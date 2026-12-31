import SwiftUI

struct VoiceStudioView: View {
    @ObservedObject private var service = VoiceStudioService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Voice Isolation & Voice Changer")
                        .font(.title3.weight(.semibold))
                    Text("On-device noise gate, vocal EQ, and real-time voice presets with zero cloud upload.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(service.isRunning ? "Stop" : "Start Live") {
                    service.toggleEngine()
                }
                .buttonStyle(.borderedProminent)
                .tint(service.isRunning ? .red : .accentColor)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            // Live level meter & gate indicator
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(
                        service.isRunning ? (service.isGateOpen ? "Voice Open" : "Gate Closed (Quiet)") : "Engine Off",
                        systemImage: service.isRunning ? (service.isGateOpen ? "mic.fill" : "mic.badge.xmark") : "mic.slash"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(service.isRunning ? (service.isGateOpen ? .green : .secondary) : .secondary)
                    Spacer()
                    Text(service.isRunning ? "\(Int(service.inputLevelDB.rounded())) dBFS" : "—")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                GeometryReader { geo in
                    let levelFrac = VoiceStudioCore.meterFraction(for: service.inputLevelDB)
                    let threshFrac = VoiceStudioCore.meterFraction(for: service.config.noiseGateThresholdDB)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(service.isGateOpen ? Color.green : Color.orange.opacity(0.6))
                            .frame(width: max(0, geo.size.width * CGFloat(levelFrac)))
                            .animation(.linear(duration: 0.06), value: levelFrac)
                        // Threshold marker
                        Rectangle()
                            .fill(Color.primary)
                            .frame(width: 2, height: 10)
                            .offset(x: geo.size.width * CGFloat(threshFrac) - 1)
                    }
                }
                .frame(height: 8)
            }
            .padding(10)
            .background(Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Section 1: Customizable Voice Isolation
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Customizable Voice Isolation")
                            .font(.subheadline.weight(.medium))
                        Toggle("Enable Noise Gate & Vocal EQ", isOn: $service.config.voiceIsolationEnabled)
                        Toggle("Apple Hardware Voice Processing (takes effect on Start)", isOn: $service.config.appleVoiceProcessing)
                            .disabled(service.isRunning)

                        sliderRow(
                            "Gate Threshold",
                            value: Binding(get: { Double(service.config.noiseGateThresholdDB) }, set: { service.config.noiseGateThresholdDB = Float($0) }),
                            range: -65...(-15),
                            readout: "\(Int(service.config.noiseGateThresholdDB.rounded())) dB"
                        )
                        sliderRow(
                            "Isolation Strength",
                            value: Binding(get: { Double(service.config.isolationStrength) }, set: { service.config.isolationStrength = Float($0) }),
                            range: 0...1,
                            readout: "\(Int((service.config.isolationStrength * 100).rounded()))%"
                        )
                        sliderRow(
                            "Rumble Cut (HPF)",
                            value: Binding(get: { Double(service.config.lowCutHz) }, set: { service.config.lowCutHz = Float($0) }),
                            range: 60...240,
                            readout: "\(Int(service.config.lowCutHz.rounded())) Hz"
                        )
                        sliderRow(
                            "Vocal Presence",
                            value: Binding(get: { Double(service.config.presenceGainDB) }, set: { service.config.presenceGainDB = Float($0) }),
                            range: -6...10,
                            readout: String(format: "%+.1f dB", service.config.presenceGainDB)
                        )
                    }

                    Divider()

                    // Section 2: Real-Time Voice Changer Presets
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Real-Time Voice Changer")
                            .font(.subheadline.weight(.medium))

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6)], spacing: 6) {
                            ForEach(VoiceStudioCore.VoicePreset.allCases) { preset in
                                let selected = service.config.preset == preset
                                Button {
                                    service.applyPreset(preset)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: preset.symbol)
                                            .font(.caption)
                                        Text(preset.label)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 8)
                                    .background(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        sliderRow(
                            "Pitch Shift",
                            value: Binding(get: { Double(service.config.pitchCents) }, set: { service.config.pitchCents = Float($0) }),
                            range: -1200...1200,
                            readout: String(format: "%+.1f st", service.config.pitchCents / 100.0)
                        )
                        sliderRow(
                            "Reverb Space",
                            value: Binding(get: { Double(service.config.reverbWet) }, set: { service.config.reverbWet = Float($0) }),
                            range: 0...80,
                            readout: "\(Int(service.config.reverbWet.rounded()))%"
                        )
                        sliderRow(
                            "Grit / Radio",
                            value: Binding(get: { Double(service.config.distortionWet) }, set: { service.config.distortionWet = Float($0) }),
                            range: 0...60,
                            readout: "\(Int(service.config.distortionWet.rounded()))%"
                        )
                    }

                    Divider()

                    // Section 3: Output Routing
                    HStack {
                        Text("Monitor / Route Output")
                            .font(.caption)
                            .frame(width: 140, alignment: .leading)
                        Picker("", selection: Binding(
                            get: { service.config.targetOutputUID ?? "" },
                            set: { service.config.targetOutputUID = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("System Default (Use Headphones)").tag("")
                            ForEach(service.outputDevices) { dev in
                                Text(dev.name).tag(dev.uid)
                            }
                        }
                        .labelsHidden()
                        .disabled(service.isRunning)
                    }

                    Text("Tip: Select a virtual loopback device like BlackHole 2ch as Output to feed Zoom, Discord, or OBS, or wear headphones to monitor live without feedback.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxHeight: 330)

            if let status = service.lastStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 580)
        .onAppear {
            service.refreshDevices()
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, readout: String) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .frame(width: 120, alignment: .leading)
            Slider(value: value, in: range)
            Text(readout)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
        }
    }
}
