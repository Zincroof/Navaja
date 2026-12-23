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

    /// The app a program lives in, the outermost one, so that a browser's helpers count as the browser.
    static func appBundle(of path: String) -> String? {
        path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }

    struct NetworkUse: Equatable, Sendable {
        let pid: Int32
        /// Other devices it is connected to, one entry for each connection.
        var remotes: [String] = []
        /// Ports on which other devices can reach it.
        var openPorts: [Int] = []
    }

    /// Reads `nettop -L 1 -x -n -J state,bytes_in,bytes_out`: a line for each program, then one for each of its
    /// connections. What stays on this Mac is left out.
    static func networkUse(nettop output: String) -> [NetworkUse] {
        var all: [NetworkUse] = []
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 5 else { continue }
            let kinds = ["tcp4 ", "tcp6 ", "udp4 ", "udp6 "]
            guard kinds.contains(where: { line.hasPrefix($0) }) else {
                // The name may hold commas and dots; the number is after the last dot.
                let name = fields.dropLast(4).joined(separator: ",")
                if let pid = name.split(separator: ".").last.flatMap({ Int32($0) }) { all.append(NetworkUse(pid: pid)) }
                continue
            }
            guard !all.isEmpty else { continue }
            let ends = String(fields[0].dropFirst(5)).components(separatedBy: "<->")
            guard ends.count == 2 else { continue }
            let mark: Character = line.dropFirst(3).first == "4" ? ":" : "."
            func split(_ end: String) -> (host: String, port: String) {
                guard let at = end.lastIndex(of: mark) else { return (end, "") }
                return (String(end[..<at]), String(end[end.index(after: at)...]))
            }
            let near = split(ends[0]), far = split(ends[1])
            func isThisMac(_ host: String) -> Bool { host.hasPrefix("127.") || host == "::1" || host == "localhost" || host.hasPrefix("fe80::1%lo") }
            if fields[1] == "Listen" {
                if !isThisMac(near.host), let port = Int(near.port), !all[all.count - 1].openPorts.contains(port) {
                    all[all.count - 1].openPorts.append(port)
                }
            } else if far.host != "*", !far.host.isEmpty, !isThisMac(far.host), !["Closed", "TimeWait"].contains(fields[1]) {
                all[all.count - 1].remotes.append(far.host)
            }
        }
        return all.filter { !$0.remotes.isEmpty || !$0.openPorts.isEmpty }
    }

    /// Reads `pmset -g log`: when the lid was opened, newest first.
    static func lidOpenings(log: String) -> [Date] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        var dates: [Date] = []
        for line in log.split(separator: "\n") where line.contains("Created UserIsActive \"com.apple.powermanagement.lidopen\"") {
            guard let date = format.date(from: String(line.prefix(25))) else { continue }
            if let last = dates.last, abs(date.timeIntervalSince(last)) < 5 { continue }
            dates.append(date)
        }
        return dates.reversed()
    }

    /// Libraries that come with macOS, wherever it keeps them.
    static func isSystemLibrary(_ path: String) -> Bool {
        ["/System/", "/usr/lib/", "/Library/Apple/", "/private/var/db/", "/var/db/"].contains { path.hasPrefix($0) }
    }

    /// Whether a program holds a library someone else put there. Libraries inside its own app only need a signature.
    static func isAddedLibrary(isInsideApp: Bool, isSigned: Bool, isApple: Bool, sameDeveloper: Bool) -> Bool {
        if !isSigned { return true }
        return !isInsideApp && !isApple && !sameDeveloper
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
