import Foundation

/// One-click Café / Flight Battery Mode.
/// Saves the built-in display's brightness and Extra Brightness state, lowers brightness
/// to a battery-friendly target (without raising it if already lower), and restores cleanly
/// when switched off — even across app relaunches. Zero background timers or permissions.
@MainActor
final class BatteryModeService: ObservableObject {
    static let shared = BatteryModeService()

    private struct Snapshot: Codable {
        let displayUUID: String
        let brightness: Double
        let boostWasEnabled: Bool
    }

    private let activeKey = "navaja.batteryMode.active"
    private let targetKey = "navaja.batteryMode.targetPercent"
    private let snapshotKey = "navaja.batteryMode.snapshot"
    private var transitionTask: Task<Void, Never>?

    @Published private(set) var isActive: Bool
    @Published var targetPercent: Int {
        didSet {
            let clamped = min(max(targetPercent, 20), 80)
            if targetPercent != clamped { targetPercent = clamped }
            UserDefaults.standard.set(targetPercent, forKey: targetKey)
        }
    }
    @Published private(set) var statusMessage: String?

    private init() {
        let defaults = UserDefaults.standard
        let savedTarget = defaults.integer(forKey: targetKey)
        self.targetPercent = savedTarget == 0 ? 45 : min(max(savedTarget, 20), 80)
        self.isActive = defaults.bool(forKey: activeKey)
    }

    func setActive(_ enable: Bool, displays: [DisplayInfo]) {
        guard enable != isActive else { return }
        if enable {
            activate(displays: displays)
        } else {
            deactivate(displays: displays)
        }
    }

    func reapplyCapIfActive(displays: [DisplayInfo]) {
        guard isActive, let builtin = displays.first(where: { $0.isBuiltin }) else { return }
        let target = Double(targetPercent)
        guard builtin.brightness > target else { return }
        transitionTask?.cancel()
        statusMessage = String(localized: "Battery Mode is on. Brightness limit: \(targetPercent)%.")
        transitionTask = Task { @MainActor in
            guard !Task.isCancelled else { return }
            await BrightnessService.shared.setBrightness(target, for: builtin, isAutoAdjust: false)
        }
    }

    private func activate(displays: [DisplayInfo]) {
        guard let builtin = displays.first(where: { $0.isBuiltin }) else {
            statusMessage = String(localized: "This Mac has no built-in display.")
            return
        }

        transitionTask?.cancel()

        let boostWasEnabled = BrightnessBoostService.shared.isEnabled(for: builtin)
        let snapshot = Snapshot(
            displayUUID: builtin.displayUUID,
            brightness: min(max(builtin.brightness, 0), 100),
            boostWasEnabled: boostWasEnabled
        )
        saveSnapshot(snapshot)

        isActive = true
        UserDefaults.standard.set(true, forKey: activeKey)
        let target = Double(targetPercent)
        let shouldLower = builtin.brightness > target

        statusMessage = boostWasEnabled || shouldLower
            ? String(localized: "Battery Mode is on. Brightness is limited to \(targetPercent)% and Extra Brightness is off.")
            : String(localized: "Battery Mode is on. Brightness is already \(targetPercent)% or lower.")

        transitionTask = Task { @MainActor in
            if boostWasEnabled {
                _ = await BrightnessBoostService.shared.setEnabled(false, for: builtin)
            }
            guard !Task.isCancelled else { return }
            if shouldLower {
                await BrightnessService.shared.setBrightness(target, for: builtin, isAutoAdjust: false)
            }
        }
    }

    private func deactivate(displays: [DisplayInfo]) {
        transitionTask?.cancel()
        let snapshot = loadSnapshot()
        clearSnapshot()
        isActive = false
        UserDefaults.standard.set(false, forKey: activeKey)

        guard let snapshot,
              let display = displays.first(where: { $0.displayUUID == snapshot.displayUUID }) else {
            statusMessage = String(localized: "Battery Mode off.")
            return
        }

        statusMessage = String(localized: "Battery Mode is off. Your display settings are back.")
        transitionTask = Task { @MainActor in
            await BrightnessService.shared.setBrightness(snapshot.brightness, for: display, isAutoAdjust: false)
            guard !Task.isCancelled else { return }
            if snapshot.boostWasEnabled {
                _ = await BrightnessBoostService.shared.setEnabled(true, for: display)
            }
        }
    }

    private func saveSnapshot(_ snapshot: Snapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: snapshotKey)
        }
    }

    private func loadSnapshot() -> Snapshot? {
        guard let data = UserDefaults.standard.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    private func clearSnapshot() {
        UserDefaults.standard.removeObject(forKey: snapshotKey)
    }
}
