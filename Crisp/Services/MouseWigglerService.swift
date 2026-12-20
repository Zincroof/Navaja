import AppKit
import CoreGraphics
import IOKit.pwr_mgt

/// Optional "Look Active" mouse wiggler for WFH sessions.
/// Zero cost when off: no timer runs until enabled. Uses IOPMAssertionDeclareUserActivity
/// plus a subtle 1px-and-back cursor nudge — no Accessibility permission required.
@MainActor
final class MouseWigglerService: ObservableObject {
    static let shared = MouseWigglerService()

    @Published var isEnabled: Bool = false {
        didSet {
            guard isEnabled != oldValue else { return }
            if isEnabled { start() } else { stop() }
        }
    }

    @Published var intervalSeconds: Int = 60 {
        didSet {
            let clamped = [15, 30, 60, 120].contains(intervalSeconds) ? intervalSeconds : 60
            if intervalSeconds != clamped { intervalSeconds = clamped; return }
            if isEnabled { restartTimer() }
        }
    }

    /// 0 = run until turned off manually; otherwise auto-stop after this many minutes.
    @Published var autoStopMinutes: Int = 60 {
        didSet {
            let clamped = [0, 30, 60, 120].contains(autoStopMinutes) ? autoStopMinutes : 60
            if autoStopMinutes != clamped { autoStopMinutes = clamped; return }
            if isEnabled { updateDeadline() }
        }
    }

    private var timer: Timer?
    private var deadline: Date?
    private var assertionID: IOPMAssertionID = 0

    private init() {}

    func stop() {
        timer?.invalidate()
        timer = nil
        deadline = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        if isEnabled { isEnabled = false }
    }

    private func start() {
        updateDeadline()
        restartTimer()
        nudge()
    }

    private func updateDeadline() {
        if autoStopMinutes > 0 {
            deadline = Date().addingTimeInterval(TimeInterval(autoStopMinutes * 60))
        } else {
            deadline = nil
        }
    }

    private func restartTimer() {
        timer?.invalidate()
        let interval = TimeInterval(intervalSeconds)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isEnabled else { return }
                if let deadline = self.deadline, Date() >= deadline {
                    self.stop()
                    return
                }
                self.nudge()
            }
        }
    }

    private func nudge() {
        // Declare user activity so macOS keeps the session active without blocking sleep rules when off.
        IOPMAssertionDeclareUserActivity(
            "Navaja Mouse Wiggler" as CFString,
            kIOPMUserActiveLocal,
            &assertionID
        )
        // Subtle 1px-and-back warp keeps pointer position unchanged.
        if let loc = CGEvent(source: nil)?.location {
            let nudged = CGPoint(x: loc.x + 1, y: loc.y)
            CGWarpMouseCursorPosition(nudged)
            CGWarpMouseCursorPosition(loc)
        }
    }
}
