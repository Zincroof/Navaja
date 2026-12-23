import SwiftUI

/// Advanced Settings > Mouse.
struct AdvancedMouseTab: View {
    @ObservedObject private var service = MouseService.shared
    /// A mouse's id, all of them, or an app.
    @State private var selection: String?

    private var mouse: MouseService.Mouse? {
        selection == MouseService.allMice || app != nil ? nil : service.mice.first { $0.id == selection } ?? service.mice.first
    }
    private var app: String? { selection.flatMap(MouseHome.bundleID).flatMap { service.apps.contains($0) ? $0 : nil } }
    private var home: String { app.map(MouseHome.app) ?? mouse?.id ?? MouseService.allMice }

    /// Nil while the settings are those of all mice.
    private var ownHome: String? { home == MouseService.allMice ? nil : home }

    var body: some View {
        Form {
            Section {
                Picker("Settings For", selection: Binding(
                    get: { home }, set: { selection = $0 }
                )) {
                    ForEach(service.mice) { Text(verbatim: service.name(of: $0)).tag($0.id) }
                    Text("All Mice").tag(MouseService.allMice)
                    if !service.apps.isEmpty {
                        Divider()
                        ForEach(service.apps, id: \.self) { Text(verbatim: AppName.of($0)).tag(MouseHome.app($0)) }
                    }
                }
                CenteredRow(title: "Settings for One App", detail: Text("Scroll or use the buttons differently in an app")) {
                    HStack(spacing: 8) {
                        if let app {
                            Button("Remove \(AppName.of(app))") {
                                service.remove(app: app)
                                selection = nil
                            }
                        }
                        AppMenu(title: Text("Add App")) {
                            service.add(app: $0)
                            selection = MouseHome.app($0)
                        }
                        .fixedSize()
                    }
                }
                if app != nil {
                    caption("Scrolling follows the app under the pointer. Buttons follow the app in front.")
                } else if let mouse {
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
                MouseButtonRows(title: "Middle Button", button: .middle, mouse: ownHome)
                MouseButtonRows(title: "Back Side Button", button: .back, mouse: ownHome)
                MouseButtonRows(title: "Forward Side Button", button: .forward, mouse: ownHome)
                ForEach(service.moreButtons, id: \.self) { button in
                    MouseButtonRows(title: "Button \(button.rawValue + 1)", button: button, mouse: ownHome)
                }
                if app == nil {
                    AddMouseButtonRow()
                    caption("To swap left and right, use Secondary Click in System Settings > Mouse.")
                }
            }
            FocusFollowsSection()
            ToolSection(page: .mouse)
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
        let id = home
        let settings = Binding(get: { service.scroll(for: id) }, set: { service.setScroll($0, for: id) })
        Section {
            if ownHome != nil {
                Toggle(app == nil ? "Same as All Mice" : "Same as Other Apps", isOn: Binding(
                    get: { !service.hasOwnScroll(id) }, set: { service.setScroll($0 ? nil : service.scroll(for: id), for: id) }))
            }
            if ownHome == nil || service.hasOwnScroll(id) {
                CenteredToggle(title: "Reverse Direction", detail: Text("Changes the mouse wheel only, not the trackpad"),
                               isOn: settings.reversed)
                CenteredToggle(title: "Even Scrolling", detail: Text("Each wheel step scrolls the same distance, at any speed"), isOn: settings.even)
                if settings.wrappedValue.even {
                    LabeledContent("Lines per Step") {
                        Stepper(value: settings.lines, in: ScrollSettings.linesRange) {
                            Text("\(settings.wrappedValue.lines)").monospacedDigit()
                        }
                    }
                }
                Picker(selection: settings.sidewaysKey) {
                    Text("Off").tag(ScrollSettings.SidewaysKey.none)
                    Text(verbatim: "⌃").tag(ScrollSettings.SidewaysKey.control)
                    Text(verbatim: "⌥").tag(ScrollSettings.SidewaysKey.option)
                    Text(verbatim: "⌘").tag(ScrollSettings.SidewaysKey.command)
                } label: {
                    Text("Scroll Sideways While Holding")
                    Text("⇧ already does this in most apps")
                }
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
                    if !settings.wrappedValue.even {
                        LabeledContent("Distance") {
                            HStack(spacing: 8) {
                                Slider(value: settings.distance, in: ScrollSettings.distanceRange).accessibilityLabel("Distance")
                                Text(verbatim: String(format: "%.1f×", settings.wrappedValue.distance)).monospacedDigit()
                                    .frame(width: 40, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        } header: {
            Text("Scrolling")
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
