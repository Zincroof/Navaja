import AppKit
import Foundation

/// Curated terminal color themes for Ghostty and Apple Terminal.app.
/// Zero background cost; writes only when explicitly clicked and saves backups when replacing existing files.
@MainActor
final class TerminalThemeService: ObservableObject {
    static let shared = TerminalThemeService()

    struct Theme: Identifiable, Sendable {
        let id: String
        let name: String
        let background: String
        let foreground: String
        let cursor: String
        let selection: String
        /// 16 ANSI hex colors (0..15).
        let palette: [String]
    }

    static let themes: [Theme] = [
        Theme(
            id: "catppuccin-mocha",
            name: "Catppuccin Mocha",
            background: "#1e1e2e",
            foreground: "#cdd6f4",
            cursor: "#f5e0dc",
            selection: "#585b70",
            palette: [
                "#45475a", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#bac2de",
                "#585b70", "#f38ba8", "#a6e3a1", "#f9e2af", "#89b4fa", "#f5c2e7", "#94e2d5", "#a6adc8"
            ]
        ),
        Theme(
            id: "tokyo-night",
            name: "Tokyo Night",
            background: "#1a1b26",
            foreground: "#c0caf5",
            cursor: "#c0caf5",
            selection: "#33467c",
            palette: [
                "#15161e", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6",
                "#414868", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#c0caf5"
            ]
        ),
        Theme(
            id: "dracula",
            name: "Dracula",
            background: "#282a36",
            foreground: "#f8f8f2",
            cursor: "#f8f8f2",
            selection: "#44475a",
            palette: [
                "#21222c", "#ff5555", "#50fa7b", "#f1fa8c", "#bd93f9", "#ff79c6", "#8be9fd", "#f8f8f2",
                "#6272a4", "#ff6e6e", "#69ff94", "#ffffa5", "#d6acff", "#ff92df", "#a4ffff", "#ffffff"
            ]
        ),
        Theme(
            id: "nord",
            name: "Nord",
            background: "#2e3440",
            foreground: "#d8dee9",
            cursor: "#d8dee9",
            selection: "#4c566a",
            palette: [
                "#3b4252", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#88c0d0", "#e5e9f0",
                "#4c566a", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#8fbcbb", "#eceff4"
            ]
        ),
        Theme(
            id: "gruvbox-dark",
            name: "Gruvbox Dark",
            background: "#282828",
            foreground: "#ebdbb2",
            cursor: "#ebdbb2",
            selection: "#504945",
            palette: [
                "#282828", "#cc241d", "#98971a", "#d79921", "#458588", "#b16286", "#689d6a", "#a89984",
                "#928374", "#fb4934", "#b8bb26", "#fabd2f", "#83a598", "#d3869b", "#8ec07c", "#ebdbb2"
            ]
        ),
        Theme(
            id: "solarized-light",
            name: "Solarized Light",
            background: "#fdf6e3",
            foreground: "#657b83",
            cursor: "#586e75",
            selection: "#eee8d5",
            palette: [
                "#073642", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#eee8d5",
                "#002b36", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3"
            ]
        )
    ]

    @Published private(set) var statusMessage: String?

    private init() {}

    nonisolated static func ghosttyConfig(for theme: Theme) -> String {
        var lines: [String] = [
            "background = \(theme.background)",
            "foreground = \(theme.foreground)",
            "cursor-color = \(theme.cursor)",
            "selection-background = \(theme.selection)"
        ]
        for (index, hex) in theme.palette.enumerated() {
            lines.append("palette = \(index)=\(hex)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func copyGhosttyConfig(_ theme: Theme) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.ghosttyConfig(for: theme), forType: .string)
        statusMessage = "Copied Ghostty config for \(theme.name)."
    }

    func saveGhosttyThemeFile(_ theme: Theme) {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/ghostty/themes", isDirectory: true)
        let target = dir.appendingPathComponent(theme.id)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: target.path) {
                let backup = dir.appendingPathComponent("\(theme.id).bak")
                if FileManager.default.fileExists(atPath: backup.path) {
                    try FileManager.default.removeItem(at: backup)
                }
                try FileManager.default.copyItem(at: target, to: backup)
            }
            try Self.ghosttyConfig(for: theme).write(to: target, atomically: true, encoding: .utf8)
            statusMessage = "Saved ~/.config/ghostty/themes/\(theme.id) — add `theme = \(theme.id)` to your Ghostty config."
        } catch {
            statusMessage = "Couldn't write Ghostty theme file."
        }
    }

    func openInTerminalApp(_ theme: Theme) {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Navaja/TerminalThemes", isDirectory: true)
        let fileURL = dir.appendingPathComponent("\(theme.id).terminal")

        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "name": theme.name,
                "type": "Window Settings",
                "ProfileCurrentVersion": 2.06,
                "BackgroundColor": try archivedColor(hex: theme.background),
                "TextColor": try archivedColor(hex: theme.foreground),
                "CursorColor": try archivedColor(hex: theme.cursor),
                "SelectionColor": try archivedColor(hex: theme.selection)
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: fileURL, options: .atomic)
            NSWorkspace.shared.open(fileURL)
            statusMessage = "Opened \(theme.name) in Terminal.app."
        } catch {
            statusMessage = "Couldn't generate Terminal.app profile for \(theme.name)."
        }
    }

    private func archivedColor(hex: String) throws -> Data {
        let nsColor = Self.nsColor(from: hex)
        return try NSKeyedArchiver.archivedData(withRootObject: nsColor, requiringSecureCoding: false)
    }

    nonisolated static func nsColor(from hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xff) / 255.0
        let g = CGFloat((value >> 8) & 0xff) / 255.0
        let b = CGFloat(value & 0xff) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}
