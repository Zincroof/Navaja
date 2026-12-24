import Foundation

/// The list of every Navaja shortcut: its groups, names and clashes.
enum ShortcutGroup: String, CaseIterable {
    case displays = "Displays", presets = "Presets", sound = "Sound and Mic", keyboard = "Keyboard Light"
    case windows = "Windows", workspaces = "Workspaces", pointer = "Pointer", tools = "Tools"

    var title: String {
        switch self {
        case .displays: String(localized: "Displays")
        case .presets: String(localized: "Presets")
        case .sound: String(localized: "Sound and Mic")
        case .keyboard: String(localized: "Keyboard Light")
        case .windows: String(localized: "Windows")
        case .workspaces: String(localized: "Workspaces")
        case .pointer: String(localized: "Pointer")
        case .tools: String(localized: "Tools")
        }
    }
}

extension ShortcutAction {
    var title: String {
        switch self {
        case .keyboardLightUp: String(localized: "Keyboard Light Up")
        case .keyboardLightDown: String(localized: "Keyboard Light Down")
        case .toggleExtraDim: String(localized: "Extra Dim")
        case .toggleExtraBrightness: String(localized: "Extra Brightness")
        case .toggleFullScreenMenuBar: String(localized: "Menu Bar in Full Screen")
        case .disconnectDisplay: String(localized: "Disconnect Display Under Pointer")
        case .reconnectDisplays: String(localized: "Reconnect All Displays")
        case .toggleFocusDim: String(localized: "Focus")
        case .nextFavoriteResolution: String(localized: "Next Favorite Resolution")
        case .toggleMicMute: String(localized: "Mute Microphone")
        case .toggleScreenShareSafe: String(localized: "Hide Private Things While Sharing")
        case .togglePrivacyDim: String(localized: "Privacy Dim")
        case .pickColor: String(localized: "Color Dropper")
        case .measurePixels: String(localized: "Pixel Ruler")
        case .pastePlainText: String(localized: "Paste as Plain Text")
        case .extractText: String(localized: "Text Extractor")
        case .recordScreen: String(localized: "Record Screen")
        case .scrollingScreenshot: String(localized: "Scrolling Screenshot")
        case .findPointer: String(localized: "Find My Mouse")
        case .pointerToWindow: String(localized: "Pointer to Active Window")
        case .pointerToNextDisplay: String(localized: "Pointer to Next Display")
        case .switchWindows: String(localized: "Window Switcher")
        case .toggleHiddenIcons: String(localized: "Show or Hide Menu Bar Icons")
        case .mouseJump: String(localized: "Mouse Jump")
        case .newNote: String(localized: "New Floating Note")
        case .toggleNotes: String(localized: "Show or Hide Floating Notes")
        case .radialMenu: String(localized: "Radial Menu")
        case .toggleClickRings: String(localized: "Click Rings")
        case .ejectDrives: String(localized: "Eject All External Drives")
        case .nextOutput: String(localized: "Switch Sound Output")
        case .showClipboardHistory: String(localized: "Clipboard History")
        case .toggleCameraMirror: String(localized: "Camera Mirror")
        case .windowLeftHalf: String(localized: "Left Half")
        case .windowRightHalf: String(localized: "Right Half")
        case .windowTopHalf: String(localized: "Top Half")
        case .windowBottomHalf: String(localized: "Bottom Half")
        case .windowLeftThird: String(localized: "Left Third")
        case .windowCenterThird: String(localized: "Center Third")
        case .windowRightThird: String(localized: "Right Third")
        case .windowLeftTwoThirds: String(localized: "Left Two Thirds")
        case .windowRightTwoThirds: String(localized: "Right Two Thirds")
        case .windowMaximize: String(localized: "Fill Screen")
        case .windowCenter: String(localized: "Center")
        case .windowNextDisplay: String(localized: "Move to Next Display")
        case .windowRestore: String(localized: "Put Back")
        }
    }

    var group: ShortcutGroup {
        switch self {
        case .toggleExtraDim, .toggleExtraBrightness, .disconnectDisplay, .reconnectDisplays, .nextFavoriteResolution, .togglePrivacyDim: .displays
        case .toggleMicMute, .nextOutput: .sound
        case .keyboardLightUp, .keyboardLightDown: .keyboard
        case .findPointer, .pointerToWindow, .pointerToNextDisplay, .mouseJump, .toggleClickRings: .pointer
        case .toggleFullScreenMenuBar, .toggleScreenShareSafe, .pickColor, .measurePixels, .pastePlainText, .extractText, .recordScreen, .scrollingScreenshot,
             .ejectDrives, .showClipboardHistory, .toggleCameraMirror, .toggleHiddenIcons, .newNote, .toggleNotes, .radialMenu: .tools
        case .toggleFocusDim, .switchWindows, .windowLeftHalf, .windowRightHalf, .windowTopHalf, .windowBottomHalf, .windowLeftThird, .windowCenterThird,
             .windowRightThird, .windowLeftTwoThirds, .windowRightTwoThirds, .windowMaximize, .windowCenter, .windowNextDisplay, .windowRestore: .windows
        }
    }
}

enum ShortcutClash: Equatable {
    case macOS
    case navaja(String)

    /// What else uses the shortcut. `others`: the other rows by name; `system`: the ones macOS has turned on.
    static func find(for shortcut: KeyboardShortcut, others: [(title: String, shortcut: KeyboardShortcut?)], system: [KeyboardShortcut]) -> ShortcutClash? {
        if let other = others.first(where: { $0.shortcut?.sameKeys(as: shortcut) == true }) { return .navaja(other.title) }
        return system.contains { $0.sameKeys(as: shortcut) } ? .macOS : nil
    }

    /// One of macOS's own. Its modifiers also say "fn" for arrow and function keys, which ours never do.
    static func system(keyCode: Int, modifiers: Int) -> KeyboardShortcut? {
        guard (0..<0xFFFF).contains(keyCode), modifiers >= 0 else { return nil }
        let known = KeyboardShortcut.carbonCommand | KeyboardShortcut.carbonShift | KeyboardShortcut.carbonOption | KeyboardShortcut.carbonControl
        return KeyboardShortcut(keyCode: UInt32(keyCode), carbonModifiers: UInt32(truncatingIfNeeded: modifiers) & known, keyLabel: "")
    }
}
