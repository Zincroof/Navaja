import AppKit
import Combine
import CoreAudio
import IOKit.ps

/// Applies presets by rule. Listens only for what its rules need, so without rules it does nothing.
@MainActor
final class PresetRuleService: ObservableObject {
    static let shared = PresetRuleService()

    private enum Keys { static let rules = "crisp.presetRules", before = "crisp.presetRules.before", batteryMode = "navaja.presetRules.startedBatteryMode" }

    @Published private(set) var rules: [PresetRule] = load(Keys.rules) ?? []
    /// What an app's rule replaced. Saved, so that it also returns if this app quits first.
    private var replaced: [PresetRule.Replaced] = load(Keys.before) ?? []
    private var held: [UUID: Bool] = [:]
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?
    private var listensFor: [Bool] = []
    private var pending: Task<Void, Never>?
    private var work: Task<Void, Never>?

    private init() {}

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: Keys.rules)
        UserDefaults.standard.set(replaced.isEmpty ? nil : try? JSONEncoder().encode(replaced), forKey: Keys.before)
    }

    func start() {
        guard !rules.isEmpty || !replaced.isEmpty else { return }
        listen()
        // An app of a rule quit while this one was not running.
        let state = state()
        for id in replaced.map(\.rule) where rules.first(where: { $0.id == id })?.matches(state) != true { end(id) }
        evaluate(isLaunch: true)
        // The displays are listed a moment after launch.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.applyLasting()
        }
    }

    func add(_ trigger: PresetRule.Trigger) {
        rules.append(PresetRule(presetID: PresetService.shared.presets.first?.id, trigger: trigger))
        changed()
    }

    func setExtras(_ extras: PresetRule.Extras, of rule: PresetRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index].extras = extras
        changed()
    }

    func setPreset(_ preset: UUID?, of rule: PresetRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index].presetID = preset
        changed()
    }

    func remove(_ rule: PresetRule) {
        rules.removeAll { $0.id == rule.id }
        held[rule.id] = nil
        end(rule.id)
        changed()
    }

    private func changed() {
        save()
        listen()
        evaluate()
    }

    /// The trigger for the displays connected now.
    func currentDisplays() -> PresetRule.Trigger {
        let displays = DisplayManagerAccessor.shared.displays.filter(\.isOnline)
        return .displays(uuids: Set(displays.map(\.presetUUID)), names: displays.map(\.name).formatted(.list(type: .and)))
    }

    private func state() -> PresetRule.State {
        PresetRule.State(displays: Set(DisplayManagerAccessor.shared.displays.filter(\.isOnline).map(\.presetUUID)),
                         apps: Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)),
                         isOnBattery: IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey)
    }

    private func listen() {
        var wants = [false, false, false]
        for rule in rules {
            switch rule.trigger {
            case .displays: wants[0] = true
            case .app: wants[1] = true
            case .battery, .adapter: wants[2] = true
            }
        }
        guard wants != listensFor else { return }
        listensFor = wants
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        powerSource = nil
        func observe(_ center: NotificationCenter, _ name: Notification.Name, after seconds: Double) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateSoon(seconds) }
            }))
        }
        if wants[0] { observe(.default, NSApplication.didChangeScreenParametersNotification, after: 4) }
        if wants[1] {
            let workspace = NSWorkspace.shared.notificationCenter
            observe(workspace, NSWorkspace.didLaunchApplicationNotification, after: 0.3)
            observe(workspace, NSWorkspace.didTerminateApplicationNotification, after: 0.3)
        }
        if wants[2] {
            powerSource = IOPSNotificationCreateRunLoopSource({ _ in
                MainActor.assumeIsolated { PresetRuleService.shared.evaluateSoon(1) }
            }, nil)?.takeRetainedValue()
            if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        }
    }

    private func evaluateSoon(_ seconds: Double) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            if !Task.isCancelled { self?.evaluate() }
        }
    }

    private func evaluate(isLaunch: Bool = false) {
        let (begin, end, now) = PresetRule.changes(rules, before: held, state: state())
        held = now
        end.forEach { self.end($0.id) }
        begin.forEach(self.begin)
        if !isLaunch { applyLasting() }
    }

    // MARK: Keep Awake, Battery Mode and sound output

    private var wantedAwake = false
    /// Turned on by a rule and not touched since. Only then does a rule turn it off again.
    private var startedAwake = false
    private var awakeWatcher: AnyCancellable?

    private func applyLasting() {
        let state = state()
        let wantsAwake = PresetRule.wants(\.keepsAwake, rules, state: state), awake = KeepAwakeService.shared
        if wantsAwake != wantedAwake {
            wantedAwake = wantsAwake
            if wantsAwake, !awake.isActive {
                awake.setActive(true)
                startedAwake = awake.isActive
                awakeWatcher = awake.$isActive.dropFirst().sink { [weak self] isActive in
                    if !isActive { self?.startedAwake = false }
                }
            } else if !wantsAwake {
                // A time limit set meanwhile is the user's own.
                if startedAwake, awake.until == nil { awake.setActive(false) }
                startedAwake = false
                awakeWatcher = nil
            }
        }
        let wantsBattery = PresetRule.wants(\.usesBatteryMode, rules, state: state), battery = BatteryModeService.shared
        let defaults = UserDefaults.standard, displays = DisplayManagerAccessor.shared.displays
        if wantsBattery != wantedBattery {
            wantedBattery = wantsBattery
            if wantsBattery, !battery.isActive {
                battery.setActive(true, displays: displays)
                defaults.set(battery.isActive, forKey: Keys.batteryMode)
            }
        }
        // Kept across launches, because Battery Mode is too.
        if !wantsBattery, defaults.bool(forKey: Keys.batteryMode) {
            battery.setActive(false, displays: displays)
            defaults.removeObject(forKey: Keys.batteryMode)
        }
    }
    private var wantedBattery = false

    /// Speakers and headphones that sound can go to.
    static func outputs() -> [(uid: String, name: String)] {
        HAL.list(HAL.system, kAudioHardwarePropertyDevices).compactMap { device in
            guard !HAL.list(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
                  let uid = HAL.string(device, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("com.navajaapp."),
                  let name = HAL.string(device, kAudioObjectPropertyName) else { return nil }
            return (uid, name)
        }
    }

    /// Does nothing while that output is away.
    @discardableResult
    static func useOutput(_ uid: String) -> Bool {
        guard var device = HAL.list(HAL.system, kAudioHardwarePropertyDevices)
            .first(where: { HAL.string($0, kAudioDevicePropertyDeviceUID) == uid }) else { return false }
        var address = HAL.address(kAudioHardwarePropertyDefaultOutputDevice)
        return AudioObjectSetPropertyData(HAL.system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device) == noErr
    }

    // One after the other: presets change displays, which must not overlap, and what a rule
    // replaces can be read only once the one before it is done.

    private func begin(_ rule: PresetRule) {
        if let output = rule.extras?.output, Self.useOutput(output) { AudioPriorityService.shared.ruleChoseOutput() }
        guard rule.presetID != nil else { return }
        enqueue { [self] in
            guard let preset = PresetService.shared.presets.first(where: { $0.id == rule.presetID }) else { return }
            if rule.endsWithItsApp, !replaced.contains(where: { $0.rule == rule.id }) {
                replaced.append(.init(rule: rule.id, state: PresetService.shared.captureCurrentState(
                    name: preset.name, icon: preset.icon, includeResolution: preset.includesResolution,
                    includeBrightness: preset.includesBrightness, includeArrangement: preset.includesArrangement,
                    includeImageAdjustment: preset.includesImageAdjustment, includeHDR: preset.includesHDR,
                    includeConnection: preset.includesConnection, includeColor: preset.includesColor)))
                save()
            }
            await PresetService.shared.applyPreset(preset)
        }
    }

    private func end(_ rule: UUID) {
        enqueue { [self] in
            guard let state = PresetRule.end(rule, in: &replaced) else { return }
            save()
            await PresetService.shared.applyPreset(state)
            PresetService.shared.noteManualChange()  // no saved preset, so none may be checked
        }
    }

    private func enqueue(_ step: @escaping @MainActor () async -> Void) {
        let previous = work
        work = Task {
            await previous?.value
            for _ in 0..<60 where PresetService.shared.isApplying { try? await Task.sleep(nanoseconds: 250_000_000) }
            await step()
            try? await Task.sleep(nanoseconds: 600_000_000)  // brightness still fades for half a second
        }
    }
}
