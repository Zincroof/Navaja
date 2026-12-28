import XCTest

final class AudioRouterTests: XCTestCase {
    func testTransportClassification() {
        XCTAssertTrue(AudioRouterCore.isBuiltInTransport(AudioRouterCore.transportBuiltIn))
        XCTAssertFalse(AudioRouterCore.isBuiltInTransport(AudioRouterCore.transportBluetooth))
        XCTAssertTrue(AudioRouterCore.isBluetoothTransport(AudioRouterCore.transportBluetooth))
        XCTAssertTrue(AudioRouterCore.isBluetoothTransport(AudioRouterCore.transportBluetoothLE))
        XCTAssertFalse(AudioRouterCore.isBluetoothTransport(AudioRouterCore.transportBuiltIn))
    }

    func testUpsertRemoveAndClampVolume() {
        var routes: [AudioRouterCore.AppRoute] = []
        let r1 = AudioRouterCore.AppRoute(bundleID: "org.videolan.vlc", appName: "VLC", targetDeviceUID: "bt-1", volume: 1.8, isMuted: false)
        routes = AudioRouterCore.upsertRoute(r1, in: routes)
        XCTAssertEqual(routes.count, 1)
        XCTAssertEqual(routes[0].volume, 1.0)

        let r1Updated = AudioRouterCore.AppRoute(bundleID: "org.videolan.vlc", appName: "VLC", targetDeviceUID: "bt-2", volume: -0.5, isMuted: true)
        routes = AudioRouterCore.upsertRoute(r1Updated, in: routes)
        XCTAssertEqual(routes.count, 1)
        XCTAssertEqual(routes[0].targetDeviceUID, "bt-2")
        XCTAssertEqual(routes[0].volume, 0.0)
        XCTAssertTrue(routes[0].isMuted)

        routes = AudioRouterCore.removeRoute(bundleID: "org.videolan.vlc", from: routes)
        XCTAssertTrue(routes.isEmpty)
    }

    func testDualBluetoothWarning() {
        let devices = [
            AudioRouterCore.OutputDevice(id: 1, uid: "built-in", name: "MacBook Speakers", isBuiltIn: true, isBluetooth: false),
            AudioRouterCore.OutputDevice(id: 2, uid: "bt-a", name: "AirPods A", isBuiltIn: false, isBluetooth: true),
            AudioRouterCore.OutputDevice(id: 3, uid: "bt-b", name: "Sony XM5", isBuiltIn: false, isBluetooth: true)
        ]

        // Same Bluetooth device -> no dual-BT warning.
        let sameBT = [
            AudioRouterCore.AppRoute(bundleID: "a", appName: "VLC", targetDeviceUID: "bt-a"),
            AudioRouterCore.AppRoute(bundleID: "b", appName: "Firefox", targetDeviceUID: "bt-a")
        ]
        XCTAssertFalse(AudioRouterCore.hasDualBluetoothRoutes(routes: sameBT, devices: devices))

        // One BT + one built-in -> no dual-BT warning.
        let mixed = [
            AudioRouterCore.AppRoute(bundleID: "a", appName: "VLC", targetDeviceUID: "bt-a"),
            AudioRouterCore.AppRoute(bundleID: "b", appName: "Firefox", targetDeviceUID: "built-in")
        ]
        XCTAssertFalse(AudioRouterCore.hasDualBluetoothRoutes(routes: mixed, devices: devices))

        // Two different BT headphones -> warn.
        let dualBT = [
            AudioRouterCore.AppRoute(bundleID: "a", appName: "VLC", targetDeviceUID: "bt-a"),
            AudioRouterCore.AppRoute(bundleID: "b", appName: "Firefox", targetDeviceUID: "bt-b")
        ]
        XCTAssertTrue(AudioRouterCore.hasDualBluetoothRoutes(routes: dualBT, devices: devices))
    }

    func testStatusSummary() {
        XCTAssertTrue(AudioRouterCore.statusSummary(routeCount: 0, alertsToBuiltIn: false).contains("its own speakers"))
        XCTAssertEqual(AudioRouterCore.statusSummary(routeCount: 0, alertsToBuiltIn: true), "Alerts → MacBook speakers")
        XCTAssertTrue(AudioRouterCore.statusSummary(routeCount: 2, alertsToBuiltIn: false).contains("2 apps"))
        XCTAssertTrue(AudioRouterCore.statusSummary(routeCount: 1, alertsToBuiltIn: true).contains("1 app"))
        let autoConfig = AudioRouterCore.Config(autoSwitchOnHeadsetConnect: true, autoSwitchOnMonitorConnect: true)
        XCTAssertTrue(autoConfig.isActive)
        XCTAssertTrue(AudioRouterCore.statusSummary(config: autoConfig).contains("headset & monitor"))
    }

