import Foundation

/// Applies a preset by itself when something happens.
struct PresetRule: Codable, Identifiable, Equatable {
    enum Trigger: Codable, Equatable {
        /// Exactly these displays are connected. `names` is for the list.
        case displays(uuids: Set<String>, names: String)
        /// While the app is open; what was there before returns when it quits.
        case app(bundleID: String, name: String)
        case battery, adapter
    }

    struct State: Equatable {
        var displays: Set<String> = []
        var apps: Set<String> = []
        var isOnBattery = false
    }

    var id = UUID()
    /// nil changes no display.
    var presetID: UUID?
    var trigger: Trigger
    /// nil in rules saved before there were extras.
    var extras: Extras?

    /// What else a rule does. Keep Awake and Battery Mode last while it holds; the output changes once.
    struct Extras: Codable, Equatable {
        var keepsAwake = false
        var usesBatteryMode = false
        var output: String?
        var outputName: String?
    }

    /// Whether any rule that holds now asks for something that lasts.
    static func wants(_ extra: KeyPath<Extras, Bool>, _ rules: [PresetRule], state: State) -> Bool {
        rules.contains { $0.extras?[keyPath: extra] == true && $0.matches(state) }
    }

    func matches(_ state: State) -> Bool {
        switch trigger {
        case .displays(let uuids, _): state.displays == uuids
        case .app(let bundleID, _): state.apps.contains(bundleID)
        case .battery: state.isOnBattery
        case .adapter: !state.isOnBattery
        }
    }

    var endsWithItsApp: Bool { if case .app = trigger { true } else { false } }

    /// What to do, given which rules held a moment ago. A rule not looked at before only
    /// starts to count: opening this app or adding a rule changes nothing at once.
    static func changes(_ rules: [PresetRule], before: [UUID: Bool], state: State) -> (begin: [PresetRule], end: [PresetRule], now: [UUID: Bool]) {
        var begin: [PresetRule] = [], end: [PresetRule] = [], now: [UUID: Bool] = [:]
        for rule in rules {
            let holds = rule.matches(state)
            now[rule.id] = holds
            if let held = before[rule.id], held != holds {
                if holds { begin.append(rule) } else if rule.endsWithItsApp { end.append(rule) }
            }
        }
        return (begin, end, now)
    }

    /// What a rule replaced, kept until its app quits.
    struct Replaced: Codable {
        var rule: UUID
        var state: DisplayPreset
    }

    /// Takes out what `rule` replaced and returns what to put back now. A value that a rule
    /// begun later has changed since stays for now; that rule puts the older value back instead.
    static func end(_ rule: UUID, in replaced: inout [Replaced]) -> DisplayPreset? {
        guard let index = replaced.firstIndex(where: { $0.rule == rule }) else { return nil }
        var state = replaced.remove(at: index).state
        for entry in state.displays.indices {
            for capture in PresetCapture.allCases where state.displays[entry].has(capture) {
                let value = state.displays[entry]
                for later in replaced.indices[index...] {
                    guard let same = replaced[later].state.displays.firstIndex(where: {
                        $0.stableDisplayUUID == value.stableDisplayUUID && $0.has(capture)
                    }) else { continue }
                    replaced[later].state.displays[same].copy(capture, from: value)
                    state.displays[entry].clear(capture)
                    break
                }
            }
        }
        return state
    }
}
