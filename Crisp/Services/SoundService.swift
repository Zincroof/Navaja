import AppKit
import AudioToolbox
import CoreAudio
import os.log

/// What one app's sound does differently.
struct AppSound: Codable, Equatable {
    var level = 1.0
    var isMuted = false
    /// Plays here instead of on the Mac's output.
    var output: String?
    /// The name last seen, for the list while the app is closed.
    var name = ""

    var isStandard: Bool { level == 1 && !isMuted && output == nil }
}

/// Volume per app, volume above the Mac's loudest, and equaliser profiles per output.
///
/// Sound is touched only where something is set, and only while it plays. With everything at
/// its standard there is no listener and no tap, and macOS is never asked for permission.
@MainActor
final class SoundService: ObservableObject {
    static let shared = SoundService()

    struct App: Identifiable, Equatable {
        let id: String
        let name: String
        let path: String?
        var isPlaying: Bool
    }

    struct Output: Identifiable, Equatable {
        let id: String
        let name: String
    }

    static let loudestApp = 2.0
    static let loudestOutput = 4.0

    @Published private(set) var appSounds: [String: AppSound] = load(Keys.apps) ?? [:]
    @Published private(set) var outputSounds: [String: OutputSound] = load(Keys.outputs) ?? [:]
    @Published private(set) var imported: [String: SoundProfile] = load(Keys.imported) ?? [:]
    /// Headphones get their profile by name without being asked for.
    @Published var detectsHeadphones = UserDefaults.standard.bool(forKey: Keys.detects) {
        didSet {
            UserDefaults.standard.set(detectsHeadphones, forKey: Keys.detects)
            updateSoon()
        }
    }
    /// The volume keys go on into the boost.
    @Published var keysRaise = UserDefaults.standard.bool(forKey: Keys.keysRaise) {
        didSet { UserDefaults.standard.set(keysRaise, forKey: Keys.keysRaise) }
    }
    @Published private(set) var apps: [App] = []
    @Published private(set) var outputs: [Output] = []
    @Published private(set) var current: Output?
    /// Something plays and should be changed, but no sound arrives: macOS withholds it.
    @Published private(set) var seemsBlocked = false

    var isSupported: Bool { if #available(macOS 14.2, *) { true } else { false } }

    private enum Keys {
        static let apps = "crisp.sound.apps"
        static let outputs = "crisp.sound.outputs"
        static let imported = "crisp.sound.imported"
        static let keysRaise = "crisp.sound.keysRaise"
        static let detects = "crisp.sound.detectsHeadphones"
    }

    private static let log = Logger(subsystem: "com.crisp.app", category: "sound")

    private struct RouteKey: Hashable {
        var app: String?  // nil: all the others
        var processes: [AudioObjectID]
        var output: String
        var rate: Double
    }

    private var routes: [RouteKey: AnyObject] = [:]
    private var isProven = false
    private var isListening = false
    private var watched: Set<AudioObjectID> = []
    private var watchedDevice: AudioObjectID?
    private var lastPlayed: [String: Date] = [:]
    private var pending: Task<Void, Never>?
    private var proving: Task<Void, Never>?
    /// A function and not a block: Swift wraps a block anew for each call, so macOS would not
    /// find the one to remove. Called on a thread of Core Audio's.
    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, _ in
        DispatchQueue.main.async { MainActor.assumeIsolated { SoundService.shared.updateSoon() } }
        return noErr
    }

    private init() {}

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    func start() {
        guard isSupported, isNeeded else { return }
        update()
    }

    /// The apps get their own sound back.
    func stop() {
        pending?.cancel()
        proving?.cancel()
        proving = nil
        seemsBlocked = false
        routes = [:]
        listen(false)
    }

    // MARK: - Settings

    func sound(of app: String) -> AppSound { appSounds[app] ?? AppSound() }

    func set(_ sound: AppSound, of app: App) {
        var sound = sound
        if sound.level > max(1, self.sound(of: app.id).level), !BoostNotice.sound.isAccepted {
            sound.level = 1
            BoostNotice.sound.askAfterDragging()
        }
        sound.name = app.name
        appSounds[app.id] = sound.isStandard ? nil : sound
        Self.save(appSounds, Keys.apps)
        changed()
    }

