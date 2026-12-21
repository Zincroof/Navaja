import SwiftUI

struct TypeSwapView: View {
    @ObservedObject private var service = TypeSwapService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TypeSwap")
                        .font(.title3.weight(.semibold))
                    Text("Alt-Tab directly between your active text boxes — keep typing without clicking.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
            }

            if !service.hasAccessibility {
                HStack(spacing: 10) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(.orange)
                    Text("Accessibility permission is needed to detect and refocus text boxes.")
                        .font(.caption)
                    Spacer()
                    Button("Grant…") { service.requestAccessibility() }
                }
                .padding(10)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Form {
                Toggle("Enable TypeSwap", isOn: $service.isEnabled)

                ShortcutRecorderRow(
                    label: "Shortcut (press any combo)",
                    shortcut: customShortcutBinding,
                    stopsOnPanelClose: false
                )

                Picker("Or quick preset", selection: presetBinding) {
                    ForEach(TypeSwapCore.HotkeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }

                Toggle("Include Terminal apps", isOn: $service.config.includeTerminals)
                Toggle("Show floating HUD pill while cycling", isOn: $service.config.showHUD)

                Stepper(
                    "Remember up to \(service.config.clampedMaxSlots) input spaces",
                    value: $service.config.maxSlots,
                    in: 2...16
                )
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            if let msg = service.statusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Tracked Input Spaces (\(service.slots.count))")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if !service.slots.isEmpty {
                        Button("Clear") { service.clearHistory() }
                            .font(.caption)
                    }
                }

                if service.slots.isEmpty {
                    Text(service.isEnabled
                         ? "Click inside a text box in Notes, your browser, WhatsApp, or another app to add it here."
                         : "Enable TypeSwap to start tracking active input spaces.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(service.slots) { slot in
                                HStack(spacing: 8) {
                                    Image(systemName: slot.isTerminal ? "terminal" : "text.cursor")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(TypeSwapCore.displayLabel(for: slot))
                                            .font(.callout)
                                            .lineLimit(1)
                                        Text(slot.role)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Jump") { service.jump(to: slot) }
                                        .controlSize(.small)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                    .frame(maxHeight: 150)
                }
            }

            Text("RAM-only. Never reads or stores what you type. Password fields are always skipped. When off, nothing runs.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 480)
        .onAppear {
            service.refreshAccessibility()
        }
    }

    private var customShortcutBinding: Binding<KeyboardShortcut?> {
        Binding(
            get: {
                guard let code = service.config.customKeyCode,
                      let mods = service.config.customCarbonModifiers,
                      let label = service.config.customKeyLabel else { return nil }
                return KeyboardShortcut(keyCode: code, carbonModifiers: mods, keyLabel: label)
            },
            set: { newValue in
                if let newValue {
                    service.config.customKeyCode = newValue.keyCode
                    service.config.customCarbonModifiers = newValue.carbonModifiers
                    service.config.customKeyLabel = newValue.keyLabel
                    service.config.customKeyDisplay = newValue.display
                } else {
                    service.config.customKeyCode = nil
                    service.config.customCarbonModifiers = nil
                    service.config.customKeyLabel = nil
                    service.config.customKeyDisplay = nil
                }
            }
        )
    }

    private var presetBinding: Binding<TypeSwapCore.HotkeyPreset> {
        Binding(
            get: { service.config.shortcut },
            set: { preset in
                service.config.shortcut = preset
                // Picking a quick preset clears any custom recorded override.
                service.config.customKeyCode = nil
                service.config.customCarbonModifiers = nil
                service.config.customKeyLabel = nil
                service.config.customKeyDisplay = nil
            }
        )
    }
}
