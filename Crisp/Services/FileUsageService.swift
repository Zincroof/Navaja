import AppKit

/// Shows which apps have a file, folder or drive open, with macOS's own lsof. Looks only when asked.
@MainActor
final class FileUsageService: ObservableObject {
    static let shared = FileUsageService()
    private init() {}

    @Published private(set) var target: URL?
    @Published private(set) var users: [QuickToolsCore.FileUser] = []
    @Published private(set) var isChecking = false
    @Published private(set) var status: String?
    private var generation = 0

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = String(localized: "Check")
        if panel.runModal() == .OK, let url = panel.url { check(url) }
    }

    func check(_ url: URL) {
        generation += 1
        let current = generation
        target = url
        users = []
        status = nil
        isChecking = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { Self.lookUp(url) }.value
            guard current == generation else { return }
            isChecking = false
            users = result.users
            if result.timedOut {
                status = String(localized: "This folder is too large to check fully. Try a smaller folder inside it.")
            } else if result.users.isEmpty {
                status = String(localized: "None of your apps has it open. macOS itself or another user still could.")
            }
        }
    }

    func app(for user: QuickToolsCore.FileUser) -> NSRunningApplication? {
        NSRunningApplication(processIdentifier: user.pid)
    }

    /// Asks the app to quit, as its own Quit command does, so it can still offer to save.
    func quit(_ user: QuickToolsCore.FileUser) {
        guard let app = app(for: user), app.terminate() else {
            status = "\(user.command) could not be asked to quit."
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if let target { check(target) }
        }
    }

    nonisolated static func lookUp(_ url: URL, limit: TimeInterval = 25) -> (users: [QuickToolsCore.FileUser], timedOut: Bool) {
        let path = url.resolvingSymlinksInPath().path
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .volumeURLKey])
        let isDrive = values?.volume?.standardizedFileURL.path == url.standardizedFileURL.path
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        // A drive's own path covers every file on it. A folder needs +D to look inside.
        process.arguments = ["-w", "-n", "-P", "-F", "pcn"] + (values?.isDirectory == true && !isDrive ? ["+D", path] : ["--", path])
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return ([], false) }
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: stop)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        stop.cancel()
        let users = QuickToolsCore.fileUsers(lsof: String(decoding: data, as: UTF8.self)).filter { $0.pid != getpid() }
        return (users, process.terminationReason == .uncaughtSignal)
    }
}
