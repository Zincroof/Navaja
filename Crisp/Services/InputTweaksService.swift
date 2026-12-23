import AppKit
import Carbon.HIToolbox

/// Tweaks that change what a key or click does: quit protection, cut and paste in Finder, F2 to rename,
/// and a green button that fills the screen. One listener for keys and one for clicks, each running only
/// while a tweak needs it. Nothing typed is kept.
@MainActor
final class InputTweaksService: ObservableObject {
    static let shared = InputTweaksService()

    private enum Keys {
        static let quit = "navaja.quitGuard.quit", close = "navaja.quitGuard.close"
        static let onlyChosen = "navaja.quitGuard.onlyChosen", apps = "navaja.quitGuard.apps"
        static let cut = "navaja.finder.cutPaste", rename = "navaja.finder.rename"
        static let green = "navaja.greenButton.fills"
    }

    @Published var protectsQuit = saved(Keys.quit) { didSet { save(protectsQuit, Keys.quit, was: oldValue) } }
    @Published var protectsClose = saved(Keys.close) { didSet { save(protectsClose, Keys.close, was: oldValue) } }
    @Published var onlyChosenApps = saved(Keys.onlyChosen) { didSet { save(onlyChosenApps, Keys.onlyChosen, was: oldValue) } }
    @Published var chosenApps = UserDefaults.standard.stringArray(forKey: Keys.apps) ?? [] {
        didSet { UserDefaults.standard.set(chosenApps, forKey: Keys.apps) }
    }
    @Published var cutsInFinder = saved(Keys.cut) { didSet { save(cutsInFinder, Keys.cut, was: oldValue) } }
    @Published var renamesWithF2 = saved(Keys.rename) { didSet { save(renamesWithF2, Keys.rename, was: oldValue) } }
    @Published var greenButtonFills = saved(Keys.green) { didSet { save(greenButtonFills, Keys.green, was: oldValue) } }
    /// Turned on, but macOS does not allow it yet.
    @Published private(set) var needsAccess = false

    private static func saved(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }
    private func save(_ value: Bool, _ key: String, was old: Bool) {
        UserDefaults.standard.set(value, forKey: key)
        guard value != old else { return }
        if value, !AXIsProcessTrusted() { Accessibility.ask() }
        update()
    }

    private static let ownEvent: Int64 = 0x4E41_5641
    private var keyTap: Tap?
    private var clickTap: Tap?
    private var guardState = TweaksCore.QuitGuard()
    private var cut: Int?
    private var pressed: (window: AXWindow, at: CGPoint, fullScreen: Bool)?

    private init() {}

    private var wantsKeys: Bool { protectsQuit || protectsClose || cutsInFinder || renamesWithF2 }

    /// Also called when the access is given later.
    func update() {
        let trusted = AXIsProcessTrusted()
        needsAccess = !trusted && (wantsKeys || greenButtonFills)
        if wantsKeys, trusted {
            if keyTap == nil {
                keyTap = Tap(events: [.keyDown, .keyUp]) { InputTweaksService.shared.key($0, $1) }
            }
        } else {
            keyTap = nil
            cut = nil
        }
        if greenButtonFills, trusted {
            if clickTap == nil {
                clickTap = Tap(events: [.leftMouseDown, .leftMouseUp]) { InputTweaksService.shared.click($0, $1) }
            }
        } else {
            clickTap = nil
            pressed = nil
        }
    }

    // MARK: - Keys

