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
        ToolItem(id: "auto-calculator", title: String(localized: "Calculator"), subtitle: String(localized: "Do math, convert units or add up a list"), symbol: "plus.forwardslash.minus", keywords: ["calc", "math", "sum", "numbers", "convert", "units"]),
        ToolItem(id: "shortcut-cheatsheet", title: String(localized: "Shortcut Cheat Sheet"), subtitle: String(localized: "See the shortcuts of any open app"), symbol: "command", keywords: ["keys", "hotkeys", "menu", "keyclu"]),
        ToolItem(id: "mini-calendar", title: String(localized: "Mini Calendar"), subtitle: String(localized: "See the month"), symbol: "calendar", keywords: ["date", "month", "week", "itsycal"]),
        ToolItem(id: "screen-recording", title: String(localized: "Screen Recording"), subtitle: String(localized: "Record your screen, trim it and save a GIF"), symbol: "record.circle", keywords: ["record", "video", "gif", "capture", "trim", "mp4"]),
        ToolItem(id: "screenshot-annotate", title: String(localized: "Screenshot & Annotate"), subtitle: String(localized: "Take a screenshot, draw on it and cover private details"), symbol: "viewfinder", keywords: ["shot", "scrolling", "long", "shottr", "capture", "redact", "annotate", "image"]),
        ToolItem(id: "private-translate", title: String(localized: "Private Translate"), subtitle: String(localized: "Translate on your Mac. Nothing is sent."), symbol: "translate", keywords: ["translate", "language", "offline", "dictionary", "spanish", "french"]),
        ToolItem(id: "meeting-mode", title: String(localized: "Meeting Mode"), subtitle: String(localized: "Get ready for a call"), symbol: "video.badge.checkmark", keywords: ["meeting", "call", "zoom", "teams", "present", "share", "mute", "awake"]),
        ToolItem(id: "game-fps-overlay", title: String(localized: "Game FPS Overlay"), subtitle: String(localized: "Show the frame rate in games"), symbol: "speedometer", keywords: ["fps", "game", "gaming", "overlay", "hud", "metal", "frame", "counter"]),
        ToolItem(id: "type-swap", title: String(localized: "TypeSwap"), subtitle: String(localized: "Jump between the text boxes you are typing in"), symbol: "arrow.left.arrow.right.square", keywords: ["typeswap", "input", "focus", "text", "tab", "switch", "chat", "whatsapp", "prompt"]),
        ToolItem(id: "display-downscale", title: String(localized: "More Screen Space"), subtitle: String(localized: "Make everything smaller so more fits on an external monitor"), symbol: "arrow.down.right.and.arrow.up.left.rectangle", keywords: ["downscale", "scale", "1080p", "1440p", "space", "smaller", "kde", "mirror", "hidpi", "resolution"]),
        ToolItem(id: "audio-router", title: String(localized: "Output per App"), subtitle: String(localized: "Send each app to its own speakers or headphones"), symbol: "speaker.wave.3.fill", keywords: ["audio", "sound", "output", "route", "headphones", "bluetooth", "speaker", "alerts", "notifications", "per-app"]),
        ToolItem(id: "podcasts", title: String(localized: "Podcasts"), subtitle: String(localized: "Stream or download podcasts with OPML import and local stats"), symbol: "dot.radiowaves.left.and.right", keywords: ["podcast", "rss", "opml", "pocket casts", "audio", "episodes"]),
        ToolItem(id: "on-air-light", title: String(localized: "Keyboard \"ON AIR\" Light"), subtitle: String(localized: "Light up your Logitech keyboard whenever the microphone is live"), symbol: "light.beacon.max", keywords: ["on air", "mic", "microphone", "keyboard", "rgb", "logitech", "call", "recording"]),
        ToolItem(id: "typing-flow-shield", title: String(localized: "Typing Flow Shield"), subtitle: String(localized: "Fade overlays and pause alerts while typing fast"), symbol: "shield.lefthalf.filled", keywords: ["typing", "flow", "shield", "focus", "distraction", "overlays", "notch", "notes", "wpm"]),
        ToolItem(id: "skylight", title: String(localized: "Windowless-Room Skylight"), subtitle: String(localized: "Gentle circadian brightness and warmth arc across the day"), symbol: "sun.horizon.fill", keywords: ["skylight", "circadian", "sun", "daylight", "warmth", "kelvin", "brightness", "windowless"]),
        ToolItem(id: "boss-mode", title: String(localized: "Boss Mode"), subtitle: String(localized: "Instant offline Excel sheet + mute audio/mic (Esc to close)"), symbol: "tablecells", keywords: ["boss", "panic", "excel", "spreadsheet", "work", "busy", "hide"]),
        ToolItem(id: "module-picker", title: String(localized: "Choose Your Tools"), subtitle: String(localized: "Choose which tools are on"), symbol: "square.grid.2x2", keywords: ["modules", "suite", "ninite", "enable"]),
        ToolItem(id: "dns-picker", title: String(localized: "DNS Picker"), subtitle: String(localized: "Choose a DNS service and test which is fastest"), symbol: "network", keywords: ["dns", "nextdns", "quad9", "cloudflare", "privacy"]),
        ToolItem(id: "family-dns", title: String(localized: "Family & Kid Mode"), subtitle: String(localized: "Block unsafe sites, set a time limit and limit the volume"), symbol: "figure.and.child.holdinghands", keywords: ["kid", "family", "parent", "timer", "logout", "dns"]),
        ToolItem(id: "privacy-hardening", title: String(localized: "Apple Ads & Analytics"), subtitle: String(localized: "Turn off Apple's ads, web suggestions and Siri analytics"), symbol: "hand.raised", keywords: ["telemetry", "ads", "siri", "privacy"]),
        ToolItem(id: "tracker-zapper", title: String(localized: "Remove Link Tracking"), subtitle: String(localized: "Remove tracking codes from the link you copied"), symbol: "link.badge.plus", keywords: ["url", "utm", "trackers", "clipboard"]),
        ToolItem(id: "disk-analyzer", title: String(localized: "Disk Analyzer"), subtitle: String(localized: "See which folders use the most space"), symbol: "internaldrive", keywords: ["storage", "space", "folders", "size"]),
        ToolItem(id: "file-inspector", title: String(localized: "File Checker"), subtitle: String(localized: "See who made an app or download, and if it was changed"), symbol: "doc.badge.gearshape", keywords: ["hash", "sha256", "codesign", "verify"]),
        ToolItem(id: "terminal-themes", title: String(localized: "Terminal Themes"), subtitle: String(localized: "Colors for Terminal and Ghostty"), symbol: "terminal", keywords: ["ghostty", "theme", "color", "shell"]),
        ToolItem(id: "color-contrast", title: String(localized: "Color Contrast Checker"), subtitle: String(localized: "Check if text is easy to read on its background"), symbol: "circle.lefthalf.filled", keywords: ["wcag", "a11y", "color", "contrast"]),
        ToolItem(id: "bulk-renamer", title: String(localized: "Bulk File Renamer"), subtitle: String(localized: "Rename many files at once"), symbol: "pencil.line", keywords: ["rename", "batch", "files"]),
        ToolItem(id: "screen-cleaner", title: String(localized: "Screen Cleaner"), subtitle: String(localized: "Turn every screen black so you can wipe it"), symbol: "sparkles", keywords: ["wipe", "clean", "black", "display"]),
        ToolItem(id: "artifact-purger", title: String(localized: "Build Folder Cleaner"), subtitle: String(localized: "Find old build folders, such as node_modules"), symbol: "trash", keywords: ["dev", "clean", "build", "cache"]),
        ToolItem(id: "scheduled-cleaning", title: String(localized: "Scheduled Cleaning"), subtitle: String(localized: "Move old files to the Trash on a schedule"), symbol: "calendar.badge.clock", keywords: ["clean", "cache", "logs", "weekly"]),
        ToolItem(id: "chat-files", title: String(localized: "Chat App Files"), subtitle: String(localized: "Find files chat apps left in Downloads"), symbol: "bubble.left.and.bubble.right", keywords: ["whatsapp", "telegram", "slack", "discord", "downloads"]),
        ToolItem(id: "installer-sweeper", title: String(localized: "Old Installers"), subtitle: String(localized: "Find old installers"), symbol: "shippingbox", keywords: ["dmg", "pkg", "downloads"]),
        ToolItem(id: "mole-tools", title: String(localized: "Apps & Cleanup"), subtitle: String(localized: "Remove apps and clear old caches"), symbol: "wrench.and.screwdriver", keywords: ["uninstall", "cleanup", "cache", "mole"]),
        ToolItem(id: "plain-paste", title: String(localized: "Paste as Plain Text"), subtitle: String(localized: "Remove formatting from the clipboard"), symbol: "textformat", keywords: ["paste", "plain", "format", "clipboard", "text"]),
        ToolItem(id: "text-extractor", title: String(localized: "Text Extractor"), subtitle: String(localized: "Copy text or a QR code from the screen"), symbol: "text.viewfinder", keywords: ["ocr", "text", "copy", "screen", "qr", "scan"]),
        ToolItem(id: "pointer-tools", title: String(localized: "Find My Mouse & Pointer Jump"), subtitle: String(localized: "Show where the pointer is"), symbol: "cursorarrow.rays", keywords: ["mouse", "pointer", "cursor", "find", "spotlight"]),
        ToolItem(id: "image-converter", title: String(localized: "Image Converter"), subtitle: String(localized: "Resize or convert images and remove their location"), symbol: "photo.on.rectangle", keywords: ["image", "photo", "resize", "heic", "jpeg", "png", "exif"]),
        ToolItem(id: "file-usage", title: String(localized: "What's Using This?"), subtitle: String(localized: "See which app is using a file or drive"), symbol: "externaldrive.badge.questionmark", keywords: ["lock", "eject", "drive", "busy", "open", "lsof"]),
        ToolItem(id: "security-check", title: String(localized: "Security Check"), subtitle: String(localized: "See what starts by itself, uses the network or can watch your keyboard"), symbol: "checkmark.shield", keywords: ["security", "keylogger", "startup", "camera", "persistence", "malware", "network", "connections", "lid", "dylib"]),
        ToolItem(id: "local-vault", title: String(localized: "Password Vault & 2FA"), subtitle: String(localized: "Encrypted offline passwords, 2FA TOTP codes, and password generator"), symbol: "lock.shield", keywords: ["password", "vault", "2fa", "totp", "authenticator", "otp", "secret", "keychain", "touch id"]),
        ToolItem(id: "hardware-log", title: String(localized: "Hardware Log"), subtitle: String(localized: "See display, sleep and charger changes"), symbol: "list.bullet.rectangle", keywords: ["log", "monitor", "disconnect", "sleep", "debug"]),
        ToolItem(id: "display-advice", title: String(localized: "Display Advice"), subtitle: String(localized: "Find out why a display is slow or blurry"), symbol: "lightbulb", keywords: ["hz", "refresh", "blurry", "hidpi", "scaling", "120", "144", "monitor"]),
        ToolItem(id: "click-rings", title: String(localized: "Click Rings"), subtitle: String(localized: "Draw a ring around each click"), symbol: "cursorarrow.click.2", keywords: ["click", "demo", "record", "highlight"]),
        ToolItem(id: "camera-mirror", title: String(localized: "Camera Mirror"), subtitle: String(localized: "See yourself before a call"), symbol: "web.camera", keywords: ["camera", "webcam", "mirror", "face", "call", "video"]),
        ToolItem(id: "all-shortcuts", title: String(localized: "Navaja Shortcuts"), subtitle: String(localized: "See and change every Navaja shortcut"), symbol: "keyboard", keywords: ["keys", "hotkeys", "shortcuts", "clash"]),
        ToolItem(id: "text-snippets", title: String(localized: "Text Snippets"), subtitle: String(localized: "Edit your short codes and saved text"), symbol: "text.append", keywords: ["snippet", "expand", "text", "code"]),
        ToolItem(id: "app-usage", title: String(localized: "App Usage"), subtitle: String(localized: "See how long you use each app"), symbol: "chart.bar", keywords: ["time", "screen time", "stats", "hours"]),
        ToolItem(id: "hosts-file", title: String(localized: "Hosts File"), subtitle: String(localized: "Block websites, or send a name to another address"), symbol: "network", keywords: ["hosts", "block", "website", "dns"]),
        ToolItem(id: "homebrew", title: String(localized: "Homebrew"), subtitle: String(localized: "Update, install and remove packages"), symbol: "shippingbox", keywords: ["brew", "cask", "update", "package"]),
        ToolItem(id: "app-updates", title: String(localized: "App Updates"), subtitle: String(localized: "Find newer versions of your apps"), symbol: "arrow.down.app", keywords: ["update", "version", "upgrade"]),
        ToolItem(id: "processes", title: String(localized: "Processes & Ports"), subtitle: String(localized: "See what is busy or using a port, and stop it"), symbol: "cpu", keywords: ["kill", "port", "task manager", "activity", "slow"]),
        ToolItem(id: "floating-notes", title: String(localized: "Floating Notes"), subtitle: String(localized: "Small notes on top of your windows"), symbol: "note.text", keywords: ["sticky", "note", "memo"]),
        ToolItem(id: "wallpaper-picker", title: String(localized: "Wallpaper Picker"), subtitle: String(localized: "Browse pictures and use one on any display"), symbol: "photo.on.rectangle", keywords: ["wallpaper", "desktop", "background", "picture"]),
        ToolItem(id: "radial-menu", title: String(localized: "Radial Menu"), subtitle: String(localized: "A ring of apps and tools around the pointer"), symbol: "circle.grid.cross", keywords: ["pie", "wheel", "launcher", "ring"]),
        ToolItem(id: "workspaces", title: String(localized: "Workspaces"), subtitle: String(localized: "Save your open apps and windows, and bring them back"), symbol: "macwindow.on.rectangle", keywords: ["layout", "windows", "restore", "session"]),
        ToolItem(id: "space-scenarios", title: String(localized: "Named Spaces & Scenarios"), subtitle: String(localized: "Restore displays, audio, wallpapers, apps, and windows together"), symbol: "rectangle.3.group", keywords: ["spaces", "scenarios", "multi-monitor", "profile", "desk", "dock", "wallpaper", "audio", "arrangement"]),
        ToolItem(id: "always-on-top", title: String(localized: "Always on Top"), subtitle: String(localized: "Pin any window floating above your workspace with live preview"), symbol: "pin.square", keywords: ["always on top", "pin", "float", "pip", "overlay", "opacity", "click through", "window"]),
        ToolItem(id: "ai-usage-tracker", title: String(localized: "AI Usage Tracker"), subtitle: String(localized: "Track tokens and estimated spend across Claude Code, Codex CLI, and AI APIs"), symbol: "chart.bar.doc.horizontal", keywords: ["ai", "usage", "tokens", "claude", "codex", "openai", "anthropic", "cost", "budget", "spend"]),
        ToolItem(id: "screenshot-share", title: String(localized: "Screenshot Share Links"), subtitle: String(localized: "Upload screenshots on demand to expiring links or your own HTTPS storage"), symbol: "link.badge.plus", keywords: ["screenshot", "share", "link", "upload", "expire", "url", "storage"]),
        ToolItem(id: "gamer-pack", title: String(localized: "Gamer & Controller Pack"), subtitle: String(localized: "Controllers, DualSense triggers, crosshair overlay, and exit guard"), symbol: "gamecontroller.fill", keywords: ["gamer", "controller", "dualsense", "xbox", "ps5", "haptics", "rumble", "crosshair", "exit guard", "shader", "steam"]),
        ToolItem(id: "voice-studio", title: String(localized: "Voice Isolation & Voice Changer"), subtitle: String(localized: "On-device noise gate, vocal EQ, and real-time voice presets"), symbol: "waveform.and.mic", keywords: ["voice", "isolation", "changer", "noise gate", "eq", "pitch", "robot", "radio", "chipmunk", "deep", "mic", "blackhole"]),
        ToolItem(id: "quit-apps", title: String(localized: "Quit Several Apps"), subtitle: String(localized: "Choose open apps and quit them together"), symbol: "xmark.app", keywords: ["quit", "close", "apps", "all"]),
        ToolItem(id: "eject-drives", title: String(localized: "Eject All External Drives"), subtitle: String(localized: "Safely eject drives and disk images"), symbol: "eject", keywords: ["eject", "drive", "usb", "unmount"]),
        ToolItem(id: "permissions", title: String(localized: "Permissions"), subtitle: String(localized: "See what each macOS permission is for and which tools use it"), symbol: "checkmark.shield", keywords: ["privacy", "access", "accessibility", "screen recording", "revoke"]),
        ToolItem(id: "toggle-low-power", title: String(localized: "Toggle Low Power Mode"), subtitle: String(localized: "Save battery with macOS Low Power Mode"), symbol: "battery.25", keywords: ["battery", "low power", "save", "power"]),
        ToolItem(id: "empty-trash", title: String(localized: "Empty Trash"), subtitle: String(localized: "Permanently delete items in the Trash"), symbol: "trash", keywords: ["trash", "empty", "delete", "clean"]),
    ]

    static let builtInEmoji: [EmojiEntry] = [
        EmojiEntry(id: "check", symbol: "✅", name: String(localized: "Check Mark"), keywords: ["done", "ok", "yes", "pass"]),
        EmojiEntry(id: "rocket", symbol: "🚀", name: String(localized: "Rocket"), keywords: ["launch", "ship", "deploy", "fast"]),
        EmojiEntry(id: "fire", symbol: "🔥", name: String(localized: "Fire"), keywords: ["hot", "lit", "awesome"]),
        EmojiEntry(id: "sparkles", symbol: "✨", name: String(localized: "Sparkles"), keywords: ["new", "polish", "clean", "magic"]),
        EmojiEntry(id: "lock", symbol: "🔒", name: String(localized: "Lock"), keywords: ["private", "secure", "privacy"]),
        EmojiEntry(id: "shield", symbol: "🛡️", name: String(localized: "Shield"), keywords: ["protect", "security", "safe"]),
        EmojiEntry(id: "warning", symbol: "⚠️", name: String(localized: "Warning"), keywords: ["alert", "caution"]),
        EmojiEntry(id: "bug", symbol: "🐛", name: String(localized: "Bug"), keywords: ["fix", "issue", "debug"]),
        EmojiEntry(id: "wrench", symbol: "🔧", name: String(localized: "Wrench"), keywords: ["tool", "config", "repair"]),
        EmojiEntry(id: "mac", symbol: "💻", name: String(localized: "Laptop"), keywords: ["mac", "computer", "code"]),
        EmojiEntry(id: "coffee", symbol: "☕", name: String(localized: "Coffee"), keywords: ["cafe", "break", "awake"]),
        EmojiEntry(id: "calendar", symbol: "📅", name: String(localized: "Calendar"), keywords: ["date", "schedule", "meeting"]),
        EmojiEntry(id: "memo", symbol: "📝", name: String(localized: "Memo"), keywords: ["note", "write", "draft"]),
        EmojiEntry(id: "folder", symbol: "📁", name: String(localized: "Folder"), keywords: ["file", "directory"]),
        EmojiEntry(id: "link", symbol: "🔗", name: String(localized: "Link"), keywords: ["url", "web"]),
        EmojiEntry(id: "arrow-right", symbol: "→", name: String(localized: "Right Arrow"), keywords: ["arrow", "next"]),
        EmojiEntry(id: "cmd", symbol: "⌘", name: String(localized: "Command Key"), keywords: ["mac", "shortcut", "key"]),
        EmojiEntry(id: "opt", symbol: "⌥", name: String(localized: "Option Key"), keywords: ["alt", "mac", "key"]),
        EmojiEntry(id: "shift", symbol: "⇧", name: String(localized: "Shift Key"), keywords: ["mac", "key"]),
        EmojiEntry(id: "ctrl", symbol: "⌃", name: String(localized: "Control Key"), keywords: ["mac", "key"]),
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
                case .expression: String(localized: "Press Return to copy result")
                case .listSum(let count): String(localized: "Sum of \(count) numbers. Press Return to copy.")
                case .conversion(let detail): String(localized: "\(detail). Press Return to copy.")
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
                title: String(localized: "Open \(url.host ?? url.absoluteString)"),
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

        // Every other tool too. Those open on their page in Settings.
        let known = Set(matchedTools.map(\.id))
        for tool in ToolPlaces.search(query) where !known.contains(tool.id) && tool.id != "command-palette" {
            results.append(SearchResult(id: "tool::\(tool.id)", title: tool.name, subtitle: tool.summary, symbol: "gearshape", kind: .tool(id: tool.id)))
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
                    subtitle: String(localized: "Copy symbol to clipboard"),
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
