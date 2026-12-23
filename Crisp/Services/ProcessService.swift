import AppKit

/// Processes & Ports: looks every few seconds while its window is open, and never otherwise.
@MainActor
final class ProcessService: ObservableObject {
    static let shared = ProcessService()

    struct Listener: Identifiable, Equatable {
        let port: ProcessList.Port
        let path: String
        /// The folder it was started in, which tells one server from another.
        let folder: String?
        let isProtected: Bool
        var id: String { port.id }
        var name: String { ProcessList.app(of: path).map(ProcessList.name) ?? (path.isEmpty ? port.command : ProcessList.name(path)) }
    }

    @Published private(set) var items: [ProcessList.Item] = []
    @Published private(set) var listeners: [Listener] = []
    @Published private(set) var message: String?
    private var times: [Int32: Double] = [:]
    private var lastLook: Date?

    private init() {}

    func look() async {
        let before = times, now = Date(), elapsed = lastLook.map { now.timeIntervalSince($0) } ?? 0
        let (found, new) = await Task.detached(priority: .userInitiated) { () -> ([ProcessList.Item], [Int32: Double]) in
            var all = ProcessList.read(Self.run("/bin/ps", ["-axwwo", "pid=,uid=,%cpu=,rss=,time=,comm="]))
            for index in all.indices {
                // The real file, where ps can give a link to it or only a name.
                if let path = Self.path(all[index].pid) { all[index].path = path }
                if let size = Self.footprint(all[index].pid) { all[index].memory = size }
            }
            // Older than a few looks says little about now.
            let isFresh = elapsed > 0.5 && elapsed < 30
            let helps = Self.helped(all.filter { $0.path.contains(".xpc/") }.map(\.pid))
            return (ProcessList.items(all, before: isFresh ? before : [:], elapsed: elapsed, me: getuid(), own: getpid(), helps: helps),
                    Dictionary(all.map { ($0.pid, $0.time) }, uniquingKeysWith: { first, _ in first }))
        }.value
        items = found
        times = new
        lastLook = now
    }

    func lookAtPorts() async {
        listeners = await Task.detached(priority: .userInitiated) {
            let text = Self.run("/usr/sbin/lsof", ["-w", "-n", "-P", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"])
            return ProcessList.ports(QuickToolsCore.fileUsers(lsof: text).map { ($0.pid, $0.command, $0.paths) }).map { port in
                let path = Self.path(port.pid) ?? ""
                return Listener(port: port, path: path, folder: Self.folder(port.pid), isProtected: ProcessList.isPartOfMacOS(path) || port.pid == getpid())
            }
        }.value
    }

    // MARK: Stopping

    /// Asks an app to quit, so it can offer to save. Another program gets the usual signal to end.
    func stop(_ pids: [Int32], path: String, name: String, isForced: Bool) {
        message = nil
        // The number can belong to something else by now.
        let alive = pids.filter { pid in Self.path(pid).map { $0 == path || $0.hasPrefix(path + "/") } ?? false && pid != getpid() }
        guard let main = alive.first else { return }
        if isForced {
            alive.forEach { kill($0, SIGKILL) }
        } else if let app = NSRunningApplication(processIdentifier: main), app.activationPolicy != .prohibited {
            app.terminate()
        } else {
            kill(main, SIGTERM)
        }
        Task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .seconds(0.5))
                if kill(main, 0) != 0 { break }
            }
            if kill(main, 0) == 0 { message = String(localized: "\(name) is still running. It may be asking to save. Force Quit is in the ⋯ menu.") }
            await look()
            await lookAtPorts()
        }
    }

    // MARK: Reading

    private nonisolated static func run(_ tool: String, _ arguments: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = ["LC_ALL": "C"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func path(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// As Activity Monitor counts memory. macOS tells it only for the user's own.
    private nonisolated static func footprint(_ pid: Int32) -> UInt64? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
        return result == 0 ? usage.ri_phys_footprint : nil
    }

    private nonisolated static func folder(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty || path == "/" ? nil : (path as NSString).abbreviatingWithTildeInPath
    }

    /// macOS knows which app its helpers work for, such as a web page for Safari. Not public, so it may be missing.
    private nonisolated static func helped(_ pids: [Int32]) -> [Int32: Int32] {
        typealias Ask = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return [:] }
        let ask = unsafeBitCast(symbol, to: Ask.self)
        return Dictionary(uniqueKeysWithValues: pids.compactMap { pid in
            let boss = ask(pid)
            return boss > 0 && boss != pid ? (pid, boss) : nil
        })
    }
}
