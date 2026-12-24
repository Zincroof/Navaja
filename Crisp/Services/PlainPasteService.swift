import AppKit
import Carbon.HIToolbox

/// Pastes the clipboard without fonts, colors and links, then puts the original back.
/// Runs only when its shortcut is pressed or its button is clicked.
@MainActor
final class PlainPasteService {
    static let shared = PlainPasteService()
    private init() {}

    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private var isPasting = false

    /// Removes the formatting and leaves the plain text on the clipboard.
    func stripClipboard() {
        let board = NSPasteboard.general
        guard let text = board.string(forType: .string) else {
            QuickToast.show(String(localized: "There is no text on the clipboard"), symbol: "clipboard")
            return
        }
        write(text, to: board, isSecret: board.types?.contains(Self.concealed) == true, isTransient: false)
        QuickToast.show(String(localized: "Formatting removed"), symbol: "textformat")
    }

    func paste() {
        guard AXIsProcessTrusted() else {
            stripClipboard()
            QuickToast.show(String(localized: "Formatting removed. Allow Accessibility to paste directly."), symbol: "hand.raised")
            return
        }
        let board = NSPasteboard.general
        guard let text = board.string(forType: .string) else { NSSound.beep(); return }
        insert(text, isSecret: board.types?.contains(Self.concealed) == true)
    }

    /// Pastes this text and puts the clipboard back. `before` and `after` are for keys to press around it.
    func insert(_ text: String, isSecret: Bool = false, before: () -> Void = {}, after: @escaping @MainActor () -> Void = {}) {
        let board = NSPasteboard.general
        guard !isPasting else { return }
        isPasting = true
        let original = (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        write(text, to: board, isSecret: isSecret, isTransient: true)
        before()
        let count = board.changeCount
        Task {
            defer { isPasting = false }
            await waitForModifiersUp()
            sendPaste()
            // The app in front reads the clipboard after the key press, not during it.
            try? await Task.sleep(for: .milliseconds(100))
            after()
            try? await Task.sleep(for: .milliseconds(400))
            guard board.changeCount == count else { return }  // something new was copied: keep that
            board.clearContents()
            board.writeObjects(original.map { types in
                let item = NSPasteboardItem()
                for (type, data) in types { item.setData(data, forType: type) }
                return item
            })
        }
    }

    /// Pastes what is on the clipboard as it is.
    func pasteClipboard() {
        Task {
            await waitForModifiersUp()
            // The app in front gets the keyboard back first.
            try? await Task.sleep(for: .milliseconds(80))
            sendPaste()
        }
    }

    private func write(_ text: String, to board: NSPasteboard, isSecret: Bool, isTransient: Bool) {
        board.clearContents()
        board.setString(text, forType: .string)
        // Clipboard histories, ours included, skip text with these marks.
        if isSecret { board.setString("", forType: Self.concealed) }
        if isTransient { board.setString("", forType: Self.transient) }
    }

    /// The shortcut's own keys would otherwise change Command-V into something else.
    private func waitForModifiersUp() async {
        let keys: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        for _ in 0..<50 where !CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: keys) {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func sendPaste() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
