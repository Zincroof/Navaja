import AppKit
@preconcurrency import CoreBluetooth
import IOKit

/// Turns Bluetooth off while the Mac sleeps and on again when it wakes, so headphones in a bag
/// stay free for the phone. It hears only sleep and wake.
@MainActor
final class BluetoothSleepService: NSObject, ObservableObject {
    static let shared = BluetoothSleepService()

    private enum Keys {
        static let on = "navaja.bluetoothSleep.enabled", always = "navaja.bluetoothSleep.evenWithKeyboard", off = "navaja.bluetoothSleep.isOff"
    }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            if isEnabled { ask() }
            update()
        }
    }
    /// Off, Bluetooth stays on while a Bluetooth keyboard or mouse may have to wake the Mac.
    @Published var evenWithKeyboard = UserDefaults.standard.bool(forKey: Keys.always) {
        didSet { UserDefaults.standard.set(evenWithKeyboard, forKey: Keys.always) }
    }
    @Published private(set) var isDenied = false

    private typealias GetPower = @convention(c) () -> Int32
    private typealias SetPower = @convention(c) (Int32) -> Void
    /// Private, so it may be gone one day: the tweak then says it is not available.
    private static let framework = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)
    private static let getPower = dlsym(framework, "IOBluetoothPreferenceGetControllerPowerState").map { unsafeBitCast($0, to: GetPower.self) }
    private static let setPower = dlsym(framework, "IOBluetoothPreferenceSetControllerPowerState").map { unsafeBitCast($0, to: SetPower.self) }
    static var isAvailable: Bool { getPower != nil && setPower != nil }

    private var tokens: [NSObjectProtocol] = []
    private var manager: CBCentralManager?
    private var isAllowed: Bool { CBManager.authorization == .allowedAlways }

    private override init() { super.init() }

    func start() {
        // Navaja may have quit while the Mac slept.
        if UserDefaults.standard.bool(forKey: Keys.off) { turnOn() }
        update()
    }

    private func update() {
        let center = NSWorkspace.shared.notificationCenter
        tokens.forEach(center.removeObserver)
        tokens = []
        isDenied = isEnabled && [.denied, .restricted].contains(CBManager.authorization)
        guard isEnabled, Self.isAvailable else { return }
        tokens = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { BluetoothSleepService.shared.sleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { BluetoothSleepService.shared.turnOn() }
            }
        ]
    }

    /// macOS ends an app that touches Bluetooth without saying why, so its question comes first.
    private func ask() {
        guard CBManager.authorization == .notDetermined, manager == nil,
              Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else { return }
        manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    private func sleep() {
        guard isAllowed, let getPower = Self.getPower, let setPower = Self.setPower,
              TweaksCore.turnsBluetoothOff(isOn: getPower() == 1, hasKeyboardOrMouse: Self.hasKeyboardOrMouse(), evenWithKeyboard: evenWithKeyboard) else { return }
        UserDefaults.standard.set(true, forKey: Keys.off)
        setPower(0)
    }

    /// Only when this tweak turned it off.
    private func turnOn() {
        guard UserDefaults.standard.bool(forKey: Keys.off), isAllowed, let setPower = Self.setPower else { return }
        setPower(1)
        UserDefaults.standard.set(false, forKey: Keys.off)
    }

    private static func hasKeyboardOrMouse() -> Bool {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard (value("Transport") as? String)?.hasPrefix("Bluetooth") == true, value("PrimaryUsagePage") as? Int == 1 else { continue }
            if [1, 2, 6].contains(value("PrimaryUsage") as? Int ?? 0) { return true }  // pointer, mouse, keyboard
        }
        return false
    }
}

extension BluetoothSleepService: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard CBManager.authorization != .notDetermined else { return }
            manager = nil
            update()
        }
    }
}
