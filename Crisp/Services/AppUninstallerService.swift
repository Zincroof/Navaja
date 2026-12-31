import AppKit
import Foundation

/// On-demand visual app uninstaller and leftover remnant scanner (Mole / AppCleaner style).
/// Zero background overhead: scans only when triggered, and moves files safely to Trash.
@MainActor
final class AppUninstallerService: ObservableObject {
    static let shared = AppUninstallerService()

    enum SortOrder: String, CaseIterable, Identifiable {
        case size = "Size"
        case lastUsed = "Last Used"
        case installed = "Date Installed"
        case name = "Name"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .size: String(localized: "Size")
            case .lastUsed: String(localized: "Last Used")
            case .installed: String(localized: "Date Installed")
            case .name: String(localized: "Name")
            }
        }
    }

    struct InstalledApp: Identifiable, Sendable {
        let id: String
        let name: String
        let bundleID: String?
        let version: String?
        let url: URL
        let appSize: Int64
        let dateInstalled: Date?
        let lastUsed: Date?
        let remnants: [URL]
        let remnantsSize: Int64

        var totalSize: Int64 { appSize + remnantsSize }
    }

    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var isScanning = false
    @Published var sortOrder: SortOrder = .size
    @Published private(set) var lastStatus: String?

    private init() {}

    var sortedApps: [InstalledApp] {
        switch sortOrder {
        case .size:
            apps.sorted { $0.totalSize > $1.totalSize }
        case .lastUsed:
            apps.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        case .installed:
            apps.sorted { ($0.dateInstalled ?? .distantPast) > ($1.dateInstalled ?? .distantPast) }
        case .name:
            apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        lastStatus = nil
        Task.detached(priority: .userInitiated) {
            let found = Self.scanInstalledApps()
            await MainActor.run {
                self.apps = found
                self.isScanning = false
            }
        }
    }

    /// Moves the app bundle and its matched ~/Library remnants safely to Trash.
    func moveToTrash(_ app: InstalledApp) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let appRoots = [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
        let libRoots = Self.libraryDirectories(home: home)
        var urls: [URL] = []
        if Self.isSafeDirectChild(app.url, ofAny: appRoots) {
            urls.append(app.url)
        }
        for rem in app.remnants where Self.isSafeDirectChild(rem, ofAny: libRoots) {
            urls.append(rem)
        }
        guard !urls.isEmpty else {
            lastStatus = String(localized: "Skipped \(app.name): path is no longer in an expected location.")
            return
        }
        NSWorkspace.shared.recycle(urls) { [weak self] recycled, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    self.lastStatus = String(localized: "Could not remove \(app.name): \(error.localizedDescription)")
                    return
                }
                self.apps.removeAll { $0.id == app.id }
                let freed = Self.formatBytes(app.totalSize)
                self.lastStatus = String(localized: "Moved \(app.name) (\(recycled.count) items, ~\(freed)) to Trash.")
            }
        }
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    nonisolated private static func libraryDirectories(home: URL) -> [URL] {
        [
            home.appendingPathComponent("Library/Application Support"),
            home.appendingPathComponent("Library/Caches"),
            home.appendingPathComponent("Library/Preferences"),
            home.appendingPathComponent("Library/Logs"),
            home.appendingPathComponent("Library/Saved Application State"),
            home.appendingPathComponent("Library/Containers"),
            home.appendingPathComponent("Library/HTTPStorages")
        ]
    }

    nonisolated private static func isSafeDirectChild(_ url: URL, ofAny roots: [URL]) -> Bool {
        let fm = FileManager.default
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
              values.isSymbolicLink != true else { return false }
        let parentPath = url.deletingLastPathComponent().standardizedFileURL.path
        return roots.contains { $0.standardizedFileURL.path == parentPath } && fm.fileExists(atPath: url.path)
    }

    nonisolated private static func scanInstalledApps() -> [InstalledApp] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications")
        ]
        let libraryDirs = libraryDirectories(home: home)

        var results: [InstalledApp] = []
        var seenPaths = Set<String>()

        for root in roots {
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .creationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in items where url.pathExtension == "app" {
                let path = url.path
                guard seenPaths.insert(path).inserted else { continue }
                let bundle = Bundle(url: url)
                let bundleID = bundle?.bundleIdentifier
                let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                let installed = values?.creationDate ?? values?.contentModificationDate
                let lastUsed = lastUsedDate(for: url)
                let appSize = directorySize(url)
                let remnants = findRemnants(bundleID: bundleID, appName: name, in: libraryDirs)
                let remnantsSize = remnants.reduce(Int64(0)) { $0 + directorySize($1) }

                results.append(InstalledApp(
                    id: path,
                    name: name,
                    bundleID: bundleID,
                    version: version,
                    url: url,
                    appSize: appSize,
                    dateInstalled: installed,
                    lastUsed: lastUsed,
                    remnants: remnants,
                    remnantsSize: remnantsSize
                ))
            }
        }
        // Two copies of an app share their data, so removing one leaves it.
        let copies = Dictionary(grouping: results, by: { $0.bundleID?.lowercased() ?? $0.id }).filter { $0.value.count > 1 }
        guard !copies.isEmpty else { return results }
        return results.map { app in
            guard copies[app.bundleID?.lowercased() ?? app.id] != nil else { return app }
            return InstalledApp(id: app.id, name: app.name, bundleID: app.bundleID, version: app.version, url: app.url, appSize: app.appSize,
                                dateInstalled: app.dateInstalled, lastUsed: app.lastUsed, remnants: [], remnantsSize: 0)
        }
    }

    nonisolated private static func lastUsedDate(for url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    /// Folders of macOS in ~/Library. MobileSync holds the iPhone backups, AddressBook the contacts.
    nonisolated private static let systemFolders: Set<String> = [
        "accessibility", "addressbook", "animoji", "app store", "automator", "byhost", "callhistorydb", "callhistorytransactions",
        "clouddocs", "contactsd", "controlcenter", "crashreporter", "diagnosticreports", "differentialprivacy", "diskimages", "dock",
        "facetime", "familycircle", "fileprovider", "geoservices", "icloud", "icdd", "knowledge", "metadata", "mobiledevice", "mobilesync",
        "networkserviceproxy", "stickersd", "syncservices", "videosubscriptionsd"
    ]

    nonisolated private static func findRemnants(bundleID: String?, appName: String, in roots: [URL]) -> [URL] {
        let fm = FileManager.default
        // An app chooses its own name and ID, so one could claim folders that belong to macOS.
        let loweredID = bundleID.map { $0.lowercased() }.flatMap { $0.hasPrefix("com.apple.") ? nil : $0 }
        let loweredName = systemFolders.contains(appName.lowercased()) ? "" : appName.lowercased()
        var matches: [URL] = []

        for root in roots {
            guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for child in children {
                let fileName = child.lastPathComponent.lowercased()
                let matchesID = loweredID.map { id in
                    !id.isEmpty && (
                        fileName == id
                        || fileName == id + ".plist"
                        || fileName == id + ".savedstate"
                    )
                } ?? false
                let matchesName = loweredName.count >= 4 && fileName == loweredName
                if matchesID || matchesName {
                    matches.append(child)
                }
            }
        }
        return matches
    }

    nonisolated private static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let size = (try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]))
            return Int64(size?.totalFileAllocatedSize ?? size?.fileSize ?? 0)
        }
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey],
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
