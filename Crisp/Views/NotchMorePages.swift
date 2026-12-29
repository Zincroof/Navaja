import SwiftUI

/// Five bars that move with the music.
struct SoundBarsView: View {
    let bands: SoundBands

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { _ in
            let levels = bands.levels
            HStack(spacing: 2) {
                ForEach(0..<levels.count, id: \.self) { index in
                    Capsule().fill(.white.opacity(0.9)).frame(width: 2.5, height: 3 + 13 * levels[index])
                }
            }
            .frame(height: 16).animation(.linear(duration: 0.05), value: levels)
        }
    }
}

private enum NotchMusicSubTab: String, CaseIterable {
    case lyrics, queue, spotify, youtube
}

/// Lyrics, Up Next, and optional opt-in Spotify / YouTube tabs inside the Notch Music page.
struct NotchMusicPage: View {
    @ObservedObject private var service = NotchService.shared
    @ObservedObject private var media = NowPlayingService.shared
    @AppStorage("navaja.notch.musicSubTab") private var selectedRaw = NotchMusicSubTab.lyrics.rawValue

    private var availableTabs: [NotchMusicSubTab] {
        var list: [NotchMusicSubTab] = []
        if service.showsMedia && service.showsLyrics { list.append(.lyrics) }
        if service.showsMedia && service.showsQueue { list.append(.queue) }
        if service.showsSpotify { list.append(.spotify) }
        if service.showsYouTube { list.append(.youtube) }
        return list
    }

