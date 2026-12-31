import SwiftUI

struct AudioRouterView: View {
    @ObservedObject private var service = AudioRouterService.shared
    @Environment(\.dismiss) private var dismiss

    private var showDualBTWarning: Bool {
        AudioRouterCore.hasDualBluetoothRoutes(routes: service.config.routes, devices: service.outputDevices)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Output per App")
                        .font(.title3.weight(.semibold))
                    Text("Send each app to its own speakers or headphones.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh") { service.refresh() }
                    .controlSize(.small)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            Form {
                Toggle(
                    "Play Alerts on the MacBook Speakers",
                    isOn: Binding(
                        get: { service.config.alertsToBuiltIn },
                        set: { service.setAlertsToBuiltIn($0) }
                    )
                )
                Toggle(
                    "Switch Output When a Headset Connects",
                    isOn: Binding(
                        get: { service.config.autoSwitchOnHeadsetConnect },
                        set: { service.setAutoSwitchOnHeadsetConnect($0) }
                    )
                )
                Toggle(
                    "Switch Output When Monitor Speakers Connect",
                    isOn: Binding(
                        get: { service.config.autoSwitchOnMonitorConnect },
                        set: { service.setAutoSwitchOnMonitorConnect($0) }
                    )
                )
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            if showDualBTWarning {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.badge.exclamationmark")
                        .foregroundStyle(.orange)
                    Text("Two Bluetooth headphones are in use. The sound may get worse.")
                        .font(.caption)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if !service.isProcessTapSupported {
                Text("Output per app needs macOS 14.2 or later. Alerts on the MacBook speakers work on this version.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Running Apps (\(service.runningApps.count))")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if !service.config.routes.isEmpty {
                        Button("Reset All") { service.resetAll() }
                            .font(.caption)
                    }
                }

                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(service.runningApps) { app in
                            appRow(app)
                        }
                    }
                }
                .frame(maxHeight: 270)
            }

            if let status = service.lastStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("macOS asks for System Audio Recording the first time. Browser tabs can't be set one by one.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 540)
        .onAppear {
            service.refresh()
        }
    }

    private func appRow(_ app: AudioRouterService.RunningAppItem) -> some View {
        let route = service.config.routes.first { $0.bundleID == app.bundleID }
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "app")
                        .frame(width: 20, height: 20)
                }
                Text(app.name)
                    .font(.callout)
                    .lineLimit(1)
                Spacer()
                Picker("", selection: Binding(
                    get: { route?.targetDeviceUID ?? "" },
                    set: { newUID in
                        service.setRoute(for: app, targetDeviceUID: newUID.isEmpty ? nil : newUID)
                    }
                )) {
                    Text("System Default").tag("")
                    ForEach(service.outputDevices) { dev in
                        Text(dev.name).tag(dev.uid)
                    }
                }
                .labelsHidden()
                .frame(width: 210)
            }

            if let route {
                let targetConnected = service.outputDevices.contains { $0.uid == route.targetDeviceUID }
                if !targetConnected {
                    Text("Selected output is not connected — waiting to reconnect.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 28)
                }

                HStack(spacing: 8) {
                    Button {
                        service.toggleMute(bundleID: app.bundleID)
                    } label: {
                        Image(systemName: route.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(route.isMuted ? .red : .secondary)
                    }
                    .accessibilityLabel(route.isMuted ? "Unmute" : "Mute")
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(route.volume) },
                            set: { service.updateVolume(bundleID: app.bundleID, volume: Float($0)) }
                        ),
                        in: 0...1
                    )
                    Text("\(Int((route.volume * 100).rounded()))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)

                    Toggle(
                        "Mono",
                        isOn: Binding(
                            get: { route.isMono },
                            set: { _ in service.toggleMono(bundleID: app.bundleID) }
                        )
                    )
                    .toggleStyle(.button)
                    .controlSize(.mini)
                }
                .padding(.leading, 28)

                HStack(spacing: 6) {
                    Text("L")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(route.balance) },
                            set: { service.updateBalance(bundleID: app.bundleID, balance: Float($0)) }
                        ),
                        in: -1...1
                    )
                    .controlSize(.mini)
                    Text("R")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if abs(route.balance) > 0.02 {
                        Button("Center") {
                            service.updateBalance(bundleID: app.bundleID, balance: 0)
                        }
                        .font(.caption2)
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.leading, 28)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(route != nil ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
