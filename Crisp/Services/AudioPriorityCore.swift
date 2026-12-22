import Foundation

/// Which speakers and microphone to use, kept apart from Core Audio so it can be tested.
enum AudioPriorityCore {
    struct Device: Codable, Equatable, Identifiable, Sendable {
        let uid: String
        var name: String
        var id: String { uid }
    }

    /// The device to switch to, or nil to leave things alone.
    /// `added` are the devices that have just connected. With `keepsNew`, sound that macOS moved to a new
    /// device missing from the list stays there: someone who plugs in new headphones wants to hear them.
    static func choice(order: [String], present: [String], current: String?, added: Set<String>, keepsNew: Bool) -> String? {
        guard let best = order.first(where: present.contains), best != current else { return nil }
        if keepsNew, let current, added.contains(current), !order.contains(current) { return nil }
        return best
    }

    /// The outputs a shortcut steps through: the preferred order first, then the rest as macOS lists them.
    static func next(after current: String?, order: [String], present: [String], skipped: Set<String>) -> String? {
        let known = order.filter(present.contains)
        let all = (known + present.filter { !known.contains($0) }).filter { !skipped.contains($0) }
        guard let current, let index = all.firstIndex(of: current) else { return all.first }
        return all.count > 1 ? all[(index + 1) % all.count] : nil
    }

    static func moved(_ devices: [Device], uid: String, up: Bool) -> [Device] {
        var devices = devices
        guard let index = devices.firstIndex(where: { $0.uid == uid }) else { return devices }
        let other = up ? index - 1 : index + 1
        guard devices.indices.contains(other) else { return devices }
        devices.swapAt(index, other)
        return devices
    }
}
