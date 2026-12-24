import Foundation

/// Pure configuration and command builder for Apple's built-in Metal Performance HUD.
/// Zero side effects, zero permissions, fully unit-testable on macOS 14+.
enum GameFPSOverlayCore {
    enum Corner: String, CaseIterable, Identifiable, Codable, Sendable {
        case topLeft = "topleft"
        case topCenter = "topcenter"
        case topRight = "topright"
        case bottomLeft = "bottomleft"
        case bottomCenter = "bottomcenter"
        case bottomRight = "bottomright"

        var id: String { rawValue }

        var label: String {
            switch self {
            case .topLeft: return String(localized: "Top Left")
            case .topCenter: return String(localized: "Top Center")
            case .topRight: return String(localized: "Top Right")
            case .bottomLeft: return String(localized: "Bottom Left")
            case .bottomCenter: return String(localized: "Bottom Center")
            case .bottomRight: return String(localized: "Bottom Right")
            }
        }

        var launchctlValue: String { rawValue }
    }

    struct Config: Codable, Equatable, Sendable {
        var corner: Corner = .topRight
        var minimalFPSOnly: Bool = false
        var restoreOnQuit: Bool = false
    }

    struct Command: Equatable, Sendable {
        let executable: String
        let arguments: [String]
    }

    static let defaultsDomain = "-g"
    static let defaultsKey = "MetalForceHudEnabled"
    static let envEnabled = "MTL_HUD_ENABLED"
    static let envAlignment = "MTL_HUD_ALIGNMENT"
    static let envElements = "MTL_HUD_ELEMENTS"

    /// Commands that enable the Metal Performance HUD for newly launched games.
    static func enableCommands(for config: Config) -> [Command] {
        var commands: [Command] = [
            Command(executable: "/usr/bin/defaults", arguments: ["write", defaultsDomain, defaultsKey, "-bool", "YES"]),
            Command(executable: "/bin/launchctl", arguments: ["setenv", envEnabled, "1"]),
            Command(executable: "/bin/launchctl", arguments: ["setenv", envAlignment, config.corner.launchctlValue]),
        ]
        if config.minimalFPSOnly {
            commands.append(Command(executable: "/bin/launchctl", arguments: ["setenv", envElements, "fps"]))
        } else {
            commands.append(Command(executable: "/bin/launchctl", arguments: ["unsetenv", envElements]))
        }
        return commands
    }

    /// Commands that fully disable the Metal Performance HUD and clean up env vars.
    static func disableCommands() -> [Command] {
        [
            Command(executable: "/usr/bin/defaults", arguments: ["delete", defaultsDomain, defaultsKey]),
            Command(executable: "/bin/launchctl", arguments: ["unsetenv", envEnabled]),
            Command(executable: "/bin/launchctl", arguments: ["unsetenv", envAlignment]),
            Command(executable: "/bin/launchctl", arguments: ["unsetenv", envElements]),
        ]
    }

    /// Commands that update only the placement / detail level while already enabled.
    static func applyLayoutCommands(for config: Config) -> [Command] {
        var commands: [Command] = [
            Command(executable: "/bin/launchctl", arguments: ["setenv", envAlignment, config.corner.launchctlValue]),
        ]
        if config.minimalFPSOnly {
            commands.append(Command(executable: "/bin/launchctl", arguments: ["setenv", envElements, "fps"]))
        } else {
            commands.append(Command(executable: "/bin/launchctl", arguments: ["unsetenv", envElements]))
        }
        return commands
    }

    /// Launches a single app bundle with the Metal HUD enabled via `open --env`
    /// without altering global defaults.
    static func launchGameCommand(appPath: String, config: Config) -> Command {
        var args: [String] = [
            "--env", "\(envEnabled)=1",
            "--env", "\(envAlignment)=\(config.corner.launchctlValue)",
        ]
        if config.minimalFPSOnly {
            args.append(contentsOf: ["--env", "\(envElements)=fps"])
        }
        args.append(appPath)
        return Command(executable: "/usr/bin/open", arguments: args)
    }

    /// Parses the output of `defaults read -g MetalForceHudEnabled`.
    static func parseDefaultsBool(_ output: String) -> Bool {
        let normalized = output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "1" || normalized == "true" || normalized == "yes"
    }

    static func statusSummary(isEnabled: Bool, corner: Corner, minimalFPSOnly: Bool) -> String {
        guard isEnabled else {
            return String(localized: "Off")
        }
        let style = minimalFPSOnly ? String(localized: "FPS only") : String(localized: "Full HUD")
        return String(localized: "On · \(corner.label) · \(style)")
    }
}
