import Foundation

/// Logitech's HID++ 2.0 messages: 20 bytes, naming a device, a feature's place in that
/// device's own list, a function and its arguments. The answer repeats the first four bytes.
enum LogitechHIDPP {
    static let vendorID = 0x046D
    /// On a cable or a receiver, and over Bluetooth.
    static let usagePages = [0xFF00, 0xFF43]
    static let reportID: UInt8 = 0x11
    /// Any value marks the answers as this app's.
    private static let software: UInt8 = 0xA

    enum Feature: Int {
        case name = 0x0005, battery = 0x1000, dpi = 0x2201
    }

    static func request(device: UInt8, index: UInt8, function: UInt8, _ arguments: [UInt8] = []) -> [UInt8] {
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

    /// `answer`: the sensor, then values of two bytes. One with its top three bits set is a step.
    init?(answer: [UInt8]) {
        var values: [Int] = []
        var step: Int?
        for at in stride(from: 1, to: answer.count - 1, by: 2) {
            let value = Int(answer[at]) << 8 | Int(answer[at + 1])
            if value == 0 { break }
            if value >> 13 == 0b111 { step = value & 0x1FFF } else { values.append(value) }
        }
        guard let low = values.min(), let high = values.max(), low < high else { return nil }
        lowest = low
        highest = high
        self.step = max(1, step ?? 50)
    }

    func nearest(_ dpi: Int) -> Int {
        min(highest, max(lowest, lowest + Int((Double(dpi - lowest) / Double(step)).rounded()) * step))
    }

    /// Slider position, 0...1: doubling is the same distance everywhere.
    func position(_ dpi: Int) -> Double { log(Double(max(lowest, dpi)) / Double(lowest)) / log(Double(highest) / Double(lowest)) }
    func dpi(at position: Double) -> Int { nearest(Int((Double(lowest) * pow(Double(highest) / Double(lowest), position)).rounded())) }
}