    func testOutputClassification() {
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportBuiltIn, name: "MacBook Pro Speakers"), .builtIn)
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportBuiltIn, name: "External Headphones"), .headset)
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportBluetooth, name: "AirPods Pro"), .headset)
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportHDMI, name: "LG UltraGear"), .monitor)
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportDisplayPort, name: "Dell U2723QE"), .monitor)
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportUSB, name: "HyperX Cloud Headset"), .headset)
        XCTAssertEqual(AudioRouterCore.classifyOutput(transportType: AudioRouterCore.transportThunderbolt, name: "Studio Display Speakers"), .monitor)
    }

    func testAutoSwitchTarget() {
        let builtIn = AudioRouterCore.OutputDevice(id: 1, uid: "mac", name: "MacBook Speakers", isBuiltIn: true, isBluetooth: false, kind: .builtIn)
        let headset = AudioRouterCore.OutputDevice(id: 2, uid: "pods", name: "AirPods Pro", isBuiltIn: false, isBluetooth: true, kind: .headset)
        let monitor = AudioRouterCore.OutputDevice(id: 3, uid: "lg", name: "LG HDMI", isBuiltIn: false, isBluetooth: false, kind: .monitor)

        // Disabled -> nil
        XCTAssertNil(AudioRouterCore.autoSwitchTarget(previous: [builtIn], current: [builtIn, headset], autoSwitchHeadset: false, autoSwitchMonitor: false))

        // Headset newly connected
        XCTAssertEqual(AudioRouterCore.autoSwitchTarget(previous: [builtIn], current: [builtIn, headset], autoSwitchHeadset: true, autoSwitchMonitor: false)?.uid, "pods")

        // Monitor newly connected
        XCTAssertEqual(AudioRouterCore.autoSwitchTarget(previous: [builtIn], current: [builtIn, monitor], autoSwitchHeadset: false, autoSwitchMonitor: true)?.uid, "lg")

        // Dock plugs in both monitor and headset -> headset wins
        XCTAssertEqual(AudioRouterCore.autoSwitchTarget(previous: [builtIn], current: [builtIn, monitor, headset], autoSwitchHeadset: true, autoSwitchMonitor: true)?.uid, "pods")

        // Already connected -> no switch
        XCTAssertNil(AudioRouterCore.autoSwitchTarget(previous: [builtIn, headset], current: [builtIn, headset], autoSwitchHeadset: true, autoSwitchMonitor: true))
    }

    func testChannelGainsAndLegacyDecode() throws {
        let center = AudioRouterCore.channelGains(volume: 0.8, isMuted: false, balance: 0)
        XCTAssertEqual(center.left, 0.8, accuracy: 0.001)
        XCTAssertEqual(center.right, 0.8, accuracy: 0.001)

        let hardLeft = AudioRouterCore.channelGains(volume: 1.0, isMuted: false, balance: -1.0)
        XCTAssertEqual(hardLeft.left, 1.0, accuracy: 0.001)
        XCTAssertEqual(hardLeft.right, 0.0, accuracy: 0.001)

        let muted = AudioRouterCore.channelGains(volume: 1.0, isMuted: true, balance: 0.5)
        XCTAssertEqual(muted.left, 0.0, accuracy: 0.001)
        XCTAssertEqual(muted.right, 0.0, accuracy: 0.001)

        // Legacy JSON without balance/isMono/autoSwitch flags decodes cleanly.
        let legacyJSON = #"{"alertsToBuiltIn":true,"routes":[{"bundleID":"org.vlc","appName":"VLC","targetDeviceUID":"bt-1","volume":0.5,"isMuted":false}]}"#
        let decoded = try JSONDecoder().decode(AudioRouterCore.Config.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.alertsToBuiltIn)
        XCTAssertFalse(decoded.autoSwitchOnHeadsetConnect)
        XCTAssertFalse(decoded.autoSwitchOnMonitorConnect)
        XCTAssertEqual(decoded.routes.first?.balance, 0.0)
        XCTAssertEqual(decoded.routes.first?.isMono, false)
    }
}
