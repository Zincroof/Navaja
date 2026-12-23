import Foundation

/// When hidden menu bar icons show, besides while the pointer is there.
struct MenuBarRules: Codable, Equatable {
    var withExternalDisplay = false
    /// Only the battery icon, at 20% or less and not charging.
    var batteryWhenLow = false
    /// While one of these is in front.
    var apps: [String] = []

    init(withExternalDisplay: Bool = false, batteryWhenLow: Bool = false, apps: [String] = []) {
        (self.withExternalDisplay, self.batteryWhenLow, self.apps) = (withExternalDisplay, batteryWhenLow, apps)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        withExternalDisplay = try values.decodeIfPresent(Bool.self, forKey: .withExternalDisplay) ?? false
        batteryWhenLow = try values.decodeIfPresent(Bool.self, forKey: .batteryWhenLow) ?? false
        apps = try values.decodeIfPresent([String].self, forKey: .apps) ?? []
    }

    func showsAll(hasExternalDisplay: Bool, front: String?) -> Bool {
        (withExternalDisplay && hasExternalDisplay) || (front.map(apps.contains) ?? false)
    }

    func showsBattery(percent: Int?, isPluggedIn: Bool) -> Bool {
        guard batteryWhenLow, let percent, !isPluggedIn else { return false }
        return percent <= 20
    }
}

/// The space around menu bar icons. macOS itself uses 16 points.
enum MenuBarSpacing: Int, CaseIterable {
    case standard = 16, small = 10, smaller = 6, smallest = 2

    /// The nearest one to what is set, which another app may have changed.
    init(points: Int?) {
        let points = points ?? Self.standard.rawValue
        self = Self.allCases.min { abs($0.rawValue - points) < abs($1.rawValue - points) } ?? .standard
    }
}
