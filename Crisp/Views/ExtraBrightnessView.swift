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
    /// Guards the onChange handler while we set isOn programmatically
    /// (initial sync, revert on failure), so those writes do not re-trigger
    /// the service.
    @State private var isProgrammaticChange = false
    @State private var showingCalibration = false
    @State private var enableAfterCalibration = false

    var body: some View {
        if BrightnessBoostService.shared.isEligible(display) {
            Group {
                SettingSwitchRow(inForm: inForm, icon: "sun.max.fill", color: .yellow,
                                 label: "Extra Brightness", isOn: $isOn)
                if inForm {
                    CenteredRow(
                        title: "Boost Calibration",
                        detail: Text(calibrationSummary)
                    ) {
                        Button("Calibrate…") {
                            enableAfterCalibration = false
                            showingCalibration = true
                        }
                    }
                }
            }
            .onChange(of: isOn) { _, newValue in
                guard !isProgrammaticChange else { return }
                if newValue, inForm, !BrightnessBoostService.shared.hasCalibrated(for: display) {
                    // Guide first-time users through calibration before engaging boost.
                    enableAfterCalibration = true
                    showingCalibration = true
                    return
                }
                Task { @MainActor in
                    let ok = await BrightnessBoostService.shared.setEnabled(newValue, for: display)
                    if !ok {
                        // Quiet revert, per the spec: no dialogs.
                        isProgrammaticChange = true
                        isOn = false
                        isProgrammaticChange = false
                    }
                }
            }
            .sheet(isPresented: $showingCalibration) {
                BoostCalibrationSheet(
                    display: display,
                    enablingBoost: enableAfterCalibration
                ) { saved in
                    if enableAfterCalibration {
                        if saved {
                            Task { @MainActor in
                                let ok = await BrightnessBoostService.shared.setEnabled(true, for: display)
                                if !ok {
                                    isProgrammaticChange = true
                                    isOn = false
                                    isProgrammaticChange = false
                                }
                            }
                        } else {
                            isProgrammaticChange = true
                            isOn = false
                            isProgrammaticChange = false
                        }
                    }
                }
            }
            .onAppear {
                isProgrammaticChange = true
                isOn = BrightnessBoostService.shared.isEnabled(for: display)
                isProgrammaticChange = false
            }
            // The service can silently disable boost (BrightnessBoostService.headroomLossPolls).
            // Re-read on every panel open so the toggle doesn't go stale.
            .onReceive(NotificationCenter.default.publisher(for: .crispPanelDidOpen)) { _ in
                isProgrammaticChange = true
                isOn = BrightnessBoostService.shared.isEnabled(for: display)
                isProgrammaticChange = false
            }
            // Catches the same auto-disable while the panel stays open, once
            // maxBrightness collapses back to 100.
            .onChange(of: display.maxBrightness) { _, newValue in
                guard isOn, newValue <= 100.5, !BrightnessBoostService.shared.isEnabled(for: display) else { return }
                isProgrammaticChange = true
                isOn = false
                isProgrammaticChange = false
            }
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
                    in: BrightnessBoostMath.minCalibrationFactor...BrightnessBoostMath.maxCalibrationFactor,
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
                Button("Reset (2.0×)") {
                    factor = BrightnessBoostMath.maxFullscreenEDRFactor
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
