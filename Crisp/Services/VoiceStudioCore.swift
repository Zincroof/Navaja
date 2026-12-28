import Foundation

/// Pure Foundation DSP models, presets, noise-gate math, and EQ curves for
/// Voice Studio (Customizable Voice Isolation + Real-Time On-Device Voice Changer).
enum VoiceStudioCore {
    enum VoicePreset: String, Codable, CaseIterable, Identifiable, Sendable {
        case natural, deep, chipmunk, robot, radio, cave, whisper
        var id: String { rawValue }

        var label: String {
            switch self {
            case .natural: return String(localized: "Natural (Clean)")
            case .deep: return String(localized: "Deep")
            case .chipmunk: return String(localized: "Chipmunk")
            case .robot: return String(localized: "Robot")
            case .radio: return String(localized: "Walkie-Talkie Radio")
            case .cave: return String(localized: "Echo Cave")
            case .whisper: return String(localized: "Airy Whisper")
            }
        }

        var symbol: String {
            switch self {
            case .natural: return "waveform"
            case .deep: return "speaker.wave.3.fill"
            case .chipmunk: return "hare.fill"
            case .robot: return "cpu"
            case .radio: return "antenna.radiowaves.left.and.right"
            case .cave: return "mountain.2.fill"
            case .whisper: return "wind"
            }
        }
    }

    struct PresetParams: Equatable, Sendable {
        var pitchCents: Float       // -1200...1200
        var reverbWet: Float        // 0...80
        var distortionWet: Float    // 0...60
        var lowCutHz: Float         // 60...400
        var highCutHz: Float        // 2500...16000
        var presenceGainDB: Float   // -6...10
    }

    struct Config: Codable, Equatable, Sendable {
        var voiceIsolationEnabled: Bool = true
        var appleVoiceProcessing: Bool = true
        /// Noise gate threshold in dBFS (-65 to -15).
        var noiseGateThresholdDB: Float = -42
        /// How strongly background noise below the gate is attenuated (0 = off, 1 = full mute).
        var isolationStrength: Float = 0.85
        /// High-pass filter frequency in Hz to cut desk rumble / AC hum (60...240 Hz).
        var lowCutHz: Float = 100
        /// Vocal clarity boost around 2.8 kHz (-6...+10 dB).
        var presenceGainDB: Float = 2.5
        /// Air/de-ess shelf around 8.5 kHz (-8...+6 dB).
        var airGainDB: Float = 0.0

        var preset: VoicePreset = .natural
        var pitchCents: Float = 0
        var reverbWet: Float = 0
        var distortionWet: Float = 0
        var outputGain: Float = 1.0
        var targetOutputUID: String? = nil
    }

    static func params(for preset: VoicePreset) -> PresetParams {
        switch preset {
        case .natural:
            return PresetParams(pitchCents: 0, reverbWet: 0, distortionWet: 0, lowCutHz: 100, highCutHz: 16000, presenceGainDB: 2.0)
        case .deep:
            return PresetParams(pitchCents: -450, reverbWet: 6, distortionWet: 0, lowCutHz: 70, highCutHz: 12000, presenceGainDB: 1.5)
        case .chipmunk:
            return PresetParams(pitchCents: 720, reverbWet: 0, distortionWet: 0, lowCutHz: 140, highCutHz: 16000, presenceGainDB: 3.0)
        case .robot:
            return PresetParams(pitchCents: -80, reverbWet: 14, distortionWet: 36, lowCutHz: 180, highCutHz: 6000, presenceGainDB: 5.0)
        case .radio:
            return PresetParams(pitchCents: 0, reverbWet: 0, distortionWet: 22, lowCutHz: 340, highCutHz: 3200, presenceGainDB: 6.0)
        case .cave:
            return PresetParams(pitchCents: -160, reverbWet: 48, distortionWet: 0, lowCutHz: 90, highCutHz: 11000, presenceGainDB: 1.0)
        case .whisper:
            return PresetParams(pitchCents: 180, reverbWet: 20, distortionWet: 0, lowCutHz: 220, highCutHz: 14000, presenceGainDB: 4.5)
        }
    }

    static func clampedPitch(_ cents: Float) -> Float {
        min(max(cents, -1200), 1200)
    }

    static func clampedThresholdDB(_ db: Float) -> Float {
        min(max(db, -65), -15)
    }

    static func clampedStrength(_ s: Float) -> Float {
        min(max(s, 0), 1)
    }

    /// Computes RMS level in dBFS for a buffer of Float samples (floored at -80 dBFS).
    static func rmsDB(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return -80 }
        var sumSq: Float = 0
        for s in samples { sumSq += s * s }
        let rms = sqrt(sumSq / Float(samples.count))
        guard rms > 1e-4 else { return -80 }
        return max(-80, 20 * log10(rms))
    }

    /// Computes target gate gain (`0...1`) given current RMS dBFS, threshold, and isolation strength.
    /// Includes a smooth 6 dB knee below threshold so speech tails fade naturally.
    static func gateTargetGain(
        levelDB: Float,
        thresholdDB: Float,
        strength: Float,
        enabled: Bool
    ) -> Float {
        guard enabled else { return 1.0 }
        let s = clampedStrength(strength)
        guard s > 0 else { return 1.0 }
        let thresh = clampedThresholdDB(thresholdDB)
        if levelDB >= thresh { return 1.0 }
        let floorGain = 1.0 - s
        let knee: Float = 6.0
        let below = thresh - levelDB
        if below >= knee { return floorGain }
        let t = 1.0 - (below / knee)
        return floorGain + (1.0 - floorGain) * t
    }

    /// Normalizes dBFS (-65...0) into 0...1 for UI level meters.
    static func meterFraction(for db: Float) -> Double {
        let clamped = min(max(Double(db), -65.0), 0.0)
        return (clamped + 65.0) / 65.0
    }

    static func statusSummary(isRunning: Bool, config: Config) -> String {
        guard isRunning else {
            return String(localized: "Customizable voice isolation and real-time on-device voice changer")
        }
        var parts: [String] = [String(localized: "Live")]
        if config.voiceIsolationEnabled {
            parts.append(String(localized: "Isolation \(Int((config.isolationStrength * 100).rounded()))%"))
        }
        if config.preset != .natural || abs(config.pitchCents) > 10 {
            parts.append(config.preset.label)
        }
        return parts.joined(separator: " · ")
    }
}
