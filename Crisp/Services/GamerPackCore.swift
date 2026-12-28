import Foundation

/// Pure Foundation logic for the Gamer Pack & Controller Tools:
/// radial stick deadzone/curve tuning, lightbar battery color mapping,
/// exit-guard shortcut filtering, crosshair config, and known game cache paths.
enum GamerPackCore {
    enum CurveKind: String, Codable, CaseIterable, Identifiable, Sendable {
        case linear, precision, aggressive
        var id: String { rawValue }

        var label: String {
            switch self {
            case .linear: return String(localized: "Linear")
            case .precision: return String(localized: "Precision Aim")
            case .aggressive: return String(localized: "Quick Snap")
            }
        }

        var exponent: Double {
            switch self {
            case .linear: return 1.0
            case .precision: return 1.65
            case .aggressive: return 0.72
            }
        }
    }

    struct StickTuning: Codable, Equatable, Sendable {
        var deadzone: Double = 0.08
        var outerThreshold: Double = 0.98
        var curve: CurveKind = .linear
        var sensitivity: Double = 1.0
    }

    enum LightbarMode: String, Codable, CaseIterable, Identifiable, Sendable {
        case batteryLevel, customColor, off
        var id: String { rawValue }

        var label: String {
            switch self {
            case .batteryLevel: return String(localized: "Battery Level")
            case .customColor: return String(localized: "Custom Color")
            case .off: return String(localized: "Off")
            }
        }
    }

    struct RGBColor: Codable, Equatable, Sendable {
        var r: Double
        var g: Double
        var b: Double

        static let cyan = RGBColor(r: 0.15, g: 0.85, b: 1.0)
        static let green = RGBColor(r: 0.15, g: 0.9, b: 0.35)
        static let amber = RGBColor(r: 1.0, g: 0.65, b: 0.1)
        static let red = RGBColor(r: 1.0, g: 0.18, b: 0.22)
        static let purple = RGBColor(r: 0.68, g: 0.32, b: 1.0)
        static let off = RGBColor(r: 0, g: 0, b: 0)
    }

    enum TriggerPreset: String, Codable, CaseIterable, Identifiable, Sendable {
        case off, softClick, weaponResist, racingPedal
        var id: String { rawValue }

        var label: String {
            switch self {
            case .off: return String(localized: "Off (Standard)")
            case .softClick: return String(localized: "Soft Click")
            case .weaponResist: return String(localized: "Weapon Trigger")
            case .racingPedal: return String(localized: "Racing Pedal")
            }
        }
    }

    enum ControllerButton: String, Codable, CaseIterable, Identifiable, Sendable {
        case a, b, x, y, l1, r1, dpadUp, dpadDown, dpadLeft, dpadRight
        var id: String { rawValue }

        var label: String {
            switch self {
            case .a: return "A / Cross"
            case .b: return "B / Circle"
            case .x: return "X / Square"
            case .y: return "Y / Triangle"
            case .l1: return "L1 / LB"
            case .r1: return "R1 / RB"
            case .dpadUp: return "D-Pad Up"
            case .dpadDown: return "D-Pad Down"
            case .dpadLeft: return "D-Pad Left"
            case .dpadRight: return "D-Pad Right"
            }
        }
    }

    enum RemapAction: String, Codable, CaseIterable, Identifiable, Sendable {
        case none, space, enter, escape, leftClick, rightClick, playPause, volumeUp, volumeDown
        var id: String { rawValue }

        var label: String {
            switch self {
            case .none: return String(localized: "Unmapped")
            case .space: return String(localized: "Space")
            case .enter: return String(localized: "Return")
            case .escape: return String(localized: "Escape")
            case .leftClick: return String(localized: "Left Click")
            case .rightClick: return String(localized: "Right Click")
            case .playPause: return String(localized: "Play / Pause")
            case .volumeUp: return String(localized: "Volume Up")
            case .volumeDown: return String(localized: "Volume Down")
            }
        }
    }

    enum CrosshairStyle: String, Codable, CaseIterable, Identifiable, Sendable {
        case dot, cross, circleDot, chevron
        var id: String { rawValue }

        var label: String {
            switch self {
            case .dot: return String(localized: "Dot")
            case .cross: return String(localized: "Cross")
            case .circleDot: return String(localized: "Circle + Dot")
            case .chevron: return String(localized: "Chevron")
            }
        }
    }

    struct CrosshairConfig: Codable, Equatable, Sendable {
        var isEnabled: Bool = false
        var style: CrosshairStyle = .cross
        var size: Double = 18
        var thickness: Double = 2
        var gap: Double = 4
        var opacity: Double = 0.85
        var color: RGBColor = .green
    }

