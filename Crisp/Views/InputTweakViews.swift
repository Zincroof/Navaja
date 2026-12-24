import SwiftUI

/// Super Key and the double letter fix in Settings > Keyboard.
struct KeyTweakSections: View {
    @ObservedObject private var modules = ModuleStore.shared
    @ObservedObject private var service = KeyTweaksService.shared

    var body: some View {
        if modules.isEnabled("super-key") || service.superKey != .off {
            Section("Super Key") {
                Picker(selection: $service.superKey) {
                    Text("Off").tag(KeyTweaksService.Source.off)
                    Divider()
                    Text("Caps Lock").tag(KeyTweaksService.Source.capsLock)
                    Text("Right ⌘").tag(KeyTweaksService.Source.rightCommand)
                    Text("Right ⌥").tag(KeyTweaksService.Source.rightOption)
                    Text("Right ⌃").tag(KeyTweaksService.Source.rightControl)
                } label: {
                    Text("Key")
                    Text("Hold one key instead of several. Use it for shortcuts no other app has.")
                }
                .foundTool("super-key")
                if service.superKey != .off {
                    Picker("Works As", selection: $service.includesShift) {
                        Text(verbatim: "⌃⌥⇧⌘").tag(true)
                        Text(verbatim: "⌃⌥⌘").tag(false)
                    }
                    Picker("When Pressed Alone", selection: $service.alone) {
                        Text("Do Nothing").tag(KeyTweaksService.Alone.nothing)
                        Text("Escape").tag(KeyTweaksService.Alone.escape)
                        Text("Caps Lock").tag(KeyTweaksService.Alone.capsLock)
                    }
                    if service.isCapsLockTaken {
                        Text("Another app already changes Caps Lock. Turn that off first, or choose another key.").foregroundStyle(.orange)
                    }
                    AccessNote(isNeeded: service.needsAccess)
                }
            }
        }
        if modules.isEnabled("key-filter") || service.filtersRepeats {
            Section("Double Letters") {
                CenteredToggle(title: "Ignore Double Letters", detail: Text("For a worn keyboard that types a letter twice"),
                               isOn: $service.filtersRepeats)
                    .foundTool("key-filter")
                if service.filtersRepeats {
                    LabeledContent {
                        Stepper(value: $service.limit, in: KeyTweaksCore.RepeatFilter.range, step: 5) {
                            Text("\(service.limit) ms").monospacedDigit()
                        }
                    } label: {
                        Text("Ignore Within")
                        Text("Raise it if letters still double. Lower it if real double letters go missing.")
                    }
                    if service.stopped > 0 { LabeledContent("Ignored Since Navaja Opened") { Text("\(service.stopped)").monospacedDigit() } }
                    AccessNote(isNeeded: service.needsAccess)
                }
            }
        }
    }
}

/// Focus Follows Mouse in Settings > Mouse.
struct FocusFollowsSection: View {
    @ObservedObject private var modules = ModuleStore.shared
    @ObservedObject private var service = FocusFollowsService.shared

