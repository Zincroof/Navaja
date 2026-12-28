import Foundation

/// Pure configuration and decision logic for the Keyboard "ON AIR" Light.
/// Keeps mic-open keyboard override rules 100% testable without IOKit or CoreAudio.
struct OnAirLightConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    var color: LogitechLighting.Color = .init(red: 255, green: 0, blue: 0)
    var level: Double = 1.0
    var breathe: Bool = false
    /// When true, a muted microphone will not light the keyboard as ON AIR.
    var onlyWhenUnmuted: Bool = true

    static let presets: [(name: String, color: LogitechLighting.Color)] = [
        ("Red", .init(red: 255, green: 0, blue: 0)),
        ("Amber", .init(red: 255, green: 90, blue: 0)),
        ("Magenta", .init(red: 255, green: 0, blue: 120)),
        ("Cyan", .init(red: 0, green: 200, blue: 255)),
        ("Green", .init(red: 0, green: 255, blue: 60))
    ]
}

struct OnAirLightOverride: Equatable, Sendable {
    let effect: LogitechLighting.Effect
    let color: LogitechLighting.Color
    let level: Double
    let speed: Double
}

enum OnAirLightCore {
    static let breathingSpeed: Double = 0.45

    /// Computes the keyboard lighting override for the current microphone state.
    /// Returns `nil` when the keyboard should show its normal lighting.
    static func resolveOverride(
        config: OnAirLightConfig,
        isMicInUse: Bool,
        isMicMuted: Bool,
        isTesting: Bool,
        supportedEffects: [LogitechLighting.Effect]
    ) -> OnAirLightOverride? {
        let shouldShow = isTesting || (config.isEnabled && isMicInUse && (!config.onlyWhenUnmuted || !isMicMuted))
        guard shouldShow else { return nil }
        let clampedLevel = min(1.0, max(0.15, config.level))
        let effect: LogitechLighting.Effect = (config.breathe && supportedEffects.contains(.breathing)) ? .breathing : .steady
        return OnAirLightOverride(effect: effect, color: config.color, level: clampedLevel, speed: breathingSpeed)
    }

    static func statusSummary(
        isEnabled: Bool,
        isOnAir: Bool,
        isKeyboardConnected: Bool,
        hasInputMonitoring: Bool
    ) -> String {
        guard isEnabled else { return "Off" }
        if !isKeyboardConnected { return "On · Connect a Logitech keyboard" }
        if !hasInputMonitoring { return "On · Needs Input Monitoring" }
        return isOnAir ? "ON AIR · Microphone live" : "Armed · Waiting for mic"
    }
}
