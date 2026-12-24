import Foundation

/// Global-shortcut actions stored together, keyed by raw value.
enum ShortcutAction: String, CaseIterable, Codable {
    case keyboardLightUp, keyboardLightDown, toggleExtraDim, toggleExtraBrightness, toggleFullScreenMenuBar
    case disconnectDisplay, reconnectDisplays
    case toggleFocusDim, nextFavoriteResolution, toggleMicMute, toggleScreenShareSafe, togglePrivacyDim, pickColor, measurePixels
    case pastePlainText, extractText, recordScreen, scrollingScreenshot, findPointer, pointerToWindow, pointerToNextDisplay, toggleClickRings, ejectDrives, nextOutput, showClipboardHistory, toggleCameraMirror, mouseJump, switchWindows, toggleHiddenIcons, newNote, toggleNotes, radialMenu
    case windowLeftHalf, windowRightHalf, windowTopHalf, windowBottomHalf
    case windowLeftThird, windowCenterThird, windowRightThird, windowLeftTwoThirds, windowRightTwoThirds
    case windowMaximize, windowCenter, windowNextDisplay, windowRestore

    var windowPlacement: WindowPlacement? {
        switch self {
        case .windowLeftHalf: .leftHalf
        case .windowRightHalf: .rightHalf
        case .windowTopHalf: .topHalf
        case .windowBottomHalf: .bottomHalf
        case .windowLeftThird: .leftThird
        case .windowCenterThird: .centerThird
        case .windowRightThird: .rightThird
        case .windowLeftTwoThirds: .leftTwoThirds
        case .windowRightTwoThirds: .rightTwoThirds
        case .windowMaximize: .maximize
        case .windowCenter: .center
        default: nil
        }
    }
}
