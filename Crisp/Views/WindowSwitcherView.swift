import SwiftUI

struct WindowSwitcherView: View {
    private static let row = 44.0, padding = 10.0
    static func height(_ count: Int) -> Double { Double(count) * row + 2 * padding }

    @ObservedObject private var service = WindowSwitcherService.shared

    var body: some View {
        WindowSwitcherList(entries: service.entries, selected: service.selected, icon: service.icon,
                           point: service.point, choose: { service.choose($0) })
    }

    struct WindowSwitcherList: View {
        let entries: [WindowList.Entry]
        let selected: Int
        let icon: (pid_t) -> NSImage?
        let point: (Int) -> Void
        let choose: (Int) -> Void

        var body: some View {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry, isSelected: index == selected)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture { choose(index) }
                                .onContinuousHover { if case .active = $0 { point(index) } }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(index == selected ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                    .padding(WindowSwitcherView.padding)
                }
                .scrollIndicators(.never)
                .onChange(of: selected) { _, new in scroll.scrollTo(new) }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }

        private func row(_ entry: WindowList.Entry, isSelected: Bool) -> some View {
            HStack(spacing: 10) {
                if let image = icon(entry.pid) { Image(nsImage: image).resizable().frame(width: 30, height: 30) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: entry.title.isEmpty ? entry.app : entry.title).lineLimit(1).truncationMode(.middle)
                    if !entry.title.isEmpty, entry.title != entry.app {
                        Text(verbatim: entry.app).font(.caption).foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                    }
                }
                Spacer(minLength: 12)
                if let note = note(entry.state) {
                    Text(note).font(.caption).foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary)).fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: WindowSwitcherView.row)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isSelected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }

        private func note(_ state: WindowList.State) -> LocalizedStringKey? {
            switch state {
            case .open: nil
            case .minimized: "Minimized"
            case .hidden: "Hidden"
            case .otherDesktop: "On another desktop"
            }
        }
    }
}

/// Settings > Windows.
struct WindowSwitcherRow: View {
    @ObservedObject private var settings = SettingsService.shared
    private static let suggested = KeyboardShortcut(keyCode: 48, carbonModifiers: KeyboardShortcut.carbonOption, keyLabel: KeyboardShortcut.keyLabel(keyCode: 48, characters: nil))

    var body: some View {
        CenteredRow(title: "Window Switcher", detail: Text("Hold the shortcut to see all open windows. Press again for the next one, and let go to switch.")) {
            Button("Open") { WindowSwitcherService.shared.open() }
        }
        ActionShortcutRow(label: "Window Switcher Shortcut", action: .switchWindows)
        if settings.actionShortcuts[.switchWindows] == nil {
            Button("Use \(Self.suggested.display)") {
                settings.assignStaticShortcut(Self.suggested) { settings.actionShortcuts[.switchWindows] = $0 }
            }
        } else {
            AccessNote(isNeeded: !AXIsProcessTrusted())
        }
    }
}
