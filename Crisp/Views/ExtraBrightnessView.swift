import SwiftUI
import AppKit

/// Per-display "Extra Brightness" toggle: unlocks the brightness slider beyond
/// 100% by engaging the EDR upscaling overlay. Rendered only for displays that
/// can actually boost (built-in XDR panels, HDR-capable externals). For an
/// external in SDR mode, enabling also switches the monitor into HDR mode.
struct ExtraBrightnessView: View {
    @ObservedObject var display: DisplayInfo
    /// Plain form switch for Advanced Settings instead of the panel row.
    var inForm = false
    @State private var isOn: Bool = false
    /// Tells onChange that a new value is ours, not a click
    /// (initial sync, revert on failure), so those writes do not re-trigger
    /// the service.
    @State private var programmaticValue: Bool?
    @State private var showingCalibration = false
    @State private var enableAfterCalibration = false

    var body: some View {
        if BrightnessBoostService.shared.isEligible(display) {
            // Modifiers sit on the switch row alone: on a group, each row would get its own copy.
            SettingSwitchRow(inForm: inForm, icon: "sun.max.fill", color: .yellow,
                             label: "Extra Brightness", isOn: $isOn)
                .onChange(of: isOn) { _, newValue in
                    // Runs after setSwitch has returned, so a plain flag would be too late.
                    if programmaticValue == newValue { programmaticValue = nil; return }
                    programmaticValue = nil
                    // Guide first-time users through calibration before engaging boost.
                    // Not for externals, which can only calibrate once boost is on.
                    if newValue, inForm, display.isBuiltin,
                       !BrightnessBoostService.shared.hasCalibrated(for: display) {
                        openCalibration(enabling: true)
                        return
                    }
                    Task { @MainActor in
                        let ok = await BrightnessBoostService.shared.setEnabled(newValue, for: display)
                        // Quiet revert, per the spec: no dialogs.
                        if !ok { setSwitch(false) }
                    }
                }
                .sheet(isPresented: $showingCalibration) {
                    BoostCalibrationSheet(
                        display: display,
                        enablingBoost: enableAfterCalibration
                    ) { saved in
                        guard enableAfterCalibration else { return }
                        guard saved else {
                            setSwitch(false)
                            return
                        }
                        Task { @MainActor in
                            let ok = await BrightnessBoostService.shared.setEnabled(true, for: display)
                            if !ok {
                                BrightnessBoostService.shared.endCalibrationPreview(for: display)
                                setSwitch(false)
                            }
                        }
                    }
                }
                .onAppear {
                    setSwitch(BrightnessBoostService.shared.isEnabled(for: display))
                }
                // The service can silently disable boost (BrightnessBoostService.headroomLossPolls).
                // Re-read on every panel open so the toggle doesn't go stale.
                .onReceive(NotificationCenter.default.publisher(for: .crispPanelDidOpen)) { _ in
                    setSwitch(BrightnessBoostService.shared.isEnabled(for: display))
                }
                // Catches the same auto-disable while the panel stays open, once
                // maxBrightness collapses back to 100.
                .onChange(of: display.maxBrightness) { _, newValue in
                    guard isOn, newValue <= 100.5, !BrightnessBoostService.shared.isEnabled(for: display) else { return }
                    setSwitch(false)
                }
            if inForm {
                CenteredRow(
                    title: "Boost Calibration",
                    detail: Text(calibrationSummary)
                ) {
                    Button("Calibrate…") { openCalibration(enabling: false) }
                        .disabled(!display.isBuiltin && !isOn)
                }
            }
        }
    }

    private func setSwitch(_ on: Bool) {
        guard isOn != on else { return }
        programmaticValue = on
        isOn = on
    }

    /// The preview goes past the normal limit, so the warning comes before the sheet.
    private func openCalibration(enabling: Bool) {
        Task { @MainActor in
            guard BoostNotice.brightness.accept() else {
                if enabling { setSwitch(false) }
                return
            }
            enableAfterCalibration = enabling
            showingCalibration = true
        }
    }

