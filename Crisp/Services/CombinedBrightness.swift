import Foundation

/// One brightness for several displays, for the panel's combined slider and its fine tuning.
@MainActor
struct CombinedBrightness {
    let displays: [DisplayInfo]
    private var settings: SettingsService { .shared }

    init(displays: [DisplayInfo]) { self.displays = displays }

    /// Externals define the shared scale; unlike the built-in panel, their
    /// current DDC percentage is already the combined control's reference.
    private var referenceDisplays: [DisplayInfo] {
        let externals = displays.filter { !$0.isBuiltin }
        return externals.isEmpty ? displays : externals
    }

    /// nil makes every display take the same percentage (CombinedBrightnessMath's fallback).
    private var referenceMaxNits: Double? {
        guard settings.matchBrightnessByLuminance else { return nil }
        let values = referenceDisplays.compactMap(\.nominalMaxNits)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    var averageBrightness: Double {
        guard !referenceDisplays.isEmpty else { return 50 }
        return referenceDisplays.map { trim(for: $0).undo(combinedControlValue(for: $0)) }
            .reduce(0, +) / Double(referenceDisplays.count)
    }

    /// The combined handle's position for one reference display. A display the
    /// Brightness Control row shows as Software reports luminance through the
    /// gamma square, every other route through its DDC-linear percent.
    private func combinedControlValue(for display: DisplayInfo) -> Double {
        if usesGammaCurve(display) {
            return CombinedBrightnessMath.forcedSoftwareControlValue(
                brightness: display.brightness,
                displayMaxNits: display.nominalMaxNits,
                referenceMaxNits: referenceMaxNits)
        }
        return CombinedBrightnessMath.controlValue(
            brightness: display.brightness,
            maxBrightness: display.maxBrightness,
            displayMaxNits: display.nominalMaxNits,
            referenceMaxNits: referenceMaxNits)
    }

    /// A display the Brightness Control row shows as Software, while the combined slider
    /// matches by luminance: with matching off every display takes the same percentage (#298).
    private func usesGammaCurve(_ display: DisplayInfo) -> Bool {
        settings.matchBrightnessByLuminance
            && BrightnessService.shared.brightnessControlRow(for: display).shown == .software
    }

    private func targetBrightness(_ combined: Double, for display: DisplayInfo) -> Double {
        guard !display.isBuiltin else {
            return CombinedBrightnessMath.targetBrightness(
                combined: combined,
                maxBrightness: display.maxBrightness,
                displayMaxNits: nil,
                referenceMaxNits: nil)
        }
        if usesGammaCurve(display) {
            return CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: combined,
                maxBrightness: display.maxBrightness,
                displayMaxNits: display.nominalMaxNits,
                referenceMaxNits: referenceMaxNits)
        }
        return CombinedBrightnessMath.targetBrightness(
            combined: combined,
            maxBrightness: display.maxBrightness,
            displayMaxNits: display.nominalMaxNits,
            referenceMaxNits: referenceMaxNits)
    }

    private func builtinLinearTarget(_ combined: Double, for display: DisplayInfo) -> Double? {
        guard display.isBuiltin,
              BrightnessService.supportsLinearBrightness,
              let referenceMaxNits,
              let builtinMaxNits = display.nominalMaxNits else { return nil }
        return CombinedBrightnessMath.builtinLinearTarget(
            combined: combined,
            referenceMaxNits: referenceMaxNits,
            builtinMaxNits: builtinMaxNits,
            adjustment: settings.combinedBuiltinBrightnessFactor)
    }

    private func trim(for display: DisplayInfo) -> CombinedTrim { settings.combinedTrims[display.displayUUID] ?? CombinedTrim() }

    func setSmooth(_ combined: Double, for display: DisplayInfo) {
        let combined = trim(for: display).apply(combined)
        if let linear = builtinLinearTarget(combined, for: display) {
            BrightnessService.shared.setBuiltinLinearBrightnessSmooth(linear, for: display)
        } else {
            BrightnessService.shared.setBrightnessSmooth(
                targetBrightness(combined, for: display), for: display)
        }
    }

    func setImmediate(_ combined: Double, for display: DisplayInfo) async {
        let combined = trim(for: display).apply(combined)
        if let linear = builtinLinearTarget(combined, for: display) {
            await BrightnessService.shared.setBuiltinLinearBrightness(linear, for: display)
        } else {
            let target = targetBrightness(combined, for: display)
            display.brightness = target
            await BrightnessService.shared.setBrightness(target, for: display)
        }
    }
}
