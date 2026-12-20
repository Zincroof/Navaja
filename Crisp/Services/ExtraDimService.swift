import AppKit
import Combine

/// Dims a display below its lowest brightness with a black, click-through window.
///
/// A window and not the gamma table: macOS ignores gamma writes on some MacBook panels
/// while automatic brightness is on (developer.apple.com/forums/thread/795074). It also
/// cannot outlive the app, so a crash or quit always leaves the screen normal. Levels
/// are per display UUID and last until quit.
@MainActor
final class ExtraDimService: ObservableObject {
    static let shared = ExtraDimService()

    @Published private(set) var levels: [String: Double] = [:]

    private var windows: [String: NSWindow] = [:]
    private var brightnessWatch: [String: AnyCancellable] = [:]
    /// Brightness before the shortcut dimmed a display, put back when it undims.
    private var returnBrightness: [String: Double] = [:]
    /// The display's own brightness is still on its way down until then.
    private var settleUntil: [String: Date] = [:]

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncWindows() }
        }
    }

    func level(for display: DisplayInfo) -> Double { levels[display.displayUUID] ?? 0 }

    /// The level a brightness key press leads to, nil when it is not an extra-dim press.
    func nextLevel(for display: DisplayInfo, up: Bool, stops: Double) -> Double? {
        guard SettingsService.shared.extraDimEnabled else { return nil }
        return ExtraDimMath.next(level: level(for: display), up: up,
                                 brightness: brightness(of: display), isBuiltin: display.isBuiltin, stops: stops)
    }

    // MARK: - One scale for dim, brightness and boost

    func scale(for display: DisplayInfo) -> BrightnessScale {
        BrightnessScale(max: display.maxBrightness, isBuiltin: display.isBuiltin,
                        extraDim: SettingsService.shared.extraDimEnabled)
    }

    /// Where the display is on its scale. `heading` reads a running fade's target.
    func position(for display: DisplayInfo, heading: Bool = false) -> Double {
        scale(for: display).position(.init(brightness: heading ? brightness(of: display) : display.brightness,
                                           dim: level(for: display)))
    }

    /// `smooth` glides there, for a click; a drag follows the pointer.
    func setPosition(_ position: Double, for display: DisplayInfo, smooth: Bool = false) {
        let point = scale(for: display).point(at: position)
        if point.dim == 0 { setLevel(0, for: display) }
        if smooth {
            BrightnessService.shared.setBrightnessSmooth(point.brightness, for: display)
        } else if abs(brightness(of: display) - point.brightness) > 0.01 {
            display.brightness = point.brightness
            Task { await BrightnessService.shared.setBrightness(point.brightness, for: display) }
        }
        if point.dim > 0 { setLevel(point.dim, for: display) }
    }

    func setLevel(_ level: Double, for display: DisplayInfo) {
        let uuid = display.displayUUID
        let clamped = min(1, max(0, level))
        guard clamped > 0.001, SettingsService.shared.extraDimEnabled else {
            clear(uuid)
            return
        }
        levels[uuid] = clamped
        if brightnessWatch[uuid] == nil {
            brightnessWatch[uuid] = display.$brightness.dropFirst().sink { [weak self, weak display] value in
                guard let self, let display else { return }
                self.brightnessChanged(to: value, for: display)
            }
        }
        syncWindows()
    }

    /// The shortcut: straight down to a dimmed screen, and back to where it was.
    func toggle(for display: DisplayInfo) {
        let uuid = display.displayUUID
        if level(for: display) > 0 {
            let back = returnBrightness[uuid]
            clear(uuid)
            if let back { BrightnessService.shared.setBrightnessSmooth(back, for: display) }
            return
        }
        guard SettingsService.shared.extraDimEnabled else { NSSound.beep(); return }
        let before = brightness(of: display)
        let floor = ExtraDimMath.floor(isBuiltin: display.isBuiltin)
        if before > floor + 0.6 {
            returnBrightness[uuid] = before
            settleUntil[uuid] = Date().addingTimeInterval(1.5)
            BrightnessService.shared.setBrightnessSmooth(floor, for: display)
        }
        setLevel(0.5, for: display)
    }

    func clearAll() {
        for uuid in Array(levels.keys) { clear(uuid) }
    }

    private func clear(_ uuid: String) {
        levels[uuid] = nil
        brightnessWatch[uuid] = nil
        returnBrightness[uuid] = nil
        settleUntil[uuid] = nil
        windows.removeValue(forKey: uuid)?.close()
    }

    private func brightness(of display: DisplayInfo) -> Double {
        BrightnessService.shared.inFlightTarget(for: display.displayID) ?? display.brightness
    }

    /// Someone turned the display up (slider, Control Center, a preset): a black
    /// window over a bright backlight would only look broken, so it goes.
    private func brightnessChanged(to value: Double, for display: DisplayInfo) {
        let uuid = display.displayUUID
        if let until = settleUntil[uuid], Date() < until { return }
        let heading = BrightnessService.shared.inFlightTarget(for: display.displayID) ?? value
        if heading > ExtraDimMath.floor(isBuiltin: display.isBuiltin) + 1 { clear(uuid) }
    }

    /// One window per dimmed display that is connected, on that display's frame. A
    /// display that went away keeps its level for when it comes back.
    private func syncWindows() {
        let displays = DisplayManagerAccessor.shared.displays
        var live: Set<String> = []
        for (uuid, level) in levels {
            guard let display = displays.first(where: { $0.displayUUID == uuid }),
                  let screen = NSScreen.screen(for: display.displayID) else { continue }
            live.insert(uuid)
            let window = windows[uuid] ?? makeWindow()
            windows[uuid] = window
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                window.animator().alphaValue = ExtraDimMath.alpha(level: level)
            }
        }
        for uuid in Array(windows.keys) where !live.contains(uuid) {
            windows.removeValue(forKey: uuid)?.close()
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.alphaValue = 0
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        // Over the menu bar, the Dock and full-screen apps; kept out of screenshots.
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.sharingType = .none
        window.collectionBehavior = [.stationary, .canJoinAllSpaces, .ignoresCycle,
                                     .canJoinAllApplications, .fullScreenAuxiliary]
        return window
    }
}
