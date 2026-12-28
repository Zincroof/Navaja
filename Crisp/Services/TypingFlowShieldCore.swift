import Foundation

/// Pure configuration and cadence tracker for Typing Flow Shield.
/// Never inspects key codes or characters — only measures keystroke timestamps.
struct TypingFlowShieldConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    /// Sustained keys per second required to enter typing flow (default 3.0 ≈ 36 WPM).
    var keysPerSecondThreshold: Double = 3.0
    /// Sliding window in seconds over which typing speed is measured.
    var windowSeconds: Double = 2.0
    /// Seconds of quiet after the last keystroke before overlays fade back in.
    var cooldownSeconds: Double = 2.5
    /// Opacity applied to shielded overlays while active (0.0 = hidden, up to 0.25 = ghosted).
    var shieldedOpacity: Double = 0.0
    var hideNotch: Bool = true
    var hideFloatingNotes: Bool = true
    var hideCameraMirror: Bool = true
    var pauseAlertsAndBreaks: Bool = true

    var clampedThreshold: Double { min(8.0, max(1.5, keysPerSecondThreshold)) }
    var clampedWindow: Double { min(5.0, max(1.0, windowSeconds)) }
    var clampedCooldown: Double { min(10.0, max(0.8, cooldownSeconds)) }
    var clampedOpacity: Double { min(0.3, max(0.0, shieldedOpacity)) }
}

/// Deterministic sliding-window typing cadence detector.
struct TypingFlowTracker: Sendable {
    private var timestamps: [TimeInterval] = []
    private(set) var isActive = false
    private(set) var lastKeystrokeAt: TimeInterval?

    mutating func reset() {
        timestamps.removeAll()
        isActive = false
        lastKeystrokeAt = nil
    }

    /// Records a keystroke timestamp and returns whether the shield is now active.
    @discardableResult
    mutating func recordKeystroke(at now: TimeInterval, config: TypingFlowShieldConfig) -> Bool {
        let window = config.clampedWindow
        let cutoff = now - window
        timestamps.removeAll { $0 < cutoff }
        timestamps.append(now)
        lastKeystrokeAt = now

        let requiredCount = max(2, Int(ceil(config.clampedThreshold * window)))
        if timestamps.count >= requiredCount {
            isActive = true
        }
        return isActive
    }

    /// Re-evaluates whether the shield should remain active at `now` (after a cooldown check).
    @discardableResult
    mutating func evaluate(at now: TimeInterval, config: TypingFlowShieldConfig) -> Bool {
        let cutoff = now - config.clampedWindow
        timestamps.removeAll { $0 < cutoff }
        guard isActive else { return false }
        guard let last = lastKeystrokeAt else {
            isActive = false
            return false
        }
        if now - last >= config.clampedCooldown {
            isActive = false
        }
        return isActive
    }

    /// Current smoothed keys/sec within the sliding window.
    func keysPerSecond(at now: TimeInterval, config: TypingFlowShieldConfig) -> Double {
        let window = config.clampedWindow
        let cutoff = now - window
        let recent = timestamps.reduce(0) { $0 + ($1 >= cutoff ? 1 : 0) }
        return Double(recent) / window
    }

    static func statusSummary(isEnabled: Bool, isActive: Bool, hasPermission: Bool) -> String {
        guard isEnabled else { return "Off" }
        guard hasPermission else { return "On · Needs Accessibility" }
        return isActive ? "Shield active · Typing in flow" : "Armed · Waiting for fast typing"
    }
}
