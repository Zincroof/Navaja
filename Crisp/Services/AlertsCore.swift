import Foundation

/// The decisions behind safer output switching and the battery and charger alerts.
enum AlertsCore {
    /// The volume to end at on a newly chosen output, or nil if nothing has to change.
    static func volumeAfterSwitch(current: Double, limit: Double?, fades: Bool) -> Double? {
        let target = limit.map { min(current, $0) } ?? current
        return fades && target > 0 || target < current ? target : nil
    }

    /// Volume steps from silence to the target, slow at first so nothing starts loud.
    static func fadeSteps(to target: Double, count: Int) -> [Double] {
        guard count > 1 else { return [target] }
        return (1...count).map { step in
            let part = Double(step) / Double(count)
            return target * part * part
        }
    }

    /// Which devices to speak up about now. Each one is named once, until it has charged again.
    static func lowBatteries(_ levels: [String: Int], alreadyTold: Set<String>, limit: Int = 15) -> (tell: [String], told: Set<String>) {
        let low = Set(levels.filter { $0.value <= limit }.keys)
        let charged = Set(levels.filter { $0.value > limit + 10 }.keys)
        return (low.subtracting(alreadyTold).sorted(), alreadyTold.subtracting(charged).union(low))
    }

    enum ChargerNote: Equatable {
        case slowCharger(watts: Int, usual: Int)
        case limitingCable(charger: Int, cable: Int)
    }

    /// The cable comes first: a better one fixes it without a new charger.
    static func chargerNote(watts: Int?, usual: Int, cable: (charger: Int, cable: Int)?) -> ChargerNote? {
        if let cable { return .limitingCable(charger: cable.charger, cable: cable.cable) }
        guard let watts, watts > 0, Double(watts) < Double(usual) * 0.6 else { return nil }
        return .slowCharger(watts: watts, usual: usual)
    }
}
