import AppKit
import os.log

/// What is playing anywhere on the Mac, and its buttons. Runs one small helper while on.
@MainActor
final class NowPlayingService: ObservableObject {
    static let shared = NowPlayingService()

    @Published private(set) var item: NowPlaying?
    @Published private(set) var artwork: NSImage?
    /// The songs after this one. nil until the player has told.
    @Published private(set) var upNext: [NowPlaying.Song]?
    /// Non-nil while stepping forward through Up Next to reach a chosen song.
    @Published private(set) var jumpingToIndex: Int?
    /// Asked for only while the list is on screen.
    var wantsQueue = false {
        didSet {
            guard wantsQueue != oldValue else { return }
            if !wantsQueue {
                jumpTask?.cancel()
                jumpTask = nil
                jumpingToIndex = nil
                upNext = nil
            }
            send("queue \(wantsQueue ? 1 : 0)")
        }
    }
    /// macOS did not let the helper work.
    @Published private(set) var isBlocked = false

    private var process: Process?
    private var input: FileHandle?
    private var isWanted = false
    private var failures = 0
    private var jumpTask: Task<Void, Never>?

    private init() {}

    func run(_ on: Bool) {
        guard on != isWanted else { return }
        isWanted = on
        failures = 0
        isBlocked = false
        if on { launch() } else { end() }
    }

    func toggle() { send("toggle") }
    func next() { send("next") }
    func previous() { send("previous") }

    /// Jumps to a song in `upNext` by stepping forward, waiting for each track change before
    /// sending the next skip so slower players do not overshoot the chosen song.
    func playUpNext(at index: Int) {
        guard let songs = upNext, songs.indices.contains(index) else { return }
        let target = songs[index]
        let steps = index + 1
        jumpTask?.cancel()
        jumpingToIndex = index
        jumpTask = Task { [weak self] in
            defer {
                if let self, self.jumpingToIndex == index {
                    self.jumpingToIndex = nil
                }
            }
            for step in 0..<steps {
                guard !Task.isCancelled, let self else { return }
                let beforeTitle = self.item?.title
                let beforeArtist = self.item?.artist
                self.next()
                guard step < steps - 1 else { return }
                // Wait for the player to acknowledge the track change (up to 1.2s).
                for _ in 0..<30 {
                    try? await Task.sleep(for: .milliseconds(40))
                    guard !Task.isCancelled else { return }
                    if self.item?.title != beforeTitle || self.item?.artist != beforeArtist {
                        break
                    }
                }
                if let current = self.item,
                   current.title == target.title,
                   target.artist.isEmpty || current.artist == target.artist {
                    return
                }
            }
        }
    }

    func seek(to seconds: Double) {
        item?.position = seconds
        item?.date = Date()
        send(String(format: "seek %.2f", locale: Locale(identifier: "en_US_POSIX"), seconds))
    }

    var app: NSRunningApplication? { item.flatMap { $0.pid > 0 ? NSRunningApplication(processIdentifier: $0.pid) : nil } }

    private func send(_ command: String) {
        try? input?.write(contentsOf: Data((command + "\n").utf8))
    }

    // Loads NowPlayingHelper.dylib into perl; see the helper for why.
    private static let script = """
    my $h = DynaLoader::dl_load_file($ARGV[0], 0) or exit 3; \
    my $s = DynaLoader::dl_find_symbol($h, "now_playing_run") or exit 3; \
    DynaLoader::dl_install_xsub("main::run", $s); run();
    """

    private func launch() {
        guard let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("NowPlayingHelper.dylib"),
              FileManager.default.fileExists(atPath: library.path) else { isBlocked = true; return }
        let process = Process(), output = Pipe(), commands = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-MDynaLoader", "-e", Self.script, library.path]
        process.environment = [:]
        process.standardOutput = output
        process.standardInput = commands
        process.standardError = FileHandle.nullDevice
        // A button pressed just as the helper ends must not end this app with SIGPIPE.
        _ = fcntl(commands.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let lines = LineReader { line in
            if let songs = NowPlaying.readQueue(line) {
                DispatchQueue.main.async { MainActor.assumeIsolated { NowPlayingService.shared.take(songs) } }
                return
            }
            guard let read = NowPlaying.read(line) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { NowPlayingService.shared.take(read.item, read.artwork) } }
        }
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { lines.add(data) }
        }
        process.terminationHandler = { ended in
            let id = ended.processIdentifier
            DispatchQueue.main.async { MainActor.assumeIsolated { NowPlayingService.shared.ended(id) } }
        }
        do { try process.run() } catch { isBlocked = true; return }
        self.process = process
        input = commands.fileHandleForWriting
        if wantsQueue { send("queue 1") }
    }

    private func end() {
        jumpTask?.cancel()
        jumpTask = nil
        jumpingToIndex = nil
        try? input?.close()  // the helper ends with its input
        process?.terminate()
        (process, input, item, artwork, upNext) = (nil, nil, nil, nil, nil)
    }

    private func ended(_ id: Int32) {
        guard isWanted, process?.processIdentifier == id else { return }
        end()
        failures += 1
        guard failures < 4 else {
            Logger(subsystem: "com.crisp.app", category: "notch").error("The media helper does not run")
            isBlocked = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(failures)) { [weak self] in
            guard let self, self.isWanted, self.process == nil else { return }
            self.launch()
        }
    }

    private func take(_ songs: [NowPlaying.Song]) { if isWanted, wantsQueue, songs != upNext { upNext = songs } }

    private func take(_ new: NowPlaying?, _ picture: NowPlaying.Artwork) {
        guard isWanted else { return }
        let isSameTitle = new?.title == item?.title
        if new != item { item = new }
        switch picture {
        case .same: if new == nil { artwork = nil }
        // Browsers drop the picture for a moment while the same title goes on.
        case .none: if !isSameTitle || new == nil { artwork = nil }
        case .new(let data): artwork = NSImage(data: data)
        }
    }
}

/// Cuts a stream into lines. Used by one reading thread at a time.
private final class LineReader: @unchecked Sendable {
    private var rest = Data()
    private let use: (Data) -> Void

    init(_ use: @escaping (Data) -> Void) { self.use = use }

    func add(_ data: Data) {
        rest.append(data)
        while let end = rest.firstIndex(of: 10) {
            use(Data(rest[rest.startIndex..<end]))
            rest = Data(rest[rest.index(after: end)...])
        }
        if rest.count > 32 << 20 { rest = Data() }
    }
}
