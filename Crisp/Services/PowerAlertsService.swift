import Foundation
import IOKit.ps

/// Speaks up once when a wireless device runs low, or when a charger or cable is slower than usual.
/// Checks devices every ten minutes and the charger only when one is plugged in, and only while turned on.
@MainActor
final class PowerAlertsService: ObservableObject {
    static let shared = PowerAlertsService()

    private enum Keys {
        static let batteries = "navaja.powerAlerts.batteries", charger = "navaja.powerAlerts.charger", usual = "navaja.powerAlerts.usualWatts"
    }

    @Published var watchesBatteries: Bool { didSet { UserDefaults.standard.set(watchesBatteries, forKey: Keys.batteries); updateBatteries() } }
    @Published var watchesCharger: Bool { didSet { UserDefaults.standard.set(watchesCharger, forKey: Keys.charger); updateCharger() } }

    var isOn: Bool { watchesBatteries || watchesCharger }

    private var timer: Timer?
    private var told: Set<String> = []
    private var source: CFRunLoopSource?
    private var wasPluggedIn = false
    private var chargerCheck: Task<Void, Never>?

    private init() {
        watchesBatteries = UserDefaults.standard.bool(forKey: Keys.batteries)
        watchesCharger = UserDefaults.standard.bool(forKey: Keys.charger)
        updateBatteries()
        updateCharger()
    }

    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: Keys.batteries) || UserDefaults.standard.bool(forKey: Keys.charger) { _ = shared }
    }

    // MARK: Devices

    private func updateBatteries() {
        timer?.invalidate()
        timer = nil
        told = []
        guard watchesBatteries else { return }
        let timer = Timer(timeInterval: 600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkBatteries() } }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Devices need a moment to report after launch.
        Task { try? await Task.sleep(for: .seconds(20)); if watchesBatteries { checkBatteries() } }
    }

    private func checkBatteries() {
        let logitech = LogitechMouseService.shared.battery
        Task {
            var levels = await Task.detached { Self.deviceLevels() }.value
            if let logitech { levels[String(localized: "Logitech mouse")] = logitech }
            let result = AlertsCore.lowBatteries(levels, alreadyTold: told)
            told = result.told
            guard watchesBatteries, !result.tell.isEmpty else { return }
            let names = result.tell.map { "\($0) \(levels[$0] ?? 0)%" }.joined(separator: ", ")
            QuickToast.show(String(localized: "Low battery: \(names)"), symbol: "battery.25percent")
        }
    }

    /// Bluetooth keyboards, mice and trackpads that report a battery level to macOS.
    nonisolated static func deviceLevels() -> [String: Int] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var levels: [String: Int] = [:]
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            if let percent = value("BatteryPercent") as? Int, let name = value("Product") as? String { levels[name] = percent }
        }
        return levels
    }

    // MARK: Charger

    private func updateCharger() {
        if watchesCharger, source == nil {
            wasPluggedIn = PowerReader.battery()?.isPluggedIn ?? false
            source = IOPSNotificationCreateRunLoopSource({ _ in
                MainActor.assumeIsolated { PowerAlertsService.shared.powerChanged() }
            }, nil)?.takeRetainedValue()
            if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
            if wasPluggedIn { checkCharger() }
        } else if !watchesCharger, let old = source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), old, .defaultMode)
            source = nil
            chargerCheck?.cancel()
        }
    }

    private func powerChanged() {
        let isPluggedIn = PowerReader.battery()?.isPluggedIn ?? false
        defer { wasPluggedIn = isPluggedIn }
        if isPluggedIn, !wasPluggedIn { checkCharger() }
        if !isPluggedIn { chargerCheck?.cancel() }
    }

    private func checkCharger() {
        chargerCheck?.cancel()
        chargerCheck = Task {
            // The charger and the Mac settle on a power level first.
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            let (battery, ports) = await Task.detached { (PowerReader.battery(), PowerReader.ports()) }.value
            guard !Task.isCancelled, let battery, battery.isPluggedIn else { return }
            let usual = UserDefaults.standard.integer(forKey: Keys.usual)
            let watts = battery.adapterWatts
            let cable = ports.first { $0.inUse != nil }?.limitedByCable
            if let watts, watts > usual { UserDefaults.standard.set(watts, forKey: Keys.usual) }
            switch AlertsCore.chargerNote(watts: watts, usual: usual, cable: cable) {
            case .limitingCable(let charger, let cable):
                QuickToast.show(String(localized: "This cable carries \(cable) W. Your charger can give \(charger) W."), symbol: "cable.connector")
            case .slowCharger(let watts, let usual):
                QuickToast.show(String(localized: "Slow charger: \(watts) W. You have used one with \(usual) W."), symbol: "bolt.trianglebadge.exclamationmark")
            case nil: break
            }
        }
    }
}
