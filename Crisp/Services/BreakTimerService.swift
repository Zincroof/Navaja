import AppKit
import SwiftUI

/// Opt-in eye-strain / focus break timer (20-20-20, 25m focus, 50m deep work).
/// Zero cost when off: no timer exists until started, and no notification permission is needed.
@MainActor
final class BreakTimerService: ObservableObject {
    static let shared = BreakTimerService()

    enum Preset: Int, CaseIterable, Identifiable {
        case eyeBreak = 20
        case pomodoro = 25
        case deepWork = 50

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .eyeBreak: String(localized: "20 min (Eyes)")
            case .pomodoro: String(localized: "25 min (Focus)")
            case .deepWork: String(localized: "50 min (Focus)")
            }
        }

        var message: String {
            switch self {
            case .eyeBreak: String(localized: "Look at something 20 feet (6 m) away for 20 seconds.")
            case .pomodoro: String(localized: "Stand up and stretch for a few minutes.")
            case .deepWork: String(localized: "Take a 10-minute break.")
            }
        }
    }

    @Published var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            if isRunning { start() } else { stop() }
        }
    }

    @Published var preset: Preset = .eyeBreak {
        didSet {
            guard preset != oldValue else { return }
            if isRunning { restartCountdown() }
        }
    }

    @Published private(set) var secondsRemaining = 0

    /// A short warm glow instead of the reminder window.
    @Published var isGentle = UserDefaults.standard.bool(forKey: "navaja.breakTimer.gentle") {
        didSet { UserDefaults.standard.set(isGentle, forKey: "navaja.breakTimer.gentle") }
    }

    private var timer: Timer?
    private var reminderWindow: NSWindow?

    private init() {}

    var formattedRemaining: String {
        let mins = secondsRemaining / 60
        let secs = secondsRemaining % 60
        return String(format: "%d:%02d", mins, secs)
    }

    func snooze(minutes: Int = 5) {
        dismissReminder()
        secondsRemaining = max(60, minutes * 60)
        startTimerLoop()
    }

    func dismissAndRestart() {
        dismissReminder()
        restartCountdown()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        dismissReminder()
        secondsRemaining = 0
        if isRunning { isRunning = false }
    }

    private func start() {
        restartCountdown()
    }

    private func restartCountdown() {
        secondsRemaining = preset.rawValue * 60
        startTimerLoop()
    }

    private func startTimerLoop() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.secondsRemaining -= 1
                if self.secondsRemaining <= 0 {
                    self.timer?.invalidate()
                    self.timer = nil
                    if !self.isGentle {
                        self.showReminder()
                    } else if WarmPulse.isFullScreenAppInFront || MicCameraMonitorService.isMicrophoneRunning() || TypingFlowShieldService.shared.shouldSuppressInterruptions {
                        self.snooze(minutes: 1)  // a film, a game or a call: wait until it is over
                    } else {
                        WarmPulse.show()
                        self.restartCountdown()
                    }
                }
            }
        }
    }

    private func showReminder() {
        guard reminderWindow == nil else { return }
        let host = NSHostingController(rootView: BreakReminderView(service: self))
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.borderless]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 320, height: 170))
        if let screen = NSScreen.main {
            window.setFrameOrigin(NSPoint(x: screen.frame.midX - 160, y: screen.frame.midY - 85))
        }
        reminderWindow = window
        window.orderFrontRegardless()
    }

    private func dismissReminder() {
        reminderWindow?.orderOut(nil)
        reminderWindow = nil
    }
}

private struct BreakReminderView: View {
    @ObservedObject var service: BreakTimerService

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("Time for a Break")
                .font(.headline)
            Text(service.preset.message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Snooze 5m") { service.snooze(minutes: 5) }
                Button("Next Round") { service.dismissAndRestart() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 320, height: 170)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A warm tint that comes and goes over three seconds on every display.
@MainActor
enum WarmPulse {
    static func show() {
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = NSColor(red: 1, green: 0.55, blue: 0.15, alpha: 1)
            window.alphaValue = 0
            window.level = .screenSaver
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            window.orderFrontRegardless()
            Task {
                await NSAnimationContext.runAnimationGroup { $0.duration = 1.2; window.animator().alphaValue = 0.22 }
                try? await Task.sleep(for: .milliseconds(600))
                await NSAnimationContext.runAnimationGroup { $0.duration = 1.2; window.animator().alphaValue = 0 }
                window.orderOut(nil)
            }
        }
    }

    static var isFullScreenAppInFront: Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let displays = NSScreen.screens.map { CGDisplayBounds($0.displayID) }
        return list.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return displays.contains(rect)
        }
    }
}
