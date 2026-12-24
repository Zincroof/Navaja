import AppKit
import Foundation

/// Safe, zero-sudo, on-demand macOS optimize & launch-agent inspection utilities.
/// Runs only when clicked, executes subprocesses off the main actor, and never modifies files silently.
@MainActor
final class MacOptimizeService: ObservableObject {
    static let shared = MacOptimizeService()

    enum Action: String, CaseIterable, Identifiable, Sendable {
        case rebuildLaunchServices
        case flushDNSCache

        var id: String { rawValue }

        var title: String {
            switch self {
            case .rebuildLaunchServices: String(localized: "Open With Menu")
            case .flushDNSCache: String(localized: "DNS Cache")
            }
        }

        var detail: String {
            switch self {
            case .rebuildLaunchServices: String(localized: "Fixes duplicate Open With entries and wrong app icons")
            case .flushDNSCache: String(localized: "Can fix sites that don't load after a DNS change")
            }
        }

        nonisolated var executable: String {
            switch self {
            case .rebuildLaunchServices:
                "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
            case .flushDNSCache:
                "/usr/bin/dscacheutil"
            }
        }

        nonisolated var arguments: [String] {
            switch self {
            case .rebuildLaunchServices: ["-r", "-domain", "local", "-domain", "system", "-domain", "user"]
            case .flushDNSCache: ["-flushcache"]
            }
        }

        nonisolated var doneMessage: String {
            switch self {
            case .rebuildLaunchServices: String(localized: "Rebuilt the Open With menu.")
            case .flushDNSCache: String(localized: "Cleared the DNS cache.")
            }
        }
    }

    struct LaunchAgentEntry: Identifiable, Sendable {
        let id: String
        let name: String
        let url: URL
        let bytes: Int64
    }

    @Published private(set) var runningAction: Action?
    @Published private(set) var isScanningAgents = false
    @Published private(set) var launchAgents: [LaunchAgentEntry] = []
    @Published private(set) var hasScannedAgents = false
    @Published private(set) var statusMessage: String?

    private init() {}

    func run(_ action: Action) {
        guard runningAction == nil else { return }
        runningAction = action
        statusMessage = String(localized: "Running \(action.title)…")

        Task.detached(priority: .utility) {
            let ok = Self.execute(executable: action.executable, arguments: action.arguments)
            let message = ok ? action.doneMessage : "\(action.title) failed. Nothing was changed."
            await MainActor.run {
                self.runningAction = nil
                self.statusMessage = message
            }
        }
    }

    func scanUserLaunchAgents() {
        guard !isScanningAgents else { return }
        isScanningAgents = true

        Task.detached(priority: .utility) {
            let entries = Self.readUserLaunchAgents()
            await MainActor.run {
                self.launchAgents = entries
                self.hasScannedAgents = true
                self.isScanningAgents = false
                self.statusMessage = entries.isEmpty
                    ? String(localized: "No startup items found.")
                    : (entries.count == 1 ? String(localized: "Found 1 startup item.") : String(localized: "Found \(entries.count) startup items."))
            }
        }
    }

    func reveal(_ entry: LaunchAgentEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    private nonisolated static func readUserLaunchAgents() -> [LaunchAgentEntry] {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls
            .filter { $0.pathExtension.lowercased() == "plist" }
            .map { url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                return LaunchAgentEntry(
                    id: url.path,
                    name: url.deletingPathExtension().lastPathComponent,
                    url: url,
                    bytes: size
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func execute(executable: String, arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
