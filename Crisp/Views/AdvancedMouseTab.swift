import SwiftUI

/// Advanced Settings > Mouse.
struct AdvancedMouseTab: View {
    @ObservedObject private var service = MouseService.shared
    /// A mouse's id, or all of them.
    @State private var selection: String?

    private var mouse: MouseService.Mouse? {
        selection == MouseService.allMice ? nil : service.mice.first { $0.id == selection } ?? service.mice.first
    }

    var body: some View {
        Form {
            Section {
                Picker("Settings For", selection: Binding(
                    get: { mouse?.id ?? MouseService.allMice }, set: { selection = $0 }
                )) {
                    ForEach(service.mice) { Text(verbatim: service.name(of: $0)).tag($0.id) }
                    Text("All Mice").tag(MouseService.allMice)
                }
                if let mouse {
                    TextField("Name", text: Binding(
                        get: { service.names[mouse.id] ?? "" }, set: { service.rename(mouse.id, to: $0) }
                    ), prompt: Text(verbatim: mouse.name))
                } else if service.mice.isEmpty {
                    Text("Connect a mouse to set it up by itself.").foregroundStyle(.secondary)
                }
            }
            if let mouse {
                if mouse.id.hasPrefix("\(LogitechHIDPP.vendorID):") { LogitechMouseSection(mouse: mouse) }
                if service.canSetSpeed {
                    Section("Pointer") {
                        MousePointerRows(settings: Binding(
                            get: { service.settings(for: mouse.id) }, set: { service.set($0, for: mouse.id) }))
                        if service.lastWriteFailed {
                            Text("The last change did not work.").foregroundStyle(.orange)
                        }
                    }
                }
            }
            scrolling
            Section("Buttons") {
                picker("Middle Button", .middle)
                picker("Back Side Button", .back)
                picker("Forward Side Button", .forward)
                caption("To swap left and right, use Secondary Click in System Settings > Mouse.")
            }
            if !service.isTrusted {
                Section {
                    CenteredRow(title: "Accessibility Is Off", detail: Text("Needed for scrolling and buttons")) {
                        Button("Open System Settings") { BrightnessKeyService.openSettings() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .frame(maxWidth: .infinity)
        .onAppear { service.refresh() }
    }

    @ViewBuilder private var scrolling: some View {
        let id = mouse?.id ?? MouseService.allMice
        let settings = Binding(get: { service.scroll(for: id) }, set: { service.setScroll($0, for: id) })
        Section {
            if mouse != nil {
                Toggle("Same as All Mice", isOn: Binding(
                    get: { !service.hasOwnScroll(id) }, set: { service.setScroll($0 ? nil : service.scroll(for: id), for: id) }))
            }
            if mouse == nil || service.hasOwnScroll(id) {
                CenteredToggle(title: "Reverse Direction", detail: Text("Changes the mouse wheel only, not the trackpad"),
                               isOn: settings.reversed)
                CenteredToggle(title: "Smooth Scrolling", detail: Text("Scrolls smoothly instead of in steps"), isOn: settings.smooth)
                if settings.wrappedValue.smooth {
                    LabeledContent("Glide") {
                        Slider(value: settings.glide, in: 0...1) { Text("Glide") } minimumValueLabel: {
                            Text("Short").font(.caption).foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Text("Long").font(.caption).foregroundStyle(.secondary)
                        }
                        .labelsHidden()
                    }
                    LabeledContent("Distance") {
                        HStack(spacing: 8) {
                            Slider(value: settings.distance, in: ScrollSettings.distanceRange).accessibilityLabel("Distance")
                            Text(verbatim: String(format: "%.1f×", settings.wrappedValue.distance)).monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                        }
                    }
                }
            }
        } header: {
            Text("Scrolling")
        }
    }

    /// The buttons of all mice, or what the selected one does differently.
    @ViewBuilder private func picker(_ title: LocalizedStringKey, _ button: MouseButton) -> some View {
        if let mouse {
            Picker(title, selection: Binding(
                get: { service.ownAction(for: button, of: mouse.id) }, set: { service.setOwn($0, for: button, of: mouse.id) }
            )) {
                Text("Same as All Mice").tag(MouseButtonAction?.none)
                Divider()
                ForEach(MouseButtonAction.allCases, id: \.self) { Text(Self.name($0)).tag(MouseButtonAction?.some($0)) }
            }
        } else {
            Picker(title, selection: Binding(
                get: { service.action(for: button) }, set: { service.set($0, for: button) }
            )) {
                ForEach(MouseButtonAction.allCases, id: \.self) { Text(Self.name($0)).tag($0) }
            }
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private static func name(_ action: MouseButtonAction) -> LocalizedStringKey {
        switch action {
        case .standard: "Standard"
        case .back: "Back"
        case .forward: "Forward"
        case .middleClick: "Middle Click"
        case .missionControl: "Mission Control"
        case .appWindows: "Application Windows"
        case .showDesktop: "Show Desktop"
        case .copy: "Copy"
        case .paste: "Paste"
        case .playPause: "Play/Pause"
        case .brighter: "Brightness Up"
        case .dimmer: "Brightness Down"
        case .nothing: "Do Nothing"
        }
    }
}

private struct MousePointerRows: View {
    @Binding var settings: MousePointerSettings

    var body: some View {
        LabeledContent("Pointer Speed") {
            HStack(spacing: 8) {
                // Doubling and halving are equally far from the middle.
                Slider(value: Binding(get: { log2(settings.speed) }, set: { settings.speed = pow(2, $0) }), in: -2...2)
                    .accessibilityLabel("Pointer Speed")
                Text(verbatim: String(format: "%.2f×", settings.speed)).monospacedDigit()
                Button("Reset") { settings.speed = 1 }.disabled(settings.speed == 1)
            }
        }
        CenteredToggle(title: "Turn Off Acceleration",
                       detail: Text("The pointer moves the same distance at any speed"),
                       isOn: $settings.noAcceleration)
        Text("Changes the pointer speed in macOS. The mouse's DPI button still works.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

/// The DPI inside a Logitech mouse, there while one is plugged in.
private struct LogitechMouseSection: View {
    let mouse: MouseService.Mouse
    @ObservedObject private var service = LogitechMouseService.shared

    var body: some View {
        if service.isConnected {
            Section {
                CenteredToggle(title: "Control Its DPI", detail: Text("Changes the DPI of the mouse sensor itself"),
                               isOn: $service.isEnabled)
                if service.isEnabled, !service.hasAccess {
                    CenteredRow(title: "Input Monitoring Is Off", detail: Text("Needed to change the mouse's DPI")) {
                        Button("Open System Settings") { ExternalKeyboardLightService.openSettings() }
                    }
                } else if service.isEnabled, let range = service.range {
                    LabeledContent("DPI") {
                        HStack(spacing: 8) {
                            Slider(value: Binding(get: { range.position(service.dpi) }, set: { service.set(range.dpi(at: $0)) }))
                                .accessibilityLabel("DPI")
                            TextField("DPI", value: Binding(get: { service.dpi }, set: { service.set($0) }), format: .number)
                                .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
                            Stepper("DPI", value: Binding(get: { service.dpi }, set: { service.set($0) }),
                                    in: range.lowest...range.highest, step: range.step).labelsHidden()
                        }
                    }
                    if let battery = service.battery {
                        LabeledContent("Battery") { Text(verbatim: "\(battery)%").monospacedDigit() }
                    }
                    if service.lastSendFailed {
                        Text("The mouse did not answer. Move it to wake it, then try again.").foregroundStyle(.orange)
                    }
                } else if service.isEnabled {
                    Text("Looking for the mouse. Move it to wake it.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Sensor")
            } footer: {
                Text("The DPI button still works. Quitting Navaja brings the old DPI back.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
