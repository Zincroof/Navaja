import AppKit
import CryptoKit
import Foundation

/// Read-only code-signature, notarization, quarantine, and streaming SHA-256 inspector.
/// Zero background cost, zero sudo, never modifies or bypasses Gatekeeper.
@MainActor
final class FileInspectorService: ObservableObject {
    static let shared = FileInspectorService()

    struct Report: Sendable {
        let fileURL: URL
        let fileName: String
        let fileSizeBytes: Int64?
        let sha256: String?
        let codeSignatureSummary: String
        let teamIdentifier: String?
        let gatekeeperSummary: String
        let isQuarantined: Bool
    }

    @Published private(set) var report: Report?
    @Published private(set) var isInspecting = false
    @Published private(set) var statusMessage: String?

    private var inspectGeneration = 0

    private init() {}

    func chooseAndInspect() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = String(localized: "Inspect")
        if panel.runModal() == .OK, let url = panel.url {
            inspect(url: url)
        }
    }

    func inspect(url: URL) {
        inspectGeneration += 1
        let generation = inspectGeneration
        isInspecting = true
        report = nil
        statusMessage = String(localized: "Inspecting \(url.lastPathComponent)…")

        Task.detached(priority: .userInitiated) {
            let result = Self.buildReport(for: url)
            await MainActor.run {
                guard self.inspectGeneration == generation else { return }
                self.report = result
                self.isInspecting = false
                self.statusMessage = nil
            }
        }
    }

    func copySHA256() {
        guard let hash = report?.sha256 else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hash, forType: .string)
        statusMessage = String(localized: "Copied SHA-256 checksum.")
    }

    private nonisolated static func buildReport(for url: URL) -> Report {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        let isDir = values?.isDirectory == true
        let fileSize = isDir ? nil : values?.fileSize.map(Int64.init)
        let hash = isDir ? nil : computeSHA256(for: url)

        let cs = run("/usr/bin/codesign", ["-dv", "--verbose=2", url.path])
        let csText = cs.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let teamID = parseField("TeamIdentifier=", from: csText)
        let signatureSummary: String
        if cs.status != 0 {
            signatureSummary = String(localized: "Not signed, or changed since it was signed")
        } else if let authority = parseField("Authority=", from: csText) {
            signatureSummary = authority
        } else {
            signatureSummary = String(localized: "Signed, but not by a known developer")
        }

        let spctl = run("/usr/sbin/spctl", ["-a", "-vv", "--type", url.pathExtension.lowercased() == "pkg" ? "install" : "exec", url.path])
        let spctlText = spctl.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let gatekeeperSummary = spctl.status == 0
            ? (spctlText.components(separatedBy: "\n").first(where: { !$0.isEmpty }) ?? String(localized: "Accepted"))
            : (spctlText.components(separatedBy: "\n").first(where: { !$0.isEmpty }) ?? String(localized: "Not checked by Apple"))

        let xattr = run("/usr/bin/xattr", ["-p", "com.apple.quarantine", url.path])
        let quarantined = xattr.status == 0 && !xattr.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return Report(
            fileURL: url,
            fileName: url.lastPathComponent,
            fileSizeBytes: fileSize,
            sha256: hash,
            codeSignatureSummary: signatureSummary,
            teamIdentifier: teamID == "not set" ? nil : teamID,
            gatekeeperSummary: gatekeeperSummary,
            isQuarantined: quarantined
        )
    }

    private nonisolated static func parseField(_ prefix: String, from text: String) -> String? {
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(prefix) {
                return String(trimmed.dropFirst(prefix.count))
            }
        }
        return nil
    }

    private nonisolated static func computeSHA256(for url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 1024 * 1024
        do {
            while true {
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                hasher.update(data: chunk)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        } catch {
            return nil
        }
    }

    private nonisolated static func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (-1, "")
        }
    }
}
