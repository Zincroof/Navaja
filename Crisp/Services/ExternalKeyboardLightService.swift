import AppKit
import IOKit.hid
import IOKit.hidsystem
import os.log

/// Brightness and colour of a Logitech G213, opt-in.
///
/// macOS guards a keyboard's lighting channel with Input Monitoring, as it shares an
/// interface with the keys. The device is opened only to send a command and closed
/// again, with no input callback, so this app never receives a keystroke.
@MainActor
final class ExternalKeyboardLightService: ObservableObject {
    static let shared = ExternalKeyboardLightService()

    @Published private(set) var isConnected = false
    @Published private(set) var hasAccess = false
    @Published private(set) var lastSendFailed = false

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled) {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if isEnabled {
                requestAccess()
                apply()
            } else {
                // What it had before cannot be read, so back to how it powers on.
                send(G213Lighting.cycle(milliseconds: 10_000))
            }
        }
    }

    /// 0...1; 0 is off.
    @Published var level = UserDefaults.standard.object(forKey: Keys.level) as? Double ?? 0.5 {
        didSet {
            UserDefaults.standard.set(level, forKey: Keys.level)
            apply()
        }
    }

    @Published var color = UserDefaults.standard.data(forKey: Keys.color)
        .flatMap { try? JSONDecoder().decode(G213Lighting.Color.self, from: $0) } ?? .white {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(color), forKey: Keys.color)
            apply()
        }
    }

    @Published var effect = UserDefaults.standard.string(forKey: Keys.effect)
        .flatMap(G213Lighting.Effect.init) ?? .steady {
        didSet {
            UserDefaults.standard.set(effect.rawValue, forKey: Keys.effect)
            apply()
        }
    }

    /// 0...1, slow to fast, for the effects that move.
    @Published var speed = UserDefaults.standard.object(forKey: Keys.speed) as? Double ?? 0.5 {
        didSet {
            UserDefaults.standard.set(speed, forKey: Keys.speed)
            if effect != .steady { apply() }
        }
    }

    @Published var waveDirection = G213Lighting.WaveDirection(
        rawValue: UInt8(clamping: UserDefaults.standard.integer(forKey: Keys.waveDirection))) ?? .right {
        didSet {
            UserDefaults.standard.set(Int(waveDirection.rawValue), forKey: Keys.waveDirection)
            if effect == .wave { apply() }
        }
    }

    var isActive: Bool { isEnabled && isConnected }

    private enum Keys {
        static let enabled = "crisp.g213.enabled"
        static let level = "crisp.g213.level"
        static let color = "crisp.g213.color"
        static let effect = "crisp.g213.effect"
        static let speed = "crisp.g213.speed"
        static let waveDirection = "crisp.g213.waveDirection"
    }

    private static let log = Logger(subsystem: "com.crisp.app", category: "external-keyboard")
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private let queue = DispatchQueue(label: "com.crisp.external-keyboard", qos: .userInitiated)
    private var pending: [UInt8]?
    private var sending = false

    private init() {}

    /// Watches for the keyboard. Only matching: the manager is never opened.
    func start() {
        refreshAccess()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: G213Lighting.vendorID, kIOHIDProductIDKey: G213Lighting.productID,
            kIOHIDDeviceUsagePageKey: G213Lighting.usagePage
        ] as CFDictionary)
        // Both fire on the main run loop, where the manager is scheduled.
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
            nonisolated(unsafe) let device = device
            MainActor.assumeIsolated { ExternalKeyboardLightService.shared.connected(device) }
        }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, device in
            nonisolated(unsafe) let device = device
            MainActor.assumeIsolated { ExternalKeyboardLightService.shared.removed(device) }
        }, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.manager = manager
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.apply() } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refreshAccess() } }
    }

    func refreshAccess() {
        let granted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        guard granted != hasAccess else { return }
        hasAccess = granted
        if granted { apply() }
    }

    /// The system prompt the first time; after that only System Settings can change it.
    private func requestAccess() {
        refreshAccess()
        if !hasAccess { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func step(up: Bool) {
        level = min(1, max(0, ((level * 16).rounded() + (up ? 1 : -1)) / 16))
    }

    private func connected(_ device: IOHIDDevice) {
        self.device = device
        isConnected = true
        apply()
    }

    private func removed(_ device: IOHIDDevice) {
        guard let current = self.device, CFEqual(current, device) else { return }
        self.device = nil
        isConnected = false
    }

    private func apply() {
        guard isEnabled else { return }
        send(G213Lighting.command(effect, color: color, level: level, speed: speed, direction: waveDirection))
    }

    /// Hands the keyboard back to its own colour cycle before the app quits.
    func restore() {
        guard isEnabled, hasAccess, let device else { return }
        pending = nil
        nonisolated(unsafe) let target = device
        queue.sync { _ = Self.write(G213Lighting.cycle(milliseconds: 10_000), to: target) }
    }

    private nonisolated static func write(_ report: [UInt8], to device: IOHIDDevice) -> IOReturn {
        let opened = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard opened == kIOReturnSuccess else { return opened }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(G213Lighting.reportID),
                                    report, report.count)
    }

    /// Latest wins: a slider drag never queues up behind the keyboard.
    private func send(_ report: [UInt8]) {
        guard hasAccess, device != nil else { return }
        pending = report
        if !sending { sendPending() }
    }

    private func sendPending() {
        guard let report = pending, let device else { pending = nil; return }
        pending = nil
        sending = true
        nonisolated(unsafe) let target = device
        queue.async {
            let result = Self.write(report, to: target)
            Task { @MainActor in
                self.sending = false
                self.lastSendFailed = result != kIOReturnSuccess
                if result != kIOReturnSuccess {
                    Self.log.error("G213 lighting command failed: \(String(result, radix: 16), privacy: .public)")
                }
                self.sendPending()
            }
        }
    }
}
