import AppKit
import IOKit.hid
import IOKit.hidsystem

/// Ignores double letters from a worn keyboard, and turns one key into several modifiers.
/// One key listener that runs only while one of them is on. No key press is stored.
@MainActor
final class KeyTweaksService: ObservableObject {
    static let shared = KeyTweaksService()

    enum Source: String, CaseIterable { case off, capsLock, rightCommand, rightOption, rightControl }
    enum Alone: String, CaseIterable { case nothing, escape, capsLock }

    private enum Keys {
        static let filter = "navaja.keyFilter.enabled", limit = "navaja.keyFilter.ms"
        static let source = "navaja.superKey.source", shift = "navaja.superKey.shift", alone = "navaja.superKey.alone"
        /// Set before Caps Lock is changed, so a crash can be cleaned up at the next start.
        static let mapped = "navaja.superKey.capsLockChanged"
    }

    @Published var filtersRepeats = UserDefaults.standard.bool(forKey: Keys.filter) {
        didSet { save(filtersRepeats, Keys.filter, changed: filtersRepeats != oldValue) }
    }
    @Published var limit = (UserDefaults.standard.object(forKey: Keys.limit) as? Int).map {
        min(KeyTweaksCore.RepeatFilter.range.upperBound, max(KeyTweaksCore.RepeatFilter.range.lowerBound, $0))
    } ?? 40 {
        didSet { UserDefaults.standard.set(limit, forKey: Keys.limit) }
    }
    @Published var superKey = UserDefaults.standard.string(forKey: Keys.source).flatMap(Source.init) ?? .off {
        didSet { save(superKey.rawValue, Keys.source, changed: superKey != oldValue) }
    }
    @Published var includesShift = UserDefaults.standard.object(forKey: Keys.shift) as? Bool ?? true {
        didSet { UserDefaults.standard.set(includesShift, forKey: Keys.shift) }
    }
    @Published var alone = UserDefaults.standard.string(forKey: Keys.alone).flatMap(Alone.init) ?? .nothing {
        didSet { UserDefaults.standard.set(alone.rawValue, forKey: Keys.alone) }
    }
    @Published private(set) var needsAccess = false
    /// Another app already changes Caps Lock, and that stays.
    @Published private(set) var isCapsLockTaken = false
    /// Double letters ignored since the app opened.
    @Published private(set) var stopped = 0

    private static let ownEvent: Int64 = 0x4E41_4B54
    private var tap: Tap?
    private var tapHearsModifiers = false
    private var filter = KeyTweaksCore.RepeatFilter()
    private var held = KeyTweaksCore.SuperKey()
    private var keyboards: IOHIDManager?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var later: Task<Void, Never>?

    private init() {}

    private func save(_ value: Any, _ key: String, changed: Bool) {
        UserDefaults.standard.set(value, forKey: key)
        guard changed else { return }
        if filtersRepeats || superKey != .off, !AXIsProcessTrusted() { Accessibility.ask() }
        update()
    }

    /// At start, after a change, and when the access is given or taken away.
    func update() {
        let trusted = AXIsProcessTrusted(), wants = filtersRepeats || superKey != .off
        needsAccess = wants && !trusted
        let modifiers = superKey != .off
        if !wants || !trusted || modifiers != tapHearsModifiers {
            tap = nil
            held = .init()
            filter = .init()
        }
        if wants, trusted, tap == nil {
            tapHearsModifiers = modifiers
            tap = Tap(events: modifiers ? [.keyDown, .keyUp, .flagsChanged] : [.keyDown, .keyUp]) { KeyTweaksService.shared.key($0, $1) }
        }
        watch(wants)
        // Without the listener Caps Lock would do nothing at all.
        changeCapsLock(superKey == .capsLock && tap != nil)
    }

    /// Caps Lock back to normal. The settings stay for the next start.
    func restore() {
        tap = nil
        watch(false)
        changeCapsLock(false)
    }

