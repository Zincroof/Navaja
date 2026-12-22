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
    }
}