    var body: some View {
        if modules.isEnabled("focus-follows-mouse") || service.isEnabled {
            Section("Windows") {
                CenteredToggle(title: "Focus Follows Mouse", detail: Text("Point at a window to bring it forward, without a click"),
                               isOn: $service.isEnabled)
                    .foundTool("focus-follows-mouse")
                if service.isEnabled {
                    LabeledContent("Delay") {
                        HStack(spacing: 8) {
                            Slider(value: $service.delay, in: FocusFollowsService.delays).accessibilityLabel("Delay")
                            Text(verbatim: String(format: "%.1f s", service.delay)).monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    AppList(title: "Skip These Apps", apps: $service.skippedApps)
                    AccessNote(isNeeded: service.needsAccess)
                }
            }
        }
    }
}

/// One button's action, with the keys or drags it needs below. `mouse` is a mouse or an app, nil for all mice.
struct MouseButtonRows: View {
    let title: LocalizedStringKey
    let button: MouseButton
    let mouse: String?
    @ObservedObject private var service = MouseService.shared

    private var home: String { mouse ?? MouseService.allMice }
    private var action: MouseButtonAction? { mouse.map { service.ownAction(for: button, of: $0) } ?? service.action(for: button) }

    var body: some View {
        if let mouse {
            Picker(title, selection: Binding(
                get: { service.ownAction(for: button, of: mouse) }, set: { service.setOwn($0, for: button, of: mouse) }
            )) {
                Text(MouseHome.bundleID(of: mouse) == nil ? "Same as All Mice" : "Same as Other Apps").tag(MouseButtonAction?.none)
                Divider()
                ForEach(MouseButtonAction.allCases, id: \.self) { Text($0.title).tag(MouseButtonAction?.some($0)) }
            }
        } else {
            Picker(title, selection: Binding(
                get: { service.action(for: button) }, set: { service.set($0, for: button) }
            )) {
                ForEach(MouseButtonAction.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        if action == .shortcut { recorder("Keys to Press", .click) }
        if action == .gestures {
            drag("Click", .click)
            drag("Drag Up", .up)
            drag("Drag Down", .down)
            drag("Drag Left", .left)
            drag("Drag Right", .right)
        }
    }

    @ViewBuilder private func drag(_ title: LocalizedStringKey, _ slot: MouseButtonSlot) -> some View {
        let choices = MouseButtonAction.allCases.filter {
            $0 != .gestures && (slot == .click || ($0 != .standard && $0 != .middleClick))
        }
        Picker(title, selection: Binding(
            get: { service.extra(for: button, of: home).drags[slot] ?? .nothing },
            set: { new in change { $0.drags[slot] = new } }
        )) {
            ForEach(choices, id: \.self) { Text($0.title).tag($0) }
        }
        .padding(.leading, 16)
        if service.extra(for: button, of: home).drags[slot] == .shortcut { recorder("Keys to Press", slot).padding(.leading, 16) }
    }

    private func recorder(_ label: LocalizedStringKey, _ slot: MouseButtonSlot) -> some View {
        ShortcutRecorderRow(label: label, shortcut: Binding(
            get: { service.extra(for: button, of: home).shortcuts[slot] },
            set: { new in change { $0.shortcuts[slot] = new } }
        ), stopsOnPanelClose: false, anyKey: true)
        .padding(.horizontal, -12)
    }

    private func change(_ edit: (inout MouseButtonExtra) -> Void) {
        var extra = service.extra(for: button, of: home)
        edit(&extra)
        service.setExtra(extra, for: button, of: home)
    }
}

/// Adds a button by pressing it, since every mouse numbers them its own way.
struct AddMouseButtonRow: View {
    @ObservedObject private var service = MouseService.shared
    @State private var monitor: Any?
    @State private var isUsual = false

    var body: some View {
        CenteredRow(title: "More Buttons",
                    detail: monitor == nil ? Text("For a mouse with more than two side buttons")
                        : isUsual ? Text("That button is already in the list. Press another one.") : Text("Press the button on your mouse")) {
            HStack(spacing: 8) {
                if monitor == nil, !service.moreButtons.isEmpty {
                    Menu("Remove") {
                        ForEach(service.moreButtons, id: \.self) { button in
                            Button("Button \(button.rawValue + 1)") { service.forget(button) }
                        }
                    }
                    .fixedSize()
                }
                Button(monitor == nil ? "Add Button…" : "Cancel") { monitor == nil ? start() : stop() }
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        isUsual = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { event in
            let button = MouseButton(rawValue: event.buttonNumber)
            if MouseButton.usual.contains(button) || MouseService.shared.moreButtons.contains(button) {
                isUsual = true
            } else {
                MouseService.shared.offer(button)
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private extension MouseButtonAction {
    var title: LocalizedStringKey {
        switch self {
        case .standard: "Standard"
        case .back: "Back"
        case .forward: "Forward"
        case .middleClick: "Middle Click"
        case .missionControl: "Mission Control"
        case .appWindows: "Application Windows"
        case .showDesktop: "Show Desktop"
        case .spaceLeft: "Space on the Left"
        case .spaceRight: "Space on the Right"
        case .copy: "Copy"
        case .paste: "Paste"
        case .playPause: "Play/Pause"
        case .brighter: "Brightness Up"
        case .dimmer: "Brightness Down"
        case .radialMenu: "Radial Menu"
        case .shortcut: "Keyboard Shortcut…"
        case .gestures: "Hold and Drag…"
        case .nothing: "Do Nothing"
        }
    }
}
