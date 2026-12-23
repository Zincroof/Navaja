import AppKit

/// Corner Dial: scroll in a corner of the screen to change brightness, volume or the keyboard light.
/// Hears scrolling only while on.
@MainActor
final class CornerDialService: ObservableObject {
    static let shared = CornerDialService()
    private enum Keys { static let on = "navaja.cornerDial.enabled", corners = "navaja.cornerDial.corners" }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            guard isEnabled != oldValue else { return }
            if isEnabled, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published private(set) var actions: [String: String] = UserDefaults.standard.dictionary(forKey: Keys.corners) as? [String: String]
        ?? [CornerDial.Corner.bottomLeft.rawValue: CornerDial.Action.brightness.rawValue,
            CornerDial.Corner.bottomRight.rawValue: CornerDial.Action.volume.rawValue]
    @Published private(set) var needsAccess = false

    private var tap: Tap?
    private var dial = CornerDial()
    private var turning = CornerDial.Action.nothing
    private var token: NSObjectProtocol?
    private var later: Task<Void, Never>?

    private init() {}

    func action(of corner: CornerDial.Corner) -> CornerDial.Action { actions[corner.rawValue].flatMap(CornerDial.Action.init) ?? .nothing }

    func set(_ action: CornerDial.Action, for corner: CornerDial.Corner) {
        actions[corner.rawValue] = action.rawValue
        UserDefaults.standard.set(actions, forKey: Keys.corners)
    }

    /// At start, after a change, and when the access is given or taken away.
    func update() {
        let trusted = AXIsProcessTrusted()
        if needsAccess != (isEnabled && !trusted) { needsAccess = isEnabled && !trusted }
        if !isEnabled || !trusted {
            tap = nil
            dial = CornerDial()
        } else if tap == nil {
            tap = Tap(events: [.scrollWheel]) { CornerDialService.shared.scrolled($1) }
        }
        let center = DistributedNotificationCenter.default()
        if isEnabled, token == nil {
            token = center.addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { CornerDialService.shared.updateSoon() }
            }
        } else if !isEnabled, let token {
            center.removeObserver(token)
            self.token = nil
            later?.cancel()
        }
    }

    /// The access takes a moment to show.
    private func updateSoon() {
        later?.cancel()
        later = Task {
            for _ in 0..<2 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                update()
            }
        }
    }

    /// What a scroll at this point would turn. The mouse's own scroll settings leave it alone.
    func dialAction(at point: CGPoint) -> CornerDial.Action {
        guard tap != nil else { return .nothing }
        var display = CGMainDisplayID(), count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else { return .nothing }
        return CornerDial.corner(at: point, of: CGDisplayBounds(display)).map(action(of:)) ?? .nothing
    }

    /// Whether the event goes on to the app.
    private func scrolled(_ event: CGEvent) -> Bool {
        // What an app made itself, such as smooth scrolling, is not a hand at the dial.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return true }
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let isNotch = event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0
        var distance = isNotch ? event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            : Double(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
        // Up is up, also with natural scrolling.
        if NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice == true { distance = -distance }
        let action = dialAction(at: event.location)
        let scroll = CornerDial.Scroll(distance: distance, isNotch: isNotch, begins: phase == 1 || phase == 128,
                                       coasts: event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0)
        if isNotch || scroll.begins { turning = action }
        let (takes, steps) = dial.turn(scroll, inCorner: action != .nothing)
        if steps != 0 {
            let action = turning
            // After the tap has answered: a slow display must not hold up scrolling.
            Task { @MainActor in for _ in 0..<abs(steps) { Self.step(action, up: steps > 0) } }
        }
        return !takes
    }

    private static func step(_ action: CornerDial.Action, up: Bool) {
        switch action {
        case .nothing: break
        case .brightness: BrightnessKeyService.shared.adjustFromShortcut(up: up)
        case .volume: BrightnessKeyService.shared.adjustVolumeFromShortcut(up: up)
        case .keyboardLight: BrightnessKeyService.shared.adjustKeyboardLight(up: up)
        }
    }

    /// macOS does something of its own when the pointer enters this corner.
    static func isHotCorner(_ corner: CornerDial.Corner) -> Bool {
        let name = switch corner { case .topLeft: "tl"; case .topRight: "tr"; case .bottomLeft: "bl"; case .bottomRight: "br" }
        return (CFPreferencesCopyAppValue("wvous-\(name)-corner" as CFString, "com.apple.dock" as CFString) as? Int ?? 0) > 1
    }
}
