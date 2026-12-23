import Foundation

/// Hosts File: reads it when its window opens, and writes it only with Save, after macOS asks for the password.
@MainActor
final class HostsFileService: ObservableObject {
    static let shared = HostsFileService()
    private static let path = "/etc/hosts", first = "/etc/hosts.before-navaja"

    @Published var file = HostsFile("")
    @Published private(set) var isSaving = false
    @Published private(set) var message: String?
    @Published private var saved = ""

    private init() {}

    var isChanged: Bool { file.text != saved }
    var canPutBack: Bool { (try? String(contentsOfFile: Self.first, encoding: .utf8)).map { $0 != file.text } ?? false }

    func load() {
        message = nil
        guard let text = try? String(contentsOfFile: Self.path, encoding: .utf8) else {
            message = String(localized: "The hosts file can't be read.")
            return
        }
        saved = text
        file = HostsFile(text)
    }

    /// As it was before the first change with Navaja. Still needs Save.
    func putBack() {
        if let text = try? String(contentsOfFile: Self.first, encoding: .utf8) { file = HostsFile(text) }
    }

    func save() {
        guard !isSaving, isChanged else { return }
        message = nil
        guard (try? String(contentsOfFile: Self.path, encoding: .utf8)) == saved else {
            load()
            message = String(localized: "Another app changed the file, so this shows the new one. Make your changes again.")
            return
        }
        let text = file.text
        guard let command = HostsFile.saveCommand(text) else {
            message = String(localized: "The file is too long to save here.")
            return
        }
        isSaving = true
        Task {
            let problem = await HiDPIService.shared.executePrivilegedCommand(HiDPIOverrideCommand.appleScriptLiteral(command))
            isSaving = false
            if (try? String(contentsOfFile: Self.path, encoding: .utf8)) == text {
                saved = text
            } else {
                message = problem.map { $0.contains("canceled") ? String(localized: "Not saved.") : $0 } ?? String(localized: "Not saved.")
            }
        }
    }
}
