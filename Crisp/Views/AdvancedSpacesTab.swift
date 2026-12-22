import SwiftUI

/// Advanced Settings > Spaces: how several monitors and full-screen apps behave, in plain words.
struct AdvancedSpacesTab: View {
    @ObservedObject private var service = SpacesService.shared

    var body: some View {
        Form {
            Section {
                ForEach(MultiDisplaySetup.allCases, id: \.self) { setup in
                    CenteredRow(title: Self.title(setup), detail: Text(Self.detail(setup))) {
                        if service.setup == setup {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                                .accessibilityLabel("In use")
                        } else {
                            Button("Use") { service.use(setup) }
                        }
                    }
                }
            } header: {
                Text("Recommended Setups")
            } footer: {
                footer("Each one sets the switches below. You can still change them one by one.")
            }

            Section {
                Toggle("Displays Have Separate Spaces", isOn: Binding(
                    get: { service.separateSpaces }, set: { service.setSeparateSpaces($0) }))
                HStack(alignment: .top, spacing: 16) {
                    SpacesExplainer(separate: true, selected: service.separateSpaces)
                    SpacesExplainer(separate: false, selected: !service.separateSpaces)
                }
                .padding(.vertical, 4)
                if service.needsLogOut {
                    Label("Log out and back in to finish this change.", systemImage: "arrow.right.circle.fill")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Full Screen on Several Monitors")
            } footer: {
                footer("macOS applies this only after you log out. Stage Manager and window tiling need it on.")
            }

            Section {
                CenteredToggle(title: "Keep Spaces in Order", detail: Text("Stops macOS moving the Space you used last to the front"),
                               isOn: Binding(get: { !service.reordersSpaces }, set: { service.setReordersSpaces(!$0) }))
            } header: {
                Text("Space Order")
            } footer: {
                footer("The Dock restarts for a moment to apply this. Your windows stay where they are.")
            }

            Section {
                menuBarToggle("Show on the Desktop", "Off, it slides in when the pointer touches the top edge", \.onDesktop)
                menuBarToggle("Show in Full Screen", "Keeps the clock, menus and status icons in view over full-screen apps",
                              \.inFullScreen)
            } header: {
                Text("Menu Bar")
            } footer: {
                footer("Applies to every monitor. Set a shortcut for full screen in Keyboard.")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .frame(maxWidth: .infinity)
        .onAppear { service.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            service.refresh()
        }
    }

    private func menuBarToggle(_ title: LocalizedStringKey, _ detail: LocalizedStringKey,
                               _ path: WritableKeyPath<MenuBarVisibility, Bool>) -> some View {
        CenteredToggle(title: title, detail: Text(detail), isOn: Binding(
            get: { service.menuBar[keyPath: path] },
            set: { on in
                var value = service.menuBar
                value[keyPath: path] = on
                service.setMenuBar(value)
            }))
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func title(_ setup: MultiDisplaySetup) -> LocalizedStringKey {
        switch setup {
        case .focusAndReference: "Full Screen Plus Free Monitors"
        case .everythingInView: "Everything in View"
        case .oneBigDesktop: "One Big Desktop"
        }
    }

    private static func detail(_ setup: MultiDisplaySetup) -> LocalizedStringKey {
        switch setup {
        case .focusAndReference:
            "Best for most people. A video, game or editor fills one monitor and the others stay usable."
        case .everythingInView:
            "For work with many apps. The same, and the menu bar and clock stay visible in full screen."
        case .oneBigDesktop:
            "For windows stretched across monitors. Enlarge windows instead of using full screen, which blacks out the other monitors."
        }
    }
}

/// Two small monitors showing what full screen does with the setting on or off.
private struct SpacesExplainer: View {
    let separate: Bool
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                monitor { RoundedRectangle(cornerRadius: 3).fill(Color.accentColor) }
                monitor {
                    if separate {
                        ZStack {
                            RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.18))
                            RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.75)).frame(width: 26, height: 17).offset(x: -8, y: -3)
                            RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 26, height: 17).offset(x: 8, y: 5)
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 3).fill(.black)
                    }
                }
            }
            .accessibilityHidden(true)
            Text(separate ? "On" : "Off").fontWeight(.semibold)
            Text(separate
                 ? "A full-screen app fills only its own monitor. Each monitor has its own menu bar and switches Spaces by itself."
                 : "A full-screen app takes over: the other monitors go black. All monitors switch Spaces together, and a window can span them.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(selected ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }

    private func monitor(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .padding(3)
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.tertiary) }
    }
}
