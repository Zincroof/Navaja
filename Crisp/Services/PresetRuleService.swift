import AppKit
import IOKit.ps

/// Applies presets by rule. Listens only for what its rules need, so without rules it does nothing.
@MainActor
final class PresetRuleService: ObservableObject {
    static let shared = PresetRuleService()

    private enum Keys { static let rules = "crisp.presetRules", before = "crisp.presetRules.before" }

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
        evaluate()
    }

    func add(_ trigger: PresetRule.Trigger) {
        guard let preset = PresetService.shared.presets.first else { return }
        rules.append(PresetRule(presetID: preset.id, trigger: trigger))
        changed()
    }

    func setPreset(_ preset: UUID, of rule: PresetRule) {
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

    private func evaluate() {
        let (begin, end, now) = PresetRule.changes(rules, before: held, state: state())
        held = now
        end.forEach { self.end($0.id) }
        begin.forEach(self.begin)
    }

    // One after the other: presets change displays, which must not overlap, and what a rule
    // replaces can be read only once the one before it is done.

    private func begin(_ rule: PresetRule) {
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
