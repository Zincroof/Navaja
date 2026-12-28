import ApplicationServices
import SwiftUI

struct GamerPackView: View {
    @ObservedObject private var service = GamerPackService.shared
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case controllers = "Controllers"
        case crosshair = "Crosshair"
        case guardMode = "Exit Guard"
        case caches = "Game Caches"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .controllers

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Gamer & Controller Pack")
                        .font(.title3.weight(.semibold))
                    Text("Controllers, DualSense haptics & triggers, click-through crosshair, and accidental exit guard.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Enabled", isOn: $service.config.isEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                Button("Done") { dismiss() }
            }

            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            Group {
                switch tab {
                case .controllers: controllersTab
                case .crosshair: crosshairTab
                case .guardMode: exitGuardTab
                case .caches: cachesTab
                }
            }
            .disabled(!service.config.isEnabled && tab != .caches)
            .opacity(!service.config.isEnabled && tab != .caches ? 0.55 : 1.0)

            if let status = service.lastStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 600)
        .onAppear {
            if service.config.isEnabled {
                service.refreshControllers()
            }
        }
    }

    private var controllersTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Connected Controllers (\(service.controllers.count))")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Button("Refresh") { service.refreshControllers() }
                        .controlSize(.small)
                }

                if service.controllers.isEmpty {
                    Text("Pair a PlayStation DualSense, Xbox, or Switch controller via Bluetooth or USB.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    ForEach(service.controllers) { gc in
                        HStack(spacing: 10) {
                            Image(systemName: "gamecontroller.fill")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(gc.vendor).font(.callout.weight(.medium))
                                Text(gc.isDualSense ? "DualSense · Adaptive Triggers + Lightbar" : gc.name)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let level = gc.batteryLevel {
                                Label("\(Int((level * 100).rounded()))%", systemImage: gc.isCharging ? "battery.100.bolt" : "battery.75")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(level < 0.2 ? .orange : .secondary)
                            }
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

                Divider()

                // Haptics & DualSense
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("Mute Rumble / Vibration", isOn: $service.config.rumbleDisabled)
                        Spacer()
                        Button("Test Haptics") { service.testHaptics() }
                            .controlSize(.small)
                            .disabled(service.config.rumbleDisabled)
                    }

                    HStack {
                        Text("Rumble Intensity")
                            .font(.caption)
                            .frame(width: 110, alignment: .leading)
                        Slider(value: $service.config.rumbleIntensity, in: 0.1...1.0)
                            .disabled(service.config.rumbleDisabled)
                        Text("\(Int((service.config.rumbleIntensity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 38, alignment: .trailing)
                    }

                    HStack {
                        Text("Lightbar")
                            .font(.caption)
                            .frame(width: 110, alignment: .leading)
                        Picker("", selection: $service.config.lightbarMode) {
                            ForEach(GamerPackCore.LightbarMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)

                        if service.config.lightbarMode == .customColor {
                            HStack(spacing: 6) {
                                colorDot(.cyan, "Cyan")
                                colorDot(.purple, "Purple")
                                colorDot(.green, "Green")
                                colorDot(.amber, "Amber")
                                colorDot(.red, "Red")
                            }
                        }
                    }

                    HStack {
                        Text("DualSense Triggers")
                            .font(.caption)
                            .frame(width: 110, alignment: .leading)
                        Picker("", selection: $service.config.triggerPreset) {
                            ForEach(GamerPackCore.TriggerPreset.allCases) { preset in
                                Text(preset.label).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                    }
                }

                Divider()

                // Stick Tuning & Couch Media
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Stick Deadzone (Drift Fix)")
                            .font(.caption)
                            .frame(width: 155, alignment: .leading)
                        Slider(value: $service.config.leftStick.deadzone, in: 0.0...0.35)
                        Text("\(Int((service.config.leftStick.deadzone * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 36, alignment: .trailing)
                    }

                    HStack {
                        Text("Response Curve")
                            .font(.caption)
                            .frame(width: 155, alignment: .leading)
                        Picker("", selection: $service.config.leftStick.curve) {
                            ForEach(GamerPackCore.CurveKind.allCases) { curve in
                                Text(curve.label).tag(curve)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }

                    Toggle("Low-Battery Whisper (< 15%)", isOn: $service.config.lowBatteryWhisper)
                    Toggle("Couch Media Mode (A: Play/Pause · L1/R1 & D-Pad: Volume)", isOn: $service.config.couchMediaMode)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(maxHeight: 330)
    }

    private func colorDot(_ rgb: GamerPackCore.RGBColor, _ label: String) -> some View {
        Button {
            service.config.lightbarColor = rgb
        } label: {
            Circle()
                .fill(Color(red: rgb.r, green: rgb.g, blue: rgb.b))
                .frame(width: 16, height: 16)
                .overlay(
                    Circle().stroke(service.config.lightbarColor == rgb ? Color.white : Color.clear, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var crosshairTab: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Show Click-Through Crosshair Overlay", isOn: $service.config.crosshair.isEnabled)

                HStack {
                    Text("Style").font(.caption).frame(width: 70, alignment: .leading)
                    Picker("", selection: $service.config.crosshair.style) {
                        ForEach(GamerPackCore.CrosshairStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .labelsHidden()
                }

                sliderRow("Size", value: $service.config.crosshair.size, range: 8...40)
                sliderRow("Thickness", value: $service.config.crosshair.thickness, range: 1...4)
                sliderRow("Gap", value: $service.config.crosshair.gap, range: 1...10)
                sliderRow("Opacity", value: $service.config.crosshair.opacity, range: 0.2...1.0)

                HStack(spacing: 8) {
                    Text("Color").font(.caption).frame(width: 70, alignment: .leading)
                    ForEach([
                        ("Green", GamerPackCore.RGBColor.green),
                        ("Cyan", GamerPackCore.RGBColor.cyan),
                        ("Red", GamerPackCore.RGBColor.red),
                        ("Amber", GamerPackCore.RGBColor.amber)
                    ], id: \.0) { name, rgb in
                        Button {
                            service.config.crosshair.color = rgb
                        } label: {
                            Circle()
                                .fill(Color(red: rgb.r, green: rgb.g, blue: rgb.b))
                                .frame(width: 18, height: 18)
                                .overlay(Circle().stroke(service.config.crosshair.color == rgb ? Color.white : Color.clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(name)
                    }
                }
            }

            VStack(spacing: 6) {
                Text("Preview").font(.caption).foregroundStyle(.secondary)
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.82))
                    CrosshairCanvasView(config: service.config.crosshair)
                }
                .frame(width: 120, height: 120)
            }
        }
        .padding(.vertical, 6)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).font(.caption).frame(width: 70, alignment: .leading)
            Slider(value: value, in: range)
        }
    }

    private var exitGuardTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Enable Accidental Exit Guard", isOn: $service.config.exitGuard.isEnabled)
            Group {
                Toggle("Block ⌘Q (Quit)", isOn: $service.config.exitGuard.blockCmdQ)
                Toggle("Block ⌘H (Hide)", isOn: $service.config.exitGuard.blockCmdH)
                Toggle("Block ⌘Tab (App Switcher)", isOn: $service.config.exitGuard.blockCmdTab)
                Toggle("Only while frontmost window is Fullscreen", isOn: $service.config.exitGuard.fullscreenOnly)
            }
            .padding(.leading, 18)
            .disabled(!service.config.exitGuard.isEnabled)

            if !AXIsProcessTrusted() {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Exit Guard requires Accessibility permission in System Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 6)
    }

    private var cachesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Shader & Launcher Caches")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button(service.isScanningCaches ? "Scanning…" : "Scan Caches") {
                    service.scanGameCaches()
                }
                .disabled(service.isScanningCaches)
            }

            Text("Scans Steam, Epic Games, and CrossOver shader/launcher caches. Never touches game installs or saves; moves selected caches safely to Trash.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if service.scannedCaches.isEmpty {
                Text("Click Scan Caches to check how much space game caches are using.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(service.scannedCaches) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name).font(.callout.weight(.medium))
                            Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Move to Trash", role: .destructive) {
                            service.trashGameCache(item)
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(.vertical, 6)
    }
}
