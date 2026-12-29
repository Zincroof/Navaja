import Foundation

/// Which page of Settings each tool is on, and the search that finds it. Every finished tool
/// is on exactly one page (ToolPlacesTests).
enum ToolPlaces {
    /// Pages by the raw value of `SettingsPage`, tools in the order they are shown.
    static let pages: [(page: String, tools: [String])] = [
        ("displays", ["displays", "extra-dim", "edr-boost", "skylight", "display-downscale", "display-advice", "privacy-dim", "grayscale", "game-fps-overlay", "gamer-pack", "screen-cleaner", "wallpaper-picker"]),
        ("windows", ["window-snap", "window-switcher", "workspaces", "space-scenarios", "always-on-top", "window-drag", "dock-previews", "dock-clicks", "focus-dim", "green-button", "quit-guard", "quit-on-close", "quit-apps"]),
        ("menuBar", ["menu-bar-stats", "world-clock", "menu-bar-hide", "menu-bar-spacing", "quick-toggles", "screen-share-safe"]),
        ("sound", ["mic-mute", "on-air-light", "voice-studio", "headphone-guard", "audio-router", "podcasts", "audio-priority", "output-cycle", "output-switch", "music-blocker"]),
        ("keyboard", ["all-shortcuts", "super-key", "key-filter", "type-swap", "typing-flow-shield", "shortcut-cheatsheet", "shortcut-trainer", "text-snippets", "keyboard-clean"]),
        ("mouse", ["focus-follows-mouse", "three-finger-click", "corner-dial", "pointer-tools", "clickguard"]),
        ("clipboard", ["clipboard", "plain-paste", "text-extractor", "tracker-zapper", "private-translate"]),
        ("capture", ["screenshot-annotate", "screenshot-share", "screen-recording", "color-dropper", "color-contrast", "pixel-ruler", "keystroke-visualizer", "click-rings"]),
        ("files", ["finder-keys", "image-converter", "bulk-renamer", "file-usage", "disk-analyzer"]),
        ("everyday", ["command-palette", "radial-menu", "auto-calculator", "mini-calendar", "break-timer", "meeting-mode", "camera-mirror", "floating-notes", "app-usage", "ai-usage-tracker", "terminal-themes"]),
        ("power", ["keep-awake", "mouse-wiggler", "cafe-mode", "power-alerts", "battery-estimate", "bluetooth-sleep", "hardware-log"]),
        ("system", ["system-alerts", "speed-test", "processes"]),
        ("cleanup", ["mac-rescue", "mac-optimize", "disk-cleaner", "installer-sweeper", "scheduled-cleaning", "chat-files", "artifact-purger", "disk-images", "app-updates", "homebrew"]),
        ("privacy", ["local-vault", "security-check", "launchagent-watchdog", "mic-monitor", "file-inspector", "dns-picker", "privacy-hardening", "hosts-file", "family-dns"])
    ]

    /// On their page whether or not they are chosen: they are part of it, not an extra.
    static let alwaysShown: Set<String> = [
        "displays", "extra-dim", "edr-boost", "window-snap", "focus-dim", "menu-bar-stats", "world-clock", "menu-bar-hide", "menu-bar-spacing",
        "quick-toggles", "screen-share-safe", "mic-mute", "headphone-guard", "keep-awake"
    ]

    /// Pages with nothing but tools. They go away when all of theirs are off.
    static let toolPages: Set<String> = ["clipboard", "capture", "files", "everyday", "cleanup", "privacy"]

    static func tools(on page: String) -> [String] { pages.first { $0.page == page }?.tools ?? [] }
    static func page(of tool: String) -> String? { pages.first { $0.tools.contains(tool) }?.page }

