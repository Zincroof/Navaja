import Foundation

/// What a USB-C cable's chip says about the cable. Only cables with a chip (over 3 A, or
/// faster than USB 2) answer. The bit layout is USB Power Delivery's; reading it follows
/// WhatCable (MIT, see ACKNOWLEDGMENTS.md).
struct CableInfo: Equatable {
    enum Speed: Int { case usb2 = 0, gen1, gen2, usb4, usb4v2 }

    var speed: Speed
    var amps: Double
    var watts: Int
    var isActive: Bool
    var vendorID: Int

    /// `vdos` as the cable sent them: the ID header first, the cable's own word fourth.
    init?(vdos: [UInt32]) {
        guard vdos.count >= 4 else { return nil }
        let kind = (vdos[0] >> 27) & 0b111
        guard kind == 3 || kind == 4 else { return nil }  // passive or active cable
        let word = vdos[3]
        guard let speed = Speed(rawValue: Int(word & 0b111)) else { return nil }
        self.speed = speed
        isActive = kind == 4
        vendorID = Int(vdos[0] & 0xFFFF)
        amps = (word >> 5) & 0b11 == 2 ? 5 : 3
        // 50 V is what the insulation stands; Power Delivery stops at 48.
        let volts: Double = (word >> 9) & 0b11 == 3 ? 48 : 20
        watts = Int((volts * amps).rounded())
    }

    static func word(_ data: Data) -> UInt32? {
        guard data.count >= 4 else { return nil }
        return data.prefix(4).reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}

/// One voltage a charger offers.
struct ChargerOption: Equatable, Hashable {
    var millivolts: Int
    var milliamps: Int
    var milliwatts: Int

    init?(_ raw: [String: Any]?) {
        guard let raw, let volts = (raw["Voltage (mV)"] as? NSNumber)?.intValue, volts > 0 else { return nil }
        millivolts = volts
        milliamps = (raw["Max Current (mA)"] as? NSNumber)?.intValue ?? 0
        milliwatts = (raw["Max Power (mW)"] as? NSNumber)?.intValue ?? volts * milliamps / 1000
    }

    var watts: Int { Int((Double(milliwatts) / 1000).rounded()) }
}

struct PortInfo: Identifiable, Equatable {
    var id: String
    var name: String
    var isConnected: Bool
    var transports: [String] = []
    var offered: [ChargerOption] = []
    var inUse: ChargerOption?
    var cable: CableInfo?

    /// The charger's best offer, when the cable cannot carry all of it.
    var limitedByCable: (charger: Int, cable: Int)? {
        guard let cable, let best = offered.map(\.watts).max(), best > cable.watts else { return nil }
        return (best, cable.watts)
    }
}

struct BatteryInfo: Equatable {
    var percent: Int
    var isCharging: Bool
    var isPluggedIn: Bool
    var volts: Double
    /// Positive into the battery, negative out of it.
    var watts: Double
    var cycles: Int
    /// Share of the capacity it had when new.
    var health: Double?
    var celsius: Double?
    var minutesLeft: Int?
    var systemWatts: Double?
    var adapterName: String?
    var adapterWatts: Int?
    var adapterVolts: Double?
    var adapterAmps: Double?
    var inputWatts: Double?

    init?(_ raw: [String: Any]) {
        func number(_ key: String, in values: [String: Any]) -> Double? {
            (values[key] as? NSNumber).map { Double($0.int64Value) }  // negative values arrive as huge ones
        }
        guard let millivolts = number("Voltage", in: raw), let percent = number("CurrentCapacity", in: raw) else { return nil }
        self.percent = Int(percent)
        isCharging = raw["IsCharging"] as? Bool ?? false
        isPluggedIn = raw["ExternalConnected"] as? Bool ?? false
        volts = millivolts / 1000
        watts = volts * (number("InstantAmperage", in: raw) ?? number("Amperage", in: raw) ?? 0) / 1000
        cycles = Int(number("CycleCount", in: raw) ?? 0)
        // Newer macOS versions keep these one level down.
        let data = raw["BatteryData"] as? [String: Any] ?? [:]
        func either(_ key: String) -> Double? { number(key, in: raw) ?? number(key, in: data) }
        if let design = either("DesignCapacity"), design > 0,
           let now = either("NominalChargeCapacity") ?? either("AppleRawMaxCapacity") {
            health = min(1, now / design)
        }
        celsius = number("Temperature", in: raw).map { $0 / 100 }
        minutesLeft = number("TimeRemaining", in: raw).map(Int.init).flatMap { (1..<6000).contains($0) ? $0 : nil }
        let telemetry = raw["PowerTelemetryData"] as? [String: Any] ?? [:]
        systemWatts = number("SystemLoad", in: telemetry).flatMap { $0 > 0 ? $0 / 1000 : nil }
        inputWatts = number("SystemPowerIn", in: telemetry).flatMap { $0 > 0 ? $0 / 1000 : nil }
        let adapter = raw["AdapterDetails"] as? [String: Any] ?? [:]
        adapterName = adapter["Name"] as? String ?? adapter["Description"] as? String
        adapterWatts = number("Watts", in: adapter).map(Int.init)
        adapterVolts = number("AdapterVoltage", in: adapter).map { $0 / 1000 }
        adapterAmps = number("Current", in: adapter).map { $0 / 1000 }
    }
}
