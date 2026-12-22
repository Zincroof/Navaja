import AppKit
import CoreAudio
import Foundation

/// Uses the speakers and microphone highest on the user's lists when devices come and go, and steps
/// through outputs with a shortcut. A choice made by hand stands until the next device connects or leaves.
/// Listens only while a list is turned on.
@MainActor
final class AudioPriorityService: ObservableObject {
    static let shared = AudioPriorityService()
    typealias Device = AudioPriorityCore.Device
    enum Kind: CaseIterable { case output, input }

    private enum Keys {
        static let outputOn = "navaja.audioPriority.output", inputOn = "navaja.audioPriority.input"
        static let outputs = "navaja.audioPriority.outputs", inputs = "navaja.audioPriority.inputs"
        static let skipped = "navaja.outputCycle.skipped"
    }

    @Published var ordersOutputs = UserDefaults.standard.bool(forKey: Keys.outputOn) {
        didSet { UserDefaults.standard.set(ordersOutputs, forKey: Keys.outputOn); changed(.output, on: ordersOutputs) }
    }
    @Published var ordersInputs = UserDefaults.standard.bool(forKey: Keys.inputOn) {
        didSet { UserDefaults.standard.set(ordersInputs, forKey: Keys.inputOn); changed(.input, on: ordersInputs) }
    }
    @Published private(set) var outputs = saved(Keys.outputs)
    @Published private(set) var inputs = saved(Keys.inputs)
    /// Outputs the shortcut passes over.
    @Published var skipped = Set(UserDefaults.standard.stringArray(forKey: Keys.skipped) ?? []) {
        didSet { UserDefaults.standard.set(skipped.sorted(), forKey: Keys.skipped) }
    }

    var isOn: Bool { ordersOutputs || ordersInputs }

    private var listener: AudioObjectPropertyListenerBlock?
    private var present: [Kind: [String]] = [:]
    private var added: [Kind: Set<String>] = [:]
    private var settle: Task<Void, Never>?
    /// macOS makes its own choice up to a few seconds after a device connects.
    private var settlesUntil = Date.distantPast
    private var ruleHoldsUntil = Date.distantPast

    private init() { update() }

    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: Keys.outputOn) || UserDefaults.standard.bool(forKey: Keys.inputOn) { _ = shared }
    }

    // MARK: - Lists

    func list(_ kind: Kind) -> [Device] { kind == .output ? outputs : inputs }

    func setList(_ devices: [Device], _ kind: Kind) {
        if kind == .output { outputs = devices } else { inputs = devices }
        UserDefaults.standard.set(try? JSONEncoder().encode(devices), forKey: kind == .output ? Keys.outputs : Keys.inputs)
        if kind == .output ? ordersOutputs : ordersInputs { apply(kind) }
    }

    private static func saved(_ key: String) -> [Device] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Device].self, from: $0) } ?? []
    }

    private func changed(_ kind: Kind, on: Bool) {
        if on, list(kind).isEmpty {
            // Begins with what is in use now, so turning it on changes nothing by itself.
            let devices = Self.devices(kind), current = Self.current(kind)
            setList(devices.filter { $0.uid == current } + devices.filter { $0.uid != current }, kind)
        }
        update()
        if on { apply(kind) }
    }

    // MARK: - Following devices

    private func update() {
        let selectors = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice]
        if isOn, listener == nil {
            for kind in Kind.allCases { present[kind] = Self.devices(kind).map(\.uid) }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.devicesChanged() } }
            for selector in selectors {
                var address = HAL.address(selector)
                AudioObjectAddPropertyListenerBlock(HAL.system, &address, .main, block)
            }
            listener = block
        } else if !isOn, let block = listener {
            for selector in selectors {
                var address = HAL.address(selector)
                AudioObjectRemovePropertyListenerBlock(HAL.system, &address, .main, block)
            }
            listener = nil
            settle?.cancel()
        }
    }

    private func devicesChanged() {
        for kind in Kind.allCases {
            let now = Self.devices(kind).map(\.uid), before = present[kind] ?? []
            guard Set(now) != Set(before) else { continue }
            present[kind] = now
            added[kind] = Set(now).subtracting(before)
            settlesUntil = .now + 4
        }
        // Outside that time the change was the user's own, or another app's, and stands.
        guard Date.now < settlesUntil else { return }
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            if ordersOutputs { apply(.output) }
            if ordersInputs { apply(.input) }
        }
    }

    private func apply(_ kind: Kind) {
        if kind == .output, Date.now < ruleHoldsUntil { return }
        let pick = AudioPriorityCore.choice(order: list(kind).map(\.uid), present: Self.devices(kind).map(\.uid), current: Self.current(kind),
                                            added: Date.now < settlesUntil ? added[kind] ?? [] : [], keepsNew: kind == .output)
        if let pick { Self.use(pick, kind) }
    }

    /// An automatic setup chose the output. It is the more specific wish, so it wins.
    func ruleChoseOutput() { ruleHoldsUntil = .now + 10 }

    // MARK: - Shortcut

    func nextOutput() {
        let devices = Self.devices(.output)
        guard let pick = AudioPriorityCore.next(after: Self.current(.output), order: outputs.map(\.uid), present: devices.map(\.uid), skipped: skipped),
              let device = devices.first(where: { $0.uid == pick }) else {
            QuickToast.show(String(localized: "No other speakers or headphones connected"), symbol: "hifispeaker")
            return
        }
        settlesUntil = .distantPast  // chosen by hand
        settle?.cancel()
        if Self.use(pick, .output) { QuickToast.show(device.name, symbol: "hifispeaker") } else { NSSound.beep() }
    }

    // MARK: - Core Audio

    static func devices(_ kind: Kind) -> [Device] {
        let scope = kind == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
        return HAL.list(HAL.system, kAudioHardwarePropertyDevices).compactMap { device in
            guard !HAL.list(device, kAudioDevicePropertyStreams, scope).isEmpty, canBeDefault(device, scope),
                  HAL.value(device, kAudioDevicePropertyIsHidden, UInt32(0)) != 1,
                  // Navaja makes devices of its own while it changes the sound of apps.
                  let uid = HAL.string(device, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("com.navajaapp."),
                  let name = HAL.string(device, kAudioObjectPropertyName) else { return nil }
            return Device(uid: uid, name: name)
        }
    }

    private static func canBeDefault(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Bool {
        var address = HAL.address(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope), value: UInt32 = 0, size = UInt32(4)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) != noErr || value != 0
    }

    private static func selector(_ kind: Kind) -> AudioObjectPropertySelector {
        kind == .output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
    }

    static func current(_ kind: Kind) -> String? {
        guard let device = HAL.value(HAL.system, selector(kind), AudioObjectID(0)), device != 0 else { return nil }
        return HAL.string(device, kAudioDevicePropertyDeviceUID)
    }

    @discardableResult
    static func use(_ uid: String, _ kind: Kind) -> Bool {
        guard var device = HAL.list(HAL.system, kAudioHardwarePropertyDevices)
            .first(where: { HAL.string($0, kAudioDevicePropertyDeviceUID) == uid }) else { return false }
        var address = HAL.address(selector(kind))
        return AudioObjectSetPropertyData(HAL.system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device) == noErr
    }
}
