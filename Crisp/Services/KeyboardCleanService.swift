import AppKit
import CoreGraphics
import SwiftUI

/// Temporarily swallows keyboard input so you can wipe down your keyboard safely.
/// Zero cost when off: no event tap or timer exists until locked.
/// Shows a floating countdown panel with an "Unlock Now" mouse button so you are never stuck.
@MainActor
final class KeyboardCleanService: ObservableObject {
    static let shared = KeyboardCleanService()

    @Published private(set) var isLocked = false
    @Published private(set) var secondsRemaining = 0
    @Published private(set) var statusMessage: String?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var countdownTimer: Timer?
    private var overlayWindow: NSWindow?

    private init() {}

    func lock(seconds: Int = 30) {
        guard !isLocked else { return }
        statusMessage = nil

        guard AXIsProcessTrusted() else {
            statusMessage = String(localized: "Allow Accessibility in System Settings to lock the keyboard.")
            return
        }

        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout {
                Task { @MainActor in KeyboardCleanService.shared.reenableTapIfLocked() }
                return Unmanaged.passUnretained(event)
            }
            if type == .tapDisabledByUserInput {
                Task { @MainActor in KeyboardCleanService.shared.unlock() }
                return Unmanaged.passUnretained(event)
            }
            return nil
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: nil
        ) else {
            statusMessage = String(localized: "Could not lock the keyboard. Check Accessibility in System Settings.")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isLocked = true
        secondsRemaining = max(5, seconds)
        showOverlay()

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isLocked else { return }
                self.secondsRemaining -= 1
                if self.secondsRemaining <= 0 {
                    self.unlock()
                }
            }
        }
    }

    private func reenableTapIfLocked() {
        guard isLocked, let tap = eventTap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func unlock() {
        countdownTimer?.invalidate()
        countdownTimer = nil

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }

        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        isLocked = false
        secondsRemaining = 0
    }

    private func showOverlay() {
        let host = NSHostingController(rootView: KeyboardCleanOverlay(service: self))
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.borderless]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 300, height: 156))
        if let screen = NSScreen.main {
            let x = screen.frame.midX - 150
            let y = screen.frame.midY - 78
            window.setFrameOrigin(NSPoint(x: x, y: y))
        }
        overlayWindow = window
        window.orderFrontRegardless()
    }
}

private struct KeyboardCleanOverlay: View {
    @ObservedObject var service: KeyboardCleanService

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "keyboard")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("Keyboard Locked for Cleaning")
                .font(.headline)
            Text("Unlocks automatically in \(service.secondsRemaining)s")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Button("Unlock Now") {
                service.unlock()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(20)
        .frame(width: 300, height: 156)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
