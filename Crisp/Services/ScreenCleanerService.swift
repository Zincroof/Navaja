import AppKit
import Foundation

/// Full-screen solid matte black wipe overlay across every connected display
/// so dust and smudges show clearly while cleaning. Click or press Escape to exit.
/// Zero background timers, zero permissions.
@MainActor
final class ScreenCleanerService: ObservableObject {
    static let shared = ScreenCleanerService()

    @Published private(set) var isActive = false

    private var windows: [NSWindow] = []
    private var keyMonitor: Any?

    private init() {}

    func toggle() {
        if isActive { stop() } else { start() }
    }

    func start() {
        guard !isActive else { return }
        isActive = true

        for screen in NSScreen.screens {
            let window = CleanerWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false,
                screen: screen
            )
            window.level = .screenSaver
            window.backgroundColor = .black
            window.isOpaque = true
            window.hasShadow = false
            window.ignoresMouseEvents = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.contentView = CleanerView { [weak self] in
                self?.stop()
            }
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.stop()
                return nil
            }
            return nil
        }

        NSCursor.hide()
        NSApp.activate(ignoringOtherApps: true)
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()
        NSCursor.unhide()
    }

    private final class CleanerWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
    }

    private final class CleanerView: NSView {
        private let onExit: () -> Void
        private let hintLabel: NSTextField

        init(onExit: @escaping () -> Void) {
            self.onExit = onExit
            self.hintLabel = NSTextField(labelWithString: String(localized: "Press Esc or double-click to close"))
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor

            hintLabel.textColor = NSColor.white.withAlphaComponent(0.28)
            hintLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            hintLabel.translatesAutoresizingMaskIntoConstraints = false
            addSubview(hintLabel)

            NSLayoutConstraint.activate([
                hintLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
                hintLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -36)
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount >= 2 {
                onExit()
            }
        }
    }
}
