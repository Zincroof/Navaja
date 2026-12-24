import Foundation

/// The list of every Navaja shortcut: its groups, names and clashes.
enum ShortcutGroup: String, CaseIterable {
    case displays = "Displays", presets = "Presets", sound = "Sound and Mic", keyboard = "Keyboard Light"
    case windows = "Windows", workspaces = "Workspaces", pointer = "Pointer", tools = "Tools"
}

extension ShortcutAction {
    var title: String {
        switch self {
        case .keyboardLightUp: "Keyboard Light Up"
        case .keyboardLightDown: "Keyboard Light Down"
        case .toggleExtraDim: "Extra Dim"
        case .toggleExtraBrightness: "Extra Brightness"
        case .toggleFullScreenMenuBar: "Menu Bar in Full Screen"
        case .disconnectDisplay: "Disconnect Display Under Pointer"
        case .reconnectDisplays: "Reconnect All Displays"
        case .toggleFocusDim: "Focus"
        case .nextFavoriteResolution: "Next Favorite Resolution"
        case .toggleMicMute: "Mute Microphone"
        case .toggleScreenShareSafe: "Hide Private Things While Sharing"
        case .togglePrivacyDim: "Privacy Dim"
        case .pickColor: "Color Dropper"
        case .measurePixels: "Pixel Ruler"
        case .pastePlainText: "Paste as Plain Text"
        case .extractText: "Text Extractor"
        case .recordScreen: "Record Screen"
        case .scrollingScreenshot: "Scrolling Screenshot"
        case .findPointer: "Find My Mouse"
        case .pointerToWindow: "Pointer to Active Window"
        case .pointerToNextDisplay: "Pointer to Next Display"
        case .switchWindows: "Window Switcher"
        case .toggleHiddenIcons: "Show or Hide Menu Bar Icons"
        case .mouseJump: "Mouse Jump"
        case .newNote: "New Floating Note"
        case .toggleNotes: "Show or Hide Floating Notes"
        case .radialMenu: "Radial Menu"
        case .toggleClickRings: "Click Rings"
        case .ejectDrives: "Eject All External Drives"
        case .nextOutput: "Switch Sound Output"
        case .showClipboardHistory: "Clipboard History"
        case .toggleCameraMirror: "Camera Mirror"
        case .windowLeftHalf: "Left Half"
        case .windowRightHalf: "Right Half"
        case .windowTopHalf: "Top Half"
        case .windowBottomHalf: "Bottom Half"
        case .windowLeftThird: "Left Third"
        case .windowCenterThird: "Center Third"
        case .windowRightThird: "Right Third"
        case .windowLeftTwoThirds: "Left Two Thirds"
        case .windowRightTwoThirds: "Right Two Thirds"
        case .windowMaximize: "Fill Screen"
        case .windowCenter: "Center"
        case .windowNextDisplay: "Move to Next Display"
        case .windowRestore: "Put Back"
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
