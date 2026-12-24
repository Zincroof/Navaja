import AppKit
import Foundation

/// Offline bulk file renamer (Transnomino-inspired) with live preview and collision safety.
/// Zero background cost, zero extra permissions.
@MainActor
final class BulkRenamerService: ObservableObject {
    static let shared = BulkRenamerService()

    struct PreviewRow: Identifiable, Sendable {
        let id: String
        let originalURL: URL
        let originalName: String
        let newName: String
        let targetURL: URL
        let hasCollision: Bool
    }

    @Published var selectedURLs: [URL] = []
    @Published var findText: String = ""
    @Published var replaceText: String = ""
    @Published var caseSensitive: Bool = false
    @Published var prefixText: String = ""
    @Published var suffixText: String = ""
    @Published var addSequenceNumbers: Bool = false
    @Published var sequenceStart: Int = 1
    @Published private(set) var statusMessage: String?

    private init() {}

    var previewRows: [PreviewRow] {
        var plannedPaths: [String: Int] = [:]
        var drafts: [(url: URL, original: String, newName: String, target: URL)] = []

        for (index, url) in selectedURLs.enumerated() {
            let ext = url.pathExtension
            let base = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
            var updatedBase = base

            if !findText.isEmpty {
                let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
                updatedBase = updatedBase.replacingOccurrences(of: findText, with: replaceText, options: options)
            }

            updatedBase = prefixText + updatedBase + suffixText

            if addSequenceNumbers {
                let number = sequenceStart + index
                updatedBase += String(format: "_%03d", number)
            }

            if updatedBase.isEmpty {
                updatedBase = base
            }

            // Strip path separators so renaming can never move files across directories.
            updatedBase = updatedBase
                .replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: ":", with: "-")

            let finalName = ext.isEmpty ? updatedBase : "\(updatedBase).\(ext)"
            let targetURL = url.deletingLastPathComponent().appendingPathComponent(finalName)
            plannedPaths[targetURL.path, default: 0] += 1
            drafts.append((url, url.lastPathComponent, finalName, targetURL))
        }

        let fm = FileManager.default
        let sourcePaths = Set(selectedURLs.map(\.path))

        return drafts.map { draft in
            let duplicatePlanned = (plannedPaths[draft.target.path] ?? 0) > 1
            let changed = draft.target.path != draft.url.path
            let existsExternally = changed && !sourcePaths.contains(draft.target.path) && fm.fileExists(atPath: draft.target.path)
            return PreviewRow(
                id: draft.url.path,
                originalURL: draft.url,
                originalName: draft.original,
                newName: draft.newName,
                targetURL: draft.target,
                hasCollision: duplicatePlanned || existsExternally
            )
        }
    }

    var canApply: Bool {
        let rows = previewRows
        guard !rows.isEmpty else { return false }
        guard rows.allSatisfy({ !$0.hasCollision }) else { return false }
        return rows.contains(where: { $0.originalName != $0.newName })
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Select")
        if panel.runModal() == .OK {
            selectedURLs = panel.urls.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
            statusMessage = (selectedURLs.count == 1 ? String(localized: "1 file loaded.") : String(localized: "\(selectedURLs.count) files loaded."))
        }
    }

    func clear() {
        selectedURLs = []
        statusMessage = nil
    }

    func applyRename() {
        let rows = previewRows
        guard canApply else {
            statusMessage = String(localized: "Two files would get the same name. Change the rules first.")
            return
        }

        let changes = rows.filter { $0.originalName != $0.newName }
        let fm = FileManager.default
        var staged: [(original: URL, temp: URL, final: URL)] = []
        var completedPhase2: [(temp: URL, final: URL)] = []
        var updatedURLs: [URL] = []

        do {
            // Two-phase move via unique temp names allows safe swaps (e.g. a.txt <-> b.txt).
            for row in rows {
                guard row.originalName != row.newName else {
                    updatedURLs.append(row.originalURL)
                    continue
                }
                let tempURL = row.originalURL.deletingLastPathComponent()
                    .appendingPathComponent(".navaja-rename-\(UUID().uuidString)")
                try fm.moveItem(at: row.originalURL, to: tempURL)
                staged.append((original: row.originalURL, temp: tempURL, final: row.targetURL))
                updatedURLs.append(row.targetURL)
            }
            for item in staged {
                if fm.fileExists(atPath: item.final.path) {
                    throw NSError(
                        domain: "Navaja.BulkRenamer",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "A file named \(item.final.lastPathComponent) already exists.")]
                    )
                }
                try fm.moveItem(at: item.temp, to: item.final)
                completedPhase2.append((temp: item.temp, final: item.final))
            }
            selectedURLs = updatedURLs
            statusMessage = (changes.count == 1 ? String(localized: "Renamed 1 file.") : String(localized: "Renamed \(changes.count) files."))
        } catch {
            // Roll back phase 2 then phase 1 so files are never left under temp names.
            for done in completedPhase2.reversed() {
                try? fm.moveItem(at: done.final, to: done.temp)
            }
            for item in staged.reversed() {
                if fm.fileExists(atPath: item.temp.path) {
                    try? fm.moveItem(at: item.temp, to: item.original)
                }
            }
            statusMessage = String(localized: "Nothing was renamed: \(error.localizedDescription)")
        }
    }
}
