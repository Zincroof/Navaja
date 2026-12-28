import Foundation

/// Pure Foundation logic for Per-App Audio Output Routing, per-app mono/balance,
/// separate Alerts/Notifications output, and auto-switching when a headset or monitor connects.
enum AudioRouterCore {
    enum OutputKind: String, Codable, Equatable, Sendable {
        case builtIn
        case headset
        case monitor
        case other

        var symbol: String {
            switch self {
            case .builtIn: return "laptopcomputer"
            case .headset: return "headphones"
            case .monitor: return "display"
            case .other: return "hifispeaker"
            }
        }
    }

    struct OutputDevice: Equatable, Identifiable, Sendable {
        let id: UInt32
        let uid: String
        let name: String
        let isBuiltIn: Bool
        let isBluetooth: Bool
        let kind: OutputKind

        init(
            id: UInt32,
            uid: String,
            name: String,
            isBuiltIn: Bool,
            isBluetooth: Bool,
            kind: OutputKind? = nil
        ) {
            self.id = id
            self.uid = uid
            self.name = name
            self.isBuiltIn = isBuiltIn
            self.isBluetooth = isBluetooth
            if let kind {
                self.kind = kind
            } else if isBluetooth {
                self.kind = .headset
            } else if isBuiltIn {
                self.kind = .builtIn
            } else {
                self.kind = .other
            }
        }
    }

    struct AppRoute: Codable, Equatable, Identifiable, Sendable {
        var id: String { bundleID }
        let bundleID: String
        var appName: String
        var targetDeviceUID: String
        var volume: Float = 1.0
        var isMuted: Bool = false
        /// Stereo balance from -1.0 (left only) through 0.0 (center) to +1.0 (right only).
        var balance: Float = 0.0
        var isMono: Bool = false

        init(
            bundleID: String,
            appName: String,
            targetDeviceUID: String,
            volume: Float = 1.0,
            isMuted: Bool = false,
            balance: Float = 0.0,
            isMono: Bool = false
        ) {
            self.bundleID = bundleID
            self.appName = appName
            self.targetDeviceUID = targetDeviceUID
            self.volume = volume
            self.isMuted = isMuted
            self.balance = balance
            self.isMono = isMono
        }

        private enum CodingKeys: String, CodingKey {
            case bundleID, appName, targetDeviceUID, volume, isMuted, balance, isMono
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bundleID = try c.decode(String.self, forKey: .bundleID)
            appName = try c.decode(String.self, forKey: .appName)
            targetDeviceUID = try c.decode(String.self, forKey: .targetDeviceUID)
            volume = try c.decodeIfPresent(Float.self, forKey: .volume) ?? 1.0
            isMuted = try c.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
            balance = try c.decodeIfPresent(Float.self, forKey: .balance) ?? 0.0
            isMono = try c.decodeIfPresent(Bool.self, forKey: .isMono) ?? false
        }
    }

    struct Config: Codable, Equatable, Sendable {
        var alertsToBuiltIn: Bool = false
        var routes: [AppRoute] = []
        var autoSwitchOnHeadsetConnect: Bool = false
        var autoSwitchOnMonitorConnect: Bool = false

        var isActive: Bool {
            alertsToBuiltIn || !routes.isEmpty || autoSwitchOnHeadsetConnect || autoSwitchOnMonitorConnect
        }

        init(
            alertsToBuiltIn: Bool = false,
            routes: [AppRoute] = [],
            autoSwitchOnHeadsetConnect: Bool = false,
            autoSwitchOnMonitorConnect: Bool = false
        ) {
            self.alertsToBuiltIn = alertsToBuiltIn
            self.routes = routes
            self.autoSwitchOnHeadsetConnect = autoSwitchOnHeadsetConnect
            self.autoSwitchOnMonitorConnect = autoSwitchOnMonitorConnect
        }

        private enum CodingKeys: String, CodingKey {
            case alertsToBuiltIn, routes, autoSwitchOnHeadsetConnect, autoSwitchOnMonitorConnect
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            alertsToBuiltIn = try c.decodeIfPresent(Bool.self, forKey: .alertsToBuiltIn) ?? false
            routes = try c.decodeIfPresent([AppRoute].self, forKey: .routes) ?? []
            autoSwitchOnHeadsetConnect = try c.decodeIfPresent(Bool.self, forKey: .autoSwitchOnHeadsetConnect) ?? false
            autoSwitchOnMonitorConnect = try c.decodeIfPresent(Bool.self, forKey: .autoSwitchOnMonitorConnect) ?? false
        }
    }

    // CoreAudio FourCC transport types (kAudioDeviceTransportType*).
    static let transportBuiltIn: UInt32 = 0x626C_746E     // 'bltn'
    static let transportBluetooth: UInt32 = 0x626C_7565   // 'blue'
    static let transportBluetoothLE: UInt32 = 0x626C_6561 // 'blea'
    static let transportUSB: UInt32 = 0x7573_6220         // 'usb '
    static let transportHDMI: UInt32 = 0x6864_6D69        // 'hdmi'
    static let transportDisplayPort: UInt32 = 0x6470_7274 // 'dprt'
    static let transportThunderbolt: UInt32 = 0x7468_756E // 'thun'

    private static let headsetKeywords = [
        "headphone", "headset", "earphone", "earbud", "airpods", "beats",
        "arctis", "jabra", "plantronics", "bose", "sennheiser", "wh-1000", "wf-1000"
    ]

