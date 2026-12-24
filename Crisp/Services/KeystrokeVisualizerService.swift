import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import SwiftUI

/// KeyCastr-style opt-in floating keystroke visualizer for demos and recordings.
/// Off by default: zero event tap, zero overlays, never persists or logs keystrokes.
@MainActor
final class KeystrokeVisualizerService: ObservableObject {
    static let shared = KeystrokeVisualizerService()

    @Published var isEnabled = false {
        didSet {
            if isEnabled {
                start()
            } else {
                stop()
            }
        }
    }
    @Published private(set) var statusMessage: String?
    @Published fileprivate(set) var currentLabel = ""

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var overlayWindow: NSWindow?
    private var hideWorkItem: DispatchWorkItem?
    private let hideDelay: TimeInterval = 1.4

    private init() {}

    func start() {
        guard eventTap == nil else { return }
        guard AXIsProcessTrusted() else {
            statusMessage = String(localized: "Allow Accessibility and Input Monitoring in System Settings to show keystrokes.")
            isEnabled = false
            return
        }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: keystrokeTapCallback,
            userInfo: nil
        ) else {
            statusMessage = String(localized: "Could not start. Check Accessibility and Input Monitoring in System Settings.")
            isEnabled = false
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            statusMessage = String(localized: "Could not start. Try again.")
            isEnabled = false
            return
        }

        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        statusMessage = String(localized: "Showing keystrokes. Nothing is saved. Pauses in password fields.")
    }

    func stop() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        currentLabel = ""
        statusMessage = nil
    }

    fileprivate func reenableTapIfNeeded() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    fileprivate func showKeystroke(_ text: String) {
        guard isEnabled, !text.isEmpty else { return }
        currentLabel = text
        ensureOverlayWindow()
        overlayWindow?.orderFrontRegardless()

        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.overlayWindow?.orderOut(nil)
                self?.currentLabel = ""
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + hideDelay, execute: item)
    }

    private func ensureOverlayWindow() {
        if let overlayWindow {
            position(overlayWindow)
            return
        }
        let host = NSHostingView(rootView: KeystrokePillView(service: self))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 64),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.ignoresMouseEvents = true
        window.hasShadow = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.contentView = host
        position(window)
        overlayWindow = window
    }

    private func position(_ window: NSWindow) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = window.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY + 48
        )
        window.setFrameOrigin(origin)
    }
}

private struct KeystrokePillView: View {
    @ObservedObject var service: KeystrokeVisualizerService

    var body: some View {
        HStack {
            Spacer()
            if !service.currentLabel.isEmpty {
                Text(service.currentLabel)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.82))
                    )
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private func keystrokeTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        Task { @MainActor in
            KeystrokeVisualizerService.shared.reenableTapIfNeeded()
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .keyDown else { return Unmanaged.passUnretained(event) }
    // Never display keystrokes when macOS Secure Event Input is active (password fields, sudo, vaults).
    if IsSecureEventInputEnabled() {
        return Unmanaged.passUnretained(event)
    }
    let label = formatKeystroke(event: event)
    if !label.isEmpty {
        Task { @MainActor in
            KeystrokeVisualizerService.shared.showKeystroke(label)
        }
    }
    return Unmanaged.passUnretained(event)
}

private func formatKeystroke(event: CGEvent) -> String {
    var parts = ""
    let flags = event.flags
    if flags.contains(.maskControl) { parts += "⌃" }
    if flags.contains(.maskAlternate) { parts += "⌥" }
    if flags.contains(.maskShift) { parts += "⇧" }
    if flags.contains(.maskCommand) { parts += "⌘" }

    let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
    let special: [Int: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc",
        76: "⌤", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
    if let named = special[keyCode] {
        return parts + named
    }

    var length = 0
    var chars = [UniChar](repeating: 0, count: 4)
    event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
    guard length > 0 else { return "" }
    let text = String(utf16CodeUnits: chars, count: length).uppercased()
    // Avoid showing single bare control characters.
    if text.unicodeScalars.allSatisfy({ CharacterSet.controlCharacters.contains($0) }) {
        return ""
    }
    return parts + text
}
