import SwiftUI

/// A Logitech keyboard's brightness and colour in the panel, once it is turned on and plugged in.
struct ExternalKeyboardBlock: View {
    @ObservedObject private var service = ExternalKeyboardLightService.shared
    @AppStorage("navaja.externalKeyboard.dismissedPrompt") private var dismissedPrompt = false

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
                SectionDivider()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: service.name ?? "Logitech Keyboard")
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(service.level <= 0.001 ? "Off" : "\(Int((service.level * 100).rounded()))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .monospacedDigit()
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
                    HStack(spacing: 0) {
                        ForEach(Self.presets.indices, id: \.self) { index in
                            swatch(Self.presets[index].name, Self.presets[index].color)
                            if index < Self.presets.count - 1 {
                                Spacer(minLength: 4)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .opacity(service.effect.usesColor ? 1 : 0.35)
                    .disabled(!service.effect.usesColor)
                    .allowsHitTesting(service.effect.usesColor)
                    KeyboardEffectControls(keepSpeedRowMounted: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                } else {
                    Button("Allow Input Monitoring…") { ExternalKeyboardLightService.openSettings() }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if service.isConnected && service.isEnabled && !service.hasAccess {
            VStack(alignment: .leading, spacing: 0) {
                SectionDivider()
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Needs Input Monitoring")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Button("Allow…") { ExternalKeyboardLightService.openSettings() }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if service.isConnected && !service.isEnabled && !dismissedPrompt {
            VStack(alignment: .leading, spacing: 0) {
                SectionDivider()
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(verbatim: service.name ?? "Logitech keyboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 6)
                    Button("Enable") {
                        service.isEnabled = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button {
                        dismissedPrompt = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func swatch(_ name: LocalizedStringKey, _ color: LogitechLighting.Color) -> some View {
        Button { service.color = color } label: {
            Circle()
                .fill(color == .white ? Color.white : color.swiftUI)
                .overlay(Circle().strokeBorder(.primary.opacity(service.color == color ? 0.9 : 0.25),
                                               lineWidth: service.color == color ? 2 : 1))
                .frame(width: 16, height: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(service.color == color ? .isSelected : [])
    }
}

/// The effect, and its speed while it is one that moves.
struct KeyboardEffectControls: View {
    @ObservedObject private var service = ExternalKeyboardLightService.shared
    var keepSpeedRowMounted: Bool = false

    private static let allEffects: [(effect: LogitechLighting.Effect, title: LocalizedStringKey)] = [
        (.steady, "Steady"),
        (.breathing, "Breathing"),
        (.cycle, "Cycle"),
        (.wave, "Wave")
    ]

    private var availableEffects: [(effect: LogitechLighting.Effect, title: LocalizedStringKey)] {
        Self.allEffects.filter { service.effects.contains($0.effect) }
    }

    private var hasMovingEffect: Bool {
        service.effects.contains(where: { $0 != .steady })
    }

    var body: some View {
        VStack(spacing: 6) {
            if !availableEffects.isEmpty {
                HStack(spacing: 2) {
                    ForEach(availableEffects, id: \.effect) { item in
                        let isSelected = service.effect == item.effect
                        Button {
                            service.effect = item.effect
                        } label: {
                            Text(item.title)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .allowsTightening(true)
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isSelected ? Color.accentColor : Color.clear)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
                .frame(maxWidth: .infinity)
            }
            if keepSpeedRowMounted ? hasMovingEffect : service.effect != .steady {
                let speedActive = service.effect != .steady
                HStack(spacing: 8) {
                    Image(systemName: "tortoise.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    Slider(value: $service.speed, in: 0...1)
                        .controlSize(.small)
                        .accessibilityLabel("Effect speed")
                    Image(systemName: "hare.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                        .accessibilityHidden(true)
                }
                .opacity(speedActive ? 1 : 0.35)
                .disabled(!speedActive)
                .allowsHitTesting(speedActive)
            }
        }
        .frame(maxWidth: .infinity)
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
