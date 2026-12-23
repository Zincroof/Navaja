import AppKit
import Darwin
import Security

/// Lists what starts by itself, uses the network or can watch the keyboard, libraries added to apps, and when the
/// lid was opened.
/// Looks once per click, changes nothing and needs no permission.
@MainActor
final class SecurityCheckService: ObservableObject {
    static let shared = SecurityCheckService()
    private init() {}

    enum Signature: Equatable, Sendable {
        case apple, developer(String), unsigned, missing, script, empty
    }

    struct Startup: Identifiable, Sendable {
        let file: URL
        let item: SystemWatchCore.StartupItem
        let signature: Signature
        var id: String { file.path }
    }

    struct KeyWatcher: Identifiable, Sendable {
        let pid: pid_t
        let name: String
        let path: String
        let signature: Signature
        var id: pid_t { pid }
    }

    /// An app, or a program on its own, with all its helpers.
    struct NetworkApp: Identifiable, Sendable {
        let path: String
        let name: String
        let signature: Signature
        var connections = 0
        var devices: Set<String> = []
        var openPorts: Set<Int> = []
        var id: String { path }
    }

    struct AddedLibrary: Identifiable, Sendable {
        let program: String
        let path: String
        let signature: Signature
        var id: String { program + path }
    }

    struct Program: Identifiable, Sendable {
        let path: String
        let signature: Signature
        var id: String { path }
    }

    struct Report: Sendable {
        let network: [NetworkApp]
        let macOSNetworkPrograms: Int
        let libraries: [AddedLibrary]
        /// Running now without a signature.
        let unsigned: [Program]
        let lidOpenings: [Date]
        let startups: [Startup]
        let watchers: [KeyWatcher]
        let cameraIsOn: Bool
        let microphoneIsOn: Bool
    }

    @Published private(set) var report: Report?
    @Published private(set) var isChecking = false

