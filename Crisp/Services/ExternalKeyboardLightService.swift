import AppKit
import IOKit.hid
import IOKit.hidsystem
import os.log

/// Brightness and colour of a Logitech keyboard, opt-in.
///
/// macOS guards a keyboard's lighting channel with Input Monitoring, as it can share an
/// interface with the keys. A keyboard on a cable is opened to ask once what its lights can do,
/// which `LogitechHIDPPLink` does without looking at anything else, and then only to send a command.
@MainActor
final class ExternalKeyboardLightService: ObservableObject {
    static let shared = ExternalKeyboardLightService()

    /// Something that could be such a keyboard is plugged in. A receiver tells only when asked.
    @Published private(set) var isConnected = false
    @Published private(set) var effects: [LogitechLighting.Effect] = []
    @Published private(set) var name: String?
    @Published private(set) var hasAccess = false
    @Published private(set) var lastSendFailed = false

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled) {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if isEnabled {
                requestAccess()
                apply()
                lookSoon()
            } else {
                // Keep ON AIR active if the mic is live; otherwise hand back to the keyboard.
                if onAirOverride != nil {
                    apply()
                } else if let target {
                    send(LogitechLighting.handBack(target.layout))
                }
            }
        }
    }

    /// 0...1; 0 is off.
    @Published var level = UserDefaults.standard.object(forKey: Keys.level) as? Double ?? 0.5 {
        didSet {
            guard level != oldValue else { return }
            UserDefaults.standard.set(level, forKey: Keys.level)
            apply()
        }
    }

    @Published var color = UserDefaults.standard.data(forKey: Keys.color)
        .flatMap { try? JSONDecoder().decode(LogitechLighting.Color.self, from: $0) } ?? .white {
        didSet {
            guard color != oldValue else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(color), forKey: Keys.color)
            apply()
        }
    }

    @Published var effect = UserDefaults.standard.string(forKey: Keys.effect)
        .flatMap(LogitechLighting.Effect.init) ?? .steady {
        didSet {
            guard effect != oldValue else { return }
            UserDefaults.standard.set(effect.rawValue, forKey: Keys.effect)
            apply()
        }
    }

    /// 0...1, slow to fast, for the effects that move.
    @Published var speed = UserDefaults.standard.object(forKey: Keys.speed) as? Double ?? 0.5 {
        didSet {
            guard speed != oldValue else { return }
            UserDefaults.standard.set(speed, forKey: Keys.speed)
            if effect != .steady { apply() }
        }
    }

    @Published var waveDirection = LogitechLighting.WaveDirection(
        rawValue: UInt8(clamping: UserDefaults.standard.integer(forKey: Keys.waveDirection))) ?? .right {
        didSet {
            guard waveDirection != oldValue else { return }
            UserDefaults.standard.set(Int(waveDirection.rawValue), forKey: Keys.waveDirection)
            if effect == .wave { apply() }
        }
    }

    var isActive: Bool { isEnabled && !effects.isEmpty }
    private var onAirEnabled = false
    private var onAirOverride: OnAirLightOverride?
    private var wantsControl: Bool { isEnabled || onAirEnabled }

    func setOnAirEnabled(_ enabled: Bool) {
        guard enabled != onAirEnabled else { return }
        onAirEnabled = enabled
        if enabled {
            requestAccess()
            apply()
            lookSoon()
        } else if !isEnabled, let target {
            send(LogitechLighting.handBack(target.layout))
        }
    }

    func setOnAirOverride(_ override: OnAirLightOverride?) {
        guard override != onAirOverride else { return }
        onAirOverride = override
        if override != nil {
            apply()
            lookSoon()
        } else if isEnabled {
            apply()
        } else if let target {
            send(LogitechLighting.handBack(target.layout))
        }
    }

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
    private var candidates: [IOHIDDevice] = []
    private var target: (device: IOHIDDevice, layout: LogitechLighting.Layout)? {
        didSet { effects = target?.layout.effects ?? [] }
    }
    /// Kept only for a receiver, which tells when its keyboard is switched on again. No keys pass here.
    private var link: LogitechHIDPPLink?
    private var looking: Task<Void, Never>?
    private let queue = DispatchQueue(label: "com.crisp.external-keyboard", qos: .userInitiated)
    private var pending: [[UInt8]]?
    private var sending = false

    private init() {}

    /// Watches for the keyboard. Only matching: the manager is never opened.
    func start() {
        refreshAccess()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, LogitechHIDPP.usagePages.map {
            [kIOHIDVendorIDKey: LogitechHIDPP.vendorID, kIOHIDDeviceUsagePageKey: $0]
        } as CFArray)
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
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                OnAirLightService.shared.refreshOnWake()
                self?.apply()
                self?.lookSoon()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refreshAccess() } }
    }

    func refreshAccess() {
        let granted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        guard granted != hasAccess else { return }
        hasAccess = granted
        if granted { apply(); lookSoon() }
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
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? ""
        guard !["mouse", "headset"].contains(where: product.lowercased().contains),
              !candidates.contains(where: { CFEqual($0, device) }) else { return }
        candidates.append(device)
        isConnected = true
        if IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int == LogitechLighting.g213ProductID {
            found(device, LogitechLighting.g213, product)
        } else {
            lookSoon()
        }
    }

    private func removed(_ device: IOHIDDevice) {
        candidates.removeAll { CFEqual($0, device) }
        isConnected = !candidates.isEmpty
        guard let target, CFEqual(target.device, device) else { return }
        looking?.cancel()
        pending = nil
        link?.close()
        link = nil
        self.target = nil
        name = nil
        lookSoon()
    }

    private func found(_ device: IOHIDDevice, _ layout: LogitechLighting.Layout, _ name: String?) {
        target = (device, layout)
        self.name = name.flatMap { $0.isEmpty ? nil : $0 }
        apply()
        OnAirLightService.shared.reapplyIfNeeded()
    }

    /// A device needs a moment after it is plugged in or wakes.
    private func lookSoon() {
        guard wantsControl, hasAccess, target == nil, !candidates.isEmpty else { return }
        let previous = looking
        previous?.cancel()
        looking = Task { [weak self] in
            // Never two at once: each would open the same device.
            await previous?.value
            try? await Task.sleep(nanoseconds: 800_000_000)
            if !Task.isCancelled { await self?.look() }
        }
    }

    private func look() async {
        for device in candidates where target == nil && !Task.isCancelled {
            guard let link = LogitechHIDPPLink(device, software: 0xB, event: { [weak self] in
                if LogitechHIDPP.isReconnect($0) { self?.apply() }
            }) else { continue }
            let isReceiver = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String)?.contains("Receiver") == true
            for index in isReceiver ? Array(1...6) : [UInt8(0xFF)] {
                guard !Task.isCancelled else { break }
                guard await link.isKeyboard(index), let layout = await Self.layout(link, index) else { continue }
                let name = await link.name(index)
                // It may have been unplugged, or the feature turned off, in the meantime.
                guard wantsControl, candidates.contains(where: { CFEqual($0, device) }) else { break }
                if isReceiver { self.link = link }
                found(device, layout, name)
                break
            }
            if self.link !== link { link.close() }
        }
    }

    private static func layout(_ link: LogitechHIDPPLink, _ index: UInt8) async -> LogitechLighting.Layout? {
        var layout: LogitechLighting.Layout
        if let feature = await link.feature(.rgbEffects, index) {
            layout = .init(device: index, feature: feature, isNewer: true, zones: [])
        } else if let feature = await link.feature(.colorEffects, index) {
            layout = .init(device: index, feature: feature, zones: [])
        } else {
            return nil
        }
        // The same three questions, asked and answered a little differently by the newer kind.
        let newer = layout.isNewer, feature = layout.feature
        guard let info = await link.ask(index, feature, 0, newer ? [0xFF, 0xFF, 0] : []), info.count > 4 else { return nil }
        for zone in 0..<min(8, info[newer ? 2 : 0]) {
            guard let answer = await link.ask(index, feature, newer ? 0 : 1, newer ? [zone, 0xFF, 0] : [zone]), answer.count > 4 else { continue }
            var places: [LogitechLighting.Effect: UInt8] = [:]
            for place in 0..<min(32, answer[newer ? 4 : 3]) {
                guard let effect = await link.ask(index, feature, newer ? 0 : 2, [zone, place, 0]), effect.count > 3 else { continue }
                let id = Int(effect[2]) << 8 | Int(effect[3])
                if let known = LogitechLighting.Effect.allCases.first(where: { $0.id == id }) { places[known] = place }
            }
            if !places.isEmpty { layout.zones.append(.init(index: zone, effects: places)) }
        }
        return layout.zones.isEmpty ? nil : layout
    }

    private func apply() {
        guard let target else { return }
        if let override = onAirOverride {
            send(LogitechLighting.commands(override.effect, color: override.color, level: override.level, speed: override.speed, direction: waveDirection, on: target.layout))
        } else if isEnabled {
            send(LogitechLighting.commands(effect, color: color, level: level, speed: speed, direction: waveDirection, on: target.layout))
        } else if onAirEnabled {
            send(LogitechLighting.handBack(target.layout))
        }
    }

    /// Hands the keyboard back to its own lighting before the app quits.
    func restore() {
        guard (isEnabled || onAirOverride != nil || onAirEnabled), hasAccess, let target else { return }
        pending = nil
        nonisolated(unsafe) let device = target.device
        let isOpen = link != nil
        queue.sync { _ = Self.write(LogitechLighting.handBack(target.layout), to: device, isOpen: isOpen) }
    }

    private nonisolated static func write(_ reports: [[UInt8]], to device: IOHIDDevice, isOpen: Bool) -> IOReturn {
        if !isOpen {
            let opened = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard opened == kIOReturnSuccess else { return opened }
        }
        defer { if !isOpen { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) } }
        for report in reports {
            let result = LogitechHIDPPLink.write(report, to: device)
            if result != kIOReturnSuccess { return result }
        }
        return kIOReturnSuccess
    }

    /// Latest wins: a slider drag never queues up behind the keyboard.
    private func send(_ reports: [[UInt8]]) {
        guard hasAccess, target != nil else { return }
        pending = reports
        if !sending { sendPending() }
    }

    private func sendPending() {
        guard let reports = pending, let target else { pending = nil; return }
        pending = nil
        sending = true
        nonisolated(unsafe) let device = target.device
        let isOpen = link != nil
        queue.async {
            let result = Self.write(reports, to: device, isOpen: isOpen)
            Task { @MainActor in
                self.sending = false
                self.lastSendFailed = result != kIOReturnSuccess
                if result != kIOReturnSuccess {
                    Self.log.error("Lighting command failed: \(String(result, radix: 16), privacy: .public)")
                }
                self.sendPending()
            }
        }
    }
}
