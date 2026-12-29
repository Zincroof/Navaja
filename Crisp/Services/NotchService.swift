import AppKit
import SwiftUI

/// Makes something of the notch: media, a shelf for files, and volume and brightness.
///
/// Waiting costs one small still window per screen. The panel exists only while open.
@MainActor
final class NotchService: ObservableObject {
    static let shared = NotchService()

    private enum Keys {
        static let enabled = "crisp.notch", media = "crisp.notch.media", beside = "crisp.notch.beside"
        static let shelf = "crisp.notch.files", levels = "crisp.notch.levels", every = "crisp.notch.everyDisplay"
        static let timers = "crisp.notch.timers", calendar = "crisp.notch.calendar", downloads = "crisp.notch.downloads"
        static let batteries = "crisp.notch.batteries", swipes = "crisp.notch.swipes"
        static let bars = "crisp.notch.bars", lyrics = "crisp.notch.lyrics", queue = "crisp.notch.queue"
        static let notifications = "crisp.notch.notifications", watch = "crisp.notch.watch"
        static let hidesSystemBanner = "navaja.notch.hidesSystemBanner"
        static let pet = "navaja.notch.pet"
        static let spotify = "navaja.notch.spotify"
        static let youtube = "navaja.notch.youtube"
    }

    private static func saved(_ key: String, _ standard: Bool) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? standard }

    private func changed(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
        update()
    }

    @Published var isEnabled = saved(Keys.enabled, false) { didSet { changed(Keys.enabled, isEnabled) } }
    @Published var showsMedia = saved(Keys.media, true) { didSet { changed(Keys.media, showsMedia) } }
    @Published var showsBeside = saved(Keys.beside, true) { didSet { changed(Keys.beside, showsBeside) } }
    @Published var showsShelf = saved(Keys.shelf, true) { didSet { changed(Keys.shelf, showsShelf) } }
    @Published var showsLevels = saved(Keys.levels, true) { didSet { changed(Keys.levels, showsLevels) } }
    @Published var onEveryDisplay = saved(Keys.every, false) { didSet { changed(Keys.every, onEveryDisplay) } }

    @Published var showsTimers = saved(Keys.timers, true) { didSet { changed(Keys.timers, showsTimers) } }
    @Published var showsCalendar = saved(Keys.calendar, false) { didSet { changed(Keys.calendar, showsCalendar) } }
    @Published var showsDownloads = saved(Keys.downloads, false) { didSet { changed(Keys.downloads, showsDownloads) } }
    @Published var showsBatteries = saved(Keys.batteries, false) { didSet { changed(Keys.batteries, showsBatteries) } }
    @Published var takesSwipes = saved(Keys.swipes, true) { didSet { changed(Keys.swipes, takesSwipes) } }

    @Published var showsBars = saved(Keys.bars, false) { didSet { changed(Keys.bars, showsBars) } }
    @Published var showsLyrics = saved(Keys.lyrics, false) { didSet { changed(Keys.lyrics, showsLyrics) } }
    @Published var showsQueue = saved(Keys.queue, false) { didSet { changed(Keys.queue, showsQueue) } }
    @Published var showsSpotify = saved(Keys.spotify, false) { didSet { changed(Keys.spotify, showsSpotify) } }
    @Published var showsYouTube = saved(Keys.youtube, false) { didSet { changed(Keys.youtube, showsYouTube) } }
    @Published var showsNotifications = saved(Keys.notifications, false) { didSet { changed(Keys.notifications, showsNotifications) } }
    @Published var hidesSystemBanner = saved(Keys.hidesSystemBanner, false) { didSet { changed(Keys.hidesSystemBanner, hidesSystemBanner) } }
    @Published var showsWatch = saved(Keys.watch, false) { didSet { changed(Keys.watch, showsWatch) } }
    @Published var showsPet = saved(Keys.pet, false) { didSet { changed(Keys.pet, showsPet) } }

    /// The page to show when the notch opens.
    @Published var page = NotchPage.home
    @Published private(set) var batteries: [DeviceBattery] = []

    var pages: [NotchPage] {
        NotchPage.allCases.filter { page in
            switch page {
            case .home: showsMedia || showsShelf
            case .music: (showsMedia && (showsLyrics || showsQueue)) || showsSpotify || showsYouTube
            case .calendar: showsCalendar
            case .timers: showsTimers
            case .downloads: showsDownloads
            case .notifications: showsNotifications
            case .watch: showsWatch
            case .pet: showsPet
            }
        }
    }
    var current: NotchPage? { pages.contains(page) ? page : pages.first }

    private var screens: [CGDirectDisplayID: NotchScreen] = [:]
    private var flowShieldAlpha: CGFloat = 1.0
    private var observers: [Any] = []

    private init() {}

    func start() {
        NotchTimerService.startIfNeeded()
        if isEnabled { update() }
    }

    func stop() {
        NowPlayingService.shared.run(false)
        NotchDownloadsService.shared.run(false)
        NotchNotificationsService.shared.run(false)
        NotchWatchService.shared.stop()
        SoundBarsService.shared.run(nil)
        batteries = []
        observers = []
        screens.values.forEach { $0.remove() }
        screens = [:]
    }

    /// The same for every page, so the notch does not jump under the pointer.
    var bodyHeight: Double {
        let home = (showsMedia ? 92.0 : 0) + (showsShelf ? 92 : 0)
        return 14 + (pages == [.home] ? home : max(home, 150))
    }

    /// Read once, when the notch opens.
    func readBatteries() {
        guard showsBatteries else { batteries = []; return }
        let logitech = LogitechMouseService.shared.battery.map { [String(localized: "Logitech mouse"): $0] } ?? [:]
        Task {
            let (devices, headphones) = await Task.detached { (PowerAlertsService.deviceLevels(), Self.headphones()) }.value
            if showsBatteries { batteries = DeviceBattery.merge(devices, logitech, headphones) }
        }
    }

    private nonisolated static func headphones() -> [String: Int] {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["-json", "-timeout", "5", "SPBluetoothDataType"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return DeviceBattery.headphones(data)
    }

    private func update() {
        guard isEnabled else { return stop() }
        if observers.isEmpty {
            observers = [
                NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                    .sink { [weak self] _ in MainActor.assumeIsolated { self?.update() } },
                // A published value is set after this is sent, so look a moment later.
                NowPlayingService.shared.$item.map { $0?.isPlaying == true ? $0?.pid : nil }.removeDuplicates()
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in MainActor.assumeIsolated { self?.layOut() } },
                NotchTimerService.shared.$timers.map { $0.contains(where: \.isRunning) }.removeDuplicates()
                    .receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.layOut() } },
                NotchDownloadsService.shared.$active.map(\.isEmpty).removeDuplicates()
                    .receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.layOut() } }
            ]
        }
        var found: [CGDirectDisplayID: NotchGeometry] = [:]
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            found[id] = NotchGeometry(screen: screen.frame, leftWidth: screen.auxiliaryTopLeftArea.map { $0.width },
                                      rightWidth: screen.auxiliaryTopRightArea.map { $0.width }, topInset: screen.safeAreaInsets.top,
                                      menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY, standsIn: onEveryDisplay)
        }
        for (id, screen) in screens where found[id] != screen.geometry {
            screen.remove()
            screens[id] = nil
        }
        for (id, geometry) in found where screens[id] == nil {
            let screen = NotchScreen(geometry)
            if flowShieldAlpha < 0.99 { screen.setFlowShieldAlpha(flowShieldAlpha) }
            screens[id] = screen
        }
        screens.values.forEach { $0.layOut() }
        NowPlayingService.shared.run(showsMedia && !screens.isEmpty)
        NotchDownloadsService.shared.run(showsDownloads && !screens.isEmpty)
        NotchNotificationsService.shared.hidesSystemBanner = hidesSystemBanner
        NotchNotificationsService.shared.run(showsNotifications && !screens.isEmpty)
        if !showsWatch { NotchWatchService.shared.stop() }
        if showsShelf { ShelfService.shared.load() }
        runBars()
    }

    private func layOut() {
        screens.values.forEach { $0.layOut() }
        runBars()
    }

    private func runBars() {
        let item = NowPlayingService.shared.item, isSeen = showsMedia && showsBeside && showsBars && screens.values.contains { $0.geometry.isReal }
        SoundBarsService.shared.run(isSeen && item?.isPlaying == true ? item?.pid : nil)
    }

    // MARK: - Notifications

    func show(_ notice: NotchNotice) {
        let all = screens.values, screen = all.first { $0.geometry.isReal } ?? all.first
        if let screen, !screen.isOpen { screen.show(notice) }
    }

    // MARK: - Volume and brightness

    private func target(_ screen: NSScreen) -> NotchScreen? {
        guard isEnabled, showsLevels,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let target = screens[id], !target.isOpen else { return nil }
        return target
    }

    /// false where there is no notch to show it at; the usual slider then appears.
    func show(level: Double, image: OSDImage, marks: [Double], on screen: NSScreen) -> Bool {
        guard let target = target(screen) else { return false }
        target.show(NotchLevel(value: min(max(level / 100, 0), 1), image: image, marks: marks))
        return true
    }

    /// A volume key, if the notch shows it or it can go past 100%. macOS would draw its own
    /// slider as well, so the volume is set here then.
    func takeVolumeKey(up: Bool?, fine: Bool) -> Bool {
        let pointer = NSEvent.mouseLocation, sound = SoundService.shared
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }),
              target(screen) != nil || (sound.isSupported && sound.keysRaise), let device = SystemVolume.device else { return false }
        let wasMuted = SystemVolume.isMuted(device), level = SystemVolume.level(of: device)
        guard let up else {
            guard SystemVolume.canMute(device) else { return false }
            SystemVolume.set(level, muted: !wasMuted, on: device)
            sound.showVolume(level, isMuted: !wasMuted, on: screen)
            return true
        }
        let new = sound.volume(after: level, up: up, fine: fine)
        SystemVolume.set(new, muted: new <= 0, on: device)
        sound.showVolume(new, isMuted: new <= 0, on: screen)
        return true
    }

    func setFlowShieldAlpha(_ alpha: CGFloat) {
        guard alpha != flowShieldAlpha else { return }
        flowShieldAlpha = alpha
        for screen in screens.values {
            screen.setFlowShieldAlpha(alpha)
        }
    }
}

