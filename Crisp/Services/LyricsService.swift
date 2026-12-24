import Foundation

/// Finds the words of the song that plays, at LRCLIB. Asks only after the user agreed to it, and
/// only while the lyrics are on screen.
@MainActor
final class LyricsService: ObservableObject {
    static let shared = LyricsService()

    enum State: Equatable { case nothing, looking, found(Lyrics), missing, failed(String) }

    @Published private(set) var state = State.nothing

    private var known: [Lyrics.Question: Lyrics?] = [:]
    private var asked: Lyrics.Question?
    private var work: Task<Void, Never>?
    private var waitUntil = Date.distantPast
    private lazy var session: URLSession = {
        // Keeps nothing on disk: no cookies, no history.
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForRequest = 20
        setup.httpAdditionalHeaders = ["User-Agent": "Navaja/\(AppInfo.version) (https://navaja.ca)"]
        return URLSession(configuration: setup, delegate: OnlyLyricsSite(), delegateQueue: nil)
    }()

    private init() {}

    func find(_ item: NowPlaying?, again: Bool = false) {
        guard OnlineNotice.lyrics.isAccepted, let item else { return stop() }
        guard let question = Lyrics.Question(title: item.title, artist: item.artist, album: item.album, duration: item.duration) else {
            stop()
            state = .missing
            return
        }
        guard question != asked || again else { return }
        work?.cancel()
        asked = question
        if let answer = known[question] { state = answer.map(State.found) ?? .missing; return }
        guard Date() >= waitUntil else { state = .failed(String(localized: "The site is busy. Try again in a minute.")); return }
        state = .looking
        work = Task {
            do {
                // Songs that are skipped quickly are not looked up.
                try await Task.sleep(for: .milliseconds(600))
                var answer: Lyrics?
                if let url = question.exact, let data = try await get(url) { answer = try Lyrics.read(data) }
                if answer == nil, let url = question.search, let data = try await get(url) { answer = try Lyrics.best(data, seconds: question.seconds) }
                try Task.checkCancellation()
                if known.count > 40 { known = [:] }
                known[question] = .some(answer)
                state = answer.map(State.found) ?? .missing
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed(error is Lyrics.Problem ? String(localized: "The site gave an answer that Navaja can't read. Try again later.")
                    : Date() < waitUntil ? String(localized: "The site is busy. Try again in a minute.")
                    : String(localized: "Could not connect. If you use a firewall, allow Navaja and try again."))
            }
        }
    }

    func stop() {
        work?.cancel()
        asked = nil
        state = .nothing
    }

    /// nil if the site does not have it.
    private func get(_ url: URL) async throws -> Data? {
        let (data, response) = try await session.data(from: url)
        guard let answer = response as? HTTPURLResponse else { throw Lyrics.Problem.unreadable }
        switch answer.statusCode {
        case 200: return data
        case 404: return nil
        case 429, 503:
            let wait = answer.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            waitUntil = Date().addingTimeInterval(min(max(wait, 10), 3600) * .random(in: 1...1.3))
            throw URLError(.resourceUnavailable)
        default: throw Lyrics.Problem.unreadable
        }
    }
}

/// The site must not send Navaja on to another one that the user was not told about.
private final class OnlyLyricsSite: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        request.url?.scheme == "https" && request.url?.host == Lyrics.host ? request : nil
    }
}