    private var activeTab: NotchMusicSubTab {
        if let saved = NotchMusicSubTab(rawValue: selectedRaw), availableTabs.contains(saved) {
            return saved
        }
        return availableTabs.first ?? .lyrics
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if availableTabs.count > 1 {
                VStack(spacing: 6) {
                    if availableTabs.contains(.lyrics) { choice("quote.bubble", "Lyrics", .lyrics) }
                    if availableTabs.contains(.queue) { choice("list.bullet", "Up Next", .queue) }
                    if availableTabs.contains(.spotify) { choice("music.note.list", "Spotify", .spotify) }
                    if availableTabs.contains(.youtube) { choice("play.rectangle.fill", "YouTube", .youtube) }
                }
                .padding(.top, 10)
            }
            Group {
                switch activeTab {
                case .lyrics:
                    if media.item == nil { NotchNote(text: "Nothing is playing.") } else { NotchLyricsView() }
                case .queue:
                    if media.item == nil { NotchNote(text: "Nothing is playing.") } else { NotchQueueView() }
                case .spotify:
                    NotchSpotifyView()
                case .youtube:
                    NotchYouTubeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func choice(_ symbol: String, _ name: LocalizedStringKey, _ tab: NotchMusicSubTab) -> some View {
        let selected = activeTab == tab
        return Button { selectedRaw = tab.rawValue } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
                .foregroundStyle(selected ? .black : .white).background(.white.opacity(selected ? 1 : 0.12), in: Circle())
        }
        .buttonStyle(.plain).help(Text(name)).accessibilityLabel(Text(name)).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct NotchSpotifyView: View {
    @ObservedObject private var streaming = NotchStreamingService.shared
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !streaming.isSpotifySignedIn {
                Text("Spotify in the Notch").font(.caption.weight(.semibold)).foregroundStyle(.white)
                TextField("Spotify Client ID (redirect: navaja://oauth-callback)", text: $streaming.spotifyClientID)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                HStack {
                    Button("Sign in with Spotify") { Task { await streaming.signInSpotify() } }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    if let status = streaming.spotifyStatus {
                        Text(verbatim: status).font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    TextField("Search Spotify tracks…", text: $query)
                        .textFieldStyle(.roundedBorder).font(.caption)
                        .onSubmit { Task { await streaming.searchSpotify(query) } }
                    if streaming.spotifyCurrent != nil {
                        Button { Task { await streaming.toggleSpotifyLike() } } label: {
                            Image(systemName: streaming.spotifyIsLiked ? "heart.fill" : "heart")
                                .foregroundStyle(streaming.spotifyIsLiked ? .green : .white)
                        }
                        .buttonStyle(.plain).help(streaming.spotifyIsLiked ? "Unlike current song" : "Like current song")
                    }
                    Button { Task { await streaming.refreshSpotify() } } label: {
                        Image(systemName: "arrow.clockwise").foregroundStyle(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain).help("Refresh")
                    Button { streaming.signOutSpotify() } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right").foregroundStyle(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain).help("Sign out")
                }

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !streaming.spotifySearchResults.isEmpty {
                            Text("Search").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            ForEach(streaming.spotifySearchResults) { track in
                                spotifyButton(title: track.title, subtitle: track.artist, uri: track.uri)
                            }
                        }
                        if !streaming.spotifyQueue.isEmpty {
                            Text("Real Queue").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            ForEach(streaming.spotifyQueue.prefix(6)) { track in
                                spotifyButton(title: track.title, subtitle: track.artist, uri: track.uri)
                            }
                        }
                        if !streaming.spotifyPlaylists.isEmpty {
                            Text("Playlists").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            ForEach(streaming.spotifyPlaylists.prefix(8)) { pl in
                                spotifyButton(title: pl.name, subtitle: "\(pl.trackCount) tracks", uri: pl.uri)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .task { if streaming.isSpotifySignedIn && streaming.spotifyPlaylists.isEmpty { await streaming.refreshSpotify() } }
    }

    private func spotifyButton(title: String, subtitle: String, uri: String) -> some View {
        Button { Task { await streaming.playSpotifyURI(uri) } } label: {
            HStack {
                Text(verbatim: title).font(.caption).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: subtitle).font(.caption2).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}

private struct NotchYouTubeView: View {
    @ObservedObject private var streaming = NotchStreamingService.shared
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !streaming.isYouTubeSignedIn {
                Text("YouTube in the Notch").font(.caption.weight(.semibold)).foregroundStyle(.white)
                TextField("Google OAuth Client ID (redirect: navaja://oauth-callback)", text: $streaming.youtubeClientID)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                HStack {
                    Button("Sign in with Google") { Task { await streaming.signInYouTube() } }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    if let status = streaming.youtubeStatus {
                        Text(verbatim: status).font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    TextField("Search YouTube…", text: $query)
                        .textFieldStyle(.roundedBorder).font(.caption)
                        .onSubmit { Task { await streaming.searchYouTube(query) } }
                    Button { Task { await streaming.refreshYouTube() } } label: {
                        Image(systemName: "arrow.clockwise").foregroundStyle(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain).help("Refresh")
                    Button { streaming.signOutYouTube() } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right").foregroundStyle(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain).help("Sign out")
                }

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !streaming.youtubeSearchResults.isEmpty {
                            Text("Search").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            ForEach(streaming.youtubeSearchResults) { item in youtubeRow(item) }
                        }
                        if !streaming.youtubeSubscriptions.isEmpty {
                            Text("Subscriptions").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            ForEach(streaming.youtubeSubscriptions.prefix(8)) { item in youtubeRow(item) }
                        }
                        if !streaming.youtubePlaylists.isEmpty {
                            Text("Playlists").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                            ForEach(streaming.youtubePlaylists.prefix(8)) { item in youtubeRow(item) }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .task { if streaming.isYouTubeSignedIn && streaming.youtubeSubscriptions.isEmpty { await streaming.refreshYouTube() } }
    }

    private func youtubeRow(_ item: YouTubeItem) -> some View {
        Button { NSWorkspace.shared.open(item.webURL) } label: {
            HStack {
                Text(verbatim: item.title).font(.caption).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: item.subtitle).font(.caption2).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}

private struct NotchQueueView: View {
    @ObservedObject private var media = NowPlayingService.shared
    @State private var hoveredIndex: Int?

    var body: some View {
        Group {
            if let songs = media.upNext, !songs.isEmpty {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                            let isJumping = media.jumpingToIndex == index
                            let isHovered = hoveredIndex == index
                            Button {
                                media.playUpNext(at: index)
                            } label: {
                                HStack(spacing: 10) {
                                    Group {
                                        if isJumping || isHovered {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(.white)
                                        } else {
                                            Text(verbatim: "\(index + 1)")
                                                .font(.system(size: 11))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(width: 18, alignment: .trailing)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(verbatim: song.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                        if !song.artist.isEmpty { Text(verbatim: song.artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(.white.opacity(isJumping ? 0.18 : (isHovered ? 0.10 : 0)))
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { inside in hoveredIndex = inside ? index : (hoveredIndex == index ? nil : hoveredIndex) }
                            .accessibilityLabel(Text("Play \(song.title)"))
                        }
                    }
                    .padding(.vertical, 10)
                }
            } else {
                NotchNote(text: media.upNext == nil ? "Looking…" : "\(media.app?.localizedName ?? String(localized: "This player")) does not share what comes next.")
            }
        }
        .onAppear { media.wantsQueue = true }
        .onDisappear { media.wantsQueue = false }
    }
}

private struct NotchLyricsView: View {
    @ObservedObject private var media = NowPlayingService.shared
    @ObservedObject private var service = LyricsService.shared
    /// The song the user asked about, outside a music player. There it could be any video, so it is not sent by itself.
    @State private var allowed: String?

    private var isMusicPlayer: Bool {
        guard let pid = media.item?.pid, pid > 0, let path = SoundService.appPath(of: pid), let app = Bundle(path: path) else { return false }
        return Lyrics.isMusicPlayer(id: app.bundleIdentifier ?? "", category: app.infoDictionary?["LSApplicationCategoryType"] as? String ?? "")
    }
    private var song: String { [media.item?.title, media.item?.artist, media.item.map { "\(Int($0.duration))" }].compactMap { $0 }.joined(separator: "\n") }

    var body: some View {
        Group {
            if !OnlineNotice.lyrics.isAccepted {
                ask(String(localized: "Lyrics come from the website lrclib.net."), "Go Online…") { if OnlineNotice.lyrics.accept() { find() } }
            } else if !isMusicPlayer, allowed != song {
                ask(String(localized: "Look up “\(media.item?.title ?? "")” at lrclib.net?"), "Find Lyrics") { allowed = song; find() }
            } else {
                switch service.state {
                case .nothing, .looking: NotchNote(text: "Looking…")
                case .missing: NotchNote(text: "No lyrics found for this song.")
                case .failed(let why): ask(why, "Try Again") { service.find(media.item, again: true) }
                case .found(let lyrics):
                    if lyrics.lines.isEmpty { NotchNote(text: "This song has no words.") } else if let item = media.item { LyricsLines(lyrics: lyrics, item: item) }
                }
            }
        }
        .onAppear(perform: find)
        .onChange(of: song) { find() }
        .onDisappear { service.stop() }
    }

    private func find() { if isMusicPlayer || allowed == song { service.find(media.item) } else { service.stop() } }

    private func ask(_ text: String, _ button: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text(verbatim: text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3)
            PillButton(title: Text(button), isStrong: true, action: action)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LyricsLines: View {
    let lyrics: Lyrics
    let item: NowPlaying

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !item.isPlaying || !lyrics.isTimed)) { context in
            let now = lyrics.index(at: item.elapsed(at: context.date))
            ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                            Text(verbatim: line.text.isEmpty ? "♪" : line.text)
                                .font(.system(size: 15, weight: index == now ? .bold : .medium))
                                .foregroundStyle(.white.opacity(!lyrics.isTimed || index == now ? 1 : 0.4))
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                .onTapGesture { if let time = line.time { NowPlayingService.shared.seek(to: time) } }
                                .id(index)
                        }
                    }
                    .padding(.vertical, 14)
                }
                .onAppear { if let now { reader.scrollTo(now, anchor: .center) } }
                .onChange(of: now) { _, new in withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(new ?? 0, anchor: .center) } }
            }
        }
    }
}

struct NotchNoticeRow: View {
    let notice: NotchNotice
    var lines = 1

    var body: some View {
        HStack(spacing: 10) {
            if let icon = NotchNotificationsService.shared.icon(of: notice) {
                Image(nsImage: icon).resizable().frame(width: 28, height: 28)
            } else {
                Image(systemName: "bell.fill").font(.system(size: 13)).frame(width: 28, height: 28).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: notice.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if !notice.text.isEmpty { Text(verbatim: notice.text).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(lines) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct NotchNotificationsPage: View {
    @ObservedObject private var service = NotchNotificationsService.shared

    var body: some View {
        if !AXIsProcessTrusted() {
            NotchNote(text: "Allow Navaja under Privacy & Security > Accessibility to see notifications here.")
        } else if service.notices.isEmpty {
            NotchNote(text: "No new notifications")
        } else {
            HStack(alignment: .top, spacing: 8) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(service.notices) { notice in
                            HStack(spacing: 8) {
                                Button { service.open(notice) } label: { NotchNoticeRow(notice: notice, lines: 2) }.buttonStyle(.plain)
                                Text(notice.date, format: .dateTime.hour().minute()).font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 10)
                }
                RoundButton(symbol: "xmark", name: "Clear All") { service.clear() }.padding(.top, 10)
            }
        }
    }
}

/// A new notification, for a few seconds.
struct NotchBannerView: View {
    let notice: NotchNotice
    let notchHeight: Double

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(top: 8, bottom: 20).fill(.black)
            NotchNoticeRow(notice: notice, lines: 2).foregroundStyle(.white).padding(.horizontal, 24).frame(height: 48).padding(.top, notchHeight + 2)
        }
    }
}

struct NotchWatchPage: View {
    @ObservedObject private var service = NotchWatchService.shared

    var body: some View {
        HStack(spacing: 12) {
            if service.isWatching {
                Group {
                    if let picture = service.picture {
                        Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else { NotchNote(text: "Looking…") }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tell Me When It").font(.system(size: 11)).foregroundStyle(.secondary)
                    choice("Changes", .changes)
                    choice("Stops Changing", .stops)
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        RoundButton(symbol: "viewfinder", name: "Choose Another Part") { service.choose() }
                        RoundButton(symbol: "xmark", name: "Stop Watching") { service.stop() }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            } else {
                VStack(spacing: 10) {
                    Text(service.message ?? String(localized: "See a part of the screen here, such as a progress bar or a score."))
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    PillButton(title: Text("Choose a Part…"), isStrong: true) { service.choose() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.vertical, 10)
        .onAppear { service.isShown = true }
        .onDisappear { service.isShown = false }
    }

    private func choice(_ title: LocalizedStringKey, _ alert: AreaWatch.Alert) -> some View {
        PillButton(title: Text(title), isStrong: service.alert == alert) { service.alert = service.alert == alert ? .off : alert }
            .accessibilityAddTraits(service.alert == alert ? .isSelected : [])
    }
}
