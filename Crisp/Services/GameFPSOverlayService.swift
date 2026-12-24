import AppKit
import Foundation

/// Opt-in controller for Apple's built-in Metal Performance HUD (real game FPS overlay).
/// Zero timers, zero polling, zero permissions, zero background CPU/RAM when off.
@MainActor
final class GameFPSOverlayService: ObservableObject {
    static let shared = GameFPSOverlayService()

    private static let configDefaultsKey = "navaja.gameFPSOverlay.config"
    private static let operationQueue = DispatchQueue(label: "com.zincroof.navaja.gameFPSOverlay", qos: .userInitiated)

    @Published var isEnabled: Bool = false
    @Published var isWorking: Bool = false
    @Published var config: GameFPSOverlayCore.Config {
        didSet {
            saveConfig()
            if isEnabled && oldValue != config && (oldValue.corner != config.corner || oldValue.minimalFPSOnly != config.minimalFPSOnly) {
                applyLayout()
            }
        }
    }
    @Published var statusMessage: String?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.configDefaultsKey),
           let decoded = try? JSONDecoder().decode(GameFPSOverlayCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = GameFPSOverlayCore.Config()
        }
    }

    func refreshStatus() {
        Self.operationQueue.async {
            let enabled = Self.readGlobalEnabled()
            DispatchQueue.main.async {
                self.isEnabled = enabled
            }
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard !isWorking else { return }
        isWorking = true
        let currentConfig = config
        let commands = enabled
            ? GameFPSOverlayCore.enableCommands(for: currentConfig)
            : GameFPSOverlayCore.disableCommands()

        Self.operationQueue.async {
            var failedCommands = 0
            for command in commands {
                let ok = Self.run(command)
                // `defaults delete` returns non-zero when the key was already absent; treat as clean.
                let isIgnorableDelete = !enabled && command.executable == "/usr/bin/defaults"
                if !ok && !isIgnorableDelete {
                    failedCommands += 1
                }
            }
            let defaultsEnabled = Self.readGlobalEnabled()
            DispatchQueue.main.async {
                self.isWorking = false
                self.isEnabled = defaultsEnabled
                if enabled {
                    if failedCommands == 0 && defaultsEnabled {
                        self.statusMessage = String(localized: "On. Open or restart your game to see the frame rate.")
                    } else if defaultsEnabled {
                        self.statusMessage = String(localized: "On, but \(failedCommands) setting failed. Some games may not show it.")
                    } else {
                        self.statusMessage = String(localized: "Could not turn it on.")
                    }
                } else {
                    self.statusMessage = (failedCommands == 0 && !defaultsEnabled)
                        ? String(localized: "Off. Restart open games to hide it.")
                        : String(localized: "Could not turn it off completely.")
                }
            }
        }
    }

    func launchGame(url: URL) {
        let appName = url.deletingPathExtension().lastPathComponent
        if let bundleID = Bundle(url: url)?.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains(where: { !$0.isTerminated }) {
            statusMessage = String(localized: "Quit \(appName) first, then try again.")
            return
        }
        let command = GameFPSOverlayCore.launchGameCommand(appPath: url.path, config: config)
        let cornerLabel = config.corner.label
        Self.operationQueue.async {
            let ok = Self.run(command)
            DispatchQueue.main.async {
                self.statusMessage = ok
                    ? String(localized: "Opened \(appName) with the frame rate at \(cornerLabel).")
                    : String(localized: "Could not open \(appName).")
            }
        }
    }

    func restoreOnQuit() {
        guard isEnabled && config.restoreOnQuit else { return }
        Self.operationQueue.sync {
            for command in GameFPSOverlayCore.disableCommands() {
                _ = Self.run(command)
            }
        }
        isEnabled = false
    }

    private func applyLayout() {
        let commands = GameFPSOverlayCore.applyLayoutCommands(for: config)
        let cornerLabel = config.corner.label
        Self.operationQueue.async {
            var ok = true
            for command in commands {
                if !Self.run(command) {
                    ok = false
                }
            }
            DispatchQueue.main.async {
                self.statusMessage = ok
                    ? String(localized: "Moved to \(cornerLabel). Restart open games to see it.")
                    : String(localized: "Could not move it.")
            }
        }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configDefaultsKey)
        }
    }

    nonisolated private static func readGlobalEnabled() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["read", GameFPSOverlayCore.defaultsDomain, GameFPSOverlayCore.defaultsKey]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8) else {
                return false
            }
            return GameFPSOverlayCore.parseDefaultsBool(text)
        } catch {
            return false
        }
    }

    nonisolated private static func run(_ command: GameFPSOverlayCore.Command) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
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
