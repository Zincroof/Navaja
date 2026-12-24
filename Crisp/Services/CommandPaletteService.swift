import Foundation

/// Pure-Foundation offline Command Palette engine (Raycast-style core, zero AI/backend).
/// Supports inline math (via AutoCalculatorService), snippets, quicklinks, emoji, and Navaja actions.
enum CommandPaletteEngine {
    struct Snippet: Identifiable, Codable, Equatable, Sendable {
        let id: UUID
        var trigger: String
        var title: String
        var body: String

        init(id: UUID = UUID(), trigger: String, title: String, body: String) {
            self.id = id
            self.trigger = trigger
            self.title = title
            self.body = body
        }
    }

    struct EmojiEntry: Identifiable, Equatable, Sendable {
        let id: String
        let symbol: String
        let name: String
        let keywords: [String]
    }

    struct ToolItem: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let keywords: [String]
    }

    enum ResultKind: Equatable, Sendable {
        case calculation(formatted: String, detail: String)
        case tool(id: String)
        case snippet(Snippet)
        case emoji(EmojiEntry)
        case openURL(URL)
    }

    struct SearchResult: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let subtitle: String
        let symbol: String
        let kind: ResultKind
    }

    static let builtInTools: [ToolItem] = [
        ToolItem(id: "auto-calculator", title: "Calculator", subtitle: "Do math, convert units or add up a list", symbol: "plus.forwardslash.minus", keywords: ["calc", "math", "sum", "numbers", "convert", "units"]),
        ToolItem(id: "shortcut-cheatsheet", title: "Shortcut Cheat Sheet", subtitle: "See the shortcuts of any open app", symbol: "command", keywords: ["keys", "hotkeys", "menu", "keyclu"]),
        ToolItem(id: "mini-calendar", title: "Mini Calendar", subtitle: "See the month", symbol: "calendar", keywords: ["date", "month", "week", "itsycal"]),
        ToolItem(id: "screen-recording", title: "Screen Recording", subtitle: "Record your screen, trim it and save a GIF", symbol: "record.circle", keywords: ["record", "video", "gif", "capture", "trim", "mp4"]),
        ToolItem(id: "screenshot-annotate", title: "Screenshot & Annotate", subtitle: "Take a screenshot, draw on it and cover private details", symbol: "viewfinder", keywords: ["shot", "scrolling", "long", "shottr", "capture", "redact", "annotate", "image"]),
        ToolItem(id: "private-translate", title: "Private Translate", subtitle: "Translate on your Mac. Nothing is sent.", symbol: "translate", keywords: ["translate", "language", "offline", "dictionary", "spanish", "french"]),
        ToolItem(id: "meeting-mode", title: "Meeting Mode", subtitle: "Get ready for a call", symbol: "video.badge.checkmark", keywords: ["meeting", "call", "zoom", "teams", "present", "share", "mute", "awake"]),
        ToolItem(id: "game-fps-overlay", title: "Game FPS Overlay", subtitle: "Show the frame rate in games", symbol: "speedometer", keywords: ["fps", "game", "gaming", "overlay", "hud", "metal", "frame", "counter"]),
        ToolItem(id: "type-swap", title: "TypeSwap", subtitle: "Jump between the text boxes you are typing in", symbol: "arrow.left.arrow.right.square", keywords: ["typeswap", "input", "focus", "text", "tab", "switch", "chat", "whatsapp", "prompt"]),
        ToolItem(id: "display-downscale", title: "More Screen Space", subtitle: "Make everything smaller so more fits on an external monitor", symbol: "arrow.down.right.and.arrow.up.left.rectangle", keywords: ["downscale", "scale", "1080p", "1440p", "space", "smaller", "kde", "mirror", "hidpi", "resolution"]),
        ToolItem(id: "audio-router", title: "Output per App", subtitle: "Send each app to its own speakers or headphones", symbol: "speaker.wave.3.fill", keywords: ["audio", "sound", "output", "route", "headphones", "bluetooth", "speaker", "alerts", "notifications", "per-app"]),
        ToolItem(id: "boss-mode", title: "Boss Mode", subtitle: "Instant offline Excel sheet + mute audio/mic (Esc to close)", symbol: "tablecells", keywords: ["boss", "panic", "excel", "spreadsheet", "work", "busy", "hide"]),
        ToolItem(id: "module-picker", title: "Choose Your Tools", subtitle: "Choose which tools are on", symbol: "square.grid.2x2", keywords: ["modules", "suite", "ninite", "enable"]),
        ToolItem(id: "dns-picker", title: "DNS Picker", subtitle: "Choose a DNS service and test which is fastest", symbol: "network", keywords: ["dns", "nextdns", "quad9", "cloudflare", "privacy"]),
        ToolItem(id: "family-dns", title: "Family & Kid Mode", subtitle: "Block unsafe sites, set a time limit and limit the volume", symbol: "figure.and.child.holdinghands", keywords: ["kid", "family", "parent", "timer", "logout", "dns"]),
        ToolItem(id: "privacy-hardening", title: "Apple Ads & Analytics", subtitle: "Turn off Apple's ads, web suggestions and Siri analytics", symbol: "hand.raised", keywords: ["telemetry", "ads", "siri", "privacy"]),
        ToolItem(id: "tracker-zapper", title: "Remove Link Tracking", subtitle: "Remove tracking codes from the link you copied", symbol: "link.badge.plus", keywords: ["url", "utm", "trackers", "clipboard"]),
        ToolItem(id: "disk-analyzer", title: "Disk Analyzer", subtitle: "See which folders use the most space", symbol: "internaldrive", keywords: ["storage", "space", "folders", "size"]),
        ToolItem(id: "file-inspector", title: "File Checker", subtitle: "See who made an app or download, and if it was changed", symbol: "doc.badge.gearshape", keywords: ["hash", "sha256", "codesign", "verify"]),
        ToolItem(id: "terminal-themes", title: "Terminal Themes", subtitle: "Colors for Terminal and Ghostty", symbol: "terminal", keywords: ["ghostty", "theme", "color", "shell"]),
        ToolItem(id: "color-contrast", title: "Color Contrast Checker", subtitle: "Check if text is easy to read on its background", symbol: "circle.lefthalf.filled", keywords: ["wcag", "a11y", "color", "contrast"]),
        ToolItem(id: "bulk-renamer", title: "Bulk File Renamer", subtitle: "Rename many files at once", symbol: "pencil.line", keywords: ["rename", "batch", "files"]),
        ToolItem(id: "screen-cleaner", title: "Screen Cleaner", subtitle: "Turn every screen black so you can wipe it", symbol: "sparkles", keywords: ["wipe", "clean", "black", "display"]),
        ToolItem(id: "artifact-purger", title: "Build Folder Cleaner", subtitle: "Find old build folders, such as node_modules", symbol: "trash", keywords: ["dev", "clean", "build", "cache"]),
        ToolItem(id: "scheduled-cleaning", title: "Scheduled Cleaning", subtitle: "Move old files to the Trash on a schedule", symbol: "calendar.badge.clock", keywords: ["clean", "cache", "logs", "weekly"]),
        ToolItem(id: "chat-files", title: "Chat App Files", subtitle: "Find files chat apps left in Downloads", symbol: "bubble.left.and.bubble.right", keywords: ["whatsapp", "telegram", "slack", "discord", "downloads"]),
        ToolItem(id: "installer-sweeper", title: "Old Installers", subtitle: "Find old installers", symbol: "shippingbox", keywords: ["dmg", "pkg", "downloads"]),
        ToolItem(id: "mole-tools", title: "Apps & Cleanup", subtitle: "Remove apps and clear old caches", symbol: "wrench.and.screwdriver", keywords: ["uninstall", "cleanup", "cache", "mole"]),
        ToolItem(id: "plain-paste", title: "Paste as Plain Text", subtitle: "Remove formatting from the clipboard", symbol: "textformat", keywords: ["paste", "plain", "format", "clipboard", "text"]),
        ToolItem(id: "text-extractor", title: "Text Extractor", subtitle: "Copy text or a QR code from the screen", symbol: "text.viewfinder", keywords: ["ocr", "text", "copy", "screen", "qr", "scan"]),
        ToolItem(id: "pointer-tools", title: "Find My Mouse & Pointer Jump", subtitle: "Show where the pointer is", symbol: "cursorarrow.rays", keywords: ["mouse", "pointer", "cursor", "find", "spotlight"]),
        ToolItem(id: "image-converter", title: "Image Converter", subtitle: "Resize or convert images and remove their location", symbol: "photo.on.rectangle", keywords: ["image", "photo", "resize", "heic", "jpeg", "png", "exif"]),
        ToolItem(id: "file-usage", title: "What's Using This?", subtitle: "See which app is using a file or drive", symbol: "externaldrive.badge.questionmark", keywords: ["lock", "eject", "drive", "busy", "open", "lsof"]),
        ToolItem(id: "security-check", title: "Security Check", subtitle: "See what starts by itself, uses the network or can watch your keyboard", symbol: "checkmark.shield", keywords: ["security", "keylogger", "startup", "camera", "persistence", "malware", "network", "connections", "lid", "dylib"]),
        ToolItem(id: "hardware-log", title: "Hardware Log", subtitle: "See display, sleep and charger changes", symbol: "list.bullet.rectangle", keywords: ["log", "monitor", "disconnect", "sleep", "debug"]),
        ToolItem(id: "display-advice", title: "Display Advice", subtitle: "Find out why a display is slow or blurry", symbol: "lightbulb", keywords: ["hz", "refresh", "blurry", "hidpi", "scaling", "120", "144", "monitor"]),
        ToolItem(id: "click-rings", title: "Click Rings", subtitle: "Draw a ring around each click", symbol: "cursorarrow.click.2", keywords: ["click", "demo", "record", "highlight"]),
        ToolItem(id: "camera-mirror", title: "Camera Mirror", subtitle: "See yourself before a call", symbol: "web.camera", keywords: ["camera", "webcam", "mirror", "face", "call", "video"]),
        ToolItem(id: "all-shortcuts", title: "Navaja Shortcuts", subtitle: "See and change every Navaja shortcut", symbol: "keyboard", keywords: ["keys", "hotkeys", "shortcuts", "clash"]),
        ToolItem(id: "text-snippets", title: "Text Snippets", subtitle: "Edit your short codes and saved text", symbol: "text.append", keywords: ["snippet", "expand", "text", "code"]),
        ToolItem(id: "app-usage", title: "App Usage", subtitle: "See how long you use each app", symbol: "chart.bar", keywords: ["time", "screen time", "stats", "hours"]),
        ToolItem(id: "hosts-file", title: "Hosts File", subtitle: "Block websites, or send a name to another address", symbol: "network", keywords: ["hosts", "block", "website", "dns"]),
        ToolItem(id: "homebrew", title: "Homebrew", subtitle: "Update, install and remove packages", symbol: "shippingbox", keywords: ["brew", "cask", "update", "package"]),
        ToolItem(id: "app-updates", title: "App Updates", subtitle: "Find newer versions of your apps", symbol: "arrow.down.app", keywords: ["update", "version", "upgrade"]),
        ToolItem(id: "processes", title: "Processes & Ports", subtitle: "See what is busy or using a port, and stop it", symbol: "cpu", keywords: ["kill", "port", "task manager", "activity", "slow"]),
        ToolItem(id: "floating-notes", title: "Floating Notes", subtitle: "Small notes on top of your windows", symbol: "note.text", keywords: ["sticky", "note", "memo"]),
        ToolItem(id: "wallpaper-picker", title: "Wallpaper Picker", subtitle: "Browse pictures and use one on any display", symbol: "photo.on.rectangle", keywords: ["wallpaper", "desktop", "background", "picture"]),
        ToolItem(id: "radial-menu", title: "Radial Menu", subtitle: "A ring of apps and tools around the pointer", symbol: "circle.grid.cross", keywords: ["pie", "wheel", "launcher", "ring"]),
        ToolItem(id: "workspaces", title: "Workspaces", subtitle: "Save your open apps and windows, and bring them back", symbol: "macwindow.on.rectangle", keywords: ["layout", "windows", "restore", "session"]),
        ToolItem(id: "quit-apps", title: "Quit Several Apps", subtitle: "Choose open apps and quit them together", symbol: "xmark.app", keywords: ["quit", "close", "apps", "all"]),
        ToolItem(id: "eject-drives", title: "Eject All External Drives", subtitle: "Safely eject drives and disk images", symbol: "eject", keywords: ["eject", "drive", "usb", "unmount"]),
    ]

    static let builtInEmoji: [EmojiEntry] = [
        EmojiEntry(id: "check", symbol: "✅", name: "Check Mark", keywords: ["done", "ok", "yes", "pass"]),
        EmojiEntry(id: "rocket", symbol: "🚀", name: "Rocket", keywords: ["launch", "ship", "deploy", "fast"]),
        EmojiEntry(id: "fire", symbol: "🔥", name: "Fire", keywords: ["hot", "lit", "awesome"]),
        EmojiEntry(id: "sparkles", symbol: "✨", name: "Sparkles", keywords: ["new", "polish", "clean", "magic"]),
        EmojiEntry(id: "lock", symbol: "🔒", name: "Lock", keywords: ["private", "secure", "privacy"]),
        EmojiEntry(id: "shield", symbol: "🛡️", name: "Shield", keywords: ["protect", "security", "safe"]),
        EmojiEntry(id: "warning", symbol: "⚠️", name: "Warning", keywords: ["alert", "caution"]),
        EmojiEntry(id: "bug", symbol: "🐛", name: "Bug", keywords: ["fix", "issue", "debug"]),
        EmojiEntry(id: "wrench", symbol: "🔧", name: "Wrench", keywords: ["tool", "config", "repair"]),
        EmojiEntry(id: "mac", symbol: "💻", name: "Laptop", keywords: ["mac", "computer", "code"]),
        EmojiEntry(id: "coffee", symbol: "☕", name: "Coffee", keywords: ["cafe", "break", "awake"]),
        EmojiEntry(id: "calendar", symbol: "📅", name: "Calendar", keywords: ["date", "schedule", "meeting"]),
        EmojiEntry(id: "memo", symbol: "📝", name: "Memo", keywords: ["note", "write", "draft"]),
        EmojiEntry(id: "folder", symbol: "📁", name: "Folder", keywords: ["file", "directory"]),
        EmojiEntry(id: "link", symbol: "🔗", name: "Link", keywords: ["url", "web"]),
        EmojiEntry(id: "arrow-right", symbol: "→", name: "Right Arrow", keywords: ["arrow", "next"]),
        EmojiEntry(id: "cmd", symbol: "⌘", name: "Command Key", keywords: ["mac", "shortcut", "key"]),
        EmojiEntry(id: "opt", symbol: "⌥", name: "Option Key", keywords: ["alt", "mac", "key"]),
        EmojiEntry(id: "shift", symbol: "⇧", name: "Shift Key", keywords: ["mac", "key"]),
        EmojiEntry(id: "ctrl", symbol: "⌃", name: "Control Key", keywords: ["mac", "key"]),
    ]

    static func search(query rawQuery: String, snippets: [Snippet]) -> [SearchResult] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = query.lowercased()
        var results: [SearchResult] = []

        if GoonModeCore.isHiddenSearchMatch(query) {
            results.append(SearchResult(
                id: "tool::goon-mode",
                title: "GoonMode",
                subtitle: "Hidden local-only privacy guard (dim, audio, mic, webcam check)",
                symbol: "eye.slash",
                kind: .tool(id: "goon-mode")
            ))
        }

        if !query.isEmpty, let eval = AutoCalculatorService.evaluate(query) {
            let detail: String = {
                switch eval.kind {
                case .expression: "Press Return to copy result"
                case .listSum(let count): "Sum of \(count) numbers. Press Return to copy."
                case .conversion(let detail): "\(detail). Press Return to copy."
                }
            }()
            results.append(SearchResult(
                id: "calc::\(eval.formatted)",
                title: eval.formatted,
                subtitle: detail,
                symbol: "equal.square",
                kind: .calculation(formatted: eval.formatted, detail: detail)
            ))
        }

        if let url = validWebURL(from: query) {
            results.append(SearchResult(
                id: "url::\(url.absoluteString)",
                title: "Open \(url.host ?? url.absoluteString)",
                subtitle: url.absoluteString,
                symbol: "arrow.up.right.square",
                kind: .openURL(url)
            ))
        }

        let matchedTools = query.isEmpty ? builtInTools : builtInTools.filter { tool in
            tool.title.lowercased().contains(lower) ||
            tool.subtitle.lowercased().contains(lower) ||
            tool.keywords.contains(where: { $0.contains(lower) })
        }
        for tool in matchedTools {
            results.append(SearchResult(
                id: "tool::\(tool.id)",
                title: tool.title,
                subtitle: tool.subtitle,
                symbol: tool.symbol,
                kind: .tool(id: tool.id)
            ))
        }

        let matchedSnippets = query.isEmpty ? snippets : snippets.filter { snippet in
            snippet.title.lowercased().contains(lower) ||
            snippet.trigger.lowercased().contains(lower) ||
            snippet.body.lowercased().contains(lower)
        }
        for snippet in matchedSnippets {
            let sub = snippet.trigger.isEmpty ? snippet.body : "\(snippet.trigger) — \(snippet.body)"
            results.append(SearchResult(
                id: "snippet::\(snippet.id.uuidString)",
                title: snippet.title,
                subtitle: sub,
                symbol: "doc.on.clipboard",
                kind: .snippet(snippet)
            ))
        }

        if !query.isEmpty {
            let matchedEmoji = builtInEmoji.filter { entry in
                entry.name.lowercased().contains(lower) ||
                entry.symbol == query ||
                entry.keywords.contains(where: { $0.contains(lower) })
            }
            for entry in matchedEmoji.prefix(6) {
                results.append(SearchResult(
                    id: "emoji::\(entry.id)",
                    title: "\(entry.symbol)  \(entry.name)",
                    subtitle: "Copy symbol to clipboard",
                    symbol: "face.smiling",
                    kind: .emoji(entry)
                ))
            }
        }

        return results
    }

    static func validWebURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" "),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil else {
            return nil
        }
        return url
    }
}
