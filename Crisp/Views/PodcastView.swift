import SwiftUI
import UniformTypeIdentifiers

/// Podcasts: subscribe, stream or download, and see your own listening numbers. Nothing here leaves the Mac.
struct PodcastView: View {
    @ObservedObject private var service = PodcastService.shared
    @State private var tab = Tab.library
    @State private var selectedShowID: String?
    @State private var feedText = ""

    private enum Tab: String, CaseIterable, Identifiable {
        case library = "Library", downloads = "Downloads", stats = "Stats"
        var id: String { rawValue }
    }

    private static let speeds: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Podcasts", detail: "Stream or download episodes. Your list stays on this Mac.").padding([.horizontal, .top], 14)
            if service.currentEpisode != nil { nowPlaying.padding(14); Divider() }
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().padding(12)
            switch tab {
            case .library: library
            case .downloads: downloads
            case .stats: stats
            }
            if let message = service.statusMessage {
                Divider()
                Text(message).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
        }
        .frame(minWidth: 520, minHeight: 460)
    }

    // MARK: Now playing

    private var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: service.currentEpisode?.title ?? "").font(.headline).lineLimit(1)
            Text(verbatim: service.currentShow?.title ?? "").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button { service.skip(by: -15) } label: { Image(systemName: "gobackward.15") }.accessibilityLabel("Back 15 Seconds")
                Button { service.togglePlayPause() } label: { Image(systemName: service.isPlaying ? "pause.fill" : "play.fill") }.accessibilityLabel(service.isPlaying ? "Pause" : "Play")
                    .keyboardShortcut(.space, modifiers: [])
                Button { service.skip(by: 30) } label: { Image(systemName: "goforward.30") }.accessibilityLabel("Forward 30 Seconds")
                Text(verbatim: Self.clock(service.currentTime)).font(.caption.monospacedDigit())
                Slider(value: Binding(get: { service.currentTime }, set: { service.seek(to: $0) }), in: 0...max(service.currentDuration, 1))
                Text(verbatim: Self.clock(service.currentDuration)).font(.caption.monospacedDigit())
            }
            .buttonStyle(.borderless)
            HStack {
                Picker("Speed", selection: Binding(get: { service.library.playbackRate }, set: { service.setPlaybackRate($0) })) {
                    ForEach(Self.speeds, id: \.self) { Text(verbatim: String(format: "%g×", $0)).tag($0) }
                }
                .fixedSize()
                Menu {
                    Button("Off") { service.setSleepTimer(minutes: nil) }
                    ForEach([15, 30, 60], id: \.self) { minutes in Button(String(localized: "\(minutes) minutes")) { service.setSleepTimer(minutes: minutes) } }
                } label: {
                    if let left = service.sleepTimerRemaining { Label(Self.clock(left), systemImage: "moon.zzz.fill") } else { Label("Sleep Timer", systemImage: "moon.zzz") }
                }
                .fixedSize()
                Spacer()
                Button("Stop") { service.stop() }
            }
        }
    }

    // MARK: Library

    private var library: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Add a podcast feed address", text: $feedText).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Add", action: add).disabled(feedText.trimmingCharacters(in: .whitespaces).isEmpty || service.isRefreshing)
                Button("Import OPML…", action: importOPML)
                Button("Export OPML…", action: exportOPML).disabled(service.library.shows.isEmpty)
                Button { Task { await service.refreshAll() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Check for new episodes").accessibilityLabel("Check for new episodes").disabled(service.isRefreshing)
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            if service.isRefreshing { ProgressView().controlSize(.small).padding(.bottom, 6) }
            if service.library.shows.isEmpty {
                Spacer()
                Text("Add a feed address or import an OPML file from another podcast app.").foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                HSplitView {
                    List(service.library.shows, selection: $selectedShowID) { show in
                        Text(verbatim: show.title).lineLimit(1).tag(show.id)
                    }
                    .frame(minWidth: 160, maxWidth: 220)
                    episodes
                }
            }
        }
    }

    @ViewBuilder private var episodes: some View {
        if let show = service.library.shows.first(where: { $0.id == selectedShowID }) {
            List {
                Section {
                    Stepper(String(localized: "Skip intro: \(show.skipIntroSeconds) s"), value: Binding(get: { show.skipIntroSeconds }, set: { service.setSkip(intro: $0, for: show.id) }), in: 0...300, step: 5)
                    Stepper(String(localized: "Skip outro: \(show.skipOutroSeconds) s"), value: Binding(get: { show.skipOutroSeconds }, set: { service.setSkip(outro: $0, for: show.id) }), in: 0...300, step: 5)
                    Button("Remove Show", role: .destructive) { service.removeShow(id: show.id); selectedShowID = nil }
                }
                ForEach(show.episodes) { episode in
                    HStack {
                        Button { if service.currentEpisodeID == episode.id { service.togglePlayPause() } else { service.play(episode: episode, in: show) } } label: {
                            Image(systemName: service.currentEpisodeID == episode.id && service.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.title2)
                        }
                        .accessibilityLabel(service.currentEpisodeID == episode.id && service.isPlaying ? "Pause" : "Play")
                        .buttonStyle(.borderless)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: episode.title).lineLimit(2).foregroundStyle(episode.isPlayed ? .secondary : .primary)
                            if let date = episode.pubDate { Text(date, style: .date).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if service.downloadingEpisodeIDs.contains(episode.id) {
                            ProgressView().controlSize(.small)
                        } else if episode.localFilename != nil {
                            Button { service.deleteDownload(episodeID: episode.id, showID: show.id) } label: { Image(systemName: "arrow.down.circle.fill") }
                                .buttonStyle(.borderless).help("Downloaded. Click to delete.").accessibilityLabel("Downloaded. Click to delete.")
                        } else {
                            Button { Task { await service.download(episode: episode, showID: show.id) } } label: { Image(systemName: "arrow.down.circle") }
                                .buttonStyle(.borderless).help("Download").accessibilityLabel("Download")
                        }
                        Button { service.markPlayed(!episode.isPlayed, episodeID: episode.id, showID: show.id) } label: {
                            Image(systemName: episode.isPlayed ? "checkmark.circle.fill" : "checkmark.circle")
                        }
                        .buttonStyle(.borderless).help(episode.isPlayed ? "Mark as not played" : "Mark as played").accessibilityLabel(episode.isPlayed ? "Mark as not played" : "Mark as played")
                    }
                }
            }
        } else {
            Text("Choose a show.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Downloads

    private var downloads: some View {
        Form {
            Section {
                LabeledContent("Used", value: ByteCountFormatter.string(fromByteCount: service.downloadedBytes, countStyle: .file))
                Picker("Keep up to", selection: Binding(get: { service.library.cacheLimitMB }, set: { service.setCacheLimit(mb: $0) })) {
                    Text("250 MB").tag(250); Text("500 MB").tag(500); Text("1 GB").tag(1000); Text("2 GB").tag(2000)
                }
                Toggle("Delete episodes after playing them", isOn: Binding(get: { service.library.autoDeletePlayed }, set: { service.setAutoDeletePlayed($0) }))
                Toggle("Notify me about new episodes", isOn: Binding(get: { service.library.notifyNewEpisodes }, set: { service.setNotifyNewEpisodes($0) }))
                Button("Delete All Downloads", role: .destructive) { service.clearAllDownloads() }
            } footer: {
                Text("Downloads are on this Mac only. When the limit is passed, played and oldest episodes go first. New episodes are checked when you press the refresh button.")
            }
            Section("Downloaded") {
                let items = service.library.shows.flatMap { show in show.episodes.filter { $0.localFilename != nil }.map { (show, $0) } }
                if items.isEmpty { Text("Nothing downloaded.").foregroundStyle(.secondary) }
                ForEach(items, id: \.1.id) { show, episode in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: episode.title).lineLimit(1)
                            Text(verbatim: show.title).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: episode.fileSizeBytes, countStyle: .file)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Stats

    private var stats: some View {
        let stats = service.library.stats
        let top = stats.topShows(shows: service.library.shows)
        return ScrollView {
            VStack(spacing: 12) {
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        card("Time Listened", PodcastStats.formatDuration(stats.totalListenedSeconds), "headphones")
                        card("Saved by Speed", PodcastStats.formatDuration(stats.timeSavedBySpeedSeconds), "bolt.fill")
                    }
                    GridRow {
                        card("Day Streak", String(stats.currentStreak()), "flame.fill")
                        card("Episodes Finished", String(stats.episodesCompleted), "checkmark.seal.fill")
                    }
                }
                if !top.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Top Shows").font(.headline)
                        ForEach(top, id: \.id) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(verbatim: entry.title).lineLimit(1); Spacer(); Text(verbatim: PodcastStats.formatDuration(entry.seconds)).foregroundStyle(.secondary) }
                                ProgressView(value: entry.seconds, total: max(top.first?.seconds ?? 1, 1))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("These numbers are counted on this Mac and never sent anywhere.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }

    private func card(_ title: LocalizedStringKey, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).font(.title2.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Actions

    private func add() {
        let text = feedText
        feedText = ""
        Task { await service.addFeed(urlString: text) }
    }

    private func importOPML() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "opml") ?? .xml, .xml]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await service.importOPML(from: url) }
    }

    private func exportOPML() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "navaja-podcasts.opml"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try service.exportOPML(to: url); service.statusMessage = String(localized: "Saved.") } catch { service.statusMessage = String(localized: "Could not save the file.") }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
