import CoreGraphics
import Foundation

/// The decisions behind the small tweaks, kept apart from macOS so they can be tested.
enum TweaksCore {
    // MARK: Music

    /// Seconds since the last click, key press and media key. A person opens Music with a click or a key;
    /// a play key or headphones open it with neither.
    static func openedByItself(sinceClick: Double, sinceKey: Double, sinceMediaKey: Double) -> Bool {
        let person = min(sinceClick, sinceKey)
        if person > 4 { return true }
        // Clicks are also reported as media events at the same moment, so only a clearly later one counts.
        return sinceMediaKey + 0.3 < person
    }

    // MARK: Quit protection

    /// Lets ⌘Q or ⌘W through on a second press or a short hold, and never lets a held key reach the next app.
    struct QuitGuard {
        enum Verdict: Equatable { case pass, swallow, warn }
        static let again = 1.5, hold = 0.6

        private var last: (key: String, app: pid_t, time: Double)?
        private var held: (key: String, since: Double, done: Bool)?

        mutating func press(_ key: String, app: pid_t, now: Double) -> Verdict {
            if let last, last.key == key, last.app == app, now - last.time <= Self.again {
                self.last = nil
                held = (key, now, true)
                return .pass
            }
            last = (key, app, now)
            held = (key, now, false)
            return .warn
        }

        /// A repeat of a held key. Nil when the key is not one this guard caught.
        mutating func repeated(_ key: String, now: Double) -> Verdict? {
            guard let held, held.key == key else { return nil }
            guard !held.done, now - held.since >= Self.hold else { return .swallow }
            self.held = (key, held.since, true)
            last = nil
            return .pass
        }

        var isHolding: Bool { held != nil }
        /// Letting go of another key changes nothing.
        mutating func release(_ key: String) { if held?.key == key { held = nil } }
    }

    // MARK: Finder

    enum FinderKey: Equatable { case none, cut, move, rename }

    /// `clipboard` is its change count now; `cut` the count just after a cut, or nil with nothing cut.
    static func finderKey(_ key: String, command: Bool, otherModifiers: Bool, clipboard: Int, cut: Int?,
                          cuts: Bool, renames: Bool) -> FinderKey {
        guard !otherModifiers else { return .none }
        if command, cuts, key == "x" { return .cut }
        if command, cuts, key == "v", let cut, cut == clipboard { return .move }
        if !command, renames, key == "f2" { return .rename }
        return .none
    }

    // MARK: Windows

    /// Whether a click is where a window keeps its three buttons, so other clicks cost nothing more.
    static func isNearWindowButtons(_ click: CGPoint, window: CGRect) -> Bool {
        CGRect(x: window.minX, y: window.minY, width: 110, height: 60).contains(click)
    }

    /// Fills the screen, or goes back when it already does. Apps may round their size a little.
    static func isFilled(_ frame: CGRect, target: CGRect) -> Bool {
        abs(frame.minX - target.minX) < 12 && abs(frame.minY - target.minY) < 12
            && abs(frame.width - target.width) < 24 && abs(frame.height - target.height) < 24
    }

    // MARK: Bluetooth

    static func turnsBluetoothOff(isOn: Bool, hasKeyboardOrMouse: Bool, evenWithKeyboard: Bool) -> Bool {
        isOn && (!hasKeyboardOrMouse || evenWithKeyboard)
    }
}