    /// Whether the event goes on to the app.
    private func key(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent else { return true }
        if type == .keyUp {
            if guardState.isHolding { guardState.release(Self.character(event)) }
            return true
        }
        let command = event.flags.contains(.maskCommand)
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        guard command || code == kVK_F2 || event.getIntegerValueField(.keyboardEventAutorepeat) != 0 else { return true }
        let name = code == kVK_F2 ? "f2" : Self.character(event)
        let now = ProcessInfo.processInfo.systemUptime

        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            switch guardState.repeated(name, now: now) {
            case nil: return true
            case .pass:
                event.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
                return true
            default: return false
            }
        }
        guard let app = NSWorkspace.shared.frontmostApplication else { return true }
        let others = !event.flags.isDisjoint(with: [.maskShift, .maskAlternate, .maskControl])
        if command, !others, (name == "q" && protectsQuit) || (name == "w" && protectsClose), isProtected(app) {
            guard guardState.press(name, app: app.processIdentifier, now: now) == .warn else { return true }
            let title = app.localizedName ?? ""
            QuickToast.show(name == "q" ? String(localized: "Press ⌘Q again or hold it to quit \(title)")
                                        : String(localized: "Press ⌘W again or hold it to close"), symbol: "hand.raised")
            return false
        }
        if app.bundleIdentifier == "com.apple.finder" { return finder(name, event, app: app.processIdentifier, command: command, others: others) }
        return true
    }

    private func isProtected(_ app: NSRunningApplication) -> Bool {
        !onlyChosenApps || app.bundleIdentifier.map(chosenApps.contains) == true
    }

    private func finder(_ key: String, _ event: CGEvent, app: pid_t, command: Bool, others: Bool) -> Bool {
        let action = TweaksCore.finderKey(key, command: command, otherModifiers: others, clipboard: NSPasteboard.general.changeCount,
                                          cut: cut, cuts: cutsInFinder, renames: renamesWithF2)
        // While a name is typed the keys keep their usual meaning, and so they do when Finder does not answer.
        guard action != .none, AXWindow.isTyping(in: app) == false else { return true }
        switch action {
        case .cut:
            let before = NSPasteboard.general.changeCount
            cut = nil
            Self.send(Self.code(for: "c") ?? CGKeyCode(kVK_ANSI_C), .maskCommand)
            Task {
                // Finder copies a moment after the key press.
                for _ in 0..<20 where NSPasteboard.general.changeCount == before { try? await Task.sleep(for: .milliseconds(25)) }
                let board = NSPasteboard.general
                guard board.changeCount != before, board.types?.contains(.fileURL) == true else { return }
                cut = board.changeCount
                let count = board.pasteboardItems?.count ?? 1
                QuickToast.show(count == 1 ? String(localized: "1 item ready to move. Press ⌘V in another folder.")
                                           : String(localized: "\(count) items ready to move. Press ⌘V in another folder."), symbol: "scissors")
            }
        case .move:
            cut = nil
            // Finder's own Move Item Here, so its progress, questions and Undo all work.
            Self.send(CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)), [.maskCommand, .maskAlternate])
        case .rename:
            Self.send(CGKeyCode(kVK_Return), [])
        case .none: return true
        }
        return false
    }

    private static func character(_ event: CGEvent) -> String {
        NSEvent(cgEvent: event)?.characters(byApplyingModifiers: .command)?.lowercased() ?? ""
    }

    /// The key that types this letter with Command held, which depends on the keyboard layout.
    private static func code(for letter: String) -> CGKeyCode? {
        (0..<CGKeyCode(50)).first { code in
            CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true).map { character($0) == letter } ?? false
        }
    }

    private static func send(_ code: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: ownEvent)
            event.post(tap: .cgSessionEventTap)
        }
    }

    // MARK: - Green button

    private func click(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let point = event.location
        if type == .leftMouseUp {
            guard let pressed else { return true }
            self.pressed = nil
            // Let go somewhere else means a change of mind, as with any button.
            if hypot(point.x - pressed.at.x, point.y - pressed.at.y) < 12 {
                DispatchQueue.main.async {
                    if pressed.fullScreen { pressed.window.enterFullScreen() } else { WindowService.shared.toggleFill(pressed.window) }
                }
            }
            return false
        }
        pressed = nil
        guard Self.isNearButtons(point), let window = AXWindow.withFullScreenButton(at: point), !window.isFullScreen else { return true }
        // Asked for directly: macOS looks at the key itself, so passing the click on would only zoom.
        pressed = (window, point, event.flags.contains(.maskAlternate))
        return false
    }

    private static func isNearButtons(_ point: CGPoint) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list where info[kCGWindowLayer as String] as? Int == 0 {
            guard let bounds = info[kCGWindowBounds as String], let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary), // swiftlint:disable:this force_cast
                  frame.contains(point) else { continue }
            return TweaksCore.isNearWindowButtons(point, window: frame)
        }
        return false
    }
}

/// Asking for the Accessibility permission, which macOS shows once.
@MainActor
enum Accessibility {
    static func ask() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        // The tweaks begin as soon as it is given, without opening the app again.
        guard waiting == nil else { return }
        waiting = Task {
            for _ in 0..<90 where !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(2)) }
            waiting = nil
            InputTweaksService.shared.update()
            QuitOnCloseService.shared.update()
            KeyTweaksService.shared.update()
            FocusFollowsService.shared.update()
            SnippetService.shared.update()
        }
    }
    private static var waiting: Task<Void, Never>?
}

/// An event listener that may hold events back. It stops when let go.
@MainActor
final class Tap {
    fileprivate let handler: (CGEventType, CGEvent) -> Bool
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init?(events: [CGEventType], handler: @escaping (CGEventType, CGEvent) -> Bool) {
        self.handler = handler
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            nonisolated(unsafe) let event = event
            let tap = Unmanaged<Tap>.fromOpaque(context).takeUnretainedValue()
            let passes = MainActor.assumeIsolated { tap.heard(type, event) }
            return passes ? Unmanaged.passUnretained(event) : nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        self.port = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func heard(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        }
        return handler(type, event)
    }

    isolated deinit {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
    }
}
