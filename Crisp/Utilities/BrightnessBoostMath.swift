// Crisp/Utilities/BrightnessBoostMath.swift
import Foundation

/// Pure mapping logic for the Extra Brightness (EDR upscaling) feature.
/// Kept free of AppKit so scripts/check-boost-math.swift can compile it standalone.
enum BrightnessBoostMath {
    /// currentEDR at or below this means the panel has not ramped EDR yet.
    static let hdrReadyThreshold = 1.05
    /// Applied instead of the target factor while not HDR-ready: slightly
    /// above 1.0 content is itself what prompts macOS to ramp EDR headroom.
    static let pendingHDRBrightnessFactor = 1.12

    /// UI slider ceiling for a display, from its potential EDR headroom.
    /// Headroom at or below 1.05 is noise. Capped at 200% so the exponential
    /// mapping below spends the boost region perceptually evenly. See
    /// docs/brightness-notes.md (BrightnessBoostMath).
    static func sliderMax(potentialHeadroom: Double) -> Double {
        guard potentialHeadroom > 1.05 else { return 100 }
        return (100 * min(potentialHeadroom, 2.0)).rounded()
    }

    /// Sustained fullscreen XDR ceiling (~1000 nits over 500–600 nit SDR).
    /// Apple's `currentEDR` reports small-window peak headroom (up to 4x–5x when
    /// ramping or dimmed); multiplying a fullscreen desktop above ~2x hits ABL
    /// on whites while lifting dark grays into a washed-out milky veil.
    static let maxFullscreenEDRFactor = 2.0
    static let minCalibrationFactor = 1.2
    static let maxCalibrationFactor = 3.0

    static func clampedCalibrationFactor(_ value: Double) -> Double {
        min(max(value, minCalibrationFactor), maxCalibrationFactor)
    }

    /// Externals go higher than the built-in: their ceiling starts at externalBoostCeilingLuminance.
    static func calibrationRange(isBuiltin: Bool) -> ClosedRange<Double> {
        minCalibrationFactor...(isBuiltin ? maxCalibrationFactor : externalBoostCeilingLuminance)
    }

    static func defaultCeiling(isBuiltin: Bool) -> Double {
        isBuiltin ? maxFullscreenEDRFactor : externalBoostCeilingLuminance
    }

    /// Overlay multiplier while calibrating: the asked-for factor, held to what the panel gives now.
    static func previewFactor(requested: Double, currentEDR: Double) -> Double {
        guard currentEDR > hdrReadyThreshold else { return pendingHDRBrightnessFactor }
        return min(clampedCalibrationFactor(requested), currentEDR)
    }

    /// Eases the factor on screen (`start`) to 1 along the ideal curve, so turning off never jumps.
    static func collapseFactor(start: Double, ideal: Double, idealStart: Double) -> Double {
        guard idealStart > 1 else { return 1.0 }
        return 1 + (start - 1) * min(max((ideal - 1) / (idealStart - 1), 0), 1)
    }

    /// Overlay multiplier for brightness above 100: maps exponentially onto
    /// 1.0...min(currentEDR, calibratedCeiling), since perceived luminance
    /// is roughly logarithmic. Below hdrReadyThreshold, uses the pending nudge
    /// instead of clipping before EDR ramps.
    static func overlayFactor(
        brightness: Double,
        sliderMax: Double,
        currentEDR: Double,
        potentialHeadroom: Double,
        maxFactor: Double = maxFullscreenEDRFactor
    ) -> Double {
        guard brightness > 100, sliderMax > 100 else { return 1.0 }
        guard potentialHeadroom > hdrReadyThreshold else { return 1.0 }
        guard currentEDR > hdrReadyThreshold else { return pendingHDRBrightnessFactor }
        let ceiling = min(currentEDR, clampedCalibrationFactor(maxFactor))
        let t = min(1.0, (brightness - 100) / (sliderMax - 100))
        return pow(ceiling, t)
    }

    // ponytail: one fixed ceiling and gamma for all externals; make them
    // per-display (EDID maxFALL / measured gamma) if one constant fits some
    // panel badly.
    /// Gamma-table top for EXTERNAL HDR monitors: scales the display transfer
    /// table instead of the EDR overlay, since third-party headroom reporting
    /// isn't trustworthy. Linear luminance (4.0 = two stops); too high washes
    /// out. See docs/brightness-notes.md (BrightnessBoostMath).
    static let externalBoostCeilingLuminance = 4.0
    static let externalDisplayGamma = 2.2

    /// Exponential over the boost region like overlayFactor, but against the
    /// calibrated luminance ceiling, never live headroom. Returns the
    /// encoded-domain table scale (k^2.2 relation, see docs/brightness-notes.md).
    static func externalBoostFactor(
        brightness: Double, sliderMax: Double, ceiling: Double = externalBoostCeilingLuminance
    ) -> Double {
        guard brightness > 100, sliderMax > 100 else { return 1.0 }
        let t = min(1.0, (brightness - 100) / (sliderMax - 100))
        return pow(externalTableScale(ceiling), t)
    }

    /// The table scale that gives a linear luminance factor.
    static func externalTableScale(_ luminance: Double) -> Double {
        let range = calibrationRange(isBuiltin: false)
        return pow(min(max(luminance, range.lowerBound), range.upperBound), 1.0 / externalDisplayGamma)
    }
}
