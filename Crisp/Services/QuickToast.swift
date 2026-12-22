import AppKit
import SwiftUI

/// A short message near the bottom of the screen with the pointer, for tools run from a shortcut.
@MainActor
enum QuickToast {
    private static var panel: NSPanel?
    private static var hide: Task<Void, Never>?

    static func show(_ text: String, symbol: String, seconds: Double = 1.8) {
        hide?.cancel()
        panel?.orderOut(nil)
        let view = NSHostingView(rootView: Label(text, systemImage: symbol)
            .font(.system(size: 13, weight: .medium))
            .lineLimit(2)
            .frame(maxWidth: 420)
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule()))
        let size = view.fittingSize
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let new = NSPanel(contentRect: NSRect(x: area.midX - size.width / 2, y: area.minY + 80, width: size.width, height: size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.isOpaque = false
        new.backgroundColor = .clear
        new.level = .statusBar
        new.ignoresMouseEvents = true
        new.isReleasedWhenClosed = false
        new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        new.contentView = view
        new.orderFrontRegardless()
        panel = new
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        hide = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
            panel = nil
        }
    }
}
