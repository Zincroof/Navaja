import AppKit
import Foundation

/// On-demand leftover installer sweeper (Mole `mo installer`-inspired).
/// Finds .dmg, .pkg, .iso, and .xip installers in ~/Downloads and ~/Desktop.
/// Moves files strictly to Trash when clicked — never deletes permanently.
@MainActor
final class InstallerSweeperService: ObservableObject {
    static let shared = InstallerSweeperService()

    nonisolated static let installerExtensions: Set<String> = ["dmg", "pkg", "iso", "xip"]

    struct InstallerItem: Identifiable, Sendable {
        let id: String
        let name: String
        let folderName: String
        let url: URL
        let bytes: Int64
        let modifiedDate: Date?
    }

    @Published private(set) var items: [InstallerItem] = []
    @Published private(set) var isScanning = false
    @Published private(set) var statusMessage: String?

    private var scanTask: Task<Void, Never>?
    private var scanGeneration = 0

    private init() {}

    var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.bytes }
    }

    func scan() {
        scanTask?.cancel()
        scanGeneration += 1
        let generation = scanGeneration
        isScanning = true
        items = []
        statusMessage = String(localized: "Scanning Downloads and Desktop…")

        scanTask = Task.detached(priority: .utility) {
            let found = Self.findInstallers()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.scanGeneration == generation else { return }
                self.scanTask = nil
                self.items = found
                self.isScanning = false
                self.statusMessage = found.isEmpty
                    ? String(localized: "No old installers found.")
                    : (found.count == 1 ? String(localized: "Found 1 installer · \(AppUninstallerService.formatBytes(found.reduce(0) { $0 + $1.bytes }))") : String(localized: "Found \(found.count) installers · \(AppUninstallerService.formatBytes(found.reduce(0) { $0 + $1.bytes }))"))
            }
        }
    }

    func moveToTrash(_ item: InstallerItem) {
        guard Self.isValidInstaller(item.url) else {
            items.removeAll { $0.id == item.id }
            statusMessage = String(localized: "Skipped \(item.name) because it changed since the last scan.")
            return
        }
        do {
            try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            items.removeAll { $0.id == item.id }
            statusMessage = String(localized: "Moved \(item.name) to Trash.")
        } catch {
            statusMessage = String(localized: "Couldn't move \(item.name) to Trash: \(error.localizedDescription)")
        }
    }

    func moveAllToTrash() {
        var moved = 0
        var remaining: [InstallerItem] = []
        for item in items {
            guard Self.isValidInstaller(item.url) else {
                remaining.append(item)
                continue
            }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                moved += 1
            } catch {
                remaining.append(item)
            }
        }
        items = remaining
        statusMessage = remaining.isEmpty
            ? (moved == 1 ? String(localized: "Moved 1 installer to Trash.") : String(localized: "Moved \(moved) installers to Trash."))
            : String(localized: "Moved \(moved) to Trash; \(remaining.count) couldn't be moved.")
    }

    private nonisolated static func isValidInstaller(_ url: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let allowedParents = [
            home.appendingPathComponent("Downloads", isDirectory: true).path,
            home.appendingPathComponent("Desktop", isDirectory: true).path
        ]
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        guard allowedParents.contains(parent),
              installerExtensions.contains(url.pathExtension.lowercased()),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isSymbolicLink != true,
              values.isRegularFile == true else {
            return false
        }
        return true
    }

    func reveal(_ item: InstallerItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    private nonisolated static func findInstallers() -> [InstallerItem] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let folders = ["Downloads", "Desktop"].map { home.appendingPathComponent($0, isDirectory: true) }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]

        var results: [InstallerItem] = []
        for folder in folders {
            guard let urls = try? fm.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in urls {
                if Task.isCancelled { return [] }
                guard installerExtensions.contains(url.pathExtension.lowercased()),
                      let values = try? url.resourceValues(forKeys: keys),
                      values.isSymbolicLink != true,
                      values.isRegularFile == true else { continue }

                let bytes = Int64(values.fileSize ?? 0)
                results.append(InstallerItem(
                    id: url.path,
                    name: url.lastPathComponent,
                    folderName: folder.lastPathComponent,
                    url: url,
                    bytes: bytes,
                    modifiedDate: values.contentModificationDate
                ))
            }
        }

        return results.sorted { $0.bytes > $1.bytes }
    }
}
