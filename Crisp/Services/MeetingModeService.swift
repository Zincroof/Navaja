import Combine
import Foundation

/// One-click, auto-reversible meeting preparation.
/// Dormant by default: zero timers and zero background activity until started.
@MainActor
final class MeetingModeService: ObservableObject {
    static let shared = MeetingModeService()

    @Published var options: MeetingModeCore.Options {
        didSet { saveOptions() }
    }

    @Published private(set) var snapshot: MeetingModeCore.Snapshot? {
        didSet { saveSnapshot() }
    }

    @Published private(set) var remainingSeconds: Int?

    var isActive: Bool { snapshot != nil }

    private enum Keys {
        static let options = "navaja.meetingMode.options"
        static let snapshot = "navaja.meetingMode.snapshot"
    }

    private var timer: Timer?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Keys.options),
           let decoded = try? JSONDecoder().decode(MeetingModeCore.Options.self, from: data) {
            self.options = decoded
        } else {
            self.options = MeetingModeCore.Options()
        }

        if let data = UserDefaults.standard.data(forKey: Keys.snapshot),
           let decoded = try? JSONDecoder().decode(MeetingModeCore.Snapshot.self, from: data) {
            self.snapshot = decoded
            updateRemaining()
            if decoded.autoEndMinutes > 0 {
                startTimer()
            }
        }
    }

    func start() {
        guard snapshot == nil else { return }

        let wasKeepAwakeActive: Bool? = (options.keepAwake && !KeepAwakeService.isDisabledByPolicy)
            ? KeepAwakeService.shared.isActive
            : nil
        let wasGrayscaleEnabled: Bool? = (options.disableGrayscale && GrayscaleService.shared.isSupported)
            ? GrayscaleService.shared.isEnabled
            : nil
        let wasMicMuted: Bool? = (options.muteMicOnStart && MicMuteService.shared.isSupported)
            ? MicMuteService.shared.isMuted
            : nil
        let wasDesktopIconsVisible: Bool? = options.hideDesktopIcons
            ? Self.readDesktopIconsVisible()
            : nil

        // Persist the rollback snapshot before mutating any system setting.
        let safeMinutes = MeetingModeCore.isValidAutoEndMinutes(options.autoEndMinutes) ? options.autoEndMinutes : 0
        snapshot = MeetingModeCore.Snapshot(
            wasKeepAwakeActive: wasKeepAwakeActive,
            wasGrayscaleEnabled: wasGrayscaleEnabled,
            wasMicMuted: wasMicMuted,
            wasDesktopIconsVisible: wasDesktopIconsVisible,
            startedAt: Date(),
            autoEndMinutes: safeMinutes
        )

        if let previous = wasKeepAwakeActive, !previous {
            KeepAwakeService.shared.setActive(true)
        }
        if let previous = wasGrayscaleEnabled, previous {
            GrayscaleService.shared.setEnabled(false)
        }
        if let previous = wasMicMuted, !previous {
            MicMuteService.shared.setMuted(true)
        }
        if let previous = wasDesktopIconsVisible, previous {
            Self.setDesktopIconsVisible(false)
        }

        updateRemaining()
        if safeMinutes > 0 {
            startTimer()
        }
    }

    func stop() {
        guard let current = snapshot else { return }
        stopTimer()

        if let restoreKeepAwake = MeetingModeCore.restoreKeepAwakeValue(snapshot: current) {
            KeepAwakeService.shared.setActive(restoreKeepAwake)
        }
        if let restoreGrayscale = MeetingModeCore.restoreGrayscaleValue(snapshot: current),
           GrayscaleService.shared.isSupported {
            GrayscaleService.shared.setEnabled(restoreGrayscale)
        }
        if let restoreMicMuted = MeetingModeCore.restoreMicMuteValue(snapshot: current),
           MicMuteService.shared.isSupported {
            MicMuteService.shared.setMuted(restoreMicMuted)
        }
        if let restoreIconsVisible = MeetingModeCore.restoreDesktopIconsValue(snapshot: current) {
            Self.setDesktopIconsVisible(restoreIconsVisible)
        }

        snapshot = nil
        remainingSeconds = nil
    }

    func extend(minutes: Int = 15) {
        guard var current = snapshot, current.autoEndMinutes > 0, minutes > 0 else { return }
        current.autoEndMinutes = min(240, current.autoEndMinutes + minutes)
        snapshot = current
        updateRemaining()
    }

    func restoreOnQuit() {
        if isActive {
            stop()
        }
    }

    private func startTimer() {
        stopTimer()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        updateRemaining()
        if let remaining = remainingSeconds, remaining <= 0 {
            stop()
        }
    }

    private func updateRemaining() {
        guard let snapshot else {
            remainingSeconds = nil
            return
        }
        remainingSeconds = MeetingModeCore.remainingSeconds(
            from: snapshot.startedAt,
            autoEndMinutes: snapshot.autoEndMinutes
        )
    }

    private func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: Keys.options)
        }
    }

    private func saveSnapshot() {
        if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: Keys.snapshot)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.snapshot)
        }
    }

    private nonisolated static func readDesktopIconsVisible() -> Bool {
        guard let value = CFPreferencesCopyAppValue("CreateDesktop" as CFString, "com.apple.finder" as CFString) else {
            return true
        }
        return (value as? Bool) ?? true
    }

    private nonisolated static func setDesktopIconsVisible(_ visible: Bool) {
        CFPreferencesSetAppValue("CreateDesktop" as CFString, visible as CFBoolean, "com.apple.finder" as CFString)
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Finder"]
        try? process.run()
    }
}
