import SwiftUI

struct WindowSwitcherView: View {
    private static let row = 44.0, padding = 10.0
    static func height(_ count: Int) -> Double { Double(count) * row + 2 * padding }

    @ObservedObject private var service = WindowSwitcherService.shared

    var body: some View {
        VStack(spacing: 0) {
            if service.scope != .all {
                HStack(spacing: 6) {
                    Image(systemName: service.scope == .currentDisplay ? "display" : "rectangle.on.rectangle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(verbatim: service.scope.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(service.entries.count)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 2)
            }

            if service.usesThumbnails {
                WindowSwitcherGrid(
                    entries: service.entries,
                    selected: service.selected,
                    columns: service.gridColumns,
                    thumbnails: service.thumbnails,
                    icon: service.icon,
                    point: service.point,
                    choose: { service.choose($0) }
                )
            } else {
                WindowSwitcherList(
                    entries: service.entries,
                    selected: service.selected,
                    icon: service.icon,
                    point: service.point,
                    choose: { service.choose($0) }
                )
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    struct WindowSwitcherGrid: View {
        let entries: [WindowList.Entry]
        let selected: Int
        let columns: Int
        let thumbnails: [Int: CGImage]
        let icon: (pid_t) -> NSImage?
        let point: (Int) -> Void
        let choose: (Int) -> Void

        var body: some View {
            let gridItems = Array(repeating: GridItem(.flexible(minimum: 140, maximum: 210), spacing: 12), count: max(1, columns))
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: gridItems, spacing: 12) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            card(entry, isSelected: index == selected)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture { choose(index) }
                                .onContinuousHover { if case .active = $0 { point(index) } }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(index == selected ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                    .padding(16)
                }
                .scrollIndicators(.never)
                .onChange(of: selected) { _, new in scroll.scrollTo(new) }
            }
        }

        private func card(_ entry: WindowList.Entry, isSelected: Bool) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                    if let cg = thumbnails[entry.id] {
                        Image(decorative: cg, scale: 2.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(3)
                    } else if let appIcon = icon(entry.pid) {
                        Image(nsImage: appIcon)
                            .resizable()
                            .frame(width: 44, height: 44)
                            .opacity(entry.state == .open ? 0.85 : 0.5)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 108)

                HStack(spacing: 6) {
                    if let appIcon = icon(entry.pid) {
                        Image(nsImage: appIcon)
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                    Text(verbatim: entry.title.isEmpty ? entry.app : entry.title)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 2)
                    if entry.state != .open {
                        Image(systemName: entry.state == .minimized ? "minus.circle" : "eye.slash")
                            .font(.caption2)
                            .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: 210, minHeight: 152, maxHeight: 152)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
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
    @ObservedObject private var switcher = WindowSwitcherService.shared
    private static let suggested = KeyboardShortcut(keyCode: 48, carbonModifiers: KeyboardShortcut.carbonOption, keyLabel: KeyboardShortcut.keyLabel(keyCode: 48, characters: nil))

    var body: some View {
        CenteredRow(title: "Window Switcher", detail: Text("Hold the shortcut to see all open windows. Press again for the next one, and let go to switch.")) {
            Button("Open") { WindowSwitcherService.shared.open() }
        }
        ActionShortcutRow(label: "Window Switcher Shortcut", action: .switchWindows)
        if settings.actionShortcuts[.switchWindows] == nil {
            Button("Use Option-Tab") {
                settings.assignStaticShortcut(Self.suggested) { settings.actionShortcuts[.switchWindows] = $0 }
            }
        } else {
            AccessNote(isNeeded: !AXIsProcessTrusted())
        }
        Toggle("Show live window thumbnails", isOn: $switcher.showsThumbnails)
        if switcher.showsThumbnails && !WindowPictures.isAllowed {
            HStack(spacing: 8) {
                Text("Screen Recording is needed to capture window thumbnails.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Allow…") { WindowPictures.ask() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        Picker("Show windows from", selection: $switcher.scope) {
            ForEach(WindowList.Scope.allCases, id: \.self) { scope in
                Text(verbatim: scope.label).tag(scope)
            }
        }
    }
}
