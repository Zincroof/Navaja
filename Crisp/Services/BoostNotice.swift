import AppKit

/// What to know before going past the Mac's own limits. Asked once for each kind, and a
/// boost stays off until it is accepted, however it is turned on.
@MainActor
enum BoostNotice: String {
    case brightness, sound, lid

    private static var isAsking = false
    private var key: String { "crisp.acceptedNotice.\(rawValue)" }
    var isAccepted: Bool { UserDefaults.standard.bool(forKey: key) }

    /// Shows the notice if needed. True once the user has accepted it.
    func accept() -> Bool {
        if isAccepted { return true }
        guard !Self.isAsking else { return false }
        Self.isAsking = true
        PanelOpenGuard.isConfirmationActive = true
        defer {
            Self.isAsking = false
            PanelOpenGuard.isConfirmationActive = false
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch self {
        case .brightness:
            alert.messageText = String(localized: "Before You Use Extra Brightness")
            alert.informativeText = String(localized: "This makes the whole screen brighter than macOS normally allows.\n\n• The Mac and its display get warmer, and the battery runs down faster.\n• Long use at high brightness may wear the display or leave image retention. Damage from it may not be covered by your warranty.\n• Very bright screens can strain your eyes, above all in the dark.\n\nUse it for short periods, such as outdoors. It pauses by itself when the Mac gets hot. You use it at your own risk.")
            alert.addButton(withTitle: String(localized: "Turn On"))
        case .sound:
            alert.messageText = String(localized: "Before You Raise the Volume Past 100%")
            alert.informativeText = String(localized: "This makes sound louder than the Mac or the app normally allows.\n\n• Loud sound can damage your hearing for good, above all in headphones.\n• It can distort, and may damage speakers or headphones.\n• macOS headphone safety may not count the added loudness.\n\nRaise it slowly, starting from a low volume. You use it at your own risk.")
            alert.addButton(withTitle: String(localized: "Allow"))
        case .lid:
            alert.messageText = String(localized: "Before You Close the Lid")
            alert.informativeText = String(localized: "While Keep Awake is on, the Mac keeps running with the lid closed.\n\n• Don't put it in a bag or cover it. It can get very hot.\n• The battery keeps running down.\n\nWith the lid closed, Keep Awake turns off if the Mac gets hot or the battery reaches 20%.")
            alert.addButton(withTitle: String(localized: "Turn On"))
        }
        alert.addButton(withTitle: String(localized: "Cancel"))
        // Return must not accept a warning nobody has read.
        alert.buttons[0].keyEquivalent = ""
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        UserDefaults.standard.set(true, forKey: key)
        return true
    }

    /// Asks once the slider being dragged is let go.
    func askAfterDragging() {
        RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { _ = accept() } }
    }
}
