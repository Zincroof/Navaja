import Carbon.HIToolbox
import SwiftUI

/// Every shortcut in Navaja, to see, search and change.
struct AllShortcutsView: View {
    @ObservedObject private var settings = SettingsService.shared
    @ObservedObject private var presets = PresetService.shared
    @ObservedObject private var typeSwap = TypeSwapService.shared
    @ObservedObject private var workspaces = WorkspaceService.shared
    @State private var search = ""
    @State private var onlySet = false
    @State private var system = Self.systemShortcuts()
    @State private var moved: String?

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let group: ShortcutGroup
        let shortcut: KeyboardShortcut?
        let set: (KeyboardShortcut?) -> Void
    }

    var body: some View {
        let all = entries
        let shown = all.filter { (!onlySet || $0.shortcut != nil) && (search.isEmpty || matches($0)) }
        VStack(alignment: .leading, spacing: 12) {
            SheetHeader(title: "Navaja Shortcuts", detail: "Click a shortcut to change it. They work in every app.")
            HStack {
                TextField("Search", text: $search).textFieldStyle(.roundedBorder)
                Toggle("Only Show Ones in Use (\(all.filter { $0.shortcut != nil }.count))", isOn: $onlySet).toggleStyle(.checkbox).fixedSize()
            }
            if shown.isEmpty {
                Text(search.isEmpty ? "No shortcuts are set" : "Nothing found").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    ForEach(ShortcutGroup.allCases, id: \.self) { group in
                        let rows = shown.filter { $0.group == group }
                        if !rows.isEmpty {
                            Section(group.title) { ForEach(rows) { row($0, all) } }
                        }
                    }
                }
                .formStyle(.grouped)
                .padding(.horizontal, -18)
            }
            if let moved { Text(verbatim: moved).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(18)
        .frame(width: 520, height: 600)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in system = Self.systemShortcuts() }
    }

    private func row(_ entry: Entry, _ all: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ShortcutRecorderRow(label: "\(entry.title)", shortcut: Binding(get: { entry.shortcut }, set: { change(entry, to: $0, all) }), stopsOnPanelClose: false)
                .padding(.horizontal, -12)  // the row's own inset is for the panel
            if let shortcut = entry.shortcut,
               let clash = ShortcutClash.find(for: shortcut, others: all.filter { $0.id != entry.id }.map { ($0.title, $0.shortcut) }, system: system) {
                Group {
                    switch clash {
                    case .macOS: Text("macOS also uses this, so it may not work. Pick another, or change it in System Settings > Keyboard.")
                    case .navaja(let other): Text("Also used by \(other). Only one of them works.")
                    }
                }
                .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func change(_ entry: Entry, to new: KeyboardShortcut?, _ all: [Entry]) {
        let old = new.flatMap { new in all.first { $0.id != entry.id && $0.shortcut?.sameKeys(as: new) == true } }
        entry.set(new)
        moved = nil
        // TypeSwap keeps its own and shows the clash instead.
        if let new, let old, old.id != "typeSwap" {
            moved = String(localized: "\(new.display) moved from \(old.title) to \(entry.title).")
        }
    }

    private func matches(_ entry: Entry) -> Bool {
        [entry.title, entry.group.title, entry.shortcut?.display ?? ""].contains { $0.localizedStandardContains(search) }
    }

    private var entries: [Entry] {
        func fixed(_ title: String, _ group: ShortcutGroup, _ path: ReferenceWritableKeyPath<SettingsService, KeyboardShortcut?>) -> Entry {
            Entry(id: title, title: title, group: group, shortcut: settings[keyPath: path]) { new in
                settings.assignStaticShortcut(new) { settings[keyPath: path] = $0 }
            }
        }
        var list = [
            fixed(String(localized: "Brightness Up"), .displays, \.brightnessUpShortcut), fixed(String(localized: "Brightness Down"), .displays, \.brightnessDownShortcut),
            fixed(String(localized: "Toggle HiDPI"), .displays, \.hidpiShortcut),
            fixed(String(localized: "Volume Up"), .sound, \.volumeUpShortcut), fixed(String(localized: "Volume Down"), .sound, \.volumeDownShortcut), fixed(String(localized: "Mute"), .sound, \.muteShortcut)
        ]
        list += presets.presets.map { preset in
            Entry(id: preset.id.uuidString, title: preset.name, group: .presets, shortcut: preset.shortcut) {
                PresetService.shared.commitShortcut($0, forPresetID: preset.id)
            }
        }
        list += workspaces.workspaces.map { one in
            Entry(id: one.id.uuidString, title: one.name, group: .workspaces, shortcut: one.shortcut) { WorkspaceService.shared.setShortcut($0, one.id) }
        }
        list += ShortcutAction.allCases.filter(isAvailable).map { action in
            Entry(id: action.rawValue, title: action.title, group: action.group, shortcut: settings.actionShortcuts[action]) { new in
                settings.assignStaticShortcut(new) { settings.actionShortcuts[action] = $0 }
            }
        }
        if typeSwap.isEnabled {
            list.append(Entry(id: "typeSwap", title: "TypeSwap", group: .tools, shortcut: typeSwap.shortcut) { new in
                settings.assignStaticShortcut(new) { typeSwap.setCustomShortcut($0) }
            })
        }
        return list
    }

    /// Without what this Mac cannot do, unless it has a shortcut from another Mac to remove.
    private func isAvailable(_ action: ShortcutAction) -> Bool {
        if settings.actionShortcuts[action] != nil { return true }
        return switch action {
        case .keyboardLightUp, .keyboardLightDown: KeyboardLightService.shared.isAvailable
        case .disconnectDisplay, .reconnectDisplays: PhysicalDisplayToggleService.shared.isSupported
        default: true
        }
    }

    /// The shortcuts of macOS itself that are turned on, such as those for screenshots and Spotlight.
    private static func systemShortcuts() -> [KeyboardShortcut] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return all.compactMap { one in
            guard one[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = one[kHISymbolicHotKeyCode as String] as? Int, let modifiers = one[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            return ShortcutClash.system(keyCode: code, modifiers: modifiers)
        }
    }
}