    func check() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            // The slow ones side by side.
            async let network = Task.detached(priority: .userInitiated) { Self.networkApps() }.value
            async let running = Task.detached(priority: .userInitiated) { Self.runningPrograms() }.value
            async let lid = Task.detached(priority: .userInitiated) {
                SystemWatchCore.lidOpenings(log: Self.output(of: "/usr/bin/pmset", ["-g", "log"]))
            }.value
            async let rest = Task.detached(priority: .userInitiated) {
                (Self.startups(), Self.keyWatchers(), GoonModeService.isAnyCameraRunning(), MicCameraMonitorService.isMicrophoneRunning())
            }.value
            let (apps, macOS) = await network, (libraries, unsigned) = await running, openings = await lid, others = await rest
            report = Report(network: apps, macOSNetworkPrograms: macOS, libraries: libraries, unsigned: unsigned, lidOpenings: openings,
                            startups: others.0, watchers: others.1, cameraIsOn: others.2, microphoneIsOn: others.3)
            isChecking = false
        }
    }

    nonisolated private static func output(of tool: String, _ arguments: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated private static func path(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return String(decoding: buffer.prefix(Int(max(0, length))), as: UTF8.self)
    }

    nonisolated private static func name(ofProgramAt path: String) -> String {
        if let end = path.range(of: ".systemextension/"), let info = Bundle(path: String(path[..<end.upperBound].dropLast()))?.infoDictionary,
           let name = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String { return name }
        return path.hasSuffix(".app") ? FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            : (path as NSString).lastPathComponent
    }

    /// Apps with a connection to another device, and how many of macOS's own programs have one.
    nonisolated static func networkApps() -> ([NetworkApp], Int) {
        let uses = SystemWatchCore.networkUse(nettop: output(of: "/usr/bin/nettop", ["-L", "1", "-x", "-n", "-J", "state,bytes_in,bytes_out"]))
        var apps: [String: NetworkApp] = [:], macOS: Set<String> = []
        for use in uses where use.pid != getpid() {
            let program = path(of: use.pid)
            guard !program.isEmpty else { continue }
            let place = SystemWatchCore.appBundle(of: program) ?? program
            if macOS.contains(place) { continue }
            if apps[place] == nil {
                let signature = signature(ofProgramAt: place)
                if signature == .apple { macOS.insert(place); continue }
                apps[place] = NetworkApp(path: place, name: name(ofProgramAt: place), signature: signature)
            }
            apps[place]?.connections += use.remotes.count
            apps[place]?.devices.formUnion(use.remotes)
            apps[place]?.openPorts.formUnion(use.openPorts)
        }
        return (apps.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }, macOS.count)
    }

    /// Goes through everything that runs: programs without a signature, and libraries that don't belong to the
    /// program that loaded them. macOS shows only this user's programs in full.
    nonisolated static func runningPrograms() -> ([AddedLibrary], [Program]) {
        var pids = [pid_t](repeating: 0, count: Int(max(0, proc_listallpids(nil, 0))) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var known: [String: Signature] = [:]
        func signed(_ path: String) -> Signature {
            if let found = known[path] { return found }
            let found = signature(ofProgramAt: path)
            known[path] = found
            return found
        }
        var loaded: [String: Set<String>] = [:]
        for pid in pids.prefix(Int(max(0, count))) where pid > 0 && pid != getpid() {
            let program = path(of: pid)
            if !program.isEmpty { loaded[program, default: []].formUnion(libraries(of: pid)) }
        }
        var added: [AddedLibrary] = [], unsigned: [Program] = []
        for (program, libraries) in loaded {
            let owner = signed(program)
            // Its libraries say nothing more about a program nobody signed.
            if owner == .unsigned { unsigned.append(Program(path: program, signature: owner)); continue }
            guard owner != .missing else { continue }
            let app = SystemWatchCore.appBundle(of: program)
            for library in libraries where library != program {
                let signature = signed(library)
                // Gone since: the app was updated while it ran.
                guard signature != .missing else { continue }
                if SystemWatchCore.isAddedLibrary(isInsideApp: app.map { library.hasPrefix($0 + "/") } ?? false, isSigned: signature != .unsigned,
                                                  isApple: signature == .apple, sameDeveloper: signature == owner) {
                    added.append(AddedLibrary(program: name(ofProgramAt: app ?? program), path: library, signature: signature))
                }
            }
        }
        var seen: Set<String> = []
        return (added.filter { seen.insert($0.id).inserted }.sorted { $0.id < $1.id }, unsigned.sorted { $0.path < $1.path })
    }

    /// The code files a program has loaded, without those of macOS.
    nonisolated private static func libraries(of pid: pid_t) -> Set<String> {
        var found: Set<String> = [], address: UInt64 = 0
        let size = Int32(MemoryLayout<proc_regionwithpathinfo>.size)
        while true {
            var region = proc_regionwithpathinfo()
            guard proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, address, &region, size) == size else { return found }
            let next = region.prp_prinfo.pri_address &+ region.prp_prinfo.pri_size
            guard next > address else { return found }
            address = next
            guard region.prp_prinfo.pri_protection & UInt32(VM_PROT_EXECUTE) != 0 else { continue }
            let path = withUnsafeBytes(of: &region.prp_vip.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if !path.isEmpty, !SystemWatchCore.isSystemLibrary(path) { found.insert(path) }
        }
    }

    nonisolated static func startups() -> [Startup] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = [home.appendingPathComponent("Library/LaunchAgents"), URL(fileURLWithPath: "/Library/LaunchAgents"),
                       URL(fileURLWithPath: "/Library/LaunchDaemons")]
        return folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "plist" }
            .compactMap { file in
                guard let data = try? Data(contentsOf: file),
                      let item = SystemWatchCore.startupItem(plist: data, fileName: file.deletingPathExtension().lastPathComponent) else { return nil }
                return Startup(file: file, item: item, signature: signature(of: item))
            }
            .sorted { $0.item.label.localizedCaseInsensitiveCompare($1.item.label) == .orderedAscending }
    }

    nonisolated static func signature(of item: SystemWatchCore.StartupItem) -> Signature {
        guard let program = item.program else { return .empty }
        return item.script == nil ? signature(ofProgramAt: program) : .script
    }

    nonisolated static func keyWatchers() -> [KeyWatcher] {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return [] }
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &taps, &count) == .success else { return [] }
        let pids = Set(taps.prefix(Int(count)).filter {
            SystemWatchCore.watchesKeys(mask: $0.eventsOfInterest, isEnabled: $0.enabled) && $0.tappingProcess != getpid()
        }.map(\.tappingProcess))
        return pids.map { pid in
            let path = path(of: pid)
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? (path.isEmpty ? "Process \(pid)" : (path as NSString).lastPathComponent)
            return KeyWatcher(pid: pid, name: name, path: path, signature: path.isEmpty ? .missing : signature(ofProgramAt: path))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Who signed a program, checked on this Mac without asking Apple.
    nonisolated static func signature(ofProgramAt path: String) -> Signature {
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        if SystemWatchCore.isPartOfMacOS(path: path) { return .apple }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), nil) == errSecSuccess else { return .unsigned }
        var apple: SecRequirement?
        if SecRequirementCreateWithString("anchor apple" as CFString, [], &apple) == errSecSuccess,
           SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), apple) == errSecSuccess { return .apple }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let first = certificates.first, let name = SecCertificateCopySubjectSummary(first) as String? else { return .unsigned }
        return .developer(name.replacingOccurrences(of: "Developer ID Application: ", with: ""))
    }
}
