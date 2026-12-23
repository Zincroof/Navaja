import AppKit
import Carbon.HIToolbox

/// Text Snippets: a short code typed in any app becomes the saved text. The list is the Command Palette's.
/// Hears the keyboard only while on. Keeps the last few letters in memory, never in password fields, and never saves them.
@MainActor
final class SnippetService: ObservableObject {
    static let shared = SnippetService()
    private enum Keys { static let on = "navaja.snippets.enabled", skipped = "navaja.snippets.skippedApps" }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            guard isEnabled != oldValue else { return }
            if isEnabled, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published var skippedApps = UserDefaults.standard.stringArray(forKey: Keys.skipped) ?? [] {
        didSet { UserDefaults.standard.set(skippedApps, forKey: Keys.skipped) }
    }

    private var monitor: Any?
    private var expander = SnippetExpander()
    private var app: pid_t?

    private init() {}

    func update() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        expander.reset()
        guard isEnabled, AXIsProcessTrusted() else { return }
        // Only listens, so typing never waits for Navaja. macOS sends nothing from password fields.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { event in
            MainActor.assumeIsolated { SnippetService.shared.heard(event) }
        }
    }

    private func heard(_ event: NSEvent) {
        guard event.type == .keyDown, !IsSecureEventInputEnabled(), event.modifierFlags.isDisjoint(with: [.command, .control]) else { return expander.reset() }
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == KeyTweaksService.ownEvent { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != app {
            app = front?.processIdentifier
            expander.reset()
        }
        if Int(event.keyCode) == kVK_Delete { return expander.deleteBackward() }
        // Return, Tab, Esc, arrows and the like end what is being typed.
        guard let text = event.characters, !text.isEmpty,
              text.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 && !(0xF700...0xF8FF).contains($0.value) }) else {
            // A dead key, such as ´, gives nothing yet.
            if event.characters?.isEmpty == false { expander.reset() }
            return
        }
        let snippets = CommandPaletteStore.shared.snippets
        guard let match = expander.type(text, codes: snippets.map(\.trigger)) else { return }
        if let id = front?.bundleIdentifier, skippedApps.contains(id) { return }
        guard Self.typesLetters, let front, !AXWindow.isPasswordField(in: front.processIdentifier) else { return }
        expand(snippets[match.index].body, match)
    }

    /// Not while writing Chinese or Japanese, where keys are not yet the text.
    private static var typesLetters: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return true }
        return Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue() == kTISTypeKeyboardLayout
    }

    private func expand(_ body: String, _ match: SnippetExpander.Match) {
        let (text, back) = Self.fill(body)
        PlainPasteService.shared.insert(text + match.suffix, before: { Self.press(kVK_Delete, times: match.delete) }) {
            guard back > 0 else { return }
            Self.press(kVK_LeftArrow, times: min(back + match.suffix.count, 2000))
        }
    }

    static func fill(_ body: String) -> (text: String, back: Int) {
        let now = Date()
        return SnippetExpander.fill(body, date: now.formatted(date: .long, time: .omitted), time: now.formatted(date: .omitted, time: .shortened).replacingOccurrences(of: "\u{202F}", with: " "),
                                    clipboard: NSPasteboard.general.string(forType: .string) ?? "")
    }

    private static func press(_ key: Int, times: Int) {
        let source = CGEventSource(stateID: .privateState)
        for _ in 0..<times {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
                event?.flags = []
                event?.setIntegerValueField(.eventSourceUserData, value: KeyTweaksService.ownEvent)
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
