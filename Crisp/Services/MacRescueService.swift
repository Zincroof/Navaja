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
            case .restartMenuBar: String(localized: "Menu Bar")
            case .restartDock: String(localized: "Dock & Spaces")
            case .restartFinder: String(localized: "Finder")
            case .restartNotifications: String(localized: "Notifications")
            case .resetQuickLook: String(localized: "Quick Look")
            }
        }

        var detail: String {
            switch self {
            case .restartMenuBar: String(localized: "Fixes stuck menu bar icons")
            case .restartDock: String(localized: "Fixes stuck Mission Control, Spaces or hot corners")
            case .restartFinder: String(localized: "Fixes stuck desktop icons or Finder windows")
            case .restartNotifications: String(localized: "Fixes stuck notifications")
            case .resetQuickLook: String(localized: "Fixes broken file previews")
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
            case .restartMenuBar: String(localized: "Restarted the menu bar.")
            case .restartDock: String(localized: "Restarted the Dock.")
            case .restartFinder: String(localized: "Restarted Finder.")
            case .restartNotifications: String(localized: "Restarted Notification Center.")
            case .resetQuickLook: String(localized: "Cleared old file previews.")
            }
        }
    }

    @Published private(set) var runningAction: Action?
    @Published private(set) var statusMessage: String?

    private init() {}

    func run(_ action: Action) {
        guard runningAction == nil else { return }
        runningAction = action
        statusMessage = String(localized: "Running \(action.title)…")

        Task.detached(priority: .userInitiated) {
            let result = Self.execute(executable: action.executable, arguments: action.arguments)
            let message = result ? action.doneMessage : "\(action.title) failed. Nothing was changed."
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
