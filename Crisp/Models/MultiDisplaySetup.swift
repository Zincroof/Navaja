import Foundation

/// Where macOS keeps the menu bar on screen. System Settings offers the same four
/// combinations as one list; two switches say the same thing in plainer words.
struct MenuBarVisibility: Equatable {
    var onDesktop: Bool
    var inFullScreen: Bool

    /// Control Center's "AutoHideMenuBarOption": hide always, on the desktop only, in
    /// full screen only, never (order read from ControlCenterSettings on macOS 27.2).
    var autoHideOption: Int {
        switch (onDesktop, inFullScreen) {
        case (false, false): 0
        case (false, true): 1
        case (true, false): 2
        case (true, true): 3
        }
    }
}

/// Ready-made answers to "how should my monitors behave?".
enum MultiDisplaySetup: CaseIterable {
    case focusAndReference, everythingInView, oneBigDesktop

    var separateSpaces: Bool { self != .oneBigDesktop }
    var menuBar: MenuBarVisibility {
        MenuBarVisibility(onDesktop: true, inFullScreen: self == .everythingInView)
    }

    static func matching(separateSpaces: Bool, menuBar: MenuBarVisibility) -> MultiDisplaySetup? {
        allCases.first { $0.separateSpaces == separateSpaces && $0.menuBar == menuBar }
    }
}
