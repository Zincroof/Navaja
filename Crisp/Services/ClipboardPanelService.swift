import AppKit
import SwiftUI

/// What is searched for and selected in a clipboard history list.
@MainActor
final class ClipboardPicker: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue, selected != nil { selected = 0 } } }
    /// Nil where the arrow keys do not choose, as in Settings.
    @Published private(set) var selected: Int?
    var choose: () -> Void

    init(usesKeys: Bool, choose: @escaping () -> Void = {}) {
        selected = usesKeys ? 0 : nil
        self.choose = choose
    }

    var shown: [ClipboardHistoryCore.Entry] {
        let all = ClipboardHistoryService.shared.entries
        return query.isEmpty ? all : all.filter { $0.matches(query) }
    }

    func move(by step: Int) {
        guard let selected else { return }
        self.selected = max(0, min(shown.count - 1, selected + step))
    }

    func chooseSelected() {
        guard let selected, shown.indices.contains(selected) else { NSSound.beep(); return }
        pick(shown[selected])
    }

    func pick(_ entry: ClipboardHistoryCore.Entry) {
        if ClipboardHistoryService.shared.copy(entry) {
            choose()
        } else {
            QuickToast.show(String(localized: "File moved or deleted"), symbol: "questionmark.folder")
        }
    }
}

/// Clipboard history over any app, from its shortcut. The app in front stays in front, so
/// what is chosen is pasted there.
@MainActor
final class ClipboardPanelService {
    static let shared = ClipboardPanelService()
    private var panel: ClipboardPanel?
    private var wasActive = false
    private init() {}

    func toggle() {
        if panel != nil { return close() }
        guard ClipboardHistoryService.shared.isEnabled else {
            QuickToast.show(String(localized: "Clipboard History is off"), symbol: "clipboard")
            return
        }
        let picker = ClipboardPicker(usesKeys: true) { [weak self] in
            self?.close()
            if AXIsProcessTrusted() {
                PlainPasteService.shared.pasteClipboard()
            } else {
                QuickToast.show(String(localized: "Copied"), symbol: "clipboard")
            }
        }
        let size = CGSize(width: 360, height: 440)
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main else { return }
        let new = ClipboardPanel(contentRect: Self.frame(size: size, pointer: pointer, area: screen.visibleFrame), picker: picker)
        new.onClose = { [weak self] in self?.close() }
        new.contentView = NSHostingView(rootView: ClipboardHistoryView(picker: picker)
            .frame(height: size.height)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous)))
        panel = new
        wasActive = NSApp.isActive
        new.makeKeyAndOrderFront(nil)
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil  // first: closing makes it lose the keyboard, which closes it too
        // Before it goes, or another open window of Navaja gets the keyboard and not the app in front.
        if !wasActive { NSApp.deactivate() }
        panel.orderOut(nil)
    }

    /// Below and right of the pointer, moved to stay on the screen.
    nonisolated static func frame(size: CGSize, pointer: CGPoint, area: CGRect) -> CGRect {
        CGRect(x: max(area.minX + 8, min(pointer.x, area.maxX - size.width - 8)),
               y: max(area.minY + 8, min(pointer.y - size.height, area.maxY - size.height - 8)),
               width: size.width, height: size.height)
    }
}

private final class ClipboardPanel: NSPanel {
    private let picker: ClipboardPicker
    var onClose: () -> Void = {}

    init(contentRect: CGRect, picker: ClipboardPicker) {
        self.picker = picker
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        title = String(localized: "Clipboard History")
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        onClose()
    }

    /// Before the search field, which would use the arrow keys itself. Not while it is
    /// composing a character, as in Chinese or Japanese.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            switch event.keyCode {
            case 126: return picker.move(by: -1)
            case 125: return picker.move(by: 1)
            case 36, 76: return picker.chooseSelected()
            case 53: return onClose()
            default: break
            }
        }
        super.sendEvent(event)
    }
}
