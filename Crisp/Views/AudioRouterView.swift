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
                    Text("Per-App Audio Output")
                        .font(.title3.weight(.semibold))
                    Text("Send different apps to different headphones/speakers at the same time — no virtual driver.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh") { service.refresh() }
                    .controlSize(.small)
                Button("Done") { dismiss() }
            }

            Form {
                Toggle(
                    "Route Alerts & Notifications to MacBook Speakers",
                    isOn: Binding(
                        get: { service.config.alertsToBuiltIn },
                        set: { service.setAlertsToBuiltIn($0) }
                    )
                )
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            if showDualBTWarning {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.badge.exclamationmark")
                        .foregroundStyle(.orange)
                    Text("Two apps are routed to different Bluetooth headphones. Works best on Apple Silicon; older Macs may dip in audio quality.")
                        .font(.caption)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if !service.isProcessTapSupported {
                Text("Per-app routing requires macOS 14.2 or later. Alerts → MacBook Speakers works on macOS 14.0+.")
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

            Text("Uses Apple's public CoreAudio Process Tap API (macOS 14.2+). First time you route an app, macOS asks once for System Audio Recording. Routes apply per app (not per tab inside the same browser). Nothing runs when cleared.")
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
                HStack(spacing: 8) {
                    Button {
                        service.toggleMute(bundleID: app.bundleID)
                    } label: {
                        Image(systemName: route.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundStyle(route.isMuted ? .red : .secondary)
                    }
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
