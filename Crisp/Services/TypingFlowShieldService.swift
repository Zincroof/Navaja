import AppKit
import ApplicationServices
import Foundation

/// Opt-in Typing Flow Shield: detects sustained fast typing and smoothly fades distracting
/// Navaja overlays (Notch, Floating Notes, Camera Mirror) and pauses break/system alert toasts
/// until typing pauses.
///
/// Privacy & power:
/// - Dormant at launch when disabled (zero event tap, zero timers).
/// - Uses a `.listenOnly` keyDown tap that reads ONLY the timestamp — never inspects keycodes or text.
/// - Uses a single one-shot cooldown timer (no polling).
@MainActor
final class TypingFlowShieldService: ObservableObject {
    static let shared = TypingFlowShieldService()

    @Published var config: TypingFlowShieldConfig {
        didSet {
            guard config != oldValue else { return }
            save()
            if config.isEnabled != oldValue.isEnabled {
                if config.isEnabled {
                    start()
                } else {
                    stop()
                }
            } else if isShieldActive {
                applyOverlayState()
            }
        }
    }

    @Published private(set) var isShieldActive = false
    @Published private(set) var hasPermission = AXIsProcessTrusted()
    @Published private(set) var statusMessage: String?

    /// Checked by BreakTimerService and SystemAlertsService to defer interruptions during flow.
    var shouldSuppressInterruptions: Bool {
        config.isEnabled && config.pauseAlertsAndBreaks && isShieldActive
    }

    private static let storageKey = "navaja.typingFlowShield.config"
    private var tracker = TypingFlowTracker()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var cooldownTimer: Timer?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(TypingFlowShieldConfig.self, from: data) {
            self.config = saved
        } else {
            self.config = TypingFlowShieldConfig()
        }
        if config.isEnabled {
            start()
        }
    }

    func refreshPermission() {
        let trusted = AXIsProcessTrusted()
        hasPermission = trusted
        if trusted, config.isEnabled, eventTap == nil {
            start()
        }
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() {
        guard eventTap == nil else { return }
        hasPermission = AXIsProcessTrusted()
        guard hasPermission else {
            statusMessage = String(localized: "Allow Accessibility in System Settings so Navaja can detect typing speed.")
            return
        }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: typingFlowTapCallback,
            userInfo: nil
        ) else {
            statusMessage = String(localized: "Could not start typing detector. Check Accessibility and Input Monitoring in System Settings.")
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            statusMessage = String(localized: "Could not start typing detector. Try again.")
            return
        }

        eventTap = tap
        runLoopSource = source
        statusMessage = nil
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        cooldownTimer?.invalidate()
        cooldownTimer = nil
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        tracker.reset()
        if isShieldActive {
            isShieldActive = false
            restoreAllOverlays()
        }
    }

    func stopOnQuit() {
        stop()
    }

    fileprivate func reenableTapIfNeeded() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    fileprivate func handleKeyDownTimestamp(_ now: TimeInterval) {
        guard config.isEnabled else { return }
        // Don't hide Navaja's own overlays (e.g., Floating Notes) while the user is typing inside Navaja.
        if let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           frontID == Bundle.main.bundleIdentifier {
            return
        }

        let wasActive = isShieldActive
        let active = tracker.recordKeystroke(at: now, config: config)
        if active {
            if !wasActive {
                isShieldActive = true
                applyOverlayState()
            }
            scheduleCooldownCheck()
        }
    }

    private func scheduleCooldownCheck() {
        cooldownTimer?.invalidate()
        let delay = config.clampedCooldown
        cooldownTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let stillActive = self.tracker.evaluate(at: now, config: self.config)
                if !stillActive {
                    self.isShieldActive = false
                    self.restoreAllOverlays()
                } else {
                    self.scheduleCooldownCheck()
                }
            }
        }
    }

    private func applyOverlayState() {
        let targetAlpha = CGFloat(config.clampedOpacity)
        NotchService.shared.setFlowShieldAlpha(config.hideNotch ? targetAlpha : 1.0)
        FloatingNotesService.shared.setFlowShieldAlpha(config.hideFloatingNotes ? targetAlpha : 1.0)
        CameraMirrorService.shared.setFlowShieldAlpha(config.hideCameraMirror ? targetAlpha : 1.0)
    }

    private func restoreAllOverlays() {
        NotchService.shared.setFlowShieldAlpha(1.0)
        FloatingNotesService.shared.setFlowShieldAlpha(1.0)
        CameraMirrorService.shared.setFlowShieldAlpha(1.0)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

private func typingFlowTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated {
            TypingFlowShieldService.shared.reenableTapIfNeeded()
        }
        return Unmanaged.passUnretained(event)
    }
    guard type == .keyDown else {
        return Unmanaged.passUnretained(event)
    }
    // Ignore auto-repeated keys held down so holding Backspace/arrows doesn't trigger flow.
    if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
        return Unmanaged.passUnretained(event)
    }
    let now = ProcessInfo.processInfo.systemUptime
    MainActor.assumeIsolated {
        TypingFlowShieldService.shared.handleKeyDownTimestamp(now)
    }
    return Unmanaged.passUnretained(event)
}
