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
        ToolItem(id: "auto-calculator", title: "Auto Calculator", subtitle: "Evaluate expressions or sum pasted numbers", symbol: "plus.forwardslash.minus", keywords: ["calc", "math", "sum", "numbers"]),
        ToolItem(id: "shortcut-cheatsheet", title: "Shortcut Cheat Sheet", subtitle: "Show keyboard shortcuts for any running app", symbol: "command", keywords: ["keys", "hotkeys", "menu", "keyclu"]),
        ToolItem(id: "mini-calendar", title: "Mini Calendar", subtitle: "Compact month grid with week numbers", symbol: "calendar", keywords: ["date", "month", "week", "itsycal"]),
        ToolItem(id: "screenshot-annotate", title: "Screenshot & Annotate", subtitle: "Capture, draw arrows, highlight & solidly redact offline", symbol: "viewfinder", keywords: ["shot", "shottr", "capture", "redact", "annotate", "image"]),
        ToolItem(id: "private-translate", title: "Private Translate", subtitle: "100% on-device translation, zero cloud", symbol: "translate", keywords: ["translate", "language", "offline", "dictionary", "spanish", "french"]),
        ToolItem(id: "meeting-mode", title: "Meeting Mode", subtitle: "Auto-reversible call & screen-share prep", symbol: "video.badge.checkmark", keywords: ["meeting", "call", "zoom", "teams", "present", "share", "mute", "awake"]),
        ToolItem(id: "game-fps-overlay", title: "Game FPS Overlay", subtitle: "Show Metal Performance HUD FPS counter on games", symbol: "speedometer", keywords: ["fps", "game", "gaming", "overlay", "hud", "metal", "frame", "counter"]),
        ToolItem(id: "type-swap", title: "TypeSwap", subtitle: "Alt-Tab directly between active text boxes", symbol: "arrow.left.arrow.right.square", keywords: ["typeswap", "input", "focus", "text", "tab", "switch", "chat", "whatsapp", "prompt"]),
        ToolItem(id: "display-downscale", title: "Display Downscale", subtitle: "KDE-style <100% scaling for external monitors", symbol: "arrow.down.right.and.arrow.up.left.rectangle", keywords: ["downscale", "scale", "1080p", "1440p", "space", "smaller", "kde", "mirror", "hidpi", "resolution"]),
        ToolItem(id: "audio-router", title: "Per-App Audio Output", subtitle: "Route apps to different headphones/speakers & split alerts", symbol: "speaker.wave.3.fill", keywords: ["audio", "sound", "output", "route", "headphones", "bluetooth", "speaker", "alerts", "notifications", "per-app"]),
        ToolItem(id: "boss-mode", title: "Boss Mode", subtitle: "Instant offline Excel sheet + mute audio/mic (Esc to close)", symbol: "tablecells", keywords: ["boss", "panic", "excel", "spreadsheet", "work", "busy", "hide"]),
        ToolItem(id: "module-picker", title: "Build Your Navaja", subtitle: "Toggle modules or apply a starter suite", symbol: "square.grid.2x2", keywords: ["modules", "suite", "ninite", "enable"]),
        ToolItem(id: "dns-picker", title: "Private DNS Picker", subtitle: "Cloudflare, Quad9, Canadian Shield, NextDNS & speed test", symbol: "network", keywords: ["dns", "nextdns", "quad9", "cloudflare", "privacy"]),
        ToolItem(id: "family-dns", title: "Family & Kid Mode", subtitle: "Safe DNS profile, session timer, volume cap & parent PIN", symbol: "figure.and.child.holdinghands", keywords: ["kid", "family", "parent", "timer", "logout", "dns"]),
        ToolItem(id: "privacy-hardening", title: "Privacy Hardening", subtitle: "Disable Apple Ads, Look Up web calls & Siri analytics", symbol: "hand.raised", keywords: ["telemetry", "ads", "siri", "privacy"]),
        ToolItem(id: "tracker-zapper", title: "Clean Copied URL", subtitle: "Strip utm_*, fbclid, gclid & tracking tags from clipboard", symbol: "link.badge.plus", keywords: ["url", "utm", "trackers", "clipboard"]),
        ToolItem(id: "disk-analyzer", title: "Disk Analyzer", subtitle: "On-demand folder size breakdown", symbol: "internaldrive", keywords: ["storage", "space", "folders", "size"]),
        ToolItem(id: "file-inspector", title: "File Signature & SHA-256", subtitle: "Inspect codesign, notarization & checksum", symbol: "doc.badge.gearshape", keywords: ["hash", "sha256", "codesign", "verify"]),
        ToolItem(id: "terminal-themes", title: "Terminal Themes", subtitle: "Curated themes for Ghostty and Terminal.app", symbol: "terminal", keywords: ["ghostty", "theme", "color", "shell"]),
        ToolItem(id: "color-contrast", title: "Color Contrast Checker", subtitle: "WCAG AA/AAA contrast ratio calculator", symbol: "circle.lefthalf.filled", keywords: ["wcag", "a11y", "color", "contrast"]),
        ToolItem(id: "bulk-renamer", title: "Bulk File Renamer", subtitle: "Batch rename files with preview and rollback", symbol: "pencil.line", keywords: ["rename", "batch", "files"]),
        ToolItem(id: "screen-cleaner", title: "Screen Cleaner Mode", subtitle: "Matte black wipe overlay across displays", symbol: "sparkles", keywords: ["wipe", "clean", "black", "display"]),
        ToolItem(id: "artifact-purger", title: "Project Artifact Purger", subtitle: "Find node_modules, target, .build & DerivedData", symbol: "trash", keywords: ["dev", "clean", "build", "cache"]),
        ToolItem(id: "installer-sweeper", title: "Leftover Installers", subtitle: "Find old .dmg, .pkg, .iso & .xip files", symbol: "shippingbox", keywords: ["dmg", "pkg", "downloads"]),
        ToolItem(id: "mole-tools", title: "Apps & Cleanup", subtitle: "Visual uninstaller & leftover cache cleaner", symbol: "wrench.and.screwdriver", keywords: ["uninstall", "cleanup", "cache", "mole"]),
        ToolItem(id: "plain-paste", title: "Paste as Plain Text", subtitle: "Remove formatting from the clipboard", symbol: "textformat", keywords: ["paste", "plain", "format", "clipboard", "text"]),
        ToolItem(id: "text-extractor", title: "Text Extractor", subtitle: "Copy text or a QR code from the screen", symbol: "text.viewfinder", keywords: ["ocr", "text", "copy", "screen", "qr", "scan"]),
        ToolItem(id: "pointer-tools", title: "Find My Mouse & Pointer Jump", subtitle: "Show where the pointer is", symbol: "cursorarrow.rays", keywords: ["mouse", "pointer", "cursor", "find", "spotlight"]),
        ToolItem(id: "image-converter", title: "Image Converter", subtitle: "Resize, convert & remove location details", symbol: "photo.on.rectangle", keywords: ["image", "photo", "resize", "heic", "jpeg", "png", "exif"]),
        ToolItem(id: "file-usage", title: "What's Using This?", subtitle: "Find what keeps a file or drive busy", symbol: "externaldrive.badge.questionmark", keywords: ["lock", "eject", "drive", "busy", "open", "lsof"]),
        ToolItem(id: "security-check", title: "Security Check", subtitle: "Startup items, keyboard watchers, camera & mic", symbol: "checkmark.shield", keywords: ["security", "keylogger", "startup", "camera", "persistence", "malware"]),
        ToolItem(id: "hardware-log", title: "Hardware Log", subtitle: "Display, sleep & charger changes", symbol: "list.bullet.rectangle", keywords: ["log", "monitor", "disconnect", "sleep", "debug"]),
        ToolItem(id: "display-advice", title: "Display Advice", subtitle: "Refresh rate, sharpness & scaling tips", symbol: "lightbulb", keywords: ["hz", "refresh", "blurry", "hidpi", "scaling", "120", "144", "monitor"]),
        ToolItem(id: "click-rings", title: "Click Rings", subtitle: "Ring around each click for demos", symbol: "cursorarrow.click.2", keywords: ["click", "demo", "record", "highlight"]),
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
                case .listSum(let count): "Sum of \(count) numbers — Return to copy"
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