struct NotchLevel: Equatable {
    var value: Double
    var image: OSDImage
    var marks: [Double]
    /// Volume past its mark is past the Mac's own loudest.
    var redFrom: Double? { image == .volume ? marks.first : nil }
}

/// One screen's notch: a still window that waits, and the panel it opens.
@MainActor
final class NotchScreen: ObservableObject {
    let geometry: NotchGeometry
    @Published private(set) var isOpen = false
    /// Follows `isOpen` inside an animation.
    @Published private(set) var isSpread = false
    @Published private(set) var isDropTarget = false
    @Published private(set) var level: NotchLevel?

    private let sensor: NotchWindow
    private var panel: NotchWindow?
    private var flowShieldAlpha: CGFloat = 1.0
    private var levelWindow: NotchWindow?
    private var banner: NotchWindow?
    private var bannerHiding: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    private var hiding: Task<Void, Never>?

    init(_ geometry: NotchGeometry) {
        self.geometry = geometry
        sensor = NotchWindow(geometry.sensor(showsSides: false))
        sensor.root.onHover = { [weak self] in self?.hover($0) }
        sensor.root.onDrag = { [weak self] in if $0 { NotchService.shared.page = .home; self?.open() } }
        sensor.root.onSwipe = { [weak self] in self?.swipe($0) }
        sensor.root.onDrop = { ShelfService.shared.add($0) }
        sensor.root.show(NotchSensorView(screen: self))
        sensor.orderFrontRegardless()
    }

