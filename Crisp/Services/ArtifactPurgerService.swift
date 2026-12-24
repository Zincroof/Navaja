import AppKit
import Foundation

/// On-demand dev artifact purger (Mole `mo purge`-inspired).
/// Finds regenerable build/dependency folders (node_modules, target, .build, .venv, etc.)
/// and safely moves them to Trash when explicitly clicked. Zero background scanning.
@MainActor
final class ArtifactPurgerService: ObservableObject {
    static let shared = ArtifactPurgerService()

    nonisolated static let targetFolderNames: Set<String> = [
        "node_modules", "target", ".build", ".venv", "__pycache__", "DerivedData", ".next", "dist"
    ]

    struct Artifact: Identifiable, Sendable {
        let id: String
        let name: String
        let projectName: String
        let url: URL
        let bytes: Int64
    }

    @Published private(set) var rootURLs: [URL] = ArtifactPurgerService.defaultRoots()
    @Published private(set) var artifacts: [Artifact] = []
    @Published private(set) var isScanning = false
    @Published private(set) var statusMessage: String?

    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0

    private init() {}

    static func defaultRoots() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = ["Projects", "Developer", "Documents/projects", "Code"]
        let existing = candidates
            .map { home.appendingPathComponent($0, isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        return existing.isEmpty ? [home.appendingPathComponent("Documents", isDirectory: true)] : existing
    }

    var totalBytes: Int64 {
        artifacts.reduce(0) { $0 + $1.bytes }
    }

    func chooseFolderAndScan() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Scan")
        if panel.runModal() == .OK, let url = panel.url {
            rootURLs = [url]
            scan()
        }
    }

    func cancelScan() {
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        statusMessage = String(localized: "Scan cancelled.")
    }

    func scan() {
        scanGeneration += 1
        let generation = scanGeneration
        let roots = rootURLs
        scanTask?.cancel()
        artifacts = []
        isScanning = true
        statusMessage = String(localized: "Looking for build folders…")

        scanTask = Task.detached(priority: .utility) {
            let found = Self.findArtifacts(in: roots)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.scanTask = nil
                self.artifacts = found
                self.isScanning = false
                self.statusMessage = found.isEmpty
                    ? String(localized: "No build folders found.")
                    : (found.count == 1 ? String(localized: "Found 1 build folder · \(AppUninstallerService.formatBytes(found.reduce(0) { $0 + $1.bytes }))") : String(localized: "Found \(found.count) build folders · \(AppUninstallerService.formatBytes(found.reduce(0) { $0 + $1.bytes }))"))
            }
        }
    }

    func moveToTrash(_ artifact: Artifact) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard Self.targetFolderNames.contains(artifact.url.lastPathComponent),
              let values = try? artifact.url.resourceValues(forKeys: keys),
              values.isDirectory == true,
              values.isSymbolicLink != true else {
            artifacts.removeAll { $0.id == artifact.id }
            statusMessage = String(localized: "Skipped \(artifact.name) because it changed since the last scan.")
            return
        }
        do {
            try FileManager.default.trashItem(at: artifact.url, resultingItemURL: nil)
            artifacts.removeAll { $0.id == artifact.id }
            statusMessage = String(localized: "Moved \(artifact.projectName)/\(artifact.name) to Trash.")
        } catch {
            statusMessage = String(localized: "Couldn't move \(artifact.name) to Trash: \(error.localizedDescription)")
        }
    }

    func reveal(_ artifact: Artifact) {
        NSWorkspace.shared.activateFileViewerSelecting([artifact.url])
    }

    private nonisolated static func findArtifacts(in roots: [URL]) -> [Artifact] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        var seen = Set<String>()
        var results: [Artifact] = []

        for root in roots {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: keys,
                options: [.skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                if Task.isCancelled { return [] }
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.isSymbolicLink != true,
                      values.isDirectory == true else { continue }

                let name = url.lastPathComponent
                if name == ".git" {
                    enumerator.skipDescendants()
                    continue
                }

                guard targetFolderNames.contains(name) else { continue }
                enumerator.skipDescendants()

                let canonical = url.standardizedFileURL.path
                guard seen.insert(canonical).inserted else { continue }

                let bytes = folderSize(of: url, fm: fm)
                if Task.isCancelled { return [] }
                guard bytes > 0 else { continue }

                results.append(Artifact(
                    id: canonical,
                    name: name,
                    projectName: url.deletingLastPathComponent().lastPathComponent,
                    url: url,
                    bytes: bytes
                ))
            }
        }

        return results.sorted { $0.bytes > $1.bytes }
    }

    private nonisolated static func folderSize(of url: URL, fm: FileManager) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: []) else {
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
