import Foundation

/// The decisions behind the security check, the hardware log and the battery estimate.
enum SystemWatchCore {
    // MARK: Security check

    /// Key down, key up and modifier keys, as an event tap's mask names them.
    static let keyEvents: UInt64 = 1 << 10 | 1 << 11 | 1 << 12

    static func watchesKeys(mask: UInt64, isEnabled: Bool) -> Bool { isEnabled && mask & keyEvents != 0 }

    static func isPartOfMacOS(path: String) -> Bool {
        ["/System/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/bin/", "/sbin/"].contains { path.hasPrefix($0) }
    }

    struct StartupItem: Equatable, Sendable {
        let label: String
        /// The program it starts, when the file names one.
        let program: String?
        let startsAtLogin: Bool
        /// What a shell or another interpreter is told to run. The interpreter's own signature says nothing about it.
        var script: String?
    }

    static func isInterpreter(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return ["sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish", "env", "osascript", "open", "node", "deno", "bun", "java"].contains(name)
            || ["python", "perl", "ruby", "php"].contains { name.hasPrefix($0) }
    }

    /// Reads a launchd property list.
    static func startupItem(plist data: Data, fileName: String) -> StartupItem? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        let program = plist["Program"] as? String ?? arguments.first
        // The first path tells the most; an inline command has none, so show all of it.
        let rest = arguments.dropFirst()
        let script = program.map(isInterpreter) == true
            ? (rest.first { !$0.hasPrefix("-") && $0.hasPrefix("/") } ?? rest.joined(separator: " ")) : nil
        // KeepAlive is either a switch or a list of conditions.
        let keepsAlive = plist["KeepAlive"] as? Bool ?? (plist["KeepAlive"] != nil)
        return StartupItem(label: plist["Label"] as? String ?? fileName, program: program,
                           startsAtLogin: plist["RunAtLoad"] as? Bool == true || keepsAlive, script: script)
    }

    // MARK: Hardware log

    struct Screen: Equatable, Sendable {
        let name: String
        let mode: String
    }

    /// What changed between two looks at the displays, keyed by a lasting id.
    static func screenChanges(from old: [String: Screen], to new: [String: Screen]) -> [String] {
        var lines: [String] = []
        for (id, screen) in old.sorted(by: { $0.key < $1.key }) where new[id] == nil { lines.append("\(screen.name) disconnected") }
        for (id, screen) in new.sorted(by: { $0.key < $1.key }) {
            guard let before = old[id] else { lines.append("\(screen.name) connected, \(screen.mode)"); continue }
            if before.mode != screen.mode { lines.append("\(screen.name) changed from \(before.mode) to \(screen.mode)") }
        }
        return lines
    }

    // MARK: Battery estimate

    /// Minutes left at this power use. nil when plugged in or when the numbers make no sense.
    static func minutesLeft(milliampHours: Double, volts: Double, watts: Double) -> Int? {
        guard milliampHours > 0, volts > 0, watts > 0.5 else { return nil }
        return Int(milliampHours / 1000 * volts / watts * 60)
    }

    struct PowerUser: Equatable, Sendable {
        let name: String
        let power: Double
    }

    /// Reads `top -l 2 -stats power,command`. Only the last sample counts: the first has no power numbers.
    static func powerUsers(top output: String, limit: Int = 4) -> [PowerUser] {
        guard let header = output.range(of: "POWER", options: .backwards) else { return [] }
        let users = output[header.upperBound...].split(separator: "\n").dropFirst().compactMap { line -> PowerUser? in
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let power = Double(parts[0]) else { return nil }
            return PowerUser(name: parts[1].trimmingCharacters(in: .whitespaces), power: power)
        }
        return Array(users.filter { $0.power >= 1 }.sorted { $0.power > $1.power }.prefix(limit))
    }
}
