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
    case missionControl, appWindows, showDesktop
    case copy, paste, playPause, brighter, dimmer
    case nothing
}

/// Everything past the left and right button. macOS numbers them from 0.
enum MouseButton: Int, CaseIterable, Codable {
    case middle = 2, back = 3, forward = 4
}

/// What becomes of one press, release or drag of such a button.
enum MouseButtonVerdict: Equatable {
    case pass, swallow
    /// Goes on as the middle button.
    case middle
    /// Swallowed, and the action runs.
    case perform(MouseButtonAction)

    static func of(button: Int, isPress: Bool, actions: [MouseButton: MouseButtonAction]) -> MouseButtonVerdict {
        guard let button = MouseButton(rawValue: button) else { return .pass }
        switch actions[button] ?? .standard {
        case .standard: return .pass
        case .nothing: return .swallow
        case .middleClick: return button == .middle ? .pass : .middle
        case let action: return isPress ? .perform(action) : .swallow
        }
    }
}