    private var showsSides: Bool {
        let service = NotchService.shared
        return geometry.isReal && (service.showsMedia && service.showsBeside && NowPlayingService.shared.item?.isPlaying == true
            || service.showsTimers && NotchTimerService.shared.next != nil || !NotchDownloadsService.shared.active.isEmpty)
    }

    func layOut() {
        let frame = geometry.sensor(showsSides: showsSides)
        if sensor.frame != frame { sensor.setFrame(frame, display: true) }
        sensor.root.acceptsFiles = NotchService.shared.showsShelf
        if isOpen, let panel {
            panel.root.acceptsFiles = NotchService.shared.showsShelf
            panel.setFrame(openFrame, display: true)
        }
    }

    private var openFrame: CGRect { geometry.open(bodyHeight: NotchService.shared.bodyHeight, pages: NotchService.shared.pages.count) }

    func remove() {
        [opening, watching, hiding, bannerHiding].forEach { $0?.cancel() }
        [sensor, panel, levelWindow, banner].forEach { $0?.close() }
        (panel, levelWindow, banner) = (nil, nil, nil)
    }

    // MARK: - Opening

    /// Only a pointer that stays opens it; one on its way to the menu bar passes.
    private func hover(_ isInside: Bool) {
        opening?.cancel()
        guard isInside, !isOpen else { return }
        let wait: UInt64 = geometry.isReal ? 180_000_000 : 350_000_000
        opening = Task { [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            if !Task.isCancelled { self?.open() }
        }
    }

    func open() {
        guard !isOpen, !NotchService.shared.pages.isEmpty else { return }
        opening?.cancel()
        NotchService.shared.readBatteries()
        hideLevel()
        hideBanner()
        let panel = self.panel ?? NotchWindow(openFrame)
        self.panel = panel
        panel.alphaValue = flowShieldAlpha
        panel.root.acceptsFiles = NotchService.shared.showsShelf
        panel.root.onDrag = { [weak self] in
            if $0 { NotchService.shared.page = .home }
            self?.isDropTarget = $0
        }
        panel.root.onSwipe = { [weak self] in self?.swipe($0) }
        panel.root.onDrop = { ShelfService.shared.add($0) }
        panel.root.show(NotchPanelView(screen: self))
        panel.orderFrontRegardless()
        isOpen = true
        DispatchQueue.main.async { [weak self] in self?.spread(true) }
        // Looks where the pointer is only while open, which also covers drags and windows
        // that come in front, where macOS sends no event for leaving.
        watching = Task { [weak self] in
            var away = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard let self, !Task.isCancelled, let frame = self.panel?.frame else { return }
                let isAway = !frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) && NSEvent.pressedMouseButtons == 0
                away = isAway ? away + 1 : 0
                if away >= 2 { return self.close() }
            }
        }
    }

    /// Down opens and up closes. Sideways changes the track, as on the cover of a music app.
    private func swipe(_ direction: NotchSwipe.Direction) {
        let service = NotchService.shared
        guard service.takesSwipes else { return }
        switch direction {
        case .down: open()
        case .up: if isOpen { close() } else { opening?.cancel() }
        case .left, .right:
            guard service.showsMedia, !isOpen || service.current == .home, NowPlayingService.shared.item != nil else { return }
            if direction == .left { NowPlayingService.shared.next() } else { NowPlayingService.shared.previous() }
        }
    }

    private func close() {
        watching?.cancel()
        isDropTarget = false
        spread(false)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard let self else { return }
            self.isOpen = false
            self.panel?.close()
            self.panel = nil
        }
    }

    private func spread(_ on: Bool) {
        let reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduces ? nil : .spring(duration: 0.32, bounce: on ? 0.18 : 0)) { isSpread = on }
    }

    // MARK: - Level

    func show(_ new: NotchLevel) {
        level = new
        if levelWindow == nil {
            let window = NotchWindow(geometry.level)
            window.ignoresMouseEvents = true
            window.root.show(NotchLevelView(screen: self))
            levelWindow = window
        }
        levelWindow?.orderFrontRegardless()
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            if !Task.isCancelled { self?.hideLevel() }
        }
    }

    // MARK: - Notifications

    func show(_ notice: NotchNotice) {
        let window = banner ?? NotchWindow(geometry.banner)
        banner = window
        window.alphaValue = flowShieldAlpha
        window.root.onHover = { [weak self] in if $0 { self?.bannerHiding?.cancel() } else { self?.hideBanner(after: 1.5) } }
        window.root.show(NotchBannerView(notice: notice, notchHeight: geometry.notch.height).onTapGesture { [weak self] in
            self?.hideBanner()
            NotchNotificationsService.shared.open(notice)
        })
        window.orderFrontRegardless()
        hideBanner(after: 5)
    }

    private func hideBanner(after seconds: Double) {
        bannerHiding?.cancel()
        bannerHiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.hideBanner() }
        }
    }

    private func hideBanner() {
        bannerHiding?.cancel()
        banner?.close()
        banner = nil
    }

    private func hideLevel() {
        hiding?.cancel()
        levelWindow?.close()
        levelWindow = nil
    }

    func setFlowShieldAlpha(_ alpha: CGFloat) {
        guard alpha != flowShieldAlpha else { return }
        flowShieldAlpha = alpha
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = alpha < 0.99 ? 0.18 : 0.3
            panel?.animator().alphaValue = alpha
            banner?.animator().alphaValue = alpha
        }
    }
}

