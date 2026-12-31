import SwiftUI

/// Settings sheet and interactive 24-hour curve preview for Windowless-Room Skylight.
struct SkylightView: View {
    @ObservedObject private var service = SkylightService.shared

    private var activeHour: Double {
        service.previewHour ?? SkylightCore.hourOfDay(for: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: service.currentSample.elevation > 0.1 ? "sun.horizon.fill" : "moon.stars.fill")
                    .font(.title3)
                    .foregroundStyle(service.config.isEnabled ? Color.orange : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Windowless-Room Skylight")
                        .font(.headline)
                    Text(SkylightCore.statusSummary(isEnabled: service.config.isEnabled, sample: service.currentSample))
                        .font(.caption)
                        .foregroundStyle(service.config.isEnabled ? Color.orange : Color.secondary)
                }
                Spacer()
                Toggle("Windowless-Room Skylight", isOn: $service.config.isEnabled)
                    .labelHidden { service.config.isEnabled.toggle() }
                    .toggleStyle(.switch)
                SheetDoneButton()
            }

            // 24-hour solar arc visualization
            SkylightCurveGraph(config: service.config, currentHour: activeHour, sample: service.currentSample)
                .frame(height: 104)

            // Interactive time-of-day preview scrubber
            HStack(spacing: 8) {
                Text("Preview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { activeHour },
                        set: { service.previewHour = $0 }
                    ),
                    in: 0...23.75,
                    step: 0.25
                )
                Text(SkylightCore.formatHour(activeHour))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .trailing)
                if service.previewHour != nil {
                    Button("Now") { service.previewHour = nil }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Morning ramp")
                        .font(.subheadline)
                    Slider(value: $service.config.wakeHour, in: 4.0...11.0, step: 0.5)
                    Text(SkylightCore.formatHour(service.config.wakeHour))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .trailing)
                }
                HStack {
                    Text("Wind-down end")
                        .font(.subheadline)
                    Slider(value: $service.config.windDownHour, in: 17.0...23.5, step: 0.5)
                    Text(SkylightCore.formatHour(service.config.windDownHour))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .trailing)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Follow brightness curve", isOn: $service.config.adjustBrightness)
                if service.config.adjustBrightness {
                    HStack {
                        Text("Peak / Night")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: $service.config.peakBrightness, in: 45...100, step: 5)
                        Text("\(Int(service.config.peakBrightness))%")
                            .font(.caption)
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                        Slider(value: $service.config.nightBrightness, in: 15...65, step: 5)
                        Text("\(Int(service.config.nightBrightness))%")
                            .font(.caption)
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                }

                Toggle("Follow color warmth curve", isOn: $service.config.adjustWarmth)
                if service.config.adjustWarmth {
                    HStack {
                        Text("Night warmth")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: $service.config.nightKelvin, in: 2400...4500, step: 100)
                        Text("\(Int(service.config.nightKelvin)) K")
                            .font(.caption)
                            .monospacedDigit()
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            }

            Text("Gradually shifts brightness and warmth across the day to mimic natural daylight in windowless rooms. Respects Café / Flight Battery Mode caps.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 470)
        .onAppear { service.refreshSample() }
        .onDisappear { service.previewHour = nil }
    }
}

private struct SkylightCurveGraph: View {
    let config: SkylightConfig
    let currentHour: Double
    let sample: SkylightSample

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(0.05))

            GeometryReader { geo in
                let points = SkylightCore.dayCurve(config: config, steps: 48)
                let w = geo.size.width
                let h = geo.size.height
                let padX: CGFloat = 10
                let padTop: CGFloat = 16
                let padBottom: CGFloat = 20
                let plotW = max(1, w - padX * 2)
                let plotH = max(1, h - padTop - padBottom)

                let path = Path { p in
                    for (idx, pt) in points.enumerated() {
                        let x = padX + plotW * CGFloat(pt.hour / 24.0)
                        let y = padTop + plotH * CGFloat(1.0 - pt.elevation)
                        if idx == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }

                let fillPath = Path { p in
                    p.addPath(path)
                    p.addLine(to: CGPoint(x: padX + plotW, y: padTop + plotH))
                    p.addLine(to: CGPoint(x: padX, y: padTop + plotH))
                    p.closeSubpath()
                }

                fillPath.fill(
                    LinearGradient(
                        colors: [Color.orange.opacity(0.32), Color.blue.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                path.stroke(
                    LinearGradient(
                        colors: [.indigo, .orange, .yellow, .orange, .indigo],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )

                let dotX = padX + plotW * CGFloat(currentHour / 24.0)
                let dotY = padTop + plotH * CGFloat(1.0 - sample.elevation)
                Circle()
                    .fill(sample.elevation > 0.1 ? Color.orange : Color.indigo)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                    .position(x: dotX, y: dotY)

                HStack {
                    Text("12 AM")
                    Spacer()
                    Text("6 AM")
                    Spacer()
                    Text("12 PM")
                    Spacer()
                    Text("6 PM")
                    Spacer()
                    Text("12 AM")
                }
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .padding(.horizontal, padX)
                .position(x: w / 2, y: h - 9)
            }
        }
    }
}
