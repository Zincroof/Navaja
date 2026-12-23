import AppKit
import ImageIO

/// Free pictures from NASA and Wikimedia Commons. Connects only after the user agreed to it, and only while searching or downloading.
@MainActor
final class WallpaperDownloads: ObservableObject {
    static let shared = WallpaperDownloads()
    nonisolated static let folder = URL.applicationSupportDirectory.appendingPathComponent("Navaja/Wallpapers")

    @Published private(set) var found: [OnlineWallpaper] = []
    @Published private(set) var hasMore = false
    @Published private(set) var isSearching = false
    @Published private(set) var downloading: OnlineWallpaper?
    @Published private(set) var message: String?
    @Published var isWide = false

    private var work: Task<Void, Never>?
    private var last: (source: OnlineWallpaper.Source, search: String, isWide: Bool, after: String?)?
    private lazy var session: URLSession = {
        // Keeps nothing on disk: no cookies, no history.
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForRequest = 60
        setup.httpMaximumConnectionsPerHost = 3
        setup.httpAdditionalHeaders = ["User-Agent": "Navaja/\(AppInfo.version) (https://navaja.ca)"]
        return URLSession(configuration: setup, delegate: OnlyKnownSites(), delegateQueue: nil)
    }()

    private init() {}

    func search(_ source: OnlineWallpaper.Source, for text: String) {
        let words = text.trimmingCharacters(in: .whitespaces)
        guard OnlineNotice.wallpapers.isAccepted, !words.isEmpty else { return }
        found = []
        last = (source, words, isWide, nil)
        next()
    }

    func more() { if hasMore, !isSearching { next() } }

    private func next() {
        guard let from = last else { return }
        work?.cancel()
        isSearching = true
        message = nil
        work = Task {
            do {
                var after = from.after, isMore = true, new: [OnlineWallpaper] = []
                // Small ones are left out, and there can be many. One question at a time.
                for _ in 0..<4 where isMore && new.count < 12 {
                    guard let url = OnlineWallpaper.address(from.source, search: from.search, after: after, isWide: from.isWide) else { break }
                    let answer = try OnlineWallpaper.read(await get(url), from: from.source)
                    try Task.checkCancellation()
                    new += answer.found.filter { !from.isWide || OnlineWallpaper.isWide($0.size) }
                    after = answer.next
                    isMore = after != nil
                }
                last?.after = after
                hasMore = isMore
                let known = Set(found.map(\.id))
                found += new.filter { !known.contains($0.id) }
            } catch {
                guard !Task.isCancelled else { return }
                message = Self.explain(error)
            }
            isSearching = false
        }
    }

    private func get(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        try Self.check(response)
        return data
    }

    private nonisolated static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 || code == 503 { throw OnlineWallpaper.Problem.busy }
        if code != 200 { throw OnlineWallpaper.Problem.unreadable }
    }

    private static func explain(_ error: Error) -> String {
        switch error {
        case OnlineWallpaper.Problem.busy: String(localized: "The site is busy. Wait a minute and try again, or choose one of the topics.")
        case OnlineWallpaper.Problem.unreadable: String(localized: "The site gave an answer that Navaja can't read. Try again later.")
        default: String(localized: "Could not connect. Check your internet connection. If you use a firewall, allow Navaja and try again.")
        }
    }

    func preview(_ one: OnlineWallpaper) async -> CGImage? {
        guard OnlineNotice.wallpapers.isAccepted, let data = try? await get(one.preview) else { return nil }
        return await Task.detached(priority: .utility) {
            CGImageSourceCreateWithData(data as CFData, nil).flatMap {
                CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 360] as CFDictionary)
            }
        }.value
    }

    // MARK: Downloading

    /// Saves it, or finds it if it was saved before, and gives the file.
    func download(_ one: OnlineWallpaper, then use: @escaping (URL) -> Void) {
        guard OnlineNotice.wallpapers.isAccepted else { return }
        let target = Self.folder.appendingPathComponent(one.fileName)
        message = nil
        if FileManager.default.fileExists(atPath: target.path) { return use(target) }
        work?.cancel()
        isSearching = false
        downloading = one
        work = Task {
            do {
                let (file, response) = try await session.download(from: one.file)
                defer { try? FileManager.default.removeItem(at: file) }
                try Self.check(response)
                try Task.checkCancellation()
                try Self.keep(file, as: target, from: one)
                downloading = nil
                use(target)
            } catch {
                guard !Task.isCancelled else { return }
                downloading = nil
                message = Self.explain(error)
            }
        }
    }

    /// Only a real picture of the promised size is kept.
    nonisolated static func keep(_ file: URL, as target: URL, from one: OnlineWallpaper) throws {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double,
              max(width, height) >= OnlineWallpaper.smallest.width, min(width, height) >= OnlineWallpaper.smallest.height else { throw OnlineWallpaper.Problem.unreadable }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: target)
        // Finder shows it in Get Info, so the maker can be found later.
        if let origin = try? PropertyListSerialization.data(fromPropertyList: [one.file.absoluteString, one.page.absoluteString], format: .binary, options: 0) {
            _ = origin.withUnsafeBytes { setxattr(target.path, "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, $0.count, 0, 0) }
        }
    }

    func stop() {
        work?.cancel()
        isSearching = false
        downloading = nil
    }

    func close() {
        stop()
        found = []
        last = nil
        hasMore = false
        message = nil
    }
}

/// A site must not send Navaja on to another one that the user was not told about.
private final class OnlyKnownSites: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        request.url.map(OnlineWallpaper.isAllowed) == true ? request : nil
    }
}
