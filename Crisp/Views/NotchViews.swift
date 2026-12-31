import SwiftUI

/// The notch's outline: curved out to the screen's edge above, rounded below.
/// From DynamicNotchKit (MIT, see ACKNOWLEDGMENTS.md).
struct NotchShape: Shape {
    var top = 6.0
    var bottom = NotchGeometry.cornerRadius

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(top, bottom) }
        set { (top, bottom) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: rect.minX + top, y: rect.minY + top), control: CGPoint(x: rect.minX + top, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
            path.addQuadCurve(to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY), control: CGPoint(x: rect.minX + top, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom), control: CGPoint(x: rect.maxX - top, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - top, y: rect.minY))
            path.closeSubpath()
        }
    }
}

/// What is there all the time: nothing, or what plays, counts down or downloads beside the notch.
struct NotchSensorView: View {
    let screen: NotchScreen
    @ObservedObject private var media = NowPlayingService.shared
    @ObservedObject private var timers = NotchTimerService.shared
    @ObservedObject private var downloads = NotchDownloadsService.shared
    @ObservedObject private var sound = SoundBarsService.shared
    @ObservedObject private var service = NotchService.shared

    private var timer: NotchTimer? { service.showsTimers ? timers.next : nil }

    @ViewBuilder private func left(_ size: Double) -> some View {
        if service.showsMedia, service.showsBeside, media.item?.isPlaying == true {
            ArtworkView(size: size, radius: 4)
        } else {
            Image(systemName: timer != nil ? "timer" : "arrow.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).frame(width: size)
        }
    }

    @ViewBuilder private var right: some View {
        if let timer {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(verbatim: timer.shortClock(at: context.date)).font(.system(size: 11, weight: .medium)).monospacedDigit().fixedSize()
            }
        } else if !downloads.active.isEmpty {
            TimelineView(.periodic(from: .now, by: 1)) { _ in DownloadRing(fraction: downloads.fraction) }.frame(width: 16, height: 16)
        } else if let bands = sound.bands {
            SoundBarsView(bands: bands)
        } else {
            Image(systemName: "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > screen.geometry.notch.width + 1 {
                ZStack {
                    NotchShape(top: 4, bottom: 10).fill(.black)
                    HStack(spacing: 0) {
                        left(geo.size.height - 12).frame(width: NotchGeometry.sideWidth)
                        Spacer(minLength: 0)
                        right.frame(width: NotchGeometry.sideWidth)
                    }
                    .padding(.horizontal, 2)
                }
                .accessibilityHidden(true)
            } else {
                // Not quite clear: macOS sends nothing to a window that cannot be seen.
                Color.black.opacity(0.01)
            }
        }
    }
}

private struct ArtworkView: View {
    let size: Double
    let radius: Double
    @ObservedObject private var media = NowPlayingService.shared

