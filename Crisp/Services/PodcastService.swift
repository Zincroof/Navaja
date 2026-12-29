import AppKit
@preconcurrency import AVFoundation
import MediaPlayer
@preconcurrency import UserNotifications

/// A small podcast player. Nothing runs until you add a show or press play: no timers, no
/// network and no audio session at launch. Everything stays in ~/Library/Application Support.
@MainActor
final class PodcastService: ObservableObject {
    static let shared = PodcastService()

    @Published private(set) var library = PodcastLibrary()
    @Published private(set) var currentShowID: String?
    @Published private(set) var currentEpisodeID: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var currentDuration: TimeInterval = 0
    @Published private(set) var isRefreshing = false
    @Published private(set) var downloadingEpisodeIDs: Set<String> = []
    @Published private(set) var sleepTimerRemaining: TimeInterval?
    @Published var statusMessage: String?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var lastTick: TimeInterval?
    private var sleepTimer: Timer?
    private var commandsInstalled = false
    private var artwork: MPMediaItemArtwork?
    private var artworkShowID: String?
    private var lastSaved = Date.distantPast

    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Navaja/podcasts", isDirectory: true)
    private static var libraryURL: URL { folder.appendingPathComponent("library.json") }
    private static var downloadsURL: URL { folder.appendingPathComponent("downloads", isDirectory: true) }

    private init() {
        if let data = try? Data(contentsOf: Self.libraryURL), let saved = try? JSONDecoder().decode(PodcastLibrary.self, from: data) {
            library = saved
        }
    }

    var currentShow: PodcastShow? { library.shows.first { $0.id == currentShowID } }
    var currentEpisode: PodcastEpisode? { currentShow?.episodes.first { $0.id == currentEpisodeID } }
    var downloadedBytes: Int64 { library.shows.flatMap(\.episodes).filter { $0.localFilename != nil }.reduce(0) { $0 + $1.fileSizeBytes } }

    // MARK: Library

    private func save(force: Bool = true) {
        if !force, Date().timeIntervalSince(lastSaved) < 15 { return }
        lastSaved = Date()
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(library) { try? data.write(to: Self.libraryURL, options: .atomic) }
    }

    private func update(show id: String, _ change: (inout PodcastShow) -> Void) {
        guard let index = library.shows.firstIndex(where: { $0.id == id }) else { return }
        change(&library.shows[index])
    }

    private func update(episode: String, in show: String, _ change: (inout PodcastEpisode) -> Void) {
        update(show: show) { show in
            guard let i = show.episodes.firstIndex(where: { $0.id == episode }) else { return }
            change(&show.episodes[i])
        }
    }

    func setSkip(intro: Int? = nil, outro: Int? = nil, for showID: String) {
        update(show: showID) {
            if let intro { $0.skipIntroSeconds = max(0, intro) }
            if let outro { $0.skipOutroSeconds = max(0, outro) }
        }
        save()
    }

    func setCacheLimit(mb: Int) { library.cacheLimitMB = mb; enforceCacheLimit(); save() }
    func setAutoDeletePlayed(_ on: Bool) { library.autoDeletePlayed = on; save() }