    func sound(of output: Output) -> OutputSound { outputSounds[output.id] ?? OutputSound() }

    func set(_ sound: OutputSound, of output: Output) {
        var sound = sound
        if sound.boost > max(1, self.sound(of: output).boost), !BoostNotice.sound.isAccepted {
            sound.boost = 1
            BoostNotice.sound.askAfterDragging()
        }
        outputSounds[output.id] = sound == OutputSound() ? nil : sound
        Self.save(outputSounds, Keys.outputs)
        changed()
    }

    private func setBoost(_ boost: Double) {
        guard let current, sound(of: current).boost != boost else { return }
        var sound = sound(of: current)
        sound.boost = boost
        set(sound, of: current)
    }

    /// Sets the boost for a volume key and returns the Mac's or monitor's own new volume.
    func volume(after level: Double, up: Bool, fine: Bool) -> Double {
        guard isSupported, keysRaise else { return min(max(BrightnessKeySteps.next(from: level, up: up, fine: fine), 0), 100) }
        readOutputs()
        let next = VolumeScale.step(level: level, boost: current.map { sound(of: $0).boost } ?? 1, up: up, fine: fine)
        setBoost(next.boost)
        return next.level
    }

    /// The same for a place on the slider.
    func volume(at position: Double) -> Double {
        guard isSupported, keysRaise else { return position * 100 }
        let next = VolumeScale.split(position)
        readOutputs()
        setBoost(next.boost)
        return next.level
    }

    func showVolume(_ level: Double, isMuted: Bool, on screen: NSScreen) {
        let raises = isSupported && keysRaise
        if raises { readOutputs() }
        let shown = raises ? VolumeScale.position(level: level, boost: current.map { sound(of: $0).boost } ?? 1) * 100 : level
        BrightnessHUDService.shared.show(level: isMuted ? 0 : shown, image: isMuted || level <= 0 ? .mute : .volume,
                                         marks: raises ? [VolumeScale.systemEnd] : [], on: screen)
    }

