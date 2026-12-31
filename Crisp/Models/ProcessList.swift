import Foundation

/// What runs on this Mac, put together the way a person knows it: one line for an app and all its helpers.
enum ProcessList {
    struct One: Equatable {
        let pid: Int32
        let user: UInt32
        /// Percent of one core, as macOS averages it.
        let average: Double
        /// Bytes.
        var memory: UInt64
        /// Seconds of processor time since it started.
        let time: Double
        var path: String
    }

    struct Item: Identifiable, Equatable {
        /// The app or the program. A program that runs twice has its number added.
        let id: String
        let name: String
        let path: String
        /// The main one first.
        var pids: [Int32]
        /// 100 is one core fully busy.
        var cpu: Double
        var memory: UInt64
        /// macOS needs it, or it belongs to another user.
        let isProtected: Bool
        var isApp: Bool { path.hasSuffix(".app") }
    }

    /// From `ps -axwwo pid=,uid=,%cpu=,rss=,time=,comm=`.
    static func read(_ text: String) -> [One] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard parts.count == 6, let pid = Int32(parts[0]), let user = UInt32(parts[1]), let average = Double(parts[2]), let size = UInt64(parts[3]),
                  let time = seconds(String(parts[4])) else { return nil }
            return One(pid: pid, user: user, average: average, memory: min(size, 1 << 50) * 1024, time: time, path: parts[5].trimmingCharacters(in: .whitespaces))
        }
    }

    /// "177:02.85" or "1-02:03:04".
    static func seconds(_ text: String) -> Double? {
        let days = text.split(separator: "-"), clock = (days.last ?? "").split(separator: ":").map { Double($0) }
        guard !clock.isEmpty, clock.allSatisfy({ $0 != nil }) else { return nil }
        return clock.compactMap { $0 }.reduce(0) { $0 * 60 + $1 } + (days.count > 1 ? (Double(days[0]) ?? 0) * 86400 : 0)
    }

    /// The outermost app a program is in: helpers are inside the app they work for.
    static func app(of path: String) -> String? { path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } }

    static func isPartOfMacOS(_ path: String) -> Bool {
        // Safari is in a folder of its own, deeper in /System.
        if path.hasPrefix("/System/"), path.contains("/System/Applications/") { return false }
        return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) }
    }

    /// `before` is the processor time at the last look, `helps` the app that a helper of macOS works for.
    static func items(_ all: [One], before: [Int32: Double], elapsed: Double, me: UInt32, own: Int32, helps: [Int32: Int32] = [:]) -> [Item] {
        let paths = Dictionary(all.map { ($0.pid, $0.path) }, uniquingKeysWith: { first, _ in first })
        var items: [String: Item] = [:], main: [String: Int32] = [:]
        for one in all.sorted(by: { $0.pid < $1.pid }) {
            var home = app(of: one.path)
            if home == nil || isPartOfMacOS(one.path), let boss = helps[one.pid].flatMap({ paths[$0] }).flatMap(app) { home = boss }
            let shown = home ?? one.path, isProtected = isPartOfMacOS(shown) || one.user != me || one.pid == own
            // Programs of macOS are one line each. Your own are apart, so that one can be stopped.
            let key = home ?? (isProtected ? one.path : "\(one.path) \(one.pid)")
            let cpu = before[one.pid].flatMap { elapsed > 0 && one.time >= $0 ? (one.time - $0) / elapsed * 100 : nil } ?? one.average
            // The program in the app itself, not one of its helpers.
            if let home, main[key] == nil, one.path.hasPrefix(home + "/Contents/MacOS/"), !one.path.dropFirst(home.count + 1).contains(".app/") { main[key] = one.pid }
            if var item = items[key] {
                item.pids.append(one.pid)
                item.cpu += cpu
                item.memory += one.memory
                items[key] = item
            } else {
                items[key] = Item(id: key, name: name(shown), path: shown, pids: [one.pid], cpu: cpu, memory: one.memory, isProtected: isProtected)
            }
        }
        return items.values.map { item in
            guard let first = main[item.id] else { return item }
            var item = item
            item.pids = [first] + item.pids.filter { $0 != first }
            return item
        }
    }

    static func name(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        if last.hasSuffix(".app") { return String(last.dropLast(4)) }
        return last.hasPrefix("-") ? String(last.dropFirst()) : last
    }

    /// What the busiest parts of macOS do.
    static func meaning(_ path: String) -> String? {
        guard isPartOfMacOS(path) else { return nil }
        return switch name(path) {
        case "mds", "mds_stores", "mdworker", "mdworker_shared", "mdbulkimport", "corespotlightd": String(localized: "Spotlight, indexing your files")
        case "WindowServer": String(localized: "Draws everything on your screens")
        case "kernel_task": String(localized: "The core of macOS. Busy when it cools the Mac")
        case "launchd": String(localized: "Starts all other processes")
        case "coreaudiod", "usbaudiod": String(localized: "Sound")
        case "bluetoothd": String(localized: "Bluetooth")
        case "photoanalysisd", "mediaanalysisd", "photolibraryd": String(localized: "Photos, sorting your library")
        case "backupd", "backupd-helper": String(localized: "Time Machine backup")
        case "bird", "cloudd", "fileproviderd": String(localized: "iCloud and other cloud files")
        case "softwareupdated", "mobileassetd": String(localized: "Software updates")
        case "syspolicyd", "XProtect", "XprotectService", "XProtectRemediator": String(localized: "Checks apps for malware")
        case "trustd": String(localized: "Checks certificates")
        case "corebrightnessd": String(localized: "Display and keyboard brightness")
        case "com.apple.AppleUserHIDDrivers": String(localized: "Keyboards, mice and trackpads")
        case "distnoted": String(localized: "Passes messages between apps")
        case "mDNSResponder": String(localized: "Looks up internet names")
        case "rapportd": String(localized: "Handoff and your other Apple devices")
        case "ControlCenter": String(localized: "Control Center and menu bar icons")
        case "WindowManager": String(localized: "Window tiling and Stage Manager")
        case "ReportCrash", "spindump", "analyticsd": String(localized: "Crash and usage reports")
        default: nil
        }
    }

    // MARK: Ports

    struct Port: Identifiable, Equatable {
        let number: Int
        let pid: Int32
        let command: String
        /// Other devices on the network can reach it, not only this Mac.
        var isOpen: Bool
        var id: String { "\(number) \(pid)" }
    }

    /// "*:3000", "127.0.0.1:52019" and "[::1]:3000".
    static func port(_ name: String) -> (number: Int, isOpen: Bool)? {
        guard let mark = name.lastIndex(of: ":"), let number = Int(name[name.index(after: mark)...]), (1...65535).contains(number) else { return nil }
        let address = name[..<mark]
        return (number, !(address.hasPrefix("127.") || address == "[::1]" || address == "localhost"))
    }

    static func ports(_ users: [(pid: Int32, command: String, names: [String])]) -> [Port] {
        var found: [String: Port] = [:]
        for user in users {
            for name in user.names {
                guard let port = port(name) else { continue }
                let new = Port(number: port.number, pid: user.pid, command: user.command, isOpen: port.isOpen)
                if found[new.id] == nil { found[new.id] = new } else if new.isOpen { found[new.id]?.isOpen = true }
            }
        }
        return found.values.sorted { ($0.number, $0.pid) < ($1.number, $1.pid) }
    }
}
