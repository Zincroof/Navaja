import Foundation

/// Canonical feature module catalog matching `site/data/features.json`.
/// Pure Foundation model so it compiles cleanly in both the app and `CrispTests`.
enum FeatureCatalog {
    enum Tier: String, Codable, Sendable {
        case free
        case addon
    }

    struct Feature: Identifiable, Equatable, Codable, Sendable {
        let id: String
        let name: String
        let summary: String
        let group: String
        let tier: Tier
        let priceUSD: Int
        let permission: String?
        let defaultOn: Bool
        let shipped: Bool
    }

    struct Suite: Identifiable, Equatable, Codable, Sendable {
        let id: String
        let name: String
        let tagline: String
        let featureIDs: [String]
    }

    struct ConfigureRequest: Equatable, Sendable {
        let enabledIDs: [String]
        let ignoredIDs: [String]
        let suiteID: String?
    }

    /// All module IDs mirrored from `site/data/features.json`.
    static let features: [Feature] = [
        // Displays
        Feature(id: "displays", name: "Core Display Control", summary: "DDC brightness, HiDPI scaling, refresh rates, and presets.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "extra-dim", name: "Extra Dim & Night Shade", summary: "Dim below macOS minimum without washing out colors.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "edr-boost", name: "HDR / EDR Brightness Boost", summary: "Unlock extra peak luminance on supported displays.", group: "displays", tier: .addon, priceUSD: 4, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "focus-dim", name: "Focus Dim", summary: "Softly dim inactive monitors to keep eyes on your work.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "privacy-dim", name: "Privacy Peek Dim", summary: "One-hotkey privacy shade across every connected display.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "grayscale", name: "Grayscale Focus Toggle", summary: "One-click monochrome display toggle to reduce visual clutter.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screen-cleaner", name: "Screen Cleaner Mode", summary: "Matte black wipe overlay across all displays; Esc or double-click to exit.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "game-fps-overlay", name: "Game FPS Overlay", summary: "Apple Metal Performance HUD toggle with corner picker, compact FPS mode, and single-game launcher.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "display-downscale", name: "Display Downscale (Extra Space)", summary: "KDE-style <100% scaling (90%, 85%, 75%, 67%) for external monitors via hidden HiDPI virtual mirror.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Audio & Mic
        Feature(id: "mic-mute", name: "Global Mic Mute", summary: "System-wide CoreAudio input mute with hotkey and OSD.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "headphone-guard", name: "Headphone Disconnect Guard", summary: "Auto-mutes speakers if Bluetooth or USB headphones unplug.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "screen-share-safe", name: "Screen-Share Safe", summary: "One click hides desktop icons, mutes mic, and restores later.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "audio-router", name: "Per-App Audio Output Switcher", summary: "Route different apps to different headphones or speakers simultaneously, and send alerts to MacBook speakers.", group: "audio", tier: .free, priceUSD: 0, permission: "System Audio Recording", defaultOn: false, shipped: true),
        Feature(id: "audio-priority", name: "Preferred Speakers & Microphone", summary: "Keep the devices you like best when headphones and monitors come and go.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "output-cycle", name: "Switch Output Shortcut", summary: "Step through your speakers and headphones with one shortcut.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "music-blocker", name: "Stop Music Opening by Itself", summary: "Play keys and headphones no longer open Music, or open the player you choose instead.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "output-switch", name: "Safe Output Switching", summary: "Limit and fade in the volume when sound moves to another output.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Power & Focus
        Feature(id: "keep-awake", name: "Smart Keep Awake", summary: "Timers, power-only rules, and automatic battery floor.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "cafe-mode", name: "Café / Flight Mode", summary: "One-click battery saver: caps brightness, drops boost, restores later.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mouse-wiggler", name: "Mouse Wiggler (Look Active)", summary: "Invisible 1 px nudge with interval and auto-stop.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "break-timer", name: "Break & Pomodoro Timer", summary: "20-20-20 eye breaks and focus blocks without notification prompts.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "world-clock", name: "World Clock", summary: "Lightweight time zone readout in the menu bar.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "bluetooth-sleep", name: "Bluetooth Off During Sleep", summary: "Headphones in a bag stop connecting to a sleeping Mac.", group: "power", tier: .free, priceUSD: 0, permission: "Bluetooth", defaultOn: false, shipped: true),
        Feature(id: "power-alerts", name: "Battery & Charger Alerts", summary: "One quiet note when a wireless device runs low or a charger or cable is slow.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "battery-estimate", name: "Battery Estimate", summary: "Time left at your present power use, and the apps using the most.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Windows & Input
        Feature(id: "window-snap", name: "Window Snapping", summary: "Halves, thirds, maximize, center, and move across displays.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "clipboard", name: "Private Clipboard History", summary: "RAM-only history that automatically skips password managers.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "color-dropper", name: "Color Dropper", summary: "Native picker with HEX, RGB, SwiftUI output, and recent swatches.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "color-contrast", name: "Color Contrast Checker", summary: "WCAG 2.1 AA/AAA ratio calculator with native eyedroppers.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "pixel-ruler", name: "Pixel Ruler", summary: "Drag-to-measure overlay in pt and Retina px. Copies W×H.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screenshot-annotate", name: "Screenshot & Annotate", summary: "Capture, draw arrows/highlights, solidly redact sensitive text, and copy or save offline.", group: "windows", tier: .free, priceUSD: 0, permission: "Screen Recording", defaultOn: false, shipped: true),
        Feature(id: "private-translate", name: "Private Translate", summary: "100% on-device translation using Apple Translation packs. Zero cloud, never saved.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "meeting-mode", name: "Meeting Mode", summary: "One-click call prep (keep awake, normal color, mute mic, hide desktop) that auto-reverts when done.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "keyboard-clean", name: "Clean Keyboard Lock", summary: "Temporarily lock keys for 30s or 60s to wipe your keyboard.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "clickguard", name: "Clickguard (Mouse Bounce Fix)", summary: "Opt-in 20–150 ms debounce filter for aging Logitech mouse switches.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "quick-toggles", name: "Quick Toggles", summary: "Desktop icons, hidden files, and sleep display in one click.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "menu-bar-hide", name: "Menu Bar Icon Hider", summary: "Keep your menu bar calm and uncluttered.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "menu-bar-stats", name: "Menu Bar System Stats", summary: "CPU, GPU, temp, memory, and network — only sampled when visible.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "terminal-themes", name: "Terminal Theme Switcher", summary: "One-click Ghostty and Terminal.app themes with automatic backups.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "bulk-renamer", name: "Bulk File Renamer", summary: "Batch rename with find/replace, prefix/suffix, numbering, and rollback.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mini-calendar", name: "Mini Calendar", summary: "Compact month grid with optional week numbers and zero Calendar permissions.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "keystroke-visualizer", name: "Keystroke Visualizer", summary: "Opt-in floating key pill for recordings; pauses automatically in password fields.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "auto-calculator", name: "Auto Calculator", summary: "Offline math expression and pasted list-sum evaluator with zero permissions.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "shortcut-cheatsheet", name: "Shortcut Cheat Sheet", summary: "On-demand searchable list of keyboard shortcuts for any running app.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "type-swap", name: "TypeSwap", summary: "Alt-Tab directly between active text boxes across apps and keep typing without clicking.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "plain-paste", name: "Paste as Plain Text", summary: "Paste without fonts, colors, or links, and keep the original on the clipboard.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "text-extractor", name: "Text Extractor", summary: "Drag over anything on screen to copy its text or QR code, recognized on your Mac.", group: "windows", tier: .free, priceUSD: 0, permission: "Screen Recording", defaultOn: false, shipped: true),
        Feature(id: "pointer-tools", name: "Find My Mouse & Pointer Jump", summary: "Spotlight the pointer, or send it to the active window or next display.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "click-rings", name: "Click Rings", summary: "Draw a ring around each click for demos and recordings.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "quit-guard", name: "Quit Protection", summary: "Press ⌘Q or ⌘W twice, or hold it, so a slip never closes your work.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "quit-on-close", name: "Quit on Last Window", summary: "Closing an app's last window quits the app, except the ones you leave alone.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "green-button", name: "Green Button Fills the Screen", summary: "Fill the screen without a separate full screen Space; hold ⌥ for full screen.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "finder-keys", name: "Finder Cut & Paste", summary: "Move files with ⌘X and ⌘V, and rename them with F2.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "image-converter", name: "Image Converter", summary: "Batch resize, convert, and strip location details without touching originals.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Privacy & Security
        Feature(id: "privacy-hardening", name: "macOS Telemetry Hardening", summary: "Reversible switches for Apple Ads, Spotlight web suggestions, and analytics.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "dns-picker", name: "Private DNS Picker & Speed Test", summary: "Cloudflare, Quad9, Canadian Shield, AdGuard, Mullvad, NextDNS ID, and live latency test.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "tracker-zapper", name: "URL Tracker Zapper", summary: "Strip utm_*, fbclid, gclid, igshid, and ref parameters offline.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "file-inspector", name: "File Signature & Hash Inspector", summary: "Streaming SHA-256 checksum, codesign Team ID, Gatekeeper, and quarantine check.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "launchagent-watchdog", name: "LaunchAgent Watchdog", summary: "Zero-polling kqueue watch for new ~/Library/LaunchAgents persistence items.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mic-monitor", name: "Mic Activity Monitor", summary: "CoreAudio listener logging when any app activates a microphone (zero Mic permission).", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "security-check", name: "Security Check", summary: "See what starts by itself, what can watch your keyboard, and whether the camera or mic is on.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Rescue & Cleanup
        Feature(id: "mac-rescue", name: "Fix My Mac", summary: "Safe zero-sudo restarts for Menu Bar, Dock, Finder, and QuickLook.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "mac-optimize", name: "Optimize Suite", summary: "Rebuild LaunchServices and inspect user LaunchAgents safely.", group: "maintenance", tier: .addon, priceUSD: 4, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-cleaner", name: "App Uninstaller & Cache Cleaner", summary: "Find app leftovers and reclaim caches safely via Trash.", group: "maintenance", tier: .addon, priceUSD: 5, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-analyzer", name: "Disk Space Analyzer", summary: "On-demand folder breakdown with drill-down and Finder reveal.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "artifact-purger", name: "Dev Artifact Purger", summary: "Scan and trash node_modules, target, .build, .venv, and DerivedData.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "installer-sweeper", name: "Leftover Installer Sweeper", summary: "Find old .dmg, .pkg, .iso, and .xip installers in Downloads and Desktop.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "file-usage", name: "What's Using This?", summary: "See which app keeps a file, folder, or drive busy.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "hardware-log", name: "Hardware Log", summary: "A private log of display, sleep, and charger changes for tracking down flaky hardware.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "display-advice", name: "Display Advice", summary: "Why a display is slower or less sharp than it could be, in plain words.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Specialty Packs (Coming Soon)
        Feature(id: "command-palette", name: "Offline Command Palette", summary: "Instant launcher, snippets, calculator, and Navaja toggles.", group: "pro", tier: .addon, priceUSD: 7, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "gamer-pack", name: "Gamer & Controller Pack", summary: "Rumble tuning, deadzone fix, exit guard, and crosshair overlay.", group: "pro", tier: .addon, priceUSD: 6, permission: "Accessibility", defaultOn: false, shipped: false),
        Feature(id: "family-dns", name: "Family & Kid Mode", summary: "Safe DNS filter preset, bedtime dim, and volume ceiling.", group: "pro", tier: .addon, priceUSD: 3, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "wireguard-vpn", name: "WireGuard & AmneziaWG", summary: "Import your own .conf files for one-click private tunnels.", group: "pro", tier: .addon, priceUSD: 6, permission: "Network Extension", defaultOn: false, shipped: false),
        Feature(id: "outbound-firewall", name: "Outbound Firewall", summary: "Popup alerts to approve or block apps accessing the internet.", group: "pro", tier: .addon, priceUSD: 6, permission: "Network Extension", defaultOn: false, shipped: false),
    ]

    static let suites: [Suite] = [
        Suite(id: "remote-worker", name: "Remote Worker", tagline: "Calls, screen-share safety, and staying active.", featureIDs: ["displays", "mic-mute", "headphone-guard", "screen-share-safe", "audio-router", "mouse-wiggler", "keep-awake", "break-timer", "mic-monitor", "mini-calendar", "auto-calculator", "meeting-mode", "type-swap"]),
        Suite(id: "digital-nomad", name: "Digital Nomad", tagline: "Battery stretch, privacy shade, and travel essentials.", featureIDs: ["displays", "cafe-mode", "world-clock", "privacy-dim", "headphone-guard", "keyboard-clean", "keep-awake", "dns-picker", "privacy-hardening", "tracker-zapper", "private-translate"]),
        Suite(id: "gamer", name: "Gamer", tagline: "Performance stats, sharp scaling, and controller tools.", featureIDs: ["displays", "edr-boost", "headphone-guard", "audio-router", "keep-awake", "menu-bar-stats", "game-fps-overlay", "gamer-pack", "window-snap", "clickguard"]),
        Suite(id: "developer", name: "Developer", tagline: "Fast windowing, CLI control, and clean dev caches.", featureIDs: ["displays", "display-downscale", "window-snap", "clipboard", "quick-toggles", "menu-bar-stats", "mac-rescue", "mac-optimize", "disk-cleaner", "artifact-purger", "terminal-themes", "file-inspector", "shortcut-cheatsheet", "auto-calculator", "type-swap", "command-palette"]),
        Suite(id: "vibe-coder", name: "Vibe Coder", tagline: "Flow-first setup: quick commands, clipboard, and cleanup.", featureIDs: ["displays", "window-snap", "clipboard", "color-dropper", "pixel-ruler", "quick-toggles", "break-timer", "mac-rescue", "terminal-themes", "artifact-purger", "type-swap", "command-palette"]),
        Suite(id: "writer", name: "Writer & Focus", tagline: "Zero clutter, soft dimming, and gentle breaks.", featureIDs: ["focus-dim", "privacy-dim", "grayscale", "menu-bar-hide", "keyboard-clean", "break-timer", "keep-awake", "clipboard", "private-translate", "type-swap"]),
        Suite(id: "content-creator", name: "Content Creator", tagline: "Clean captures, screen-share prep, and audio guards.", featureIDs: ["displays", "mic-mute", "screen-share-safe", "headphone-guard", "color-dropper", "pixel-ruler", "screenshot-annotate", "menu-bar-stats", "disk-cleaner", "bulk-renamer", "screen-cleaner", "keystroke-visualizer", "meeting-mode"]),
        Suite(id: "digital-artist", name: "Digital Artist", tagline: "Color accuracy, rulers, and distraction-free canvas.", featureIDs: ["displays", "color-dropper", "color-contrast", "pixel-ruler", "extra-dim", "edr-boost", "focus-dim", "keyboard-clean", "screen-cleaner"]),
        Suite(id: "designer", name: "Designer", tagline: "Retina pixel measurements, swatches, and HiDPI control.", featureIDs: ["displays", "pixel-ruler", "screenshot-annotate", "color-dropper", "color-contrast", "window-snap", "clipboard", "extra-dim", "mac-rescue", "bulk-renamer"]),
        Suite(id: "photographer", name: "Photographer", tagline: "Consistent luminance, profiles, and quick cleanup.", featureIDs: ["displays", "extra-dim", "edr-boost", "color-dropper", "disk-cleaner", "disk-analyzer", "bulk-renamer", "keep-awake"]),
        Suite(id: "streamer", name: "Streamer", tagline: "Mic safety, live stats, and clean scenes.", featureIDs: ["displays", "mic-mute", "mic-monitor", "headphone-guard", "screen-share-safe", "audio-router", "menu-bar-stats", "game-fps-overlay", "keep-awake", "quick-toggles", "keystroke-visualizer", "meeting-mode"]),
        Suite(id: "family", name: "Family & Kid Mode", tagline: "Safe defaults, bedtime dim, and keyboard lock.", featureIDs: ["displays", "extra-dim", "keyboard-clean", "headphone-guard", "break-timer", "dns-picker", "family-dns", "privacy-hardening", "installer-sweeper"]),
    ]

    static let featuresByID: [String: Feature] = Dictionary(uniqueKeysWithValues: features.map { ($0.id, $0) })
    static let knownIDs: Set<String> = Set(featuresByID.keys)
    static let defaultEnabledIDs: Set<String> = Set(features.filter(\.defaultOn).map(\.id))

    static func suite(id: String) -> Suite? {
        suites.first { $0.id == id }
    }

    /// Parses `navaja://configure?enable=a,b,c` or `navaja://configure?suite=developer`.
    /// Validates every ID against `knownIDs`, preserves order, and deduplicates safely.
    static func parseConfigureURL(_ url: URL) -> ConfigureRequest? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "navaja",
              components.host?.lowercased() == "configure" else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        let suiteID = queryItems.first { $0.name == "suite" }?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        let enableRaw = queryItems.first { $0.name == "enable" }?.value

        var candidateIDs: [String] = []
        var matchedSuiteID: String?
        if let suiteID, !suiteID.isEmpty, let suite = suite(id: suiteID) {
            candidateIDs.append(contentsOf: suite.featureIDs)
            matchedSuiteID = suite.id
        }
        if let enableRaw, !enableRaw.isEmpty {
            let split = enableRaw
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            candidateIDs.append(contentsOf: split)
        }

        var enabled: [String] = []
        var ignored: [String] = []
        var seen = Set<String>()
        for id in candidateIDs where seen.insert(id).inserted {
            if knownIDs.contains(id) {
                enabled.append(id)
            } else {
                ignored.append(id)
            }
        }

        guard !enabled.isEmpty || !ignored.isEmpty else { return nil }
        return ConfigureRequest(enabledIDs: enabled, ignoredIDs: ignored, suiteID: matchedSuiteID)
    }

    /// Builds a canonical deep link for a set of enabled IDs.
    static func makeConfigureURL(enable ids: some Collection<String>, suiteID: String? = nil) -> URL? {
        let valid = ids.filter { knownIDs.contains($0) }.sorted()
        guard !valid.isEmpty || suiteID != nil else { return nil }
        var components = URLComponents()
        components.scheme = "navaja"
        components.host = "configure"
        var items: [URLQueryItem] = []
        if let suiteID, suite(id: suiteID) != nil {
            items.append(URLQueryItem(name: "suite", value: suiteID))
        }
        if !valid.isEmpty {
            items.append(URLQueryItem(name: "enable", value: valid.joined(separator: ",")))
        }
        components.queryItems = items
        return components.url
    }
}
