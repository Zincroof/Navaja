import SwiftUI

extension Toggle {
    /// Hides the label beside a switch. On macOS 27 a switch with a hidden label no longer hears VoiceOver,
    /// Voice Control or Switch Control, so what a press does is said again here.
    func labelHidden(press: @escaping () -> Void) -> some View {
        labelsHidden().accessibilityAction(.default, press)
    }
}
