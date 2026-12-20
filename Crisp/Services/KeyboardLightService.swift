import AppKit
import os.log

/// The built-in keyboard's backlight, including levels below macOS's lowest step.
///
/// macOS keeps owning the light at off and at its own sixteen steps. Below them this
/// service takes over: it saves what it found, turns the keyboard's automatic
/// brightness off (which would undo the level), and puts both back on leaving, on quit,
/// and at the next launch after a crash. Changes are pushed by CoreBrightness, so
/// nothing runs while idle, except while a `.fade` stop is held.
@MainActor
final class KeyboardLightService: ObservableObject {
    static let shared = KeyboardLightService()

    /// What the keyboard was set to before the app took over.
    struct Snapshot: Codable, Equatable {
        let brightness: Float
        let automatic: Bool
    }

    @Published private(set) var isAvailable = false
    @Published private(set) var stops: [KeyboardLightScale.Stop] = [.off]
    @Published private(set) var index = 0

    /// 0...1 along the stops, for the slider and the HUD.
    var fraction: Double { stops.count > 1 ? Double(index) / Double(stops.count - 1) : 0 }

    var nativeMarks: [Double] { KeyboardLightScale.nativeMarks(in: stops) }

    private static let log = Logger(subsystem: "com.crisp.app", category: "keyboard-light")
    private static let recoveryFile = "keyboard-light-recovery.json"

    private let bridge = KeyboardLightBridge()
    private var keyboard: UInt64 = 0
    /// Non-nil exactly while the app holds a below-minimum level.
    private var snapshot: Snapshot?
    /// Until then a read-back that differs is our own write settling, or macOS
    /// restoring the light after idle, not someone else's change.
    private var settleUntil: TimeInterval = 0
    private var settleCheck: DispatchWorkItem?
    private var wasIdle = false

    private var fade: KeyboardFadePlan?
    private var fadeTimer: Timer?

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var held: KeyboardLightScale.Stop? { snapshot == nil ? nil : stops[index] }

    private init() {}

    // MARK: - Lifecycle