    private func watch(_ on: Bool) {
        if on, tokens.isEmpty {
            let access = DistributedNotificationCenter.default(), workspace = NSWorkspace.shared.notificationCenter
            let changed: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { KeyTweaksService.shared.updateSoon() } }
            tokens = [
                (access, access.addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main, using: changed)),
                (workspace, workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: changed))
            ]
        } else if !on {
            for (center, token) in tokens { center.removeObserver(token) }
            tokens = []
            later?.cancel()
        }
        let wantsKeyboards = on && superKey == .capsLock
        if wantsKeyboards, keyboards == nil {
            // Only tells when a keyboard comes: never opened, so it hears no keys.
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerSetDeviceMatching(manager, [
                kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
            ] as CFDictionary)
            IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, _ in
                MainActor.assumeIsolated { KeyTweaksService.shared.updateSoon() }
            }, nil)
            IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            keyboards = manager
        } else if !wantsKeyboards, let manager = keyboards {
            IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            keyboards = nil
        }
    }

    /// The access and a new keyboard both take a moment to show.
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

    // MARK: - Keys

    /// Whether the event goes on to the app.
    private func key(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // Typed by a person: what other apps send is left alone.
        guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent,
              event.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return true }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode)), now = ProcessInfo.processInfo.systemUptime
        if superKey != .off, code == superKey.code {
            let isDown = type == .flagsChanged ? event.flags.rawValue & superKey.bit != 0 : type == .keyDown
            if isDown { held.press(now: now) } else if held.release(now: now) { pressedAlone() }
            return false
        }
        guard type != .flagsChanged else { return true }
        // The time of the key itself, so a busy moment cannot make two real presses look like one.
        if filtersRepeats, let time = NSEvent(cgEvent: event)?.timestamp {
            let at = UInt64(max(0, time) * 1e9)
            let passes = type == .keyUp ? filter.release(code, at: at)
                : filter.press(code, at: at, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0, limit: limit)
            if !passes {
                if type == .keyDown { stopped += 1 }
                return false
            }
        }
        if type == .keyDown, superKey != .off, held.covers(now: now) {
            event.flags.formUnion(includesShift ? [.maskControl, .maskAlternate, .maskShift, .maskCommand]
                                                : [.maskControl, .maskAlternate, .maskCommand])
        }
        return true
    }

    private func pressedAlone() {
        switch alone {
        case .nothing: break
        case .escape:
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: 53, keyDown: down)
                event?.flags = []
                event?.setIntegerValueField(.eventSourceUserData, value: Self.ownEvent)
                event?.post(tap: .cgSessionEventTap)
            }
        case .capsLock: Self.setCapsLock(nil)
        }
    }

    // MARK: - Caps Lock

    /// On, off, or the other way with nil.
    private static func setCapsLock(_ on: Bool?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS else { return }
        defer { IOServiceClose(connection) }
        var current = false
        IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &current)
        if current != on ?? !current { IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), on ?? !current) }
    }

    /// Caps Lock as F18 on every keyboard, the way Apple describes in TN2450. It lasts until the Mac restarts at most.
    private func changeCapsLock(_ on: Bool) {
        let wasChanged = UserDefaults.standard.bool(forKey: Keys.mapped)
        guard on || wasChanged else {
            if isCapsLockTaken { isCapsLockTaken = false }
            return
        }
        if on, !wasChanged {
            UserDefaults.standard.set(true, forKey: Keys.mapped)
            Self.setCapsLock(false)  // or it would stay on with no key to turn it off
        }
        var taken = false
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        for service in IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        where IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0 {
            let old = IOHIDServiceClientCopyProperty(service, kIOHIDUserKeyUsageMapKey as CFString) as? [[String: Int]] ?? []
            guard let new = on ? KeyTweaksCore.adding(to: old) : KeyTweaksCore.removing(from: old) else {
                taken = true
                continue
            }
            if new != old { IOHIDServiceClientSetProperty(service, kIOHIDUserKeyUsageMapKey as CFString, new as CFArray) }
        }
        if !on { UserDefaults.standard.removeObject(forKey: Keys.mapped) }
        if isCapsLockTaken != taken { isCapsLockTaken = taken }
    }
}

private extension KeyTweaksService.Source {
    var code: Int? {
        switch self {
        case .off: nil
        case .capsLock: 79  // F18, see changeCapsLock
        case .rightCommand: 54
        case .rightOption: 61
        case .rightControl: 62
        }
    }

    /// Says whether this side's key is down (IOLLEvent.h).
    var bit: UInt64 {
        switch self {
        case .off, .capsLock: 0
        case .rightCommand: 0x10
        case .rightOption: 0x40
        case .rightControl: 0x2000
        }
    }
}
