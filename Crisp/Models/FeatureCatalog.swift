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
        Feature(id: "displays", name: "Display Control", summary: "Set brightness, HiDPI resolution and refresh rate for every display. Save your setups as presets.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "extra-dim", name: "Extra Dim", summary: "Go dimmer than the lowest macOS setting.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "edr-boost", name: "Extra Brightness", summary: "Go brighter than the highest macOS setting, on displays with XDR or HDR.", group: "displays", tier: .addon, priceUSD: 4, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "focus-dim", name: "Focus Dim", summary: "Dim everything except the window you are using.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "privacy-dim", name: "Privacy Dim", summary: "Darken every screen with one shortcut.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "grayscale", name: "Grayscale", summary: "Turn the screen black and white.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screen-cleaner", name: "Screen Cleaner", summary: "Turn every screen black so you can see dust and wipe it off.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "game-fps-overlay", name: "Game FPS Overlay", summary: "Show the frame rate in games.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "display-downscale", name: "More Screen Space", summary: "Scale an external display below 100% to fit more on it.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Audio & Mic
        Feature(id: "mic-mute", name: "Mute Microphone", summary: "Mute the microphone in every app with a shortcut.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "headphone-guard", name: "Mute When Headphones Disconnect", summary: "Mute the speakers when your headphones disconnect.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "screen-share-safe", name: "Screen-Share Safe", summary: "Hide desktop icons and mute the microphone before you share your screen.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "audio-router", name: "Output per App", summary: "Send each app to its own speakers or headphones.", group: "audio", tier: .free, priceUSD: 0, permission: "System Audio Recording", defaultOn: false, shipped: true),
        Feature(id: "audio-priority", name: "Preferred Speakers & Microphone", summary: "Put your speakers and microphones in order. Your Mac uses the first one that's connected.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "output-cycle", name: "Switch Output Shortcut", summary: "Switch between speakers and headphones with a shortcut.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "music-blocker", name: "Stop Music Opening by Itself", summary: "Close Music when a play key or headphones open it. Or open another player.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "output-switch", name: "Safe Volume When Switching", summary: "Lower the volume when sound moves to another device.", group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Power & Focus
        Feature(id: "keep-awake", name: "Keep Awake", summary: "Stop the Mac from sleeping, even with the lid closed. Set a time limit or a battery level.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "cafe-mode", name: "Café / Flight Mode", summary: "Lower the brightness to save battery, and get it back when you turn this off.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mouse-wiggler", name: "Mouse Wiggler", summary: "Move the pointer a little so you look active.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "break-timer", name: "Break & Focus Timer", summary: "Get reminded to rest your eyes, or work in timed blocks.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "world-clock", name: "World Clock", summary: "Show other time zones in the menu bar.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "bluetooth-sleep", name: "Bluetooth Off During Sleep", summary: "Stop headphones from connecting to your Mac while it sleeps.", group: "power", tier: .free, priceUSD: 0, permission: "Bluetooth", defaultOn: false, shipped: true),
        Feature(id: "power-alerts", name: "Battery & Charger Alerts", summary: "Get an alert when a wireless device needs charging, or a charger or cable is slow.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "battery-estimate", name: "Battery Estimate", summary: "See how long the battery will last and which apps use the most.", group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Windows & Input
        Feature(id: "window-snap", name: "Window Snapping", summary: "Snap windows to halves, quarters or thirds, or move them to another screen.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "clipboard", name: "Clipboard History", summary: "Find text, pictures and files you copied earlier. Open it anywhere with a shortcut and pin what you use often. Nothing is saved to disk, and password managers are skipped.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "color-dropper", name: "Color Dropper", summary: "Pick any color on screen and copy it as HEX, RGB or SwiftUI.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "color-contrast", name: "Color Contrast Checker", summary: "Check text and background colors against WCAG AA and AAA.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "pixel-ruler", name: "Pixel Ruler", summary: "Drag to measure anything on screen.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screenshot-annotate", name: "Screenshot & Annotate", summary: "Take a screenshot, even of a page that scrolls. Draw on it, cover private details and add a background.", group: "windows", tier: .free, priceUSD: 0, permission: "Screen Recording", defaultOn: false, shipped: true),
        Feature(id: "private-translate", name: "Private Translate", summary: "Translate text without it leaving your Mac.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "meeting-mode", name: "Meeting Mode", summary: "Get ready for a call: stay awake, mute the microphone and hide the desktop.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "camera-mirror", name: "Camera Mirror", summary: "See yourself before a call. Nothing is recorded, and the camera is on only while the window is visible.", group: "windows", tier: .free, priceUSD: 0, permission: "Camera", defaultOn: false, shipped: true),
        Feature(id: "keyboard-clean", name: "Clean Keyboard Lock", summary: "Lock the keys for 30 or 60 seconds while you clean them.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "clickguard", name: "Double-Click Fix", summary: "Fix a worn mouse that clicks twice when you click once.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "quick-toggles", name: "Quick Toggles", summary: "Hide desktop icons, show hidden files or turn off the display.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "menu-bar-hide", name: "Menu Bar Icon Hider", summary: "Hide menu bar icons you don't need, and choose when they show.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "menu-bar-stats", name: "Menu Bar System Stats", summary: "Show processor, memory, temperature and network in the menu bar.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "terminal-themes", name: "Terminal Themes", summary: "Change the colors of Terminal and Ghostty.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "bulk-renamer", name: "Bulk File Renamer", summary: "Rename many files at once, and see the new names before you do.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mini-calendar", name: "Mini Calendar", summary: "See the month without opening Calendar.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "keystroke-visualizer", name: "Show Keystrokes", summary: "Show the keys you press, for recordings. It pauses in password fields.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "auto-calculator", name: "Calculator", summary: "Do math, convert units, or add up a list of numbers you paste in.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "shortcut-cheatsheet", name: "Shortcut Cheat Sheet", summary: "See the keyboard shortcuts of the app you are using.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "all-shortcuts", name: "Navaja Shortcuts", summary: "See and change every Navaja shortcut in one list.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "type-swap", name: "TypeSwap", summary: "Jump between the text boxes you are typing in, in any app.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "plain-paste", name: "Paste as Plain Text", summary: "Paste text without fonts, colors or links.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "text-extractor", name: "Text Extractor", summary: "Drag over anything on screen to copy its text or read a QR code.", group: "windows", tier: .free, priceUSD: 0, permission: "Screen Recording", defaultOn: false, shipped: true),
        Feature(id: "pointer-tools", name: "Find My Mouse & Pointer Jump", summary: "Find the pointer, or move it to another screen with a small map.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "click-rings", name: "Click Rings", summary: "Draw a ring around each click, for demos and recordings.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "quit-guard", name: "Quit Protection", summary: "Press ⌘Q or ⌘W twice, or hold it, so you don't quit by accident.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "quit-on-close", name: "Quit on Last Window", summary: "Quit an app when you close its last window.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "window-switcher", name: "Window Switcher", summary: "Hold a shortcut to see all open windows and switch to one.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "window-drag", name: "Move & Resize from Anywhere", summary: "Hold two keys and drag any part of a window to move or resize it.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "dock-previews", name: "Dock Previews", summary: "Point at an app in the Dock to see its windows, with pictures if you want.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "dock-clicks", name: "Dock Clicks", summary: "Click an app in the Dock to minimize or hide it. Click again to bring it back.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "text-snippets", name: "Text Snippets", summary: "Type a short code in any app and it becomes your saved text.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "menu-bar-spacing", name: "Menu Bar Spacing", summary: "Put menu bar icons closer together so more of them fit.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "app-usage", name: "App Usage", summary: "See how long you use each app every day. Saved only on your Mac.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "hosts-file", name: "Hosts File", summary: "Block websites in every app, or point a web address to a different server.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "homebrew", name: "Homebrew Manager", summary: "Install, update and remove Homebrew apps without Terminal. Save your app list for a new Mac.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "app-updates", name: "App Updates", summary: "Find newer versions of your apps, wherever you got them.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-images", name: "Install from Disk Images", summary: "Open a .dmg and press Install. Navaja copies the app, ejects the image and moves it to the Trash.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "processes", name: "Processes & Ports", summary: "See what's slowing your Mac down or using a port, and stop it.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "floating-notes", name: "Floating Notes", summary: "Keep small notes on top of your windows. Saved only on your Mac.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "wallpaper-picker", name: "Wallpaper Picker", summary: "Use your own pictures or free 4K ones from NASA and Wikimedia. One picture can stretch across all your displays.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "radial-menu", name: "Radial Menu", summary: "Open a ring of your apps and tools around the pointer.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "scheduled-cleaning", name: "Scheduled Cleaning", summary: "Find old installers, caches and logs every day, week or month, and move them to the Trash.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "chat-files", name: "Chat App Files", summary: "Find files that WhatsApp, Telegram, Slack and other chat apps left in Downloads.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screen-recording", name: "Screen Recording", summary: "Record part of the screen, a window or a display. Trim the video and save it as a GIF.", group: "windows", tier: .free, priceUSD: 0, permission: "Screen Recording", defaultOn: false, shipped: true),
        Feature(id: "workspaces", name: "Workspaces", summary: "Save your open apps and windows, then bring them back with one click.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "quit-apps", name: "Quit Several Apps", summary: "Choose from a list of open apps and quit them together.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "green-button", name: "Green Button Fills the Screen", summary: "Fill the screen without going full screen. Hold ⌥ for full screen.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "finder-keys", name: "Finder Cut & Paste", summary: "Move files with ⌘X and ⌘V. Rename them with F2.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "super-key", name: "Super Key", summary: "Turn Caps Lock or another key into ⌃⌥⇧⌘, for shortcuts no other app uses.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "key-filter", name: "Double Letter Fix", summary: "Fix a worn keyboard that types a letter twice.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "focus-follows-mouse", name: "Focus Follows Mouse", summary: "Point at a window to bring it forward, without a click.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "three-finger-click", name: "3-Finger Middle Click", summary: "Tap the trackpad with three fingers to middle-click.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "corner-dial", name: "Corner Dial", summary: "Scroll in a corner of the screen to change brightness, volume or the keyboard light.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "shortcut-trainer", name: "Shortcut Trainer", summary: "Click a menu item to see its keyboard shortcut.", group: "windows", tier: .free, priceUSD: 0, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "image-converter", name: "Image Converter", summary: "Resize or convert many images at once and remove their location.", group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Privacy & Security
        Feature(id: "privacy-hardening", name: "Apple Ads & Analytics", summary: "Turn off Apple's ads, web suggestions and analytics. You can turn them back on.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "dns-picker", name: "DNS Picker & Speed Test", summary: "Choose a DNS service and test which one is fastest.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "tracker-zapper", name: "Link Tracker Remover", summary: "Remove tracking codes like utm and fbclid from links before you share them.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "file-inspector", name: "File Checker", summary: "Check who signed an app or download, if Apple notarized it, and its SHA-256.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "launchagent-watchdog", name: "Startup Item Alerts", summary: "Get an alert when an app adds something that starts by itself.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mic-monitor", name: "Mic Activity Monitor", summary: "See when your microphone was turned on.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "security-check", name: "Security Check", summary: "See what starts by itself, uses the network or can watch your keyboard, and when your lid was opened.", group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Rescue & Cleanup
        Feature(id: "mac-rescue", name: "Fix My Mac", summary: "Restart the menu bar, Dock or Finder when it gets stuck.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "mac-optimize", name: "Mac Maintenance", summary: "Fix duplicate Open With entries, clear the DNS cache and see what starts by itself.", group: "maintenance", tier: .addon, priceUSD: 4, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-cleaner", name: "App Uninstaller & Cache Cleaner", summary: "Remove apps and their leftover files, and clear old caches. Everything goes to the Trash.", group: "maintenance", tier: .addon, priceUSD: 5, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-analyzer", name: "Disk Space Analyzer", summary: "See which folders use the most space.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "artifact-purger", name: "Build Folder Cleaner", summary: "Find old build folders like node_modules and DerivedData, and move them to the Trash.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "installer-sweeper", name: "Old Installer Cleaner", summary: "Find old installers in Downloads and on the desktop.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "file-usage", name: "What's Using This?", summary: "See which app is using a file or drive.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "system-alerts", name: "System Alerts", summary: "Get an alert when your Mac stays hot or busy, or is running out of memory or disk space.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "speed-test", name: "Internet Speed Test", summary: "Test your download and upload speed.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "hardware-log", name: "Hardware Log", summary: "Keep a log of display, sleep and charger changes. Helps find a bad cable or dock.", group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "display-advice", name: "Display Advice", summary: "See why a display looks blurry or runs slow, and how to fix it.", group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Specialty Packs (Coming Soon)
        Feature(id: "command-palette", name: "Command Palette", summary: "Type to open apps, paste saved text or turn tools on and off.", group: "pro", tier: .addon, priceUSD: 7, permission: "Accessibility", defaultOn: false, shipped: true),
        Feature(id: "gamer-pack", name: "Gamer & Controller Pack", summary: "Set up controllers, stop accidental quits and show a crosshair.", group: "pro", tier: .addon, priceUSD: 6, permission: "Accessibility", defaultOn: false, shipped: false),
        Feature(id: "family-dns", name: "Family & Kid Mode", summary: "Block unsafe sites, set a time limit and limit the volume.", group: "pro", tier: .addon, priceUSD: 3, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "wireguard-vpn", name: "WireGuard & AmneziaWG", summary: "Connect to a VPN with your own .conf files.", group: "pro", tier: .addon, priceUSD: 6, permission: "Network Extension", defaultOn: false, shipped: false),
        Feature(id: "outbound-firewall", name: "Outbound Firewall", summary: "Choose which apps can use the internet.", group: "pro", tier: .addon, priceUSD: 6, permission: "Network Extension", defaultOn: false, shipped: false),
    ]

    static let suites: [Suite] = [
        Suite(id: "remote-worker", name: "Remote Worker", tagline: "For calls and working from home.", featureIDs: ["displays", "mic-mute", "headphone-guard", "screen-share-safe", "audio-router", "mouse-wiggler", "keep-awake", "break-timer", "mic-monitor", "mini-calendar", "auto-calculator", "meeting-mode", "camera-mirror", "type-swap"]),
        Suite(id: "digital-nomad", name: "Digital Nomad", tagline: "Save battery and keep your screen private when you travel.", featureIDs: ["displays", "cafe-mode", "world-clock", "privacy-dim", "headphone-guard", "keyboard-clean", "keep-awake", "dns-picker", "privacy-hardening", "tracker-zapper", "private-translate"]),
        Suite(id: "gamer", name: "Gamer", tagline: "See your frame rate and system stats while you play.", featureIDs: ["displays", "edr-boost", "headphone-guard", "audio-router", "keep-awake", "menu-bar-stats", "game-fps-overlay", "gamer-pack", "window-snap", "clickguard"]),
        Suite(id: "developer", name: "Developer", tagline: "Snap windows, keep a clipboard history and clear old build folders.", featureIDs: ["displays", "display-downscale", "window-snap", "clipboard", "quick-toggles", "menu-bar-stats", "mac-rescue", "mac-optimize", "disk-cleaner", "artifact-purger", "terminal-themes", "file-inspector", "shortcut-cheatsheet", "auto-calculator", "type-swap", "command-palette"]),
        Suite(id: "vibe-coder", name: "Vibe Coder", tagline: "For building apps with AI, with quick commands and cleanup.", featureIDs: ["displays", "window-snap", "clipboard", "color-dropper", "pixel-ruler", "quick-toggles", "break-timer", "mac-rescue", "terminal-themes", "artifact-purger", "type-swap", "command-palette"]),
        Suite(id: "writer", name: "Writer & Focus", tagline: "Fewer distractions, and reminders to take a break.", featureIDs: ["focus-dim", "privacy-dim", "grayscale", "menu-bar-hide", "keyboard-clean", "break-timer", "keep-awake", "clipboard", "private-translate", "type-swap"]),
        Suite(id: "content-creator", name: "Content Creator", tagline: "For recording and sharing your screen.", featureIDs: ["displays", "mic-mute", "screen-share-safe", "headphone-guard", "color-dropper", "pixel-ruler", "screenshot-annotate", "menu-bar-stats", "disk-cleaner", "bulk-renamer", "screen-cleaner", "keystroke-visualizer", "meeting-mode", "camera-mirror"]),
        Suite(id: "digital-artist", name: "Digital Artist", tagline: "Pick and compare colors, measure, and dim everything else.", featureIDs: ["displays", "color-dropper", "color-contrast", "pixel-ruler", "extra-dim", "edr-boost", "focus-dim", "keyboard-clean", "screen-cleaner"]),
        Suite(id: "designer", name: "Designer", tagline: "Measure, pick colors and mark up screenshots.", featureIDs: ["displays", "pixel-ruler", "screenshot-annotate", "color-dropper", "color-contrast", "window-snap", "clipboard", "extra-dim", "mac-rescue", "bulk-renamer"]),
        Suite(id: "photographer", name: "Photographer", tagline: "For editing photos and freeing up disk space.", featureIDs: ["displays", "extra-dim", "edr-boost", "color-dropper", "disk-cleaner", "disk-analyzer", "bulk-renamer", "keep-awake"]),
        Suite(id: "streamer", name: "Streamer", tagline: "Mute your microphone, hide your desktop and watch system stats.", featureIDs: ["displays", "mic-mute", "mic-monitor", "headphone-guard", "screen-share-safe", "audio-router", "menu-bar-stats", "game-fps-overlay", "keep-awake", "quick-toggles", "keystroke-visualizer", "meeting-mode", "camera-mirror"]),
        Suite(id: "family", name: "Family & Kid Mode", tagline: "Safe sites, a time limit and a volume limit for kids.", featureIDs: ["displays", "extra-dim", "keyboard-clean", "headphone-guard", "break-timer", "dns-picker", "family-dns", "privacy-hardening", "installer-sweeper"]),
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
