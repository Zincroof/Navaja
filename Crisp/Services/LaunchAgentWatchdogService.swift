import AppKit
import Darwin
import Foundation

/// Lightweight persistence watchdog (BlockBlock-inspired) for `~/Library/LaunchAgents`.
/// Off by default with zero background cost. When enabled, watches only that directory
/// via kqueue (`DispatchSource`) — zero polling, zero sudo, zero network calls.
@MainActor
final class LaunchAgentWatchdogService: ObservableObject {
    static let shared = LaunchAgentWatchdogService()

    struct Alert: Identifiable, Sendable {
        let id: String
        let name: String
        let url: URL
        let detectedAt: Date
    }

    private let enabledKey = "navaja.launchAgentWatchdog.enabled"
    private let baselineKey = "navaja.launchAgentWatchdog.baseline"

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: enabledKey)
            if isEnabled {
                startWatching()
            } else {
                stopWatching()
            }
        }
    }
    @Published private(set) var alerts: [Alert] = []
    @Published private(set) var statusMessage: String?

    private var baseline: Set<String>
    private var fileDescriptor: Int32 = -1
    private var source: DispatchSourceFileSystemObject?

    private init() {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: baselineKey) ?? []
        self.baseline = Set(saved)
        let wasEnabled = defaults.bool(forKey: enabledKey)
        self.isEnabled = wasEnabled
        if wasEnabled {
            startWatching()
        }
    }

    func acceptCurrentAsBaseline() {
        let current = Self.readAgentFilenames()
        baseline = current
        UserDefaults.standard.set(Array(current).sorted(), forKey: baselineKey)
        alerts.removeAll()
        statusMessage = (current.count == 1 ? String(localized: "List accepted (1 item).") : String(localized: "List accepted (\(current.count) items)."))
    }

    func dismissAlert(_ alert: Alert) {
        alerts.removeAll { $0.id == alert.id }
        baseline.insert(alert.name)
        UserDefaults.standard.set(Array(baseline).sorted(), forKey: baselineKey)
    }

    func reveal(_ alert: Alert) {
        NSWorkspace.shared.activateFileViewerSelecting([alert.url])
    }

    private func startWatching() {
        stopWatching()
        let folder = Self.agentsFolder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        if baseline.isEmpty {
            let current = Self.readAgentFilenames()
            baseline = current
            UserDefaults.standard.set(Array(current).sorted(), forKey: baselineKey)
        }

        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
            statusMessage = String(localized: "Couldn't watch ~/Library/LaunchAgents.")
            return
        }
        fileDescriptor = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend],
            queue: .main  // the handlers below belong to the main actor
        )
        src.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.checkForNewAgents()
            }
        }
        src.setCancelHandler { [fd] in
            close(fd)
        }
        source = src
        src.resume()
        checkForNewAgents()
        statusMessage = String(localized: "Watching for new startup items (\(baseline.count) known).")
    }

    private func stopWatching() {
        if let source {
            source.cancel()
            self.source = nil
            fileDescriptor = -1
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
    }

    private func checkForNewAgents() {
        let folder = Self.agentsFolder()
        let current = Self.readAgentFilenames()
        let existingAlertNames = Set(alerts.map(\.name))
        let newlyAdded = current.subtracting(baseline).subtracting(existingAlertNames)

        for name in newlyAdded.sorted() {
            let url = folder.appendingPathComponent(name)
            alerts.insert(Alert(id: "\(name)-\(Date().timeIntervalSince1970)", name: name, url: url, detectedAt: Date()), at: 0)
        }
        if !newlyAdded.isEmpty {
            statusMessage = (newlyAdded.count == 1 ? String(localized: "Found 1 new startup item.") : String(localized: "Found \(newlyAdded.count) new startup items."))
        }
    }

    private nonisolated static func agentsFolder() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    private nonisolated static func readAgentFilenames() -> Set<String> {
        let folder = agentsFolder()
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return Set(urls.filter { $0.pathExtension.lowercased() == "plist" }.map(\.lastPathComponent))
    }
}