    func start() {
        guard bridge.available, let id = bridge.builtInKeyboardID() else {
            Self.log.notice("no built-in keyboard light this app can control")
            return
        }
        keyboard = id.uint64Value
        if let left = SettingsService.shared.load(Snapshot.self, filename: Self.recoveryFile) {
            Self.log.notice("restoring keyboard light left over from an unclean exit")
            snapshot = left
            restore()
        }
        guard bridge.observe(keyboard, handler: { [weak self] in
            MainActor.assumeIsolated { self?.stateChanged() }
        }) else { return }
        isAvailable = true
        reloadStops()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopFade() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reapply() }
        }
    }

    /// The extra-dim settings changed. A level that no longer exists is given up.
    func reloadStops() {
        guard isAvailable else { return }
        let settings = SettingsService.shared
        let old = held
        stops = KeyboardLightScale.stops(extraDim: settings.keyboardExtraDim, deepest: settings.keyboardDeepestLevels)
        if let old, let same = stops.firstIndex(of: old) {
            index = same
            return
        }
        if old != nil { restore() }
        index = KeyboardLightScale.nearestIndex(to: bridge.brightness(keyboard), in: stops)
    }

    /// Puts back what the keyboard had before the app took over. Safe to call any time.
    func restore() {
        stopFade()
        guard let saved = snapshot else { return }
        let ok = bridge.fade(to: saved.brightness, milliseconds: 0, keyboard: keyboard)
        endHold(restoring: saved)
        Self.log.notice("keyboard light restored to \(saved.brightness), ok \(ok)")
    }

    // MARK: - Setting

    /// Whether a press from here moves within, into or out of the below-minimum levels,
    /// so macOS must not also handle it.
    func ownsStep(up: Bool) -> Bool {
        guard isAvailable, SettingsService.shared.keyboardExtraDim else { return false }
        let next = index + (up ? 1 : -1)
        return stops[index].isBelowMinimum || (stops.indices.contains(next) && stops[next].isBelowMinimum)
    }

    func step(up: Bool) {
        guard isAvailable else { return }
        select(index + (up ? 1 : -1))
    }

    func select(fraction: Double) {
        select(Int((fraction * Double(stops.count - 1)).rounded()))
    }

    func select(_ wanted: Int) {
        guard isAvailable else { return }
        let target = min(stops.count - 1, max(0, wanted))
        guard target != index else { return }
        let stop = stops[target]
        if stop.isBelowMinimum {
            guard beginHold() else { return }
        }
        index = target
        apply(stop)
        if !stop.isBelowMinimum, let saved = snapshot { endHold(restoring: saved) }
    }

    private func apply(_ stop: KeyboardLightScale.Stop) {
        stopFade()
        settleUntil = now + 1
        let ok: Bool
        if case .fade(let center) = stop {
            ok = beginFade(center)
        } else {
            ok = bridge.setBrightness(stop.request, keyboard: keyboard)
        }
        if !ok { Self.log.error("macOS refused the keyboard light level") }
        scheduleSettleCheck()
    }

    /// One look after the settle time, since a notification inside it was ignored.
    private func scheduleSettleCheck() {
        settleCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.stateChanged() }
        }
        settleCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: check)
    }

    // MARK: - Holding a level macOS does not offer

    /// The record reaches the disk before the first write, so a crash can be undone.
    private func beginHold() -> Bool {
        guard snapshot == nil else { return true }
        let brightness = bridge.brightness(keyboard)
        guard brightness.isFinite, (0...1).contains(brightness) else { return false }
        let found = Snapshot(brightness: brightness, automatic: bridge.automatic(keyboard))
        SettingsService.shared.save(found, filename: Self.recoveryFile)
        guard SettingsService.shared.load(Snapshot.self, filename: Self.recoveryFile) == found else {
            Self.log.error("could not save the recovery record, keyboard light left alone")
            return false
        }
        snapshot = found
        if found.automatic { _ = bridge.setAutomatic(false, keyboard: keyboard) }
        return true
    }

    private func endHold(restoring saved: Snapshot) {
        if saved.automatic { _ = bridge.setAutomatic(true, keyboard: keyboard) }
        bridge.releaseControl()
        snapshot = nil
        SettingsService.shared.remove(filename: Self.recoveryFile)
    }

    /// Brightness, idle dimming or suppression changed, by anyone.
    private func stateChanged() {
        guard isAvailable else { return }
        let idle = bridge.idleDimmed(keyboard)
        defer { wasIdle = idle }
        if idle {
            // macOS turned the light off until the next key press; the level stays ours.
            stopFade()
            return
        }
        guard let held else {
            index = KeyboardLightScale.nearestIndex(to: bridge.brightness(keyboard), in: stops)
            return
        }
        if wasIdle {
            reapply()
            return
        }
        if case .fade = held {
            // A fade alternates between its two ends; anything else is not ours.
            let actual = bridge.brightness(keyboard)
            if KeyboardLightScale.matches(actual, 0) || KeyboardLightScale.matches(actual, held.request) { return }
        } else if KeyboardLightScale.matches(bridge.brightness(keyboard), held.request) {
            return
        }
        guard now >= settleUntil else { return }
        // Control Center or another app set a level: theirs wins.
        Self.log.notice("keyboard light changed elsewhere, letting go")
        stopFade()
        if let snapshot { endHold(restoring: snapshot) }
        index = KeyboardLightScale.nearestIndex(to: bridge.brightness(keyboard), in: stops)
    }

    private func reapply() {
        guard let held else { return }
        apply(held)
    }

    // MARK: - Fades

    private func beginFade(_ center: Double) -> Bool {
        fade = KeyboardFadePlan(center: center)
        // Off first: the plan models its position from there.
        guard bridge.fade(to: 0, milliseconds: 300, keyboard: keyboard) else { fade = nil; return false }
        scheduleFade(after: 0.35) { plan, now in plan.begin(at: now) }
        return true
    }

    private func scheduleFade(after delay: TimeInterval,
                              _ next: @escaping @MainActor (inout KeyboardFadePlan, TimeInterval) -> KeyboardFadePlan.Command?) {
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, var plan = self.fade else { return }
                guard let command = next(&plan, self.now) else {
                    _ = self.beginFade(plan.center)
                    return
                }
                self.fade = plan
                guard self.bridge.fade(to: command.target, milliseconds: Int32(command.milliseconds),
                                       keyboard: self.keyboard) else {
                    Self.log.error("macOS refused a keyboard fade, restoring")
                    self.restore()
                    self.stateChanged()
                    return
                }
                self.scheduleFade(after: command.next) { plan, now in plan.turn(at: now) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    private func stopFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        fade = nil
    }
}