    func setNotifyNewEpisodes(_ on: Bool) {
        library.notifyNewEpisodes = on
        save()
        if on {
            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) }
        }
    }

    // MARK: Feeds

    func addFeed(urlString: String) async {
        let text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false else {
            statusMessage = String(localized: "That is not a web address."); return
        }
        guard !library.shows.contains(where: { $0.feedURL.lowercased() == text.lowercased() }) else {
            statusMessage = String(localized: "Already subscribed."); return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        let show = PodcastShow(id: text, title: text, feedURL: text)
        library.shows.append(show)
        if await refresh(showID: text) == nil {
            library.shows.removeAll { $0.id == text }
            statusMessage = String(localized: "Could not read that feed.")
        } else {
            statusMessage = nil
        }
        save()
    }

    func importOPML(from url: URL) async {
        guard let data = try? Data(contentsOf: url) else { statusMessage = String(localized: "Could not open that file."); return }
        let entries = PodcastOPML.parse(data: data).filter { entry in !library.shows.contains { $0.feedURL.lowercased() == entry.feedURL.lowercased() } }
        guard !entries.isEmpty else { statusMessage = String(localized: "No new shows in that file."); return }
        isRefreshing = true
        defer { isRefreshing = false }
        library.shows.append(contentsOf: entries.map { PodcastShow(id: $0.feedURL, title: $0.title, feedURL: $0.feedURL) })
        var failed = 0
        await withTaskGroup(of: Bool.self) { group in
            // A few at a time, so a long list does not open hundreds of connections.
            let feedURLs = entries.map(\.feedURL)
            var nextIndex = 0
            let initialCount = min(4, feedURLs.count)
            while nextIndex < initialCount {
                let feedURL = feedURLs[nextIndex]
                nextIndex += 1
                group.addTask {
                    await self.refresh(showID: feedURL) != nil
                }
            }
            for await ok in group {
                if !ok { failed += 1 }
                if nextIndex < feedURLs.count {
                    let feedURL = feedURLs[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await self.refresh(showID: feedURL) != nil
                    }
                }
            }
        }
        statusMessage = failed == 0 ? String(localized: "Imported \(entries.count) shows.") : String(localized: "Imported \(entries.count) shows. \(failed) could not be read yet.")
        save()
    }

    func exportOPML(to url: URL) throws {
        try PodcastOPML.export(shows: library.shows).write(to: url, atomically: true, encoding: .utf8)
    }

    func removeShow(id: String) {
        if currentShowID == id { stop() }
        for episode in library.shows.first(where: { $0.id == id })?.episodes ?? [] where episode.localFilename != nil {
            removeFile(episode)
        }
        library.shows.removeAll { $0.id == id }
        save()
    }

    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        var fresh: [PodcastEpisode] = []
        for show in library.shows { fresh += await refresh(showID: show.id) ?? [] }
        save()
        statusMessage = fresh.isEmpty ? String(localized: "Up to date.") : String(localized: "\(fresh.count) new episodes.")
        guard library.notifyNewEpisodes, !fresh.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "New podcast episodes")
        content.body = fresh.count == 1 ? fresh[0].title : String(localized: "\(fresh.count) new episodes")
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "navaja.podcasts", content: content, trigger: nil))
    }

    /// Returns the new episodes, or nil if the feed could not be read. A 304 is an empty list.
    @discardableResult
    private func refresh(showID: String) async -> [PodcastEpisode]? {
        guard let show = library.shows.first(where: { $0.id == showID }), let url = URL(string: show.feedURL) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        if let etag = show.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let modified = show.lastModified { request.setValue(modified, forHTTPHeaderField: "If-Modified-Since") }
        guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 304 { return [] }
        guard (200..<300).contains(http.statusCode), let parsed = PodcastRSSParser.parse(data: data, feedURL: show.feedURL) else { return nil }
        // Match the freshest copy: the library may have changed while the request ran.
        guard let current = library.shows.first(where: { $0.id == showID }) else { return nil }
        var result = PodcastEngine.merge(existing: current, parsed: parsed)
        result.updated.etag = http.value(forHTTPHeaderField: "ETag")
        result.updated.lastModified = http.value(forHTTPHeaderField: "Last-Modified")
        update(show: showID) { $0 = result.updated }
        return result.newEpisodes
    }

    // MARK: Playback

    func play(episode: PodcastEpisode, in show: PodcastShow) {
        teardownPlayer()
        let item: AVPlayerItem
        if let name = episode.localFilename,
           let localURL = PodcastEngine.validatedDownloadURL(filename: name, in: Self.downloadsURL),
           FileManager.default.fileExists(atPath: localURL.path) {
            item = AVPlayerItem(url: localURL)
        } else if let url = PodcastEngine.validHTTPURL(episode.audioURL) {
            item = AVPlayerItem(url: url)
        } else { return }
        let player = AVPlayer(playerItem: item)
        self.player = player
        currentShowID = show.id
        currentEpisodeID = episode.id
        currentTime = 0
        currentDuration = episode.duration
        lastTick = nil
        library.lastShowID = show.id
        library.lastEpisodeID = episode.id
        let start = episode.isPlayed ? 0 : (episode.position > 0 ? episode.position : TimeInterval(show.skipIntroSeconds))
        if start > 0 { player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in self?.tick(seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.finishCurrent() }
        }
        installCommands()
        player.rate = library.playbackRate
        isPlaying = true
        loadArtwork(for: show)
        updateNowPlaying()
        save()
    }

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func pause() {
        player?.pause()
        isPlaying = false
        lastTick = nil
        persistPosition()
        updateNowPlaying()
        save()
    }

    func resume() {
        guard let player else { return }
        player.rate = library.playbackRate
        isPlaying = true
        updateNowPlaying()
    }

    func stop(persist: Bool = true) {
        if persist { persistPosition() }
        teardownPlayer()
        currentShowID = nil
        currentEpisodeID = nil
        currentTime = 0
        currentDuration = 0
        isPlaying = false
        setSleepTimer(minutes: nil)
        removeCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        save()
    }

    func skip(by seconds: TimeInterval) { seek(to: currentTime + seconds) }

    func seek(to seconds: TimeInterval) {
        let limit = currentDuration > 0 ? currentDuration : .greatestFiniteMagnitude
        let target = min(max(0, seconds), limit)
        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        currentTime = target
        lastTick = nil
        updateNowPlaying()
    }

    func setPlaybackRate(_ rate: Float) {
        library.playbackRate = min(max(rate, 0.5), 3.0)
        if isPlaying { player?.rate = library.playbackRate }
        updateNowPlaying()
        save()
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        guard let minutes, minutes > 0 else { sleepTimerRemaining = nil; return }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerRemaining = TimeInterval(minutes * 60)
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let left = end.timeIntervalSinceNow
                if left <= 0 { self.setSleepTimer(minutes: nil); self.pause() } else { self.sleepTimerRemaining = left }
            }
        }
    }

    func markPlayed(_ played: Bool, episodeID: String, showID: String) {
        update(episode: episodeID, in: showID) {
            $0.isPlayed = played
            if played { $0.position = 0 }
        }
        if played { removeIfAutoDelete(episodeID: episodeID, showID: showID) }
        save()
    }

    private func tick(_ seconds: TimeInterval) {
        guard seconds.isFinite, let showID = currentShowID, let episodeID = currentEpisodeID else { return }
        if let last = lastTick, isPlaying {
            PodcastEngine.recordListeningTick(stats: &library.stats, showID: showID, realElapsed: (seconds - last) / Double(max(library.playbackRate, 0.1)), playbackRate: library.playbackRate, dayKey: PodcastStats.dayKey(Date()))
        }
        lastTick = seconds
        currentTime = seconds
        if let duration = player?.currentItem?.duration.seconds, duration.isFinite, duration > 0, abs(duration - currentDuration) > 1 { currentDuration = duration }
        update(episode: episodeID, in: showID) { $0.position = seconds }
        let outro = TimeInterval(currentShow?.skipOutroSeconds ?? 0)
        if outro > 0, currentDuration > 0, seconds >= currentDuration - outro - 1.5 { finishCurrent(); return }
        updateNowPlaying()
        save(force: false)
    }

    private func finishCurrent() {
        guard let showID = currentShowID, let episodeID = currentEpisodeID else { return }
        library.stats.episodesCompleted += 1
        update(episode: episodeID, in: showID) { $0.isPlayed = true; $0.position = 0 }
        // Play the next older unplayed episode of the show if there is one.
        if let show = library.shows.first(where: { $0.id == showID }),
           let index = show.episodes.firstIndex(where: { $0.id == episodeID }),
           let next = show.episodes.dropFirst(index + 1).first(where: { !$0.isPlayed }) {
            play(episode: next, in: show)
        } else {
            stop(persist: false)
        }
        // Delete after switching/stopping so AVPlayer has released the file handle.
        removeIfAutoDelete(episodeID: episodeID, showID: showID)
        save()
    }

    private func persistPosition() {
        guard let showID = currentShowID, let episodeID = currentEpisodeID else { return }
        update(episode: episodeID, in: showID) { $0.position = currentTime }
    }

    private func teardownPlayer() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player?.pause()
        player = nil
        lastTick = nil
    }

    // MARK: Downloads

    func download(episode: PodcastEpisode, showID: String) async {
        guard episode.localFilename == nil, !downloadingEpisodeIDs.contains(episode.id), let url = PodcastEngine.validHTTPURL(episode.audioURL) else { return }
        downloadingEpisodeIDs.insert(episode.id)
        defer { downloadingEpisodeIDs.remove(episode.id) }
        guard let (temp, response) = try? await URLSession.shared.download(from: url), (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else {
            statusMessage = String(localized: "Download failed."); return
        }
        let name = PodcastEngine.safeDownloadFilename(episodeID: episode.id, audioURL: episode.audioURL, showID: showID)
        try? FileManager.default.createDirectory(at: Self.downloadsURL, withIntermediateDirectories: true)
        let destination = Self.downloadsURL.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: destination)
        do { try FileManager.default.moveItem(at: temp, to: destination) } catch { statusMessage = String(localized: "Download failed."); return }
        let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
        update(episode: episode.id, in: showID) { $0.localFilename = name; $0.fileSizeBytes = Int64(size) }
        enforceCacheLimit()
        save()
    }

    func deleteDownload(episodeID: String, showID: String) {
        guard let episode = library.shows.first(where: { $0.id == showID })?.episodes.first(where: { $0.id == episodeID }) else { return }
        removeFile(episode)
        update(episode: episodeID, in: showID) { $0.localFilename = nil; $0.fileSizeBytes = 0 }
        save()
    }

    func clearAllDownloads() {
        for show in library.shows {
            for episode in show.episodes where episode.localFilename != nil && episode.id != currentEpisodeID {
                deleteDownload(episodeID: episode.id, showID: show.id)
            }
        }
    }

    private func removeFile(_ episode: PodcastEpisode) {
        guard let name = episode.localFilename,
              let url = PodcastEngine.validatedDownloadURL(filename: name, in: Self.downloadsURL) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func removeIfAutoDelete(episodeID: String, showID: String) {
        guard library.autoDeletePlayed, episodeID != currentEpisodeID || !isPlaying else { return }
        deleteDownload(episodeID: episodeID, showID: showID)
    }

    private func enforceCacheLimit() {
        let all = library.shows.flatMap(\.episodes)
        for episode in PodcastEngine.evictionCandidates(episodes: all, cacheLimitBytes: Int64(library.cacheLimitMB) * 1_000_000, protectedEpisodeID: currentEpisodeID) {
            deleteDownload(episodeID: episode.id, showID: episode.showID)
        }
    }

    // MARK: Now Playing and media keys

    private func updateNowPlaying() {
        guard let episode = currentEpisode else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: episode.title,
            MPMediaItemPropertyArtist: currentShow?.title ?? "",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(library.playbackRate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if currentDuration > 0 { info[MPMediaItemPropertyPlaybackDuration] = currentDuration }
        if let artwork, artworkShowID == currentShowID { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    private func loadArtwork(for show: PodcastShow) {
        guard artworkShowID != show.id, let string = show.artworkURL, let url = URL(string: string) else { return }
        artworkShowID = show.id
        artwork = nil
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data), self.currentShowID == show.id else { return }
            self.artwork = Self.makeArtwork(image)
            self.updateNowPlaying()
        }
    }

    private nonisolated static func makeArtwork(_ image: NSImage) -> MPMediaItemArtwork {
        let size = image.size
        let tiff = image.tiffRepresentation
        return MPMediaItemArtwork(boundsSize: size) { _ in
            if let tiff, let copy = NSImage(data: tiff) { return copy }
            return NSImage(size: size)
        }
    }

    private nonisolated static func makeCommandHandler(
        _ action: @escaping @MainActor @Sendable (PodcastService) -> Void
    ) -> @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { _ in
            Task { @MainActor in action(PodcastService.shared) }
            return .success
        }
    }

    private nonisolated static func makeSeekHandler() -> @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in PodcastService.shared.seek(to: position) }
            return .success
        }
    }

    private func installCommands() {
        guard !commandsInstalled else { return }
        commandsInstalled = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget(handler: Self.makeCommandHandler { $0.resume() })
        center.pauseCommand.addTarget(handler: Self.makeCommandHandler { $0.pause() })
        center.togglePlayPauseCommand.addTarget(handler: Self.makeCommandHandler { $0.togglePlayPause() })
        center.skipForwardCommand.preferredIntervals = [30]
        center.skipForwardCommand.addTarget(handler: Self.makeCommandHandler { $0.skip(by: 30) })
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget(handler: Self.makeCommandHandler { $0.skip(by: -15) })
        center.changePlaybackPositionCommand.addTarget(handler: Self.makeSeekHandler())
    }

    private func removeCommands() {
        guard commandsInstalled else { return }
        commandsInstalled = false
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.skipForwardCommand, center.skipBackwardCommand, center.changePlaybackPositionCommand] {
            command.removeTarget(nil)
        }
    }

    func stopOnQuit() {
        guard player != nil || sleepTimer != nil || commandsInstalled || currentEpisodeID != nil else { return }
        stop()
    }
}