    var body: some View {
        Group {
            if let image = media.artwork ?? media.app?.icon {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct NotchPanelView: View {
    @ObservedObject var screen: NotchScreen
    @ObservedObject private var service = NotchService.shared

    var body: some View {
        let notch = screen.geometry.notch, isSpread = screen.isSpread
        ZStack(alignment: .top) {
            NotchShape(top: isSpread ? 10 : 4, bottom: isSpread ? 22 : 10).fill(.black)
            VStack(spacing: 0) {
                NotchTopBar(notchWidth: notch.width).frame(height: notch.height)
                switch service.current {
                case .music: NotchMusicPage()
                case .notifications: NotchNotificationsPage()
                case .watch: NotchWatchPage()
                case .pet: NotchPetView()
                case .calendar: NotchCalendarView()
                case .timers: NotchTimersView()
                case .downloads: NotchDownloadsView()
                case .home, nil:
                    if service.showsMedia { NotchMediaView().frame(height: 92) }
                    if service.showsMedia && service.showsShelf { Divider().padding(.horizontal, 12) }
                    if service.showsShelf { NotchShelfView(isDropTarget: screen.isDropTarget).frame(height: 91) }
                }
            }
            .padding(.horizontal, 22)
            .opacity(isSpread ? 1 : 0)
        }
        .frame(maxWidth: isSpread ? .infinity : notch.width, maxHeight: isSpread ? .infinity : notch.height, alignment: .top)
        .clipShape(NotchShape(top: isSpread ? 10 : 4, bottom: isSpread ? 22 : 10))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct NotchMediaView: View {
    @ObservedObject private var media = NowPlayingService.shared

    var body: some View {
        if let item = media.item {
            HStack(spacing: 14) {
                Button { media.app?.activate() } label: { ArtworkView(size: 64, radius: 8) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Open \(media.app?.localizedName ?? "")"))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(verbatim: item.artist.isEmpty ? media.app?.localizedName ?? "" : item.artist)
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    if item.duration > 0 { NotchProgress(item: item) }
                }
                HStack(spacing: 4) {
                    button("backward.fill", "Previous", 14, media.previous)
                    button(item.isPlaying ? "pause.fill" : "play.fill", item.isPlaying ? "Pause" : "Play", 20, media.toggle)
                    button("forward.fill", "Next", 14, media.next)
                }
            }
        } else {
            Text(media.isBlocked ? "macOS does not share what is playing." : "Nothing is playing.")
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
    }

    private func button(_ symbol: String, _ name: LocalizedStringKey, _ size: Double, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
    }
}

private struct NotchProgress: View {
    let item: NowPlaying
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !item.isPlaying)) { context in
            let elapsed = dragged.map { $0 * item.duration } ?? item.elapsed(at: context.date)
            HStack(spacing: 8) {
                Text(verbatim: NowPlaying.clock(elapsed))
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.2))
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: geo.size.width * elapsed / item.duration) }
                        .frame(height: 4).frame(maxHeight: .infinity).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { dragged = min(max($0.location.x / max(geo.size.width, 1), 0), 1) }
                            .onEnded { _ in
                                if let dragged { NowPlayingService.shared.seek(to: dragged * item.duration) }
                                dragged = nil
                            })
                }
                .frame(height: 14)
                Text(verbatim: NowPlaying.clock(item.duration))
            }
            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            .accessibilityElement()
            .accessibilityLabel(Text("Position"))
            .accessibilityValue(Text(verbatim: NowPlaying.clock(elapsed)))
        }
    }
}

private struct NotchShelfView: View {
    let isDropTarget: Bool
    @ObservedObject private var shelf = ShelfService.shared

    var body: some View {
        HStack(spacing: 10) {
            if shelf.items.isEmpty {
                Label(isDropTarget ? "Release to keep here" : "Drop files here", systemImage: "tray.and.arrow.down")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(shelf.items) { ShelfItemView(item: $0) } }
                }
                VStack(spacing: 6) {
                    side("AirDrop All", "dot.radiowaves.left.and.right", shelf.airDrop)
                    side("Clear Shelf", "xmark", shelf.clear)
                }
            }
        }
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(isDropTarget ? 0.6 : shelf.items.isEmpty ? 0.15 : 0), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .padding(.vertical, 6)
        }
    }

    private func side(_ name: LocalizedStringKey, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
                .background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain).help(Text(name)).accessibilityLabel(Text(name))
    }
}

private struct ShelfItemView: View {
    let item: ShelfService.Item
    @ObservedObject private var shelf = ShelfService.shared
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: shelf.pictures[item.url] ?? NSImage()).resizable().aspectRatio(contentMode: .fit).frame(width: 44, height: 44)
            Text(verbatim: item.url.lastPathComponent).font(.system(size: 10)).lineLimit(1).truncationMode(.middle).frame(width: 64)
        }
        .padding(4)
        .background(.white.opacity(isHovered ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button { shelf.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .gray)
                }
                .buttonStyle(.plain).accessibilityLabel("Remove")
            }
        }
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .help(Text(verbatim: item.url.lastPathComponent))
        .accessibilityElement(children: .combine)
        .accessibilityAction { NSWorkspace.shared.open(item.url) }
    }
}

