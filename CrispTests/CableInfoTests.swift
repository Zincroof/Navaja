import XCTest

final class CableInfoTests: XCTestCase {
    private func cable(_ word: UInt32, kind: UInt32 = 3) -> CableInfo? { CableInfo(vdos: [kind << 27 | 0x05AC, 0, 0, word]) }

    func testWattsFollowVoltsAndAmps() {
        XCTAssertEqual(cable(1 << 5)?.watts, 60)
        XCTAssertEqual(cable(2 << 5)?.watts, 100)
        XCTAssertEqual(cable(0b100 | 2 << 5 | 3 << 9)?.watts, 240)
        XCTAssertEqual(cable(0b100 | 2 << 5 | 3 << 9)?.speed, .usb4v2)
        XCTAssertEqual(cable(0)?.vendorID, 0x05AC)
    }

    func testOnlyCablesAreRead() {
        XCTAssertNil(cable(0, kind: 2))
        XCTAssertNil(cable(0b111))
        XCTAssertNil(CableInfo(vdos: [3 << 27]))
        XCTAssertEqual(cable(0, kind: 4)?.isActive, true)
    }

    func testWordIsLittleEndian() {
        XCTAssertEqual(CableInfo.word(Data([0xAC, 0x05, 0x00, 0x18])), 0x180005AC)
        XCTAssertNil(CableInfo.word(Data([1, 2])))
    }

    func testCableLimit() {
        var port = PortInfo(id: "1", name: "USB-C", isConnected: true)
        port.offered = [ChargerOption(["Voltage (mV)": 20000, "Max Current (mA)": 4800])!]
        XCTAssertEqual(port.offered[0].watts, 96)
        XCTAssertNil(port.limitedByCable)
        port.cable = cable(1 << 5)
        XCTAssertEqual(port.limitedByCable?.cable, 60)
        port.cable = cable(2 << 5)
        XCTAssertNil(port.limitedByCable)
    }

    func testBatteryReadsNegativeCurrent() {
        let battery = BatteryInfo(["Voltage": 11885, "CurrentCapacity": 81, "InstantAmperage": NSNumber(value: UInt64(bitPattern: -1127)),
                                   "DesignCapacity": 8694, "NominalChargeCapacity": 7109, "CycleCount": 765, "TimeRemaining": 65535])
        XCTAssertEqual(battery?.watts ?? 0, -13.39, accuracy: 0.01)
        XCTAssertEqual(battery?.health ?? 0, 0.8177, accuracy: 0.001)
        XCTAssertNil(battery?.minutesLeft)
        let nested = BatteryInfo(["Voltage": 11885, "CurrentCapacity": 81, "BatteryData": ["DesignCapacity": 8694, "NominalChargeCapacity": 7109]])
        XCTAssertEqual(nested?.health ?? 0, 0.8177, accuracy: 0.001)
    }
}
