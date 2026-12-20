import AppKit
import IOKit.hid
import os.log

/// The real DPI of a Logitech mouse, set in the mouse itself as Logitech's software does.
/// Off until turned on: before that the app only notices that one is plugged in, and asks
/// for no permission. The mouse gets its own DPI back when this is turned off or the app quits.
@MainActor
final class LogitechMouseService: ObservableObject {
    static let shared = LogitechMouseService()

    @Published private(set) var isConnected = false
    @Published private(set) var hasAccess = false
    @Published private(set) var name: String?
    @Published private(set) var battery: Int?
    @Published private(set) var range: MouseDPIRange?
    @Published private(set) var lastSendFailed = false
    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled) {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if isEnabled {
                requestAccess()
                connectSoon()
            } else {
                let original = original
                Task {
                    if let original { await self.write(original) }
                    self.close()
                }
            }
        }
    }
    @Published private(set) var dpi = UserDefaults.standard.integer(forKey: Keys.dpi)

    private enum Keys {
        static let enabled = "crisp.logitechMouse.enabled"
        static let dpi = "crisp.logitechMouse.dpi"
        static let original = "crisp.logitechMouse.original"
    }

    /// What the mouse used before this app set it. Saved, so it survives a crash.
    private var original: Int? {
        get { UserDefaults.standard.object(forKey: Keys.original) as? Int }
        set { UserDefaults.standard.set(newValue, forKey: Keys.original) }
    }

    private nonisolated static let log = Logger(subsystem: "com.crisp.app", category: "logitech-mouse")
    private var manager: IOHIDManager?
    private var devices: [IOHIDDevice] = []
    private var open: (device: IOHIDDevice, index: UInt8, dpiFeature: UInt8)?
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private let queue = DispatchQueue(label: "com.crisp.logitech-mouse", qos: .userInitiated)
    private var waiting: (request: [UInt8], done: CheckedContinuation<[UInt8]?, Never>)?
    private var connecting: Task<Void, Never>?
    private var sending = false

    private init() {}

    func start() {
        refreshAccess()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, LogitechHIDPP.usagePages.map {
            [kIOHIDVendorIDKey: LogitechHIDPP.vendorID, kIOHIDDeviceUsagePageKey: $0]
        } as CFArray)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
            nonisolated(unsafe) let device = device
            MainActor.assumeIsolated { LogitechMouseService.shared.added(device) }
        }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, device in
            nonisolated(unsafe) let device = device
            MainActor.assumeIsolated { LogitechMouseService.shared.removed(device) }
        }, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.manager = manager
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.connectSoon() } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refreshAccess() } }
    }

    func refreshAccess() {
        let granted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        guard granted != hasAccess else { return }
        hasAccess = granted
        if granted { connectSoon() }
    }

    private func requestAccess() {
        refreshAccess()
        if !hasAccess { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
    }

    /// The G213's lighting answers on the same page; it is not a mouse.
    private func added(_ device: IOHIDDevice) {
        guard IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int != G213Lighting.productID else { return }
        devices.append(device)
        isConnected = true
        connectSoon()
    }

    private func removed(_ device: IOHIDDevice) {
        devices.removeAll { CFEqual($0, device) }
        if let open, CFEqual(open.device, device) { close() }
        isConnected = !devices.isEmpty
    }

    func set(_ value: Int) {
        guard let range else { return }
        dpi = range.nearest(value)
        UserDefaults.standard.set(dpi, forKey: Keys.dpi)
        sendLatest()
    }

    /// Latest wins, so a slider drag never queues up.
    private func sendLatest() {
        guard !sending else { return }
        sending = true
        Task {
            var sent = 0
            while sent != dpi, open != nil {
                sent = dpi
                await write(sent)
            }
            sending = false
        }
    }

    /// Quitting: no time to wait for the answer.
    func restore() {
        guard isEnabled, let original, let open else { return }
        let report = LogitechHIDPP.request(device: open.index, index: open.dpiFeature, function: 3, [0] + Self.bytes(original))
        nonisolated(unsafe) let device = open.device
        queue.sync {
            _ = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(LogitechHIDPP.reportID), report, report.count)
        }
    }

    // MARK: - Talking to the mouse

    private static func bytes(_ value: Int) -> [UInt8] { [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)] }

    private func write(_ value: Int) async {
        guard let open else { return }
        let answer = await ask(open.device, open.index, open.dpiFeature, 3, [0] + Self.bytes(value))
        lastSendFailed = answer == nil
    }

    /// A mouse needs a moment after it wakes or reconnects.
    private func connectSoon() {
        guard isEnabled, hasAccess, !devices.isEmpty else { return }
        connecting?.cancel()
        connecting = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { await self?.connect() }
        }
    }

    private func connect() async {
        for device in devices where open == nil {
            guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }
            IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { _, _, _, _, _, bytes, count in
                let report = Array(UnsafeBufferPointer(start: bytes, count: count))
                MainActor.assumeIsolated { LogitechMouseService.shared.received(report) }
            }, nil)
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            // A receiver numbers its devices from 1, and refuses an empty place at once. On a
            // cable or Bluetooth the mouse is the device itself. The first one with a DPI counts.
            for index in [UInt8(1), 0xFF, 2, 3, 4, 5, 6] {
                guard let feature = await feature(.dpi, device, index) else { continue }
                open = (device, index, feature)
                break
            }
            if open == nil { release(device) }
        }
        guard let open else { return }
        if range == nil {
            range = await ask(open.device, open.index, open.dpiFeature, 1, [0]).flatMap(MouseDPIRange.init)
            name = await readName(open.device, open.index)
            // A receiver calls itself "USB Receiver"; the mouse behind it knows its name.
            if let name, let product = IOHIDDeviceGetProperty(open.device, kIOHIDProductIDKey as CFString) as? Int {
                MouseService.shared.learnName("Logitech \(name.components(separatedBy: " ").first ?? name)", for: "\(LogitechHIDPP.vendorID):\(product)")
            }
        }
        if let feature = await feature(.battery, open.device, open.index),
           let level = await ask(open.device, open.index, feature, 0)?.first, (1...100).contains(level) {
            battery = Int(level)
        }
        guard let range, let answer = await ask(open.device, open.index, open.dpiFeature, 2, [0]), answer.count > 2 else { return }
        let now = Int(answer[1]) << 8 | Int(answer[2])
        if original == nil, now > 0 { original = now }
        if dpi == 0 {
            dpi = range.nearest(now)
            UserDefaults.standard.set(dpi, forKey: Keys.dpi)
        }
        if now != dpi { sendLatest() }
    }

    private func feature(_ feature: LogitechHIDPP.Feature, _ device: IOHIDDevice, _ index: UInt8) async -> UInt8? {
        await ask(device, index, 0, 0, Self.bytes(feature.rawValue))?.first.flatMap { $0 == 0 ? nil : $0 }
    }

    private func readName(_ device: IOHIDDevice, _ index: UInt8) async -> String? {
        guard let feature = await feature(.name, device, index),
              let length = await ask(device, index, feature, 0)?.first, length > 0 else { return nil }
        var name: [UInt8] = []
        while name.count < Int(length), let part = await ask(device, index, feature, 1, [UInt8(name.count)])?.prefix(while: { $0 != 0 }),
              !part.isEmpty { name += part }
        return String(decoding: name.prefix(Int(length)), as: UTF8.self)
    }

    private func close() {
        connecting?.cancel()
        finish(nil)
        if let open { release(open.device) }
        open = nil
        original = isEnabled ? original : nil
        battery = nil
        range = nil
        name = nil
    }

    private func release(_ device: IOHIDDevice) {
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// One question at a time, nil if the mouse refuses or sleeps through it.
    private func ask(_ device: IOHIDDevice, _ index: UInt8, _ feature: UInt8, _ function: UInt8,
                     _ arguments: [UInt8] = []) async -> [UInt8]? {
        while waiting != nil { try? await Task.sleep(nanoseconds: 5_000_000) }
        let request = LogitechHIDPP.request(device: index, index: feature, function: function, arguments)
        nonisolated(unsafe) let target = device
        let timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if !Task.isCancelled { self?.finish(nil) }
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { done in
            waiting = (request, done)
            queue.async {
                let result = IOHIDDeviceSetReport(target, kIOHIDReportTypeOutput, CFIndex(LogitechHIDPP.reportID), request, request.count)
                if result != kIOReturnSuccess {
                    Self.log.error("HID++ request failed: \(String(result, radix: 16), privacy: .public)")
                    Task { @MainActor in self.finish(nil) }
                }
            }
        }
    }

    private func finish(_ answer: [UInt8]?) {
        guard let waiting else { return }
        self.waiting = nil
        waiting.done.resume(returning: answer)
    }

    private func received(_ report: [UInt8]) {
        if let waiting {
            switch LogitechHIDPP.reply(report, to: waiting.request) {
            case .answer(let answer): return finish(answer)
            case .failed: return finish(nil)
            case .unrelated: break
            }
        }
        if LogitechHIDPP.isReconnect(report) { connectSoon() }
    }
}
