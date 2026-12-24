import ApplicationServices
import CoreGraphics
import Foundation

/// Opt-in hardware switch-bounce debounce filter for aging mice (Clickguard-inspired).
/// Off by default with zero background cost. Filters phantom rapid clicks only when enabled
/// and Accessibility permission is granted.
@MainActor
final class ClickguardService: ObservableObject {
    static let shared = ClickguardService()

    private let enabledKey = "navaja.clickguard.enabled"
    private let debounceMsKey = "navaja.clickguard.debounceMs"

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: enabledKey)
            if isEnabled {
                startTap()
            } else {
                stopTap()
            }
        }
    }
    @Published var debounceMs: Int {
        didSet {
            let clamped = min(max(debounceMs, 20), 150)
            if debounceMs != clamped { debounceMs = clamped }
            UserDefaults.standard.set(debounceMs, forKey: debounceMsKey)
            state.updateDebounce(ms: debounceMs)
        }
    }
    @Published private(set) var blockedCount: Int = 0
    @Published private(set) var statusMessage: String?

    private final class TapState: @unchecked Sendable {
        private let lock = NSLock()
        private var debounceNs: UInt64 = 55_000_000
        private var lastUpNs: [CGMouseButton: UInt64] = [:]
        var eventTap: CFMachPort?
        var onBlocked: (() -> Void)?

        func updateDebounce(ms: Int) {
            lock.lock()
            debounceNs = UInt64(max(20, min(ms, 150))) * 1_000_000
            lock.unlock()
        }

        func handle(type: CGEventType, button: CGMouseButton) -> Bool {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = eventTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return false
            }
            let now = DispatchTime.now().uptimeNanoseconds
            lock.lock()
            defer { lock.unlock() }
            switch type {
            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                lastUpNs[button] = now
                return false
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                if let prev = lastUpNs[button], now >= prev, (now - prev) < debounceNs {
                    let callback = onBlocked
                    DispatchQueue.main.async { callback?() }
                    return true
                }
                return false
            default:
                return false
            }
        }
    }

    private let state = TapState()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private init() {
        let defaults = UserDefaults.standard
        let savedMs = defaults.integer(forKey: debounceMsKey)
        let initialMs = savedMs == 0 ? 55 : min(max(savedMs, 20), 150)
        self.debounceMs = initialMs
        self.isEnabled = false
        self.state.updateDebounce(ms: initialMs)
        self.state.onBlocked = { [weak self] in
            self?.blockedCount += 1
        }
    }

    private func startTap() {
        stopTap()
        guard AXIsProcessTrusted() else {
            statusMessage = String(localized: "Allow Accessibility in System Settings.")
            isEnabled = false
            return
        }

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue)

        let refcon = Unmanaged.passUnretained(state).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let button = CGMouseButton(rawValue: UInt32(event.getIntegerValueField(.mouseEventButtonNumber))) ?? .left
                let tapState = Unmanaged<TapState>.fromOpaque(refcon).takeUnretainedValue()
                if tapState.handle(type: type, button: button) {
                    return nil
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            statusMessage = String(localized: "Could not start. Check Accessibility in System Settings.")
            isEnabled = false
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CGEvent.tapEnable(tap: tap, enable: false)
            statusMessage = String(localized: "Could not start. Try again.")
            isEnabled = false
            return
        }
        state.eventTap = tap
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        statusMessage = String(localized: "Ignoring second clicks within \(debounceMs) ms.")
    }

    private func stopTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        state.eventTap = nil
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        // A tap that never started leaves its reason on screen.
        if eventTap != nil { statusMessage = nil }
        eventTap = nil
    }
}