    private var calibrationSummary: String {
        let ceiling = BrightnessBoostService.shared.calibratedCeiling(for: display)
        let label = String(format: "%.2f×", ceiling)
        return BrightnessBoostService.shared.hasCalibrated(for: display)
            ? "Calibrated ceiling: \(label)"
            : "Default ceiling: \(label) · tune so whites don’t clip or wash out"
    }
}

/// Interactive BetterDisplay-style XDR/EDR Boost Calibration sheet.
/// Lets the user dial in their display's exact sustained brightness ceiling while watching
/// near-white clipping and dark-gray shadow swatches live.
private struct BoostCalibrationSheet: View {
    @ObservedObject var display: DisplayInfo
    let enablingBoost: Bool
    let onComplete: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var factor: Double = BrightnessBoostMath.maxFullscreenEDRFactor
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(
                title: "Calibrate Extra Brightness",
                detail: "Raise the slider until \(display.name) is as bright as it goes without 97% white blending into 100% or dark grays turning milky."
            )

            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Highlights — stop before 97% merges into 100%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 0) {
                        swatch(0.90, label: "90%", lightText: false)
                        swatch(0.94, label: "94%", lightText: false)
                        swatch(0.97, label: "97%", lightText: false)
                        swatch(1.00, label: "100%", lightText: false)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.separator, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Shadows — stop if dark grays start looking washed out")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 0) {
                        swatch(0.06, label: "6%", lightText: true)
                        swatch(0.14, label: "14%", lightText: true)
                        swatch(0.24, label: "24%", lightText: true)
                        swatch(0.36, label: "36%", lightText: true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.separator, lineWidth: 1))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Max Boost Ceiling")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(String(format: "%.2f×", factor))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
                Slider(
                    value: $factor,
                    in: BrightnessBoostMath.calibrationRange(isBuiltin: display.isBuiltin),
                    step: 0.05
                )
                .onChange(of: factor) { _, newValue in
                    BrightnessBoostService.shared.previewCalibration(factor: newValue, for: display)
                }
                let liveEDR = BrightnessBoostService.shared.reportedCurrentHeadroom(for: display)
                Text(String(format: "Reported live headroom: %.2f× · Tip: set hardware brightness to 100%% and turn off Night Shift for clearest calibration.", liveEDR))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                Button("Reset (\(String(format: "%.1f", BrightnessBoostMath.defaultCeiling(isBuiltin: display.isBuiltin)))×)") {
                    factor = BrightnessBoostMath.defaultCeiling(isBuiltin: display.isBuiltin)
                    BrightnessBoostService.shared.previewCalibration(factor: factor, for: display)
                }
                Spacer()
                Button("Cancel") {
                    saved = false
                    dismiss()
                }
                Button(enablingBoost ? "Save & Enable Boost" : "Save Calibration") {
                    BrightnessBoostService.shared.setCalibratedCeiling(factor, for: display)
                    saved = true
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 480)
        .onAppear {
            factor = BrightnessBoostService.shared.calibratedCeiling(for: display)
            BrightnessBoostService.shared.previewCalibration(factor: factor, for: display)
        }
        .onDisappear {
            if !saved || !enablingBoost {
                BrightnessBoostService.shared.endCalibrationPreview(for: display)
            }
            onComplete(saved)
        }
        // Closing the Settings window tears the view down without a promised onDisappear.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            guard (note.object as? NSWindow)?.attachedSheet != nil else { return }
            BrightnessBoostService.shared.endCalibrationPreview(for: display)
        }
    }

    private func swatch(_ gray: Double, label: String, lightText: Bool) -> some View {
        ZStack {
            Color(white: gray)
            Text(label)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(lightText ? .white.opacity(0.85) : .black.opacity(0.7))
        }
        .frame(height: 44)
    }
}
