import SwiftUI

/// Settings sheet for Typing Flow Shield.
struct TypingFlowShieldView: View {
    @ObservedObject private var service = TypingFlowShieldService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: service.isShieldActive ? "shield.lefthalf.filled" : "keyboard")
                    .font(.title3)
                    .foregroundStyle(service.isShieldActive ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Typing Flow Shield")
                        .font(.headline)
                    Text(TypingFlowTracker.statusSummary(
                        isEnabled: service.config.isEnabled,
                        isActive: service.isShieldActive,
                        hasPermission: service.hasPermission
                    ))
                    .font(.caption)
                    .foregroundStyle(service.isShieldActive ? Color.accentColor : Color.secondary)
                }
                Spacer()
                Toggle("Typing Flow Shield", isOn: $service.config.isEnabled)
                    .labelHidden { service.config.isEnabled.toggle() }
                    .toggleStyle(.switch)
                SheetDoneButton()
            }

            if !service.hasPermission {
                HStack(spacing: 8) {
                    Label("Accessibility permission is needed to measure typing speed.", systemImage: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Allow…") { TypingFlowShieldService.openAccessibilitySettings() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else if let status = service.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("What to shield while typing fast")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Fade Notch overlay", isOn: $service.config.hideNotch)
                Toggle("Fade Floating Notes", isOn: $service.config.hideFloatingNotes)
                Toggle("Fade Camera Mirror", isOn: $service.config.hideCameraMirror)
                Toggle("Defer gentle break pulses & system alert toasts", isOn: $service.config.pauseAlertsAndBreaks)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Trigger speed")
                        .font(.subheadline)
                    Slider(value: $service.config.keysPerSecondThreshold, in: 1.5...8.0, step: 0.5)
                    Text("\(service.config.keysPerSecondThreshold, specifier: "%.1f") keys/s")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 68, alignment: .trailing)
                }

                HStack {
                    Text("Restore delay")
                        .font(.subheadline)
                    Slider(value: $service.config.cooldownSeconds, in: 1.0...6.0, step: 0.5)
                    Text("\(service.config.cooldownSeconds, specifier: "%.1f") s")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 68, alignment: .trailing)
                }

                HStack {
                    Text("Shield opacity")
                        .font(.subheadline)
                    Slider(value: $service.config.shieldedOpacity, in: 0.0...0.25, step: 0.05)
                    Text(service.config.shieldedOpacity <= 0.001 ? "Hidden" : "\(Int((service.config.shieldedOpacity * 100).rounded()))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 68, alignment: .trailing)
                }
            }

            Text("Only measures keystroke timing — never reads, stores, or inspects which keys you press.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 450)
        .onAppear { service.refreshPermission() }
    }
}