    private static let monitorKeywords = [
        "display", "monitor", "hdmi", "projector", "ultrafine", "ultragear", " tv"
    ]

    static func isBuiltInTransport(_ transportType: UInt32) -> Bool {
        transportType == transportBuiltIn
    }

    static func isBluetoothTransport(_ transportType: UInt32) -> Bool {
        transportType == transportBluetooth || transportType == transportBluetoothLE
    }

    static func classifyOutput(transportType: UInt32, name: String) -> OutputKind {
        let lowered = name.lowercased()
        let matchesHeadset = headsetKeywords.contains { lowered.contains($0) }
        let matchesMonitor = monitorKeywords.contains { lowered.contains($0) } || lowered == "tv"

        if transportType == transportHDMI || transportType == transportDisplayPort {
            return .monitor
        }
        if isBluetoothTransport(transportType) {
            return matchesMonitor ? .monitor : .headset
        }
        if isBuiltInTransport(transportType) {
            return matchesHeadset ? .headset : .builtIn
        }
        if transportType == transportUSB || transportType == transportThunderbolt {
            if matchesMonitor { return .monitor }
            if matchesHeadset { return .headset }
            return .other
        }
        if matchesMonitor { return .monitor }
        if matchesHeadset { return .headset }
        return .other
    }

    static func clampedVolume(_ value: Float) -> Float {
        min(max(value, 0.0), 1.0)
    }

    static func clampedBalance(_ value: Float) -> Float {
        min(max(value, -1.0), 1.0)
    }

    /// Computes stereo channel gains for a per-app route.
    static func channelGains(volume: Float, isMuted: Bool, balance: Float) -> (left: Float, right: Float) {
        let base = isMuted ? 0.0 : clampedVolume(volume)
        let bal = clampedBalance(balance)
        let left = base * min(1.0, max(0.0, 1.0 - bal))
        let right = base * min(1.0, max(0.0, 1.0 + bal))
        return (left, right)
    }

    /// Returns the newly connected output device to switch to, if any.
    /// Headsets take precedence over external monitors when both appear in the same hotplug event
    /// (for example, plugging in a USB-C dock with both a monitor and a USB headset).
    static func autoSwitchTarget(
        previous: [OutputDevice],
        current: [OutputDevice],
        autoSwitchHeadset: Bool,
        autoSwitchMonitor: Bool
    ) -> OutputDevice? {
        guard autoSwitchHeadset || autoSwitchMonitor else { return nil }
        let previousUIDs = Set(previous.map(\.uid))
        let added = current.filter { !previousUIDs.contains($0.uid) }
        guard !added.isEmpty else { return nil }

        if autoSwitchHeadset, let headset = added.first(where: { $0.kind == .headset }) {
            return headset
        }
        if autoSwitchMonitor, let monitor = added.first(where: { $0.kind == .monitor }) {
            return monitor
        }
        return nil
    }

    static func upsertRoute(_ route: AppRoute, in routes: [AppRoute]) -> [AppRoute] {
        var updated = routes
        var clean = route
        clean.volume = clampedVolume(route.volume)
        clean.balance = clampedBalance(route.balance)
        if let idx = updated.firstIndex(where: { $0.bundleID == clean.bundleID }) {
            updated[idx] = clean
        } else {
            updated.append(clean)
        }
        return updated
    }

    static func removeRoute(bundleID: String, from routes: [AppRoute]) -> [AppRoute] {
        routes.filter { $0.bundleID != bundleID }
    }

    /// Warns when two or more routed apps target different Bluetooth output devices simultaneously,
    /// since older Macs/headphones can lose bandwidth or drop audio quality on dual A2DP streams.
    static func hasDualBluetoothRoutes(routes: [AppRoute], devices: [OutputDevice]) -> Bool {
        let btUIDs = Set(devices.filter(\.isBluetooth).map(\.uid))
        let routedBTUIDs = Set(routes.map(\.targetDeviceUID).filter { btUIDs.contains($0) })
        return routedBTUIDs.count >= 2
    }

    private static func apps(_ count: Int) -> String {
        count == 1 ? String(localized: "1 app using another output") : String(localized: "\(count) apps using other outputs")
    }

    static func statusSummary(routeCount: Int, alertsToBuiltIn: Bool) -> String {
        statusSummary(config: Config(alertsToBuiltIn: alertsToBuiltIn, routes: (0..<routeCount).map {
            AppRoute(bundleID: "app.\($0)", appName: "App \($0)", targetDeviceUID: "dev")
        }))
    }

    static func statusSummary(config: Config) -> String {
        var parts: [String] = []
        if !config.routes.isEmpty {
            parts.append(Self.apps(config.routes.count))
        }
        if config.alertsToBuiltIn {
            parts.append(String(localized: "Alerts → MacBook speakers"))
        }
        switch (config.autoSwitchOnHeadsetConnect, config.autoSwitchOnMonitorConnect) {
        case (true, true):
            parts.append(String(localized: "Auto-switch headset & monitor"))
        case (true, false):
            parts.append(String(localized: "Auto-switch headset"))
        case (false, true):
            parts.append(String(localized: "Auto-switch monitor"))
        case (false, false):
            break
        }
        if parts.isEmpty {
            return String(localized: "Send each app to its own speakers or headphones")
        }
        return parts.joined(separator: " · ")
    }
}