    struct ExitGuardConfig: Codable, Equatable, Sendable {
        var isEnabled: Bool = false
        var blockCmdQ: Bool = true
        var blockCmdH: Bool = true
        var blockCmdTab: Bool = false
        var fullscreenOnly: Bool = true
    }

    struct Config: Codable, Equatable, Sendable {
        var isEnabled: Bool = false
        var rumbleIntensity: Double = 0.85
        var rumbleDisabled: Bool = false
        var lightbarMode: LightbarMode = .batteryLevel
        var lightbarColor: RGBColor = .cyan
        var triggerPreset: TriggerPreset = .off
        var leftStick: StickTuning = StickTuning()
        var rightStick: StickTuning = StickTuning()
        var lowBatteryWhisper: Bool = true
        var couchMediaMode: Bool = false
        var remaps: [ControllerButton: RemapAction] = [:]
        var crosshair: CrosshairConfig = CrosshairConfig()
        var exitGuard: ExitGuardConfig = ExitGuardConfig()
        var disableWarmthInFullscreenGame: Bool = false
    }

    struct CacheLocation: Equatable, Identifiable, Sendable {
        var id: String { path }
        let name: String
        let path: String
    }

    /// Applies radial deadzone, outer threshold scaling, response curve, and sensitivity to stick axes.
    static func applyStickTuning(x: Double, y: Double, tuning: StickTuning) -> (x: Double, y: Double) {
        let dead = min(max(tuning.deadzone, 0.0), 0.49)
        let outer = min(max(tuning.outerThreshold, dead + 0.05), 1.0)
        let mag = hypot(x, y)
        guard mag > dead else { return (0, 0) }

        let normalized = min(1.0, (mag - dead) / (outer - dead))
        let curved = pow(normalized, tuning.curve.exponent)
        let scaled = min(1.0, curved * min(max(tuning.sensitivity, 0.2), 2.5))
        let ratio = scaled / mag
        return (x * ratio, y * ratio)
    }

    /// Maps a controller battery fraction (`0...1`) to an intuitive lightbar status color.
    static func batteryColor(level: Float) -> RGBColor {
        switch level {
        case ..<0.20: return .red
        case ..<0.50: return .amber
        default: return .green
        }
    }

    /// Keycodes on US macOS keyboards: Q = 12, H = 4, Tab = 48.
    static let keyCodeQ: UInt16 = 12
    static let keyCodeH: UInt16 = 4
    static let keyCodeTab: UInt16 = 48

    /// Returns true if Exit Guard should swallow this keyboard event.
    static func shouldBlockShortcut(
        keyCode: UInt16,
        hasCommand: Bool,
        hasOption: Bool,
        hasControl: Bool,
        isFullscreen: Bool,
        config: ExitGuardConfig
    ) -> Bool {
        guard config.isEnabled, hasCommand, !hasOption, !hasControl else { return false }
        if config.fullscreenOnly && !isFullscreen { return false }
        switch keyCode {
        case keyCodeQ: return config.blockCmdQ
        case keyCodeH: return config.blockCmdH
        case keyCodeTab: return config.blockCmdTab
        default: return false
        }
    }

    /// Known user-writable macOS game launcher & shader cache folders (never touches saves or installs).
    static func knownGameCachePaths(homePath: String) -> [CacheLocation] {
        let base = homePath.hasSuffix("/") ? String(homePath.dropLast()) : homePath
        return [
            CacheLocation(name: "Steam Shader Cache", path: "\(base)/Library/Application Support/Steam/steamapps/shadercache"),
            CacheLocation(name: "Steam HTML Cache", path: "\(base)/Library/Application Support/Steam/config/htmlcache"),
            CacheLocation(name: "Epic Games Launcher Cache", path: "\(base)/Library/Caches/com.epicgames.EpicGamesLauncher"),
            CacheLocation(name: "CrossOver Shader Cache", path: "\(base)/Library/Caches/com.codeweavers.CrossOver")
        ]
    }

    static func statusSummary(config: Config, connectedCount: Int) -> String {
        guard config.isEnabled else {
            return String(localized: "Controllers, haptics, crosshair, and accidental exit guard")
        }
        var parts: [String] = []
        if connectedCount > 0 {
            parts.append(connectedCount == 1 ? String(localized: "1 controller") : String(localized: "\(connectedCount) controllers"))
        }
        if config.crosshair.isEnabled {
            parts.append(String(localized: "Crosshair"))
        }
        if config.exitGuard.isEnabled {
            parts.append(String(localized: "Exit Guard"))
        }
        if parts.isEmpty {
            return String(localized: "Active · Waiting for controller")
        }
        return parts.joined(separator: " · ")
    }
}
