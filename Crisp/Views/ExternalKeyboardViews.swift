import SwiftUI

/// A Logitech keyboard's brightness and colour in the panel, once it is turned on and plugged in.
struct ExternalKeyboardBlock: View {
    @ObservedObject private var service = ExternalKeyboardLightService.shared

    private static let presets: [(name: LocalizedStringKey, color: LogitechLighting.Color)] = [
        ("White", .white),
        ("Red", .init(red: 255, green: 0, blue: 0)),
        ("Orange", .init(red: 255, green: 60, blue: 0)),
        ("Green", .init(red: 0, green: 255, blue: 0)),
        ("Cyan", .init(red: 0, green: 200, blue: 170)),
        ("Blue", .init(red: 0, green: 0, blue: 255)),
        ("Purple", .init(red: 160, green: 0, blue: 200))
    ]

    var body: some View {
        if service.isActive {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(verbatim: service.name ?? "Logitech Keyboard").fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    if service.effect.usesColor {
                        ForEach(Self.presets.indices, id: \.self) { index in
                            swatch(Self.presets[index].name, Self.presets[index].color)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                if service.hasAccess {
                    HStack(spacing: 8) {
                        BrightnessStepButton(systemName: "light.min") { service.step(up: false) }
                        Slider(value: $service.level, in: 0...1)
                            .controlSize(SystemLook.isMacOS27OrLater ? .regular : .small)
                            .accessibilityLabel("Keyboard light")
                        BrightnessStepButton(systemName: "light.max") { service.step(up: true) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    KeyboardEffectControls()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                } else {
                    Button("Allow Input Monitoring…") { ExternalKeyboardLightService.openSettings() }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    private func swatch(_ name: LocalizedStringKey, _ color: LogitechLighting.Color) -> some View {
        Button { service.color = color } label: {
            Circle()
                .fill(color == .white ? Color.white : color.swiftUI)
                .overlay(Circle().strokeBorder(.primary.opacity(service.color == color ? 0.9 : 0.2),
                                               lineWidth: service.color == color ? 2 : 1))
                .frame(width: 14, height: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

/// The effect, and its speed while it is one that moves.
struct KeyboardEffectControls: View {
    @ObservedObject private var service = ExternalKeyboardLightService.shared

    var body: some View {
        VStack(spacing: 8) {
            Picker("Effect", selection: $service.effect) {
                if service.effects.contains(.steady) { Text("Steady").tag(LogitechLighting.Effect.steady) }
                if service.effects.contains(.breathing) { Text("Breathing").tag(LogitechLighting.Effect.breathing) }
                if service.effects.contains(.cycle) { Text("Cycle").tag(LogitechLighting.Effect.cycle) }
                if service.effects.contains(.wave) { Text("Wave").tag(LogitechLighting.Effect.wave) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if service.effect != .steady {
                HStack(spacing: 8) {
                    Image(systemName: "tortoise.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                    Slider(value: $service.speed, in: 0...1)
                        .controlSize(.small)
                        .accessibilityLabel("Effect speed")
                    Image(systemName: "hare.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
        }
    }
}

/// Advanced Settings > Keyboard, only with the keyboard connected or the feature on.
struct ExternalKeyboardSettingsSection: View {
    @ObservedObject private var service = ExternalKeyboardLightService.shared

    var body: some View {
        if service.isConnected || service.isEnabled {
            Section {
                CenteredToggle(title: "Control its light",
                               detail: Text("Needs Input Monitoring, because macOS guards the light together with the keys. Your typing is never looked at or kept."),
                               isOn: $service.isEnabled)
                if service.isEnabled {
                    if service.hasAccess, !service.isActive {
                        Text("No Logitech keyboard with lights Navaja can control was found yet. Press a key to wake it, then turn this off and on.")
                            .foregroundStyle(.secondary)
                    } else if service.hasAccess {
                        ColorPicker("Colour", selection: Binding(
                            get: { service.color.swiftUI },
                            set: { service.color = LogitechLighting.Color($0) }), supportsOpacity: false)
                        .disabled(!service.effect.usesColor)
                        KeyboardEffectControls()
                        if service.effect == .wave {
                            Picker("Wave direction", selection: $service.waveDirection) {
                                Text("Left to right").tag(LogitechLighting.WaveDirection.right)
                                Text("Right to left").tag(LogitechLighting.WaveDirection.left)
                                Text("Vertical").tag(LogitechLighting.WaveDirection.vertical)
                                Text("From the centre").tag(LogitechLighting.WaveDirection.outwards)
                                Text("From the edges").tag(LogitechLighting.WaveDirection.inwards)
                            }
                        }
                        if service.lastSendFailed {
                            Text("The keyboard did not accept the last change.").foregroundStyle(.orange)
                        }
                    } else {
                        Button("Open System Settings") { ExternalKeyboardLightService.openSettings() }
                    }
                }
            } header: { Text(verbatim: service.name ?? "Logitech Keyboard") }
        }
    }
}

extension LogitechLighting.Color {
    var swiftUI: Color { Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255) }

    init(_ color: Color) {
        let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .white
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
        self.init(red: byte(rgb.redComponent), green: byte(rgb.greenComponent), blue: byte(rgb.blueComponent))
    }
}
