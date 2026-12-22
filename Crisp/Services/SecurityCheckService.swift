import AppKit
import Darwin
import Security

/// Lists what starts by itself, what can watch the keyboard, and whether the camera or microphone is on.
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

    struct Report: Sendable {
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
            report = await Task.detached(priority: .userInitiated) {
                Report(startups: Self.startups(), watchers: Self.keyWatchers(),
                       cameraIsOn: GoonModeService.isAnyCameraRunning(), microphoneIsOn: MicCameraMonitorService.isMicrophoneRunning())
            }.value
            isChecking = false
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
            var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            let path = String(decoding: buffer.prefix(Int(max(0, length))), as: UTF8.self)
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
