import SwiftUI

/// Settings sheet for the Keyboard "ON AIR" Light.
struct OnAirLightView: View {
    @ObservedObject private var service = OnAirLightService.shared
    @ObservedObject private var keyboard = ExternalKeyboardLightService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(service.isOnAir ? Color.red : Color.secondary.opacity(0.35))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keyboard \"ON AIR\" Light")
                        .font(.headline)
                    Text(OnAirLightCore.statusSummary(
                        isEnabled: service.config.isEnabled,
                        isOnAir: service.isOnAir,
                        isKeyboardConnected: keyboard.isConnected,
                        hasInputMonitoring: keyboard.hasAccess
                    ))
                    .font(.caption)
                    .foregroundStyle(service.isOnAir ? .red : .secondary)
                }
                Spacer()
                Toggle("Keyboard \"ON AIR\" Light", isOn: $service.config.isEnabled)
                    .labelHidden { service.config.isEnabled.toggle() }
                    .toggleStyle(.switch)
                SheetDoneButton()
            }

            Divider()

            if !keyboard.isConnected {
                Label("Connect a supported Logitech RGB keyboard to use the ON AIR indicator.", systemImage: "keyboard")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if !keyboard.hasAccess {
                HStack(spacing: 8) {
                    Label("Input Monitoring is needed to send lighting commands to the keyboard.", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Allow…") { ExternalKeyboardLightService.openSettings() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .foregroundStyle(.secondary)
                    Text(verbatim: keyboard.name ?? String(localized: "Logitech Keyboard"))
                        .font(.subheadline)
                    Spacer()
                    Button(service.isTesting ? "Testing…" : "Test Light") {
                        service.triggerTestPulse()
                    }
                    .disabled(service.isTesting || keyboard.effects.isEmpty)
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("ON AIR Color")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach(OnAirLightConfig.presets, id: \.name) { preset in
                        let selected = service.config.color == preset.color
                        Button {
                            service.config.color = preset.color
                        } label: {
                            Circle()
                                .fill(Color(
                                    red: Double(preset.color.red) / 255,
                                    green: Double(preset.color.green) / 255,
                                    blue: Double(preset.color.blue) / 255
                                ))
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.primary, lineWidth: selected ? 2.5 : 0)
                                        .padding(-3)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(preset.name)
                        .accessibilityLabel(Text(verbatim: preset.name))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            HStack {
                Text("Brightness")
                    .font(.subheadline)
                Slider(value: $service.config.level, in: 0.15...1.0)
                Text("\(Int((service.config.level * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }

            Toggle("Gentle breathing pulse while on air", isOn: $service.config.breathe)
            Toggle("Turn off ON AIR light when microphone is muted", isOn: $service.config.onlyWhenUnmuted)

            Text("Watches macOS's microphone-in-use flag without recording audio or requesting Microphone permission. Restores your normal keyboard lighting as soon as the mic closes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 440)
    }
}