    /// Reads an AutoEq or Equalizer APO text file. nil if it holds no filters.
    func importProfile(_ url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8), let profile = SoundProfile(text: text) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: " ParametricEQ", with: "")
        imported[name] = profile
        Self.save(imported, Keys.imported)
        return name
    }

    private var isNeeded: Bool { detectsHeadphones || !appSounds.isEmpty || !outputSounds.isEmpty }

    /// Levels of running routes follow at once; what else changed follows in a moment.
    private func changed() {
        if #available(macOS 14.2, *) {
            for (key, route) in routes { if let route = route as? AudioRoute { tune(route, key) } }
        }
        updateSoon()
    }

    // MARK: - Profiles

    private lazy var headphones: [String: Substring] = {
        guard let url = Bundle.main.url(forResource: "HeadphoneProfiles", withExtension: "bin"), let data = try? Data(contentsOf: url),
              let plain = try? (data as NSData).decompressed(using: .zlib) as Data else { return [:] }
        return Dictionary(String(decoding: plain, as: UTF8.self).split(separator: "\n").compactMap { line in
            line.firstIndex(of: "\t").map { (String(line[..<$0]), line[line.index(after: $0)...]) }
        }, uniquingKeysWith: { first, _ in first })
    }()
    private var matches: [String: String?] = [:]

    private(set) lazy var headphoneNames: [String] = headphones.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }

    func match(for output: Output) -> String? {
        if let known = matches[output.name] { return known }
        let found = HeadphoneMatch.best(for: output.name, in: headphones.keys)
        matches[output.name] = .some(found)
        return found
    }

    func profile(named name: String) -> SoundProfile? { imported[name] ?? headphones[name].flatMap(SoundProfile.init(packed:)) }

    func profile(for output: Output) -> SoundProfile {
        let sound = sound(of: output)
        switch sound.profile {
        case .flat: return SoundProfile()
        case .graphic: return .graphic(sound.graphic)
        case .named(let name): return profile(named: name) ?? SoundProfile()
        case .automatic: return detectsHeadphones ? match(for: output).flatMap(profile(named:)) ?? SoundProfile() : SoundProfile()
        }
    }

    // MARK: - What plays

    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    private static let responsible: Responsible? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid"
    ).map { unsafeBitCast($0, to: Responsible.self) }

    /// A browser's helpers count as the browser: the outermost app in the path, or the app
    /// macOS holds responsible for a helper that lives in the system.
    static func appPath(of pid: pid_t) -> String? {
        func bundlePath(_ pid: pid_t) -> String? {
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
            let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
        }
        let parent = responsible?(pid) ?? pid
        return bundlePath(parent > 0 ? parent : pid) ?? bundlePath(pid)
    }

    static func appName(_ path: String) -> String {
        FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
    }

    private func owner(of process: AudioObjectID) -> App? {
        guard let pid = HAL.value(process, kAudioProcessPropertyPID, pid_t(0)), pid > 0, pid != getpid() else { return nil }
        guard let path = Self.appPath(of: pid), let bundle = Bundle(path: path),
              let id = bundle.bundleIdentifier, !path.hasPrefix("/System/Library/") else { return nil }
        return App(id: id, name: Self.appName(path), path: path,
                   isPlaying: HAL.value(process, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1)
    }

    /// For the views, which ask while they are open.
    func refresh() {
        guard isSupported else { return }
        readOutputs()
        var found: [String: App] = [:]
        for process in HAL.list(HAL.system, kAudioHardwarePropertyProcessObjectList) {
            guard let app = owner(of: process) else { continue }
            if found[app.id] == nil || app.isPlaying { found[app.id] = app }
        }
        // Playing ones, and those that were set before.
        let previousIDs = Set(apps.map(\.id))
        let shown = found.values.filter { $0.isPlaying || appSounds[$0.id] != nil || previousIDs.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if shown != apps { apps = shown }
    }

    private func readOutputs() {
        let all: [(AudioObjectID, Output)] = HAL.list(HAL.system, kAudioHardwarePropertyDevices).compactMap { device in
            guard !HAL.list(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
                  let uid = HAL.string(device, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("com.navajaapp."),
                  let name = HAL.string(device, kAudioObjectPropertyName) else { return nil }
            return (device, Output(id: uid, name: name))
        }
        devices = Dictionary(all.map { ($0.1.id, $0.0) }, uniquingKeysWith: { first, _ in first })
        let list = all.map(\.1).sorted { $0.name < $1.name }
        if list != outputs { outputs = list }
        let standard = HAL.defaultOutput.flatMap { id in all.first { $0.0 == id }?.1 }
        if standard != current { current = standard }
    }
    private var devices: [String: AudioObjectID] = [:]

    // MARK: - Routes

    private func updateSoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            if !Task.isCancelled { self?.update() }
        }
    }

    private func update() {
        guard #available(macOS 14.2, *) else { return }
        guard isNeeded else { return stop() }
        listen(true)
        readOutputs()
        guard let current, let device = devices[current.id] else { routes = [:]; seemsBlocked = false; return }
        if watchedDevice != device {
            watch(watchedDevice, device, kAudioDevicePropertyNominalSampleRate)
            watchedDevice = device
        }
        var members: [String: [AudioObjectID]] = [:]
        var playing: Set<String> = []
        var others = false
        let processes = HAL.list(HAL.system, kAudioHardwarePropertyProcessObjectList)
        for process in Set(processes).subtracting(watched) { watch(nil, process, kAudioProcessPropertyIsRunningOutput) }
        watched = Set(processes)
        let own = HAL.process(getpid())
        for process in processes where process != own {
            let runs = HAL.value(process, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1
            if let app = owner(of: process), let sound = appSounds[app.id], !sound.isStandard {
                members[app.id, default: []].append(process)
                if runs { playing.insert(app.id) }
            } else if runs {
                others = true
            }
        }
        // A pause keeps the route for a while, so that the next song does not start at full volume.
        let now = Date(), grace = 30.0
        for id in playing { lastPlayed[id] = now }
        if others { lastPlayed[""] = now }
        func isRecent(_ id: String) -> Bool { lastPlayed[id].map { now.timeIntervalSince($0) < grace } ?? false }

        var wanted: [RouteKey] = []
        for (id, objects) in members where isRecent(id) {
            let output = appSounds[id]?.output.flatMap { devices[$0] == nil ? nil : $0 } ?? current.id
            wanted.append(RouteKey(app: id, processes: objects.sorted(), output: output, rate: rate(of: output)))
        }
        let whole = sound(of: current)
        if isRecent(""), whole.boost != 1 || whole.isMono || whole.balance != 0 || !profile(for: current).bands.isEmpty {
            wanted.append(RouteKey(app: nil, processes: (wanted.flatMap(\.processes) + [own].compactMap { $0 }).sorted(),
                                   output: current.id, rate: rate(of: current.id)))
        }
        for key in routes.keys where !wanted.contains(key) { (routes.removeValue(forKey: key) as? AudioRoute)?.stop() }
        for key in wanted where routes[key] == nil {
            guard let route = AudioRoute(processes: key.processes, allExcept: key.app == nil, outputUID: key.output,
                                         rate: key.rate, silenceAtOnce: isProven) else {
                Self.log.error("macOS refused a sound route")
                continue
            }
            tune(route, key)
            routes[key] = route
        }
        if routes.isEmpty { seemsBlocked = false }
        if !isProven, !routes.isEmpty { prove() }
        // Ends what only waits out its pause.
        let resting = Set(lastPlayed.filter { now.timeIntervalSince($0.value) < grace }.keys).subtracting(playing).subtracting(others ? [""] : [])
        if !resting.isEmpty, !routes.isEmpty {
            pending = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((grace + 0.5) * 1e9))
                if !Task.isCancelled { self?.update() }
            }
        }
    }

    private func rate(of output: String) -> Double {
        devices[output].flatMap { HAL.value($0, kAudioDevicePropertyNominalSampleRate, Float64(0)) } ?? 48000
    }

    @available(macOS 14.2, *)
    private func tune(_ route: AudioRoute, _ key: RouteKey) {
        guard let output = outputs.first(where: { $0.id == key.output }) else { return }
        let whole = sound(of: output)
        var gain = SoundGain.factor(whole.boost)
        if let id = key.app, let sound = appSounds[id] { gain *= sound.isMuted ? 0 : SoundGain.factor(sound.level) }
        route.processor.set(gain: gain, profile: profile(for: output), rate: key.rate, isMono: whole.isMono, balance: whole.balance)
    }

    /// Until macOS allows it only silence arrives, so the apps keep their own sound until
    /// the first real sound does.
    @available(macOS 14.2, *)
    private func prove() {
        guard proving == nil else { return }
        proving = Task { [weak self] in
            var waited = 0
            while let self, !Task.isCancelled, !self.routes.isEmpty {
                let all = self.routes.values.compactMap { $0 as? AudioRoute }
                if all.contains(where: \.processor.hasHeardSound) {
                    Self.log.notice("Sound arrives, so the route takes over")
                    self.isProven = true
                    self.seemsBlocked = false
                    for route in all where !route.silenceOriginal() { Self.log.error("An app could not be silenced") }
                    break
                }
                waited += 1
                if waited == 50, !self.seemsBlocked {
                    Self.log.notice("No sound arrives: silence, or macOS withholds it")
                    self.seemsBlocked = true
                }
                try? await Task.sleep(nanoseconds: waited < 100 ? 100_000_000 : 1_000_000_000)
            }
            // A cancelled run was already cleared by stop(), and may have a successor.
            guard !Task.isCancelled, let self else { return }
            if self.routes.isEmpty { self.seemsBlocked = false }
            self.proving = nil
        }
    }

    // MARK: - Listening

    private func listen(_ on: Bool) {
        guard on != isListening else { return }
        isListening = on
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices, kAudioHardwarePropertyProcessObjectList] {
            if on { watch(nil, HAL.system, selector) } else { watch(HAL.system, nil, selector) }
        }
        if !on {
            for process in watched { watch(process, nil, kAudioProcessPropertyIsRunningOutput) }
            watch(watchedDevice, nil, kAudioDevicePropertyNominalSampleRate)
            watched = []
            watchedDevice = nil
        }
    }

    private func watch(_ old: AudioObjectID?, _ new: AudioObjectID?, _ selector: AudioObjectPropertySelector) {
        var address = HAL.address(selector)
        if let old { AudioObjectRemovePropertyListener(old, &address, Self.listener, nil) }
        if let new { AudioObjectAddPropertyListener(new, &address, Self.listener, nil) }
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") { NSWorkspace.shared.open(url) }
    }
}
