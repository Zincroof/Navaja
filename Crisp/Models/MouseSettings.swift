import Foundation

/// How one mouse moves the pointer. macOS scales the movement; the mouse's own DPI is untouched.
struct MousePointerSettings: Codable, Equatable {
    /// Times the normal speed.
    var speed = 1.0
    var noAcceleration = false

    static let speedRange = 0.25...4.0
    var isStandard: Bool { self == MousePointerSettings() }

    /// The resolution macOS should assume for the mouse: the lower, the faster the pointer.
    /// The limits are LinearMouse's (MIT, see ACKNOWLEDGMENTS.md).
    func resolution(from original: Double) -> Double {
        min(1995, max(10, original / min(Self.speedRange.upperBound, max(Self.speedRange.lowerBound, speed))))
    }
}

enum MouseButtonAction: String, CaseIterable, Codable {
    case standard, back, forward, middleClick
    case missionControl, appWindows, showDesktop, spaceLeft, spaceRight
    case copy, paste, playPause, brighter, dimmer, radialMenu
    /// Keys the user recorded, in `MouseButtonExtra`.
    case shortcut
    /// Hold and drag, one action for each direction.
    case gestures
    case nothing
}

/// Settings are saved by "home": a mouse, all mice, or an app. An app's come first, whatever the mouse.
enum MouseHome {
    static let all = "all"
    private static let appPrefix = "app:"

    static func app(_ bundleID: String) -> String { appPrefix + bundleID }
    static func bundleID(of home: String) -> String? {
        home.hasPrefix(appPrefix) ? String(home.dropFirst(appPrefix.count)) : nil
    }

    /// The first with settings of its own: the app, then the mouse, then all mice.
    static func first(app: String?, mouse: String?, where hasOwn: (String) -> Bool) -> String {
        if let app, hasOwn(Self.app(app)) { return Self.app(app) }
        if let mouse, hasOwn(mouse) { return mouse }
        return all
    }
}

/// Everything past the left and right button. macOS numbers them from 0.
struct MouseButton: RawRepresentable, Codable, Hashable {
    let rawValue: Int
    init(rawValue: Int) { self.rawValue = rawValue }

    static let middle = Self(rawValue: 2), back = Self(rawValue: 3), forward = Self(rawValue: 4)
    static let usual = [middle, back, forward]
    var isOffered: Bool { (2...31).contains(rawValue) }
}

/// Where a button's action comes from: a click, or a drag while it is held.
enum MouseButtonSlot: String, Codable, CaseIterable, CodingKeyRepresentable {
    case click, up, down, left, right

    static let distance = 40.0

    /// Nil until the drag is long enough and clearly one way. Down is positive, as on screen.
    static func drag(_ x: Double, _ y: Double) -> Self? {
        guard max(abs(x), abs(y)) >= distance, max(abs(x), abs(y)) > 1.5 * min(abs(x), abs(y)) else { return nil }
        return abs(x) > abs(y) ? (x < 0 ? .left : .right) : (y < 0 ? .up : .down)
    }
}

/// What a button needs beside its action: recorded keys, and what each drag does.
struct MouseButtonExtra: Codable, Equatable {
    var shortcuts: [MouseButtonSlot: KeyboardShortcut] = [:]
    var drags: [MouseButtonSlot: MouseButtonAction] = [
        .click: .standard, .up: .missionControl, .down: .appWindows, .left: .spaceLeft, .right: .spaceRight
    ]
}

/// What becomes of one press, release or drag of such a button.
enum MouseButtonVerdict: Equatable {
    case pass, swallow
    /// Goes on as the middle button.
    case middle
    /// Swallowed, and the action runs.
    case perform(MouseButtonAction)
    /// Swallowed, and followed until it is let go.
    case follow

    static func of(button: Int, isPress: Bool, actions: [MouseButton: MouseButtonAction]) -> MouseButtonVerdict {
        let button = MouseButton(rawValue: button)
        guard button.isOffered else { return .pass }
        switch actions[button] ?? .standard {
        case .standard: return .pass
        case .nothing: return .swallow
        case .middleClick: return button == .middle ? .pass : .middle
        case .gestures: return .follow
        case let action: return isPress ? .perform(action) : .swallow
        }
    }
}