    /// What people type that is in neither the name nor the description.
    private static let words: [String: String] = [
        "color-dropper": "picker eyedropper rgb", "clipboard": "copy paste history", "camera-mirror": "webcam video face",
        "screenshot-annotate": "capture snip blur scrolling long full page background", "screenshot-share": "upload share link expire url litterbox custom https storage", "text-extractor": "ocr", "disk-cleaner": "uninstall delete apps junk",
        "keep-awake": "caffeine sleep insomnia", "mouse-wiggler": "jiggler", "audio-router": "sound volume", "voice-studio": "voice isolation changer noise gate eq pitch robot radio chipmunk deep mic blackhole", "podcasts": "rss opml pocket casts player audio episodes", "on-air-light": "rgb logitech keyboard mic live indicator call recording", "typing-flow-shield": "focus distraction hide overlays notch notes fast typing wpm", "skylight": "circadian daylight sun warmth kelvin brightness curve windowless room", "gamer-pack": "controller dualsense xbox ps5 rumble haptics lightbar adaptive trigger deadzone crosshair exit guard steam shader cache", "edr-boost": "nits brighter hdr",
        "window-snap": "tile split resize edge corner", "break-timer": "pomodoro eyes", "disk-analyzer": "storage", "menu-bar-hide": "bartender", "dock-previews": "thumbnails hover windows", "dock-clicks": "minimize hide icon", "text-snippets": "text expander expansion abbreviation replace autotext", "menu-bar-spacing": "notch icons padding gap", "app-usage": "screen time statistics hours tracker", "ai-usage-tracker": "ai tokens claude codex openai anthropic gemini spend cost budget usage", "hosts-file": "etc hosts block website dns domain", "homebrew": "brew cask formula packages updates install", "app-updates": "new version upgrade latest check", "disk-images": "dmg install app eject trash", "processes": "activity monitor kill force quit task manager cpu memory port localhost", "floating-notes": "sticky stickies memo scratchpad locked secure", "local-vault": "password vault 2fa totp authenticator otp secret key keychain touch id", "wallpaper-picker": "desktop picture background image", "radial-menu": "pie wheel launcher ring circle", "screen-recording": "video gif record capture trim mp4", "scheduled-cleaning": "automatic clean weekly cache junk", "chat-files": "whatsapp telegram slack discord downloads", "window-drag": "title bar grab alt drag modifier", "window-switcher": "alt tab command tab cycle", "workspaces": "layout restore session arrange positions", "space-scenarios": "named spaces multi-monitor scenarios profiles desk dock wallpaper audio arrangement", "always-on-top": "pin float window pip picture in picture overlay click through opacity stay on top", "pointer-tools": "mouse jump map cursor lost", "shortcut-trainer": "learn hotkeys menu", "corner-dial": "hot corners knob wheel sound", "three-finger-click": "button tab scroll wheel gesture",
        "shortcut-cheatsheet": "hotkeys", "all-shortcuts": "hotkeys keys clash conflict", "mac-rescue": "restart stuck frozen", "command-palette": "launcher spotlight snippets emoji",
        "launchagent-watchdog": "login", "family-dns": "parental child", "system-alerts": "temperature overheating cpu ram storage notification warning", "speed-test": "wifi wi-fi network bandwidth mbps ping slow", "quit-apps": "close all", "pixel-ruler": "measure", "auto-calculator": "math sum converter miles km celsius fahrenheit"
    ]

    /// Finished tools with every typed word at the start of a word of theirs. By name first.
    static func search(_ query: String) -> [FeatureCatalog.Feature] {
        let typed = split(query)
        guard !typed.isEmpty else { return [] }
        func matches(_ text: String) -> Bool {
            let words = split(text)
            return typed.allSatisfy { part in words.contains { $0.hasPrefix(part) } }
        }
        let shipped = FeatureCatalog.features.filter(\.shipped)
        let named = shipped.filter { matches($0.name) }
        return named + shipped.filter { tool in
            !named.contains(tool) && matches("\(tool.name) \(tool.summary) \(words[tool.id] ?? "")")
        }
    }

    private static func split(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
