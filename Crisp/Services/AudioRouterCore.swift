import Foundation

/// Pure Foundation logic for Per-App Audio Output Routing and separate Alerts/Notifications output.
enum AudioRouterCore {
    struct OutputDevice: Equatable, Identifiable, Sendable {
        let id: UInt32
        let uid: String
        let name: String
        let isBuiltIn: Bool
        let isBluetooth: Bool
    }

    struct AppRoute: Codable, Equatable, Identifiable, Sendable {
        var id: String { bundleID }
        let bundleID: String
        var appName: String
        var targetDeviceUID: String
        var volume: Float = 1.0
        var isMuted: Bool = false
    }

    struct Config: Codable, Equatable, Sendable {
        var alertsToBuiltIn: Bool = false
        var routes: [AppRoute] = []
    }

    // CoreAudio FourCC transport types (kAudioDeviceTransportType*).
    static let transportBuiltIn: UInt32 = 0x626C_746E     // 'bltn'
    static let transportBluetooth: UInt32 = 0x626C_7565   // 'blue'
    static let transportBluetoothLE: UInt32 = 0x626C_6561 // 'blea'

    static func isBuiltInTransport(_ transportType: UInt32) -> Bool {
        transportType == transportBuiltIn
    }

    static func isBluetoothTransport(_ transportType: UInt32) -> Bool {
        transportType == transportBluetooth || transportType == transportBluetoothLE
    }

    static func clampedVolume(_ value: Float) -> Float {
        min(max(value, 0.0), 1.0)
    }

    static func upsertRoute(_ route: AppRoute, in routes: [AppRoute]) -> [AppRoute] {
        var updated = routes
        var clean = route
        clean.volume = clampedVolume(route.volume)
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
        switch (routeCount, alertsToBuiltIn) {
        case (0, false):
            return String(localized: "Send each app to its own speakers or headphones")
        case (0, true):
            return String(localized: "Alerts → MacBook speakers")
        case (let count, false):
            return Self.apps(count)
        case (let count, true):
            return Self.apps(count) + " · " + String(localized: "Alerts → MacBook speakers")
        }
    }
}
