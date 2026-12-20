import AppKit
import IOKit.hid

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
                disableGeneration &+= 1
                requestAccess()
                connectSoon()
            } else {
                disableGeneration &+= 1
                let generation = disableGeneration
                let original = original
                let link = open?.link
                Task {
                    guard self.disableGeneration == generation else { return }
                    if let original, let link, self.open?.link === link { await self.write(original) }
                    guard self.disableGeneration == generation else { return }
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

    private var manager: IOHIDManager?
    private var devices: [IOHIDDevice] = []
    private var open: (link: LogitechHIDPPLink, index: UInt8, control: MouseDPIControl)?
    private var connecting: Task<Void, Never>?
    private var sending = false
    private var disableGeneration: UInt64 = 0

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

    /// The G213 answers on the same page; it is not a mouse.
    private func added(_ device: IOHIDDevice) {
        guard IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int != LogitechLighting.g213ProductID,
              !devices.contains(where: { CFEqual($0, device) }) else { return }
        devices.append(device)
        isConnected = true
        connectSoon()
    }

    private func removed(_ device: IOHIDDevice) {
        devices.removeAll { CFEqual($0, device) }
        if let open, CFEqual(open.link.device, device) { close() }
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
        open.link.sendNow(LogitechHIDPP.request(device: open.index, index: open.control.feature, function: open.control.setFunction,
                                                open.control.arguments(original)))
    }

    // MARK: - Talking to the mouse

    private func write(_ value: Int) async {
        guard let open else { return }
        let answer = await open.link.ask(open.index, open.control.feature, open.control.setFunction, open.control.arguments(value))
        lastSendFailed = answer == nil
    }

    /// A mouse needs a moment after it wakes or reconnects.
    private func connectSoon() {
        guard isEnabled, hasAccess, !devices.isEmpty else { return }
        let previous = connecting
        previous?.cancel()
        connecting = Task { [weak self] in
            // Never two at once: each would open the same device.
            await previous?.value
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { await self?.connect() }
        }
    }

    private func connect() async {
        for device in devices where open == nil {
            guard let link = LogitechHIDPPLink(device, software: 0xA, event: { [weak self] in
                if LogitechHIDPP.isReconnect($0) { self?.connectSoon() }
            }) else { continue }
            // A receiver numbers its devices from 1, and refuses an empty place at once. On a
            // cable or Bluetooth the mouse is the device itself. The first one with a DPI counts.
            for index in [UInt8(1), 0xFF, 2, 3, 4, 5, 6] {
                guard let control = await control(link, index) else { continue }
                // It may have been unplugged, or the feature turned off, in the meantime.
                guard isEnabled, devices.contains(where: { CFEqual($0, device) }) else { break }
                open = (link, index, control)
                break
            }
            if open == nil { link.close() }
        }
        guard let open else { return }
        let link = open.link, control = open.control, index = open.index
        if range == nil {
            let readRange = await readRange(link, index, control)
            let readName = await link.name(index)
            guard self.open?.link === link, isEnabled else { return }
            range = readRange
            name = readName
            // A receiver calls itself "USB Receiver"; the mouse behind it knows its name.
            if let name, let product = IOHIDDeviceGetProperty(link.device, kIOHIDProductIDKey as CFString) as? Int {
                MouseService.shared.learnName("Logitech \(name.components(separatedBy: " ").first ?? name)", for: "\(LogitechHIDPP.vendorID):\(product)")
            }
        }
        if let level = await readBattery(link, index), (1...100).contains(level) {
            guard self.open?.link === link, isEnabled else { return }
            battery = Int(level)
        }
        guard self.open?.link === link, isEnabled, let range,
              let answer = await link.ask(index, control.feature, control.readFunction, [0]), answer.count > 2 else { return }
        guard self.open?.link === link, isEnabled else { return }
        let now = Int(answer[1]) << 8 | Int(answer[2])
        if original == nil, now > 0 { original = now }
        if dpi == 0 {
            dpi = range.nearest(now)
            UserDefaults.standard.set(dpi, forKey: Keys.dpi)
        }
        if now != dpi { sendLatest() }
    }

    private func control(_ link: LogitechHIDPPLink, _ index: UInt8) async -> MouseDPIControl? {
        if let feature = await link.feature(.dpi, index) { return MouseDPIControl(feature: feature) }
        guard let feature = await link.feature(.extendedDPI, index),
              let answer = await link.ask(index, feature, 5, [0]), answer.count > 9 else { return nil }
        return MouseDPIControl(feature: feature, isExtended: true, liftOff: answer[9])
    }

    private func readRange(_ link: LogitechHIDPPLink, _ index: UInt8, _ control: MouseDPIControl) async -> MouseDPIRange? {
        guard control.isExtended else {
            return await link.ask(index, control.feature, 1, [0]).flatMap { MouseDPIRange(list: Array($0.dropFirst())) }
        }
        // Sensor, direction and page, then the list, which can take several messages.
        var list: [UInt8] = []
        for page in UInt8(0)..<16 where !MouseDPIRange.isComplete(list) {
            guard let answer = await link.ask(index, control.feature, 2, [0, 0, page]), answer.count > 3 else { break }
            list += answer.dropFirst(3)
        }
        return MouseDPIRange(list: list)
    }

    private func readBattery(_ link: LogitechHIDPPLink, _ index: UInt8) async -> UInt8? {
        if let feature = await link.feature(.battery, index) { return await link.ask(index, feature, 0)?.first }
        guard let feature = await link.feature(.unifiedBattery, index) else { return nil }
        return await link.ask(index, feature, 1)?.first
    }

    private func close() {
        connecting?.cancel()
        open?.link.close()
        open = nil
        original = isEnabled ? original : nil
        battery = nil
        range = nil
        name = nil
    }
}
