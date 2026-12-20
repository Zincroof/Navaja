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
            case .eyeBreak: "20 min (Eye Break)"
            case .pomodoro: "25 min (Focus)"
            case .deepWork: "50 min (Deep Work)"
            }
        }

        var message: String {
            switch self {
            case .eyeBreak: "Look 20 feet away for 20 seconds to rest your eyes."
            case .pomodoro: "Nice focus session — stretch and grab some water."
            case .deepWork: "Big block complete — take a 10-minute breather."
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
                    self.showReminder()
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
