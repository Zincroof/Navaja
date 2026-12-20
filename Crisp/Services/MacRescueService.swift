import Foundation

/// Safe, zero-background-cost one-click macOS rescue utilities.
/// Runs only when clicked, never requires root/sudo, and runs subprocesses off the main actor.
@MainActor
final class MacRescueService: ObservableObject {
    static let shared = MacRescueService()

    enum Action: String, CaseIterable, Identifiable, Sendable {
        case restartMenuBar
        case restartDock
        case restartFinder
        case restartNotifications
        case resetQuickLook

        var id: String { rawValue }

        var title: String {
            switch self {
            case .restartMenuBar: "Menu Bar"
            case .restartDock: "Dock & Spaces"
            case .restartFinder: "Finder"
            case .restartNotifications: "Notifications"
            case .resetQuickLook: "QuickLook Cache"
            }
        }

        var detail: String {
            switch self {
            case .restartMenuBar: "Fixes frozen or glitched menu bar icons"
            case .restartDock: "Fixes stuck Mission Control, Spaces, or hot corners"
            case .restartFinder: "Fixes frozen desktop icons or Finder windows"
            case .restartNotifications: "Fixes stuck notification banners"
            case .resetQuickLook: "Refreshes broken file thumbnails"
            }
        }

        nonisolated var executable: String {
            switch self {
            case .resetQuickLook: "/usr/bin/qlmanage"
            default: "/usr/bin/killall"
            }
        }

        nonisolated var arguments: [String] {
            switch self {
            case .restartMenuBar: ["SystemUIServer", "ControlCenter"]
            case .restartDock: ["Dock"]
            case .restartFinder: ["Finder"]
            case .restartNotifications: ["NotificationCenter"]
            case .resetQuickLook: ["-r", "cache"]
            }
        }

        nonisolated var doneMessage: String {
            switch self {
            case .restartMenuBar: "Restarted menu bar services."
            case .restartDock: "Restarted Dock & Spaces."
            case .restartFinder: "Restarted Finder."
            case .restartNotifications: "Restarted Notification Center."
            case .resetQuickLook: "Cleared QuickLook thumbnail cache."
            }
        }
    }

    @Published private(set) var runningAction: Action?
    @Published private(set) var statusMessage: String?

    private init() {}

    func run(_ action: Action) {
        guard runningAction == nil else { return }
        runningAction = action
        statusMessage = "Running \(action.title)…"

        Task.detached(priority: .userInitiated) {
            let result = Self.execute(executable: action.executable, arguments: action.arguments)
            let message = result ? action.doneMessage : "Couldn't finish \(action.title) — nothing was changed."
            await MainActor.run {
                self.runningAction = nil
                self.statusMessage = message
            }
        }
    }

    private nonisolated static func execute(executable: String, arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