struct NotchLevelView: View {
    @ObservedObject var screen: NotchScreen

    var body: some View {
        let level = screen.level ?? NotchLevel(value: 0, image: .volume, marks: [])
        ZStack {
            NotchShape(top: 6, bottom: 12).fill(.black)
            HStack {
                Image(systemName: Self.symbol(level)).font(.system(size: 14, weight: .medium)).frame(width: 72)
                Spacer()
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        if let red = level.redFrom, level.value > red {
                            Capsule().fill(.red).frame(width: geo.size.width * level.value)
                        }
                        Capsule().fill(.white).frame(width: geo.size.width * min(level.value, level.redFrom ?? 1))
                        ForEach(level.marks, id: \.self) { mark in
                            Rectangle().fill(.gray).frame(width: 1.5).offset(x: geo.size.width * mark)
                        }
                    }
                }
                .frame(width: 64, height: 5)
                .padding(.trailing, 16)
            }
            .foregroundStyle(.white)
        }
        .accessibilityHidden(true)
    }

    private static func symbol(_ level: NotchLevel) -> String {
        switch level.image {
        case .brightness: level.value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .mute: "speaker.slash.fill"
        case .keyboardLight: level.value < 0.5 ? "light.min" : "light.max"
        default: level.value < 0.34 ? "speaker.wave.1.fill" : level.value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }
}

/// Settings > Notch.
struct AdvancedNotchTab: View {
    @ObservedObject private var service = NotchService.shared
    @ObservedObject private var media = NowPlayingService.shared
    @ObservedObject private var calendar = NotchCalendarService.shared
    @ObservedObject private var sound = SoundBarsService.shared

