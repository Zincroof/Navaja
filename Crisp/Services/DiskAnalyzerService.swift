import AppKit
import Foundation

/// On-demand folder size analyzer (Mole / DaisyDisk-inspired).
/// Strictly zero background cost: only scans when opened or when the user chooses a folder.
/// Runs traversal off the main actor, skips symlinks and package internals when summarizing top-level entries,
/// and never deletes anything automatically.
@MainActor
final class DiskAnalyzerService: ObservableObject {
    static let shared = DiskAnalyzerService()

    struct Entry: Identifiable, Sendable {
        let id: String
        let name: String
        let url: URL
        let bytes: Int64
        let isDirectory: Bool
    }

    @Published private(set) var currentURL: URL = FileManager.default.homeDirectoryForCurrentUser
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var totalBytes: Int64 = 0
    @Published private(set) var isScanning = false
    @Published private(set) var statusMessage: String?

    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0

    private init() {}

    func scanHome() {
        scan(url: FileManager.default.homeDirectoryForCurrentUser)
    }

    func chooseFolderAndScan() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Analyze")
        panel.directoryURL = currentURL
        if panel.runModal() == .OK, let url = panel.url {
            scan(url: url)
        }
    }

    func cancelScan() {
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        statusMessage = String(localized: "Scan cancelled.")
    }

    func scan(url: URL) {
        scanGeneration += 1
        let generation = scanGeneration
        scanTask?.cancel()
        currentURL = url
        entries = []
        totalBytes = 0
        isScanning = true
        statusMessage = String(localized: "Scanning \(url.lastPathComponent)…")

        scanTask = Task.detached(priority: .utility) {
            let result = Self.measureImmediateChildren(of: url)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.entries = result.entries
                self.totalBytes = result.total
                self.isScanning = false
                self.statusMessage = result.entries.isEmpty
                    ? String(localized: "This folder is empty or can't be opened.")
                    : "\(result.entries.count) items · \(AppUninstallerService.formatBytes(result.total)) total"
            }
        }
    }

    func reveal(_ entry: Entry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    private nonisolated static func measureImmediateChildren(of root: URL) -> (entries: [Entry], total: Int64) {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let children = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return ([], 0)
        }

        var measured: [Entry] = []
        var total: Int64 = 0

        for child in children {
            if Task.isCancelled { return ([], 0) }
            guard let values = try? child.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true { continue }

            let isDir = values.isDirectory == true
            let size: Int64
            if isDir {
                size = folderSize(of: child, fm: fm)
            } else {
                size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
            }

            guard size > 0 else { continue }
            total += size
            measured.append(Entry(
                id: child.path,
                name: child.lastPathComponent,
                url: child,
                bytes: size,
                isDirectory: isDir
            ))
        }

        measured.sort { $0.bytes > $1.bytes }
        return (Array(measured.prefix(40)), total)
    }

    private nonisolated static func folderSize(of url: URL, fm: FileManager) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var sum: Int64 = 0
        for case let fileURL as URL in enumerator {
            if Task.isCancelled { return sum }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true,
                  values.isRegularFile == true else { continue }
            sum += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        }
        return sum
    }
}
