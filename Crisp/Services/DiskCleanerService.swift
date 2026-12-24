import AppKit
import Foundation

/// On-demand safe cleaner for user caches, logs, and developer caches (Mole style).
/// Preview-first: never deletes anything automatically, and moves items safely to Trash.
@MainActor
final class DiskCleanerService: ObservableObject {
    static let shared = DiskCleanerService()

    struct Category: Identifiable, Sendable {
        let id: String
        let title: String
        let detail: String
        let items: [URL]
        let bytes: Int64
    }

    @Published private(set) var categories: [Category] = []
    @Published private(set) var isScanning = false
    @Published private(set) var lastStatus: String?

    private init() {}

    var totalBytes: Int64 {
        categories.reduce(0) { $0 + $1.bytes }
    }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        lastStatus = nil
        Task.detached(priority: .userInitiated) {
            let found = Self.scanCategories()
            await MainActor.run {
                self.categories = found
                self.isScanning = false
            }
        }
    }

    func clean(_ category: Category) {
        let allowedRoots = Self.allowedRoots(for: category.id)
        let safeItems = category.items.filter { Self.isSafeDirectChild($0, ofAny: allowedRoots) }
        guard !safeItems.isEmpty else {
            lastStatus = String(localized: "No \(category.title.lowercased()) left to clean.")
            return
        }
        NSWorkspace.shared.recycle(safeItems) { [weak self] recycled, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    self.lastStatus = String(localized: "Could not clean \(category.title): \(error.localizedDescription)")
                    return
                }
                self.categories.removeAll { $0.id == category.id }
                self.lastStatus = String(localized: "Moved \(recycled.count) \(category.title.lowercased()) items (~\(AppUninstallerService.formatBytes(category.bytes))) to Trash.")
            }
        }
    }

    nonisolated private static func allowedRoots(for id: String) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch id {
        case "caches": return [home.appendingPathComponent("Library/Caches")]
        case "logs": return [home.appendingPathComponent("Library/Logs")]
        case "xcode": return [home.appendingPathComponent("Library/Developer/Xcode/DerivedData")]
        case "homebrew": return [home.appendingPathComponent("Library/Caches/Homebrew")]
        default: return []
        }
    }

    nonisolated private static func isSafeDirectChild(_ url: URL, ofAny roots: [URL]) -> Bool {
        let fm = FileManager.default
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
              values.isSymbolicLink != true else { return false }
        let parentPath = url.deletingLastPathComponent().standardizedFileURL.path
        return roots.contains { $0.standardizedFileURL.path == parentPath } && fm.fileExists(atPath: url.path)
    }

    nonisolated private static func scanCategories() -> [Category] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates: [(String, String, String, [URL], Set<String>)] = [
            ("caches", String(localized: "User App Caches"), String(localized: "Temporary files. Apps make new ones when needed."), [home.appendingPathComponent("Library/Caches")], ["Homebrew"]),
            ("logs", String(localized: "App Logs"), String(localized: "Old log files from your apps"), [home.appendingPathComponent("Library/Logs")], []),
            ("xcode", String(localized: "Xcode DerivedData"), String(localized: "Old build files. Xcode makes new ones when needed."), [home.appendingPathComponent("Library/Developer/Xcode/DerivedData")], []),
            ("homebrew", String(localized: "Homebrew Downloads"), String(localized: "Cached installer archives"), [home.appendingPathComponent("Library/Caches/Homebrew")], [])
        ]
        var results: [Category] = []
        for (id, title, detail, dirs, excluded) in candidates {
            let items = dirs.flatMap { directChildren(of: $0) }
                .filter { !excluded.contains($0.lastPathComponent) }
            let bytes = items.reduce(Int64(0)) { $0 + size(of: $1) }
            if bytes > 1024 * 1024 { // Only show meaningful buckets > 1 MB
                results.append(Category(id: id, title: title, detail: detail, items: items, bytes: bytes))
            }
        }
        return results
    }

    nonisolated private static func directChildren(of url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    }

    nonisolated private static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            return Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
        }
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
               values.isRegularFile == true {
                total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            }
        }
        return total
    }
}
