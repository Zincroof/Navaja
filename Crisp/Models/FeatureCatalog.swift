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
        Feature(id: "displays", name: String(localized: "Display Control"), summary: String(localized: "Set brightness, HiDPI resolution and refresh rate for every display. Save your setups as presets."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "extra-dim", name: String(localized: "Extra Dim"), summary: String(localized: "Go dimmer than the lowest macOS setting."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "edr-boost", name: String(localized: "Extra Brightness"), summary: String(localized: "Go brighter than the highest macOS setting, on displays with XDR or HDR."), group: "displays", tier: .addon, priceUSD: 4, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "focus-dim", name: String(localized: "Focus Dim"), summary: String(localized: "Dim everything except the window you are using."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "privacy-dim", name: String(localized: "Privacy Dim"), summary: String(localized: "Darken every screen with one shortcut."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "grayscale", name: String(localized: "Grayscale"), summary: String(localized: "Turn the screen black and white."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screen-cleaner", name: String(localized: "Screen Cleaner"), summary: String(localized: "Turn every screen black so you can see dust and wipe it off."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "game-fps-overlay", name: String(localized: "Game FPS Overlay"), summary: String(localized: "Show the frame rate in games."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "display-downscale", name: String(localized: "More Screen Space"), summary: String(localized: "Scale an external display below 100% to fit more on it."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "skylight", name: String(localized: "Windowless-Room Skylight"), summary: String(localized: "Follow a gentle daylight brightness and warmth arc across the day."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Audio & Mic
        Feature(id: "mic-mute", name: String(localized: "Mute Microphone"), summary: String(localized: "Mute the microphone in every app with a shortcut."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "on-air-light", name: String(localized: "Keyboard \"ON AIR\" Light"), summary: String(localized: "Light up your Logitech RGB keyboard whenever the microphone is live."), group: "audio", tier: .free, priceUSD: 0, permission: String(localized: "Input Monitoring"), defaultOn: false, shipped: true),
        Feature(id: "headphone-guard", name: String(localized: "Mute When Headphones Disconnect"), summary: String(localized: "Mute the speakers when your headphones disconnect."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "screen-share-safe", name: String(localized: "Screen-Share Safe"), summary: String(localized: "Hide desktop icons and mute the microphone before you share your screen."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "audio-router", name: String(localized: "Output per App"), summary: String(localized: "Send each app to its own speakers or headphones."), group: "audio", tier: .free, priceUSD: 0, permission: String(localized: "System Audio Recording"), defaultOn: false, shipped: true),
        Feature(id: "voice-studio", name: String(localized: "Voice Isolation & Voice Changer"), summary: String(localized: "Customizable noise gate, vocal EQ, and real-time on-device voice presets."), group: "audio", tier: .free, priceUSD: 0, permission: String(localized: "Microphone"), defaultOn: false, shipped: true),
        Feature(id: "podcasts", name: String(localized: "Podcasts"), summary: String(localized: "Stream or download podcasts from OPML and RSS, with local stats and notch playback."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "audio-priority", name: String(localized: "Preferred Speakers & Microphone"), summary: String(localized: "Put your speakers and microphones in order. Your Mac uses the first one that's connected."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "output-cycle", name: String(localized: "Switch Output Shortcut"), summary: String(localized: "Switch between speakers and headphones with a shortcut."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "music-blocker", name: String(localized: "Stop Music Opening by Itself"), summary: String(localized: "Close Music when a play key or headphones open it. Or open another player."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "output-switch", name: String(localized: "Safe Volume When Switching"), summary: String(localized: "Lower the volume when sound moves to another device."), group: "audio", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Power & Focus
        Feature(id: "keep-awake", name: String(localized: "Keep Awake"), summary: String(localized: "Stop the Mac from sleeping, even with the lid closed. Set a time limit or a battery level."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "cafe-mode", name: String(localized: "Café / Flight Mode"), summary: String(localized: "Lower the brightness to save battery, and get it back when you turn this off."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mouse-wiggler", name: String(localized: "Mouse Wiggler"), summary: String(localized: "Move the pointer a little so you look active."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "break-timer", name: String(localized: "Break & Focus Timer"), summary: String(localized: "Get reminded to rest your eyes, or work in timed blocks."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "typing-flow-shield", name: String(localized: "Typing Flow Shield"), summary: String(localized: "Fade distracting overlays and pause alerts while you are typing fast."), group: "power", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "world-clock", name: String(localized: "World Clock"), summary: String(localized: "Show other time zones in the menu bar."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "bluetooth-sleep", name: String(localized: "Bluetooth Off During Sleep"), summary: String(localized: "Stop headphones from connecting to your Mac while it sleeps."), group: "power", tier: .free, priceUSD: 0, permission: String(localized: "Bluetooth"), defaultOn: false, shipped: true),
        Feature(id: "power-alerts", name: String(localized: "Battery & Charger Alerts"), summary: String(localized: "Get an alert when a wireless device needs charging, or a charger or cable is slow."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "battery-estimate", name: String(localized: "Battery Estimate"), summary: String(localized: "See how long the battery will last and which apps use the most."), group: "power", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Windows & Input
        Feature(id: "window-snap", name: String(localized: "Window Snapping"), summary: String(localized: "Snap windows to halves, quarters or thirds, or move them to another screen."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "clipboard", name: String(localized: "Clipboard History"), summary: String(localized: "Find text, pictures and files you copied earlier. Open it anywhere with a shortcut and pin what you use often. Nothing is saved to disk, and password managers are skipped."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "color-dropper", name: String(localized: "Color Dropper"), summary: String(localized: "Pick any color on screen and copy it as HEX, RGB or SwiftUI."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "color-contrast", name: String(localized: "Color Contrast Checker"), summary: String(localized: "Check text and background colors against WCAG AA and AAA."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "pixel-ruler", name: String(localized: "Pixel Ruler"), summary: String(localized: "Drag to measure anything on screen."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screenshot-annotate", name: String(localized: "Screenshot & Annotate"), summary: String(localized: "Take a screenshot, even of a page that scrolls. Draw on it, cover private details and add a background."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Screen Recording"), defaultOn: false, shipped: true),
        Feature(id: "private-translate", name: String(localized: "Private Translate"), summary: String(localized: "Translate text without it leaving your Mac."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "meeting-mode", name: String(localized: "Meeting Mode"), summary: String(localized: "Get ready for a call: stay awake, mute the microphone and hide the desktop."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "camera-mirror", name: String(localized: "Camera Mirror"), summary: String(localized: "See yourself before a call. Nothing is recorded, and the camera is on only while the window is visible."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Camera"), defaultOn: false, shipped: true),
        Feature(id: "keyboard-clean", name: String(localized: "Clean Keyboard Lock"), summary: String(localized: "Lock the keys for 30 or 60 seconds while you clean them."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "clickguard", name: String(localized: "Double-Click Fix"), summary: String(localized: "Fix a worn mouse that clicks twice when you click once."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "quick-toggles", name: String(localized: "Quick Toggles"), summary: String(localized: "Hide desktop icons, show hidden files or turn off the display."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "menu-bar-hide", name: String(localized: "Menu Bar Icon Hider"), summary: String(localized: "Hide menu bar icons you don't need, and choose when they show."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "menu-bar-stats", name: String(localized: "Menu Bar System Stats"), summary: String(localized: "Show processor, memory, temperature and network in the menu bar."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "terminal-themes", name: String(localized: "Terminal Themes"), summary: String(localized: "Change the colors of Terminal and Ghostty."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "bulk-renamer", name: String(localized: "Bulk File Renamer"), summary: String(localized: "Rename many files at once, and see the new names before you do."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mini-calendar", name: String(localized: "Mini Calendar"), summary: String(localized: "See the month without opening Calendar."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "keystroke-visualizer", name: String(localized: "Show Keystrokes"), summary: String(localized: "Show the keys you press, for recordings. It pauses in password fields."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "auto-calculator", name: String(localized: "Calculator"), summary: String(localized: "Do math, convert units, or add up a list of numbers you paste in."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "shortcut-cheatsheet", name: String(localized: "Shortcut Cheat Sheet"), summary: String(localized: "See the keyboard shortcuts of the app you are using."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "all-shortcuts", name: String(localized: "Navaja Shortcuts"), summary: String(localized: "See and change every Navaja shortcut in one list."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "type-swap", name: String(localized: "TypeSwap"), summary: String(localized: "Jump between the text boxes you are typing in, in any app."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "plain-paste", name: String(localized: "Paste as Plain Text"), summary: String(localized: "Paste text without fonts, colors or links."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "text-extractor", name: String(localized: "Text Extractor"), summary: String(localized: "Drag over anything on screen to copy its text or read a QR code."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Screen Recording"), defaultOn: false, shipped: true),
        Feature(id: "pointer-tools", name: String(localized: "Find My Mouse & Pointer Jump"), summary: String(localized: "Find the pointer, or move it to another screen with a small map."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "click-rings", name: String(localized: "Click Rings"), summary: String(localized: "Draw a ring around each click, for demos and recordings."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "quit-guard", name: String(localized: "Quit Protection"), summary: String(localized: "Press ⌘Q or ⌘W twice, or hold it, so you don't quit by accident."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "quit-on-close", name: String(localized: "Quit on Last Window"), summary: String(localized: "Quit an app when you close its last window."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "window-switcher", name: String(localized: "Window Switcher"), summary: String(localized: "Hold a shortcut to see all open windows and switch to one."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "window-drag", name: String(localized: "Move & Resize from Anywhere"), summary: String(localized: "Hold two keys and drag any part of a window to move or resize it."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "dock-previews", name: String(localized: "Dock Previews"), summary: String(localized: "Point at an app in the Dock to see its windows, with pictures if you want."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "dock-clicks", name: String(localized: "Dock Clicks"), summary: String(localized: "Click an app in the Dock to minimize or hide it. Click again to bring it back."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "text-snippets", name: String(localized: "Text Snippets"), summary: String(localized: "Type a short code in any app and it becomes your saved text."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "menu-bar-spacing", name: String(localized: "Menu Bar Spacing"), summary: String(localized: "Put menu bar icons closer together so more of them fit."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "app-usage", name: String(localized: "App Usage"), summary: String(localized: "See how long you use each app every day. Saved only on your Mac."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "hosts-file", name: String(localized: "Hosts File"), summary: String(localized: "Block websites in every app, or point a web address to a different server."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "homebrew", name: String(localized: "Homebrew Manager"), summary: String(localized: "Install, update and remove Homebrew apps without Terminal. Save your app list for a new Mac."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "app-updates", name: String(localized: "App Updates"), summary: String(localized: "Find newer versions of your apps, wherever you got them."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-images", name: String(localized: "Install from Disk Images"), summary: String(localized: "Open a .dmg and press Install. Navaja copies the app, ejects the image and moves it to the Trash."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "processes", name: String(localized: "Processes & Ports"), summary: String(localized: "See what's slowing your Mac down or using a port, and stop it."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "floating-notes", name: String(localized: "Floating Notes"), summary: String(localized: "Keep small notes on top of your windows. Saved only on your Mac."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "always-on-top", name: String(localized: "Always on Top"), summary: String(localized: "Pin any window above everything else with a live floating preview, opacity, and click-through."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Screen Recording"), defaultOn: false, shipped: true),
        Feature(id: "ai-usage-tracker", name: String(localized: "AI Usage Tracker"), summary: String(localized: "Track tokens and estimated spend across Claude Code, Codex CLI, and optional API sync."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screenshot-share", name: String(localized: "Screenshot Share Links"), summary: String(localized: "Upload screenshots on demand to expiring links or your own HTTPS storage."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "wallpaper-picker", name: String(localized: "Wallpaper Picker"), summary: String(localized: "Use your own pictures or free 4K ones from NASA and Wikimedia. One picture can stretch across all your displays."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "radial-menu", name: String(localized: "Radial Menu"), summary: String(localized: "Open a ring of your apps and tools around the pointer."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "scheduled-cleaning", name: String(localized: "Scheduled Cleaning"), summary: String(localized: "Find old installers, caches and logs every day, week or month, and move them to the Trash."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "chat-files", name: String(localized: "Chat App Files"), summary: String(localized: "Find files that WhatsApp, Telegram, Slack and other chat apps left in Downloads."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "screen-recording", name: String(localized: "Screen Recording"), summary: String(localized: "Record part of the screen, a window or a display. Trim the video and save it as a GIF."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Screen Recording"), defaultOn: false, shipped: true),
        Feature(id: "workspaces", name: String(localized: "Workspaces"), summary: String(localized: "Save your open apps and windows, then bring them back with one click."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "space-scenarios", name: String(localized: "Named Spaces & Scenarios"), summary: String(localized: "Name Spaces and restore displays, audio, wallpapers, apps, and windows in one click."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "quit-apps", name: String(localized: "Quit Several Apps"), summary: String(localized: "Choose from a list of open apps and quit them together."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "green-button", name: String(localized: "Green Button Fills the Screen"), summary: String(localized: "Fill the screen without going full screen. Hold ⌥ for full screen."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "finder-keys", name: String(localized: "Finder Cut & Paste"), summary: String(localized: "Move files with ⌘X and ⌘V. Rename them with F2."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "super-key", name: String(localized: "Super Key"), summary: String(localized: "Turn Caps Lock or another key into ⌃⌥⇧⌘, for shortcuts no other app uses."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "key-filter", name: String(localized: "Double Letter Fix"), summary: String(localized: "Fix a worn keyboard that types a letter twice."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "focus-follows-mouse", name: String(localized: "Focus Follows Mouse"), summary: String(localized: "Point at a window to bring it forward, without a click."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "three-finger-click", name: String(localized: "3-Finger Middle Click"), summary: String(localized: "Tap the trackpad with three fingers to middle-click."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "corner-dial", name: String(localized: "Corner Dial"), summary: String(localized: "Scroll in a corner of the screen to change brightness, volume or the keyboard light."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "shortcut-trainer", name: String(localized: "Shortcut Trainer"), summary: String(localized: "Click a menu item to see its keyboard shortcut."), group: "windows", tier: .free, priceUSD: 0, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "image-converter", name: String(localized: "Image Converter"), summary: String(localized: "Resize or convert many images at once and remove their location."), group: "windows", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Privacy & Security
        Feature(id: "privacy-hardening", name: String(localized: "Apple Ads & Analytics"), summary: String(localized: "Turn off Apple's ads, web suggestions and analytics. You can turn them back on."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "dns-picker", name: String(localized: "DNS Picker & Speed Test"), summary: String(localized: "Choose a DNS service and test which one is fastest."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "tracker-zapper", name: String(localized: "Link Tracker Remover"), summary: String(localized: "Remove tracking codes like utm and fbclid from links before you share them."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "file-inspector", name: String(localized: "File Checker"), summary: String(localized: "Check who signed an app or download, if Apple notarized it, and its SHA-256."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "launchagent-watchdog", name: String(localized: "Startup Item Alerts"), summary: String(localized: "Get an alert when an app adds something that starts by itself."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "mic-monitor", name: String(localized: "Mic Activity Monitor"), summary: String(localized: "See when your microphone was turned on."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "security-check", name: String(localized: "Security Check"), summary: String(localized: "See what starts by itself, uses the network or can watch your keyboard, and when your lid was opened."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "local-vault", name: String(localized: "Password Vault & 2FA"), summary: String(localized: "Store passwords and 2FA codes encrypted on your Mac with zero cloud and an auto-clearing clipboard."), group: "privacy", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Rescue & Cleanup
        Feature(id: "mac-rescue", name: String(localized: "Fix My Mac"), summary: String(localized: "Restart the menu bar, Dock or Finder when it gets stuck."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: true, shipped: true),
        Feature(id: "mac-optimize", name: String(localized: "Mac Maintenance"), summary: String(localized: "Fix duplicate Open With entries, clear the DNS cache and see what starts by itself."), group: "maintenance", tier: .addon, priceUSD: 4, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-cleaner", name: String(localized: "App Uninstaller & Cache Cleaner"), summary: String(localized: "Remove apps and their leftover files, and clear old caches. Everything goes to the Trash."), group: "maintenance", tier: .addon, priceUSD: 5, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "disk-analyzer", name: String(localized: "Disk Space Analyzer"), summary: String(localized: "See which folders use the most space."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "artifact-purger", name: String(localized: "Build Folder Cleaner"), summary: String(localized: "Find old build folders like node_modules and DerivedData, and move them to the Trash."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "installer-sweeper", name: String(localized: "Old Installer Cleaner"), summary: String(localized: "Find old installers in Downloads and on the desktop."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "file-usage", name: String(localized: "What's Using This?"), summary: String(localized: "See which app is using a file or drive."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "system-alerts", name: String(localized: "System Alerts"), summary: String(localized: "Get an alert when your Mac stays hot or busy, or is running out of memory or disk space."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "speed-test", name: String(localized: "Internet Speed Test"), summary: String(localized: "Test your download and upload speed."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "hardware-log", name: String(localized: "Hardware Log"), summary: String(localized: "Keep a log of display, sleep and charger changes. Helps find a bad cable or dock."), group: "maintenance", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "display-advice", name: String(localized: "Display Advice"), summary: String(localized: "See why a display looks blurry or runs slow, and how to fix it."), group: "displays", tier: .free, priceUSD: 0, permission: nil, defaultOn: false, shipped: true),

        // Specialty Packs (Coming Soon)
        Feature(id: "command-palette", name: String(localized: "Command Palette"), summary: String(localized: "Type to open apps, paste saved text or turn tools on and off."), group: "pro", tier: .addon, priceUSD: 7, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "gamer-pack", name: String(localized: "Gamer & Controller Pack"), summary: String(localized: "Set up controllers, stop accidental quits and show a crosshair."), group: "pro", tier: .addon, priceUSD: 6, permission: String(localized: "Accessibility"), defaultOn: false, shipped: true),
        Feature(id: "family-dns", name: String(localized: "Family & Kid Mode"), summary: String(localized: "Block unsafe sites, set a time limit and limit the volume."), group: "pro", tier: .addon, priceUSD: 3, permission: nil, defaultOn: false, shipped: true),
        Feature(id: "wireguard-vpn", name: String(localized: "WireGuard & AmneziaWG"), summary: String(localized: "Connect to a VPN with your own .conf files."), group: "pro", tier: .addon, priceUSD: 6, permission: String(localized: "Network Extension"), defaultOn: false, shipped: false),
        Feature(id: "outbound-firewall", name: String(localized: "Outbound Firewall"), summary: String(localized: "Choose which apps can use the internet."), group: "pro", tier: .addon, priceUSD: 6, permission: String(localized: "Network Extension"), defaultOn: false, shipped: false),
    ]

    static let suites: [Suite] = [
        Suite(id: "remote-worker", name: String(localized: "Remote Worker"), tagline: String(localized: "For calls and working from home."), featureIDs: ["displays", "mic-mute", "headphone-guard", "screen-share-safe", "audio-router", "mouse-wiggler", "keep-awake", "break-timer", "mic-monitor", "mini-calendar", "auto-calculator", "meeting-mode", "camera-mirror", "type-swap"]),
        Suite(id: "digital-nomad", name: String(localized: "Digital Nomad"), tagline: String(localized: "Save battery and keep your screen private when you travel."), featureIDs: ["displays", "cafe-mode", "world-clock", "privacy-dim", "headphone-guard", "keyboard-clean", "keep-awake", "dns-picker", "privacy-hardening", "tracker-zapper", "private-translate"]),
        Suite(id: "gamer", name: String(localized: "Gamer"), tagline: String(localized: "See your frame rate and system stats while you play."), featureIDs: ["displays", "edr-boost", "headphone-guard", "audio-router", "keep-awake", "menu-bar-stats", "game-fps-overlay", "gamer-pack", "window-snap", "clickguard"]),
        Suite(id: "developer", name: String(localized: "Developer"), tagline: String(localized: "Snap windows, keep a clipboard history and clear old build folders."), featureIDs: ["displays", "display-downscale", "window-snap", "clipboard", "quick-toggles", "menu-bar-stats", "mac-rescue", "mac-optimize", "disk-cleaner", "artifact-purger", "terminal-themes", "file-inspector", "shortcut-cheatsheet", "auto-calculator", "type-swap", "command-palette"]),
        Suite(id: "vibe-coder", name: String(localized: "Vibe Coder"), tagline: String(localized: "For building apps with AI, with quick commands and cleanup."), featureIDs: ["displays", "window-snap", "clipboard", "color-dropper", "pixel-ruler", "quick-toggles", "break-timer", "mac-rescue", "terminal-themes", "artifact-purger", "type-swap", "command-palette"]),
        Suite(id: "writer", name: String(localized: "Writer & Focus"), tagline: String(localized: "Fewer distractions, and reminders to take a break."), featureIDs: ["focus-dim", "privacy-dim", "grayscale", "menu-bar-hide", "keyboard-clean", "break-timer", "keep-awake", "clipboard", "private-translate", "type-swap"]),
        Suite(id: "content-creator", name: String(localized: "Content Creator"), tagline: String(localized: "For recording and sharing your screen."), featureIDs: ["displays", "mic-mute", "screen-share-safe", "headphone-guard", "color-dropper", "pixel-ruler", "screenshot-annotate", "menu-bar-stats", "disk-cleaner", "bulk-renamer", "screen-cleaner", "keystroke-visualizer", "meeting-mode", "camera-mirror"]),
        Suite(id: "digital-artist", name: String(localized: "Digital Artist"), tagline: String(localized: "Pick and compare colors, measure, and dim everything else."), featureIDs: ["displays", "color-dropper", "color-contrast", "pixel-ruler", "extra-dim", "edr-boost", "focus-dim", "keyboard-clean", "screen-cleaner"]),
        Suite(id: "designer", name: String(localized: "Designer"), tagline: String(localized: "Measure, pick colors and mark up screenshots."), featureIDs: ["displays", "pixel-ruler", "screenshot-annotate", "color-dropper", "color-contrast", "window-snap", "clipboard", "extra-dim", "mac-rescue", "bulk-renamer"]),
        Suite(id: "photographer", name: String(localized: "Photographer"), tagline: String(localized: "For editing photos and freeing up disk space."), featureIDs: ["displays", "extra-dim", "edr-boost", "color-dropper", "disk-cleaner", "disk-analyzer", "bulk-renamer", "keep-awake"]),
        Suite(id: "streamer", name: String(localized: "Streamer"), tagline: String(localized: "Mute your microphone, hide your desktop and watch system stats."), featureIDs: ["displays", "mic-mute", "mic-monitor", "headphone-guard", "screen-share-safe", "audio-router", "menu-bar-stats", "game-fps-overlay", "keep-awake", "quick-toggles", "keystroke-visualizer", "meeting-mode", "camera-mirror"]),
        Suite(id: "family", name: String(localized: "Family & Kid Mode"), tagline: String(localized: "Safe sites, a time limit and a volume limit for kids."), featureIDs: ["displays", "extra-dim", "keyboard-clean", "headphone-guard", "break-timer", "dns-picker", "family-dns", "privacy-hardening", "installer-sweeper"]),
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