/// Above the menu bar, on every Space, and never takes the keyboard.
final class NotchWindow: NSPanel {
    let root = NotchRootView()

    init(_ frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = root
    }

    override var canBecomeKey: Bool { false }
    // AppKit would push the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Reports the pointer and dropped files.
final class NotchRootView: NSView {
    var onHover: (Bool) -> Void = { _ in }
    var onDrag: (Bool) -> Void = { _ in }
    var onDrop: ([URL]) -> Bool = { _ in false }
    var onSwipe: (NotchSwipe.Direction) -> Void = { _ in }
    private var swipe = NotchSwipe()
    var acceptsFiles = false {
        didSet {
            guard acceptsFiles != oldValue else { return }
            if acceptsFiles { registerForDraggedTypes([.fileURL]) } else { unregisterDraggedTypes() }
        }
    }

    func show(_ view: some View) {
        subviews.forEach { $0.removeFromSuperview() }
        let host = FirstClickHostingView(rootView: AnyView(view.environment(\.colorScheme, .dark)))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func scrollWheel(with event: NSEvent) {
        // Fingers on a trackpad only: no mouse wheel, and not what rolls on after they lift.
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, !event.phase.isEmpty else { return }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { swipe = NotchSwipe() }
        let sign = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
        if let direction = swipe.move(event.scrollingDeltaX * sign, event.scrollingDeltaY * sign) { onSwipe(direction) }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Not for a file that is being dragged out of the shelf.
        guard sender.draggingSource == nil else { return [] }
        onDrag(true)
        return operation(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { sender.draggingSource == nil ? operation(sender) : [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { onDrag(false) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onDrag(false)
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return onDrop(urls)
    }

    /// The file stays where it is, so never "move".
    private func operation(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let offered = sender.draggingSourceOperationMask
        return offered.contains(.link) ? .link : offered.contains(.copy) ? .copy : offered.contains(.generic) ? .generic : []
    }
}

/// The panel is never key, so the first click has to count.
private final class FirstClickHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