    private var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }

    var body: some View {
        Form {
            Section {
                CenteredToggle(title: "Use the Notch", detail: Text("Rest the pointer on it to open it"), isOn: $service.isEnabled)
                if !hasNotch && !service.onEveryDisplay {
                    Text("No connected display has a notch. Turn on Displays Without a Notch to use the top edge.").foregroundStyle(.secondary)
                }
            }
            Section {
                CenteredToggle(title: "Media Controls", detail: Text("Shows what is playing, with play and skip buttons"), isOn: $service.showsMedia)
                if service.showsMedia {
                    CenteredToggle(title: "Show Beside the Notch", detail: Text("Shows the cover in the menu bar while it plays"),
                                   isOn: $service.showsBeside)
                    if service.showsBeside, SoundBarsService.isSupported {
                        CenteredToggle(title: "Bars That Follow the Music", detail: Text("Measures how loud the player is. macOS asks to allow this the first time."), isOn: $service.showsBars)
                        AccessNote(isNeeded: service.showsBars && sound.seemsBlocked, text: "No sound arrives. Allow Navaja under Privacy & Security > Screen & System Audio Recording.", pane: "Privacy_ScreenCapture")
                    }
                    CenteredToggle(title: "Lyrics", detail: Text("Looks up the song at lrclib.net while the lyrics are open"), isOn: Binding(get: { service.showsLyrics }, set: { on in
                        if on { Task { service.showsLyrics = OnlineNotice.lyrics.accept() } } else { service.showsLyrics = false }
                    }))
                    CenteredToggle(title: "Up Next", detail: Text("Lists the next songs. Some players do not share them."), isOn: $service.showsQueue)
                }
                CenteredToggle(title: "Spotify in the Notch", detail: Text("Like songs, pick playlists and see the real Spotify queue. Goes online only after sign-in."), isOn: $service.showsSpotify)
                if service.showsSpotify {
                    NotchSpotifyAccountRow()
                }
                CenteredToggle(title: "YouTube in the Notch", detail: Text("Browse your subscriptions and playlists from the notch. Goes online only after sign-in."), isOn: $service.showsYouTube)
                if service.showsYouTube {
                    NotchYouTubeAccountRow()
                }
                if media.isBlocked {
                    Text("macOS does not share what is playing, so the controls stay empty.").foregroundStyle(.orange)
                }
                CenteredToggle(title: "File Shelf", detail: Text("Drop files on the notch and drag them out later"),
                               isOn: $service.showsShelf)
                CenteredToggle(title: "Timers", detail: Text("Start up to three timers. The time left shows beside the notch."), isOn: $service.showsTimers)
                CenteredToggle(title: "Calendar", detail: Text("Shows today and tomorrow, with a button to join video calls"), isOn: Binding(get: { service.showsCalendar }, set: { on in
                    service.showsCalendar = on
                    if on { Task { await calendar.ask() } }
                }))
                if service.showsCalendar && !calendar.isAllowed {
                    HStack {
                        Text("Navaja cannot read your calendars yet.").foregroundStyle(.orange)
                        Spacer()
                        Button(calendar.canAsk ? "Allow…" : "Open System Settings…") {
                            if calendar.canAsk { Task { await calendar.ask() } } else { NotchCalendarView.openSettings() }
                        }
                    }
                }
                CenteredToggle(title: "Downloads", detail: Text("Shows how far your browser's downloads are"), isOn: $service.showsDownloads)
                CenteredToggle(title: "Notifications", detail: Text("Shows new ones at the notch and keeps the last \(NotchNotice.most) until you lock your Mac."), isOn: $service.showsNotifications)
                if service.showsNotifications {
                    CenteredToggle(title: "Hide macOS Notification Banner", detail: Text("Dismisses the macOS banner right after showing it at the notch."), isOn: $service.hidesSystemBanner)
                }
                AccessNote(isNeeded: service.showsNotifications && !AXIsProcessTrusted())
                CenteredToggle(title: "Watch an Area", detail: Text("Shows a part of the screen in the notch, and can tell you when it changes. Needs Screen Recording."), isOn: $service.showsWatch)
                CenteredToggle(title: "Notch Pet", detail: Text("A pocket virtual pet living in your notch. Feed, play, nap, and watch it grow."), isOn: $service.showsPet)
                CenteredToggle(title: "Device Batteries", detail: Text("Shows the two wireless devices with the lowest battery"), isOn: $service.showsBatteries)
                CenteredToggle(title: "Volume and Brightness", detail: Text("Shows the level at the notch instead of a slider"),
                               isOn: $service.showsLevels)
                CenteredToggle(title: "Trackpad Swipes", detail: Text("Swipe down to open, up to close, and sideways to change the track"), isOn: $service.takesSwipes)
                CenteredToggle(title: "Displays Without a Notch", detail: Text("Rest the pointer at the middle of the top edge"),
                               isOn: $service.onEveryDisplay)
            } footer: {
                Text("Files stay in their own folder. The volume and brightness keys need Accessibility, and the calendar needs access to your calendars.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(!service.isEnabled)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
    }
}

private struct NotchSpotifyAccountRow: View {
    @ObservedObject private var streaming = NotchStreamingService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Spotify Client ID (redirect: navaja://oauth-callback)", text: $streaming.spotifyClientID)
                    .textFieldStyle(.roundedBorder)
                if streaming.isSpotifySignedIn {
                    Button("Sign Out", role: .destructive) { streaming.signOutSpotify() }
                } else {
                    Button("Sign In") { Task { await streaming.signInSpotify() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(streaming.spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let status = streaming.spotifyStatus {
                Text(verbatim: status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 16)
        .onAppear { streaming.loadSaved() }
    }
}

private struct NotchYouTubeAccountRow: View {
    @ObservedObject private var streaming = NotchStreamingService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Google Client ID (create it as an iOS app)", text: $streaming.youtubeClientID)
                    .textFieldStyle(.roundedBorder)
                if streaming.isYouTubeSignedIn {
                    Button("Sign Out", role: .destructive) { streaming.signOutYouTube() }
                } else {
                    Button("Sign In") { Task { await streaming.signInYouTube() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(streaming.youtubeClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let status = streaming.youtubeStatus {
                Text(verbatim: status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 16)
        .onAppear { streaming.loadSaved() }
    }
}
