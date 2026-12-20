import Foundation

/// Logitech's HID++ 2.0 messages: 20 bytes, naming a device, a feature's place in that
/// device's own list, a function and its arguments. The answer repeats the first four bytes.
enum LogitechHIDPP {
    static let vendorID = 0x046D
    /// On a cable or a receiver, and over Bluetooth.
    static let usagePages = [0xFF00, 0xFF43]
    static let reportID: UInt8 = 0x11
    /// Short, long and very long messages.
    static let reportIDs: ClosedRange<UInt8> = 0x10...0x12

    enum Feature: Int {
        case name = 0x0005, battery = 0x1000, unifiedBattery = 0x1004, dpi = 0x2201, extendedDPI = 0x2202
        case colorEffects = 0x8070, rgbEffects = 0x8071
    }

    static func bytes(_ value: Int) -> [UInt8] { [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)] }

    /// `software`: any value but 0 marks the answers as this app's.
    static func request(device: UInt8, index: UInt8, function: UInt8, _ arguments: [UInt8] = [], software: UInt8 = 0xA) -> [UInt8] {
        let report = [reportID, device, index, function << 4 | software] + arguments.prefix(16)
        return report + [UInt8](repeating: 0, count: 20 - report.count)
    }

    enum Reply: Equatable {
        case answer([UInt8])
        case failed
        case unrelated
    }

    static func reply(_ report: [UInt8], to request: [UInt8]) -> Reply {
        guard report.count >= 5, report[1] == request[1] else { return .unrelated }
        // An error names the request after its own marker.
        if report[2] == 0xFF || report[2] == 0x8F { return report[3] == request[2] && report[4] == request[3] ? .failed : .unrelated }
        return report[2] == request[2] && report[3] == request[3] ? .answer(Array(report[4...])) : .unrelated
    }

    /// The receiver tells that a mouse came back, as after it was switched off.
    static func isReconnect(_ report: [UInt8]) -> Bool {
        report.count >= 5 && report[0] == 0x10 && report[2] == 0x41 && report[4] & 0x40 == 0
    }
}

/// The DPI values a mouse takes: a list, or a range with a step.
struct MouseDPIRange: Equatable {
    var lowest: Int
    var highest: Int
    var step: Int

    /// `list`: values of two bytes, up to a zero. One with its top three bits set is a step. Of
    /// several steps the largest counts, as it fits the parts with finer ones too.
    init?(list: [UInt8]) {
        var values: [Int] = []
        var step: Int?
        for value in Self.values(list) {
            if value >> 13 == 0b111 { step = max(step ?? 0, value & 0x1FFF) } else { values.append(value) }
        }
        guard let low = values.min(), let high = values.max(), low < high else { return nil }
        lowest = low
        highest = high
        self.step = max(1, step ?? 50)
    }

    private static func values(_ list: [UInt8]) -> [Int] {
        let all = stride(from: 0, to: list.count - 1, by: 2).map { Int(list[$0]) << 8 | Int(list[$0 + 1]) }
        return Array(all.prefix { $0 != 0 })
    }

    /// Whether the list has its closing zero, or goes on in the next message.
    static func isComplete(_ list: [UInt8]) -> Bool { values(list).count < list.count / 2 }

    func nearest(_ dpi: Int) -> Int {
        min(highest, max(lowest, lowest + Int((Double(dpi - lowest) / Double(step)).rounded()) * step))
    }

    /// Slider position, 0...1: doubling is the same distance everywhere.
    func position(_ dpi: Int) -> Double { log(Double(max(lowest, dpi)) / Double(lowest)) / log(Double(highest) / Double(lowest)) }
    func dpi(at position: Double) -> Int { nearest(Int((Double(lowest) * pow(Double(highest) / Double(lowest), position)).rounded())) }
}

/// How a mouse takes its DPI: newer ones have a second feature for it, with a value for each
/// direction and the height at which the sensor stops. Layout of the newer one from libratbag
/// (MIT, see ACKNOWLEDGMENTS.md).
struct MouseDPIControl: Equatable {
    var feature: UInt8
    var isExtended = false
    /// Read from the mouse, and sent back unchanged.
    var liftOff: UInt8 = 0

    var readFunction: UInt8 { isExtended ? 5 : 2 }
    var setFunction: UInt8 { isExtended ? 6 : 3 }

    func arguments(_ dpi: Int) -> [UInt8] {
        let value = LogitechHIDPP.bytes(dpi)
        return isExtended ? [0] + value + value + [liftOff] : [0] + value
    }
}
