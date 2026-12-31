# Navaja Roadmap & Feature Bundles

Every feature follows the **Porsche Rule**:
- **Off by default, zero cost when off** (no timers, no listeners, no memory bloat, no permission prompts).
- **Progressive disclosure** (sub-options stay hidden until the main toggle is turned on).
- **Private & offline** (the few features that go online ask first and name the sites, through `OnlineNotice`; nothing loads before the user agrees).
- **Plain-English help** on every section explaining what it does and if it needs any macOS permission.

## Build Order (easiest first)

Work goes from top to bottom. Tick an item here and in its section below when it ships.

1. **Small tools**
   - [x] Paste as Plain Text, Text Extractor, Find My Mouse, Pointer Jump, What's Using This, Image Converter
   - [x] Low battery alerts, output volume limiter, fade between outputs, slow charger and cable alerts
   - [x] Dark Mode and Eject All quick toggles, click rings
   - [x] 20-20-20 warmth pulse, battery time estimator
   - [x] "ON AIR" keyboard light
   - [x] Small tweaks: stop Music opening by itself, quit protection, quit on last window, fixed Space order, green button fills the screen, Bluetooth off during sleep, Finder cut and paste, rename shortcut
   - [x] Sound tweaks: preferred speakers and microphone, shortcut to switch output
   - [x] Mouse and keyboard tweaks: even scrolling, sideways scroll key, key repeat filter, Super key, shortcuts on mouse buttons, focus follows mouse
   - [x] Settings backup
   - [x] Clipboard images, files and pins
   - [x] Camera mirror
   - [x] System alerts
   - [x] Keep awake with the lid closed
   - [x] Internet speed test
   - [x] Unit conversion
   - [x] Quit several apps at once
   - [x] One list of all shortcuts
2. **Watchers and automation**
   - [x] Hardware log
   - [x] Settings that drift after sleep, refresh rate and sharpness advisor, hub and Bluetooth hint
   - [x] Automatic desk and café setups, more Keep Awake triggers, ease off before the fans get loud
   - [x] Mono and balance
   - [x] Automatic output switching (Preferred Speakers & Microphone), daylight curve
   - [x] Security Check: startup items, key loggers, camera and microphone use
   - [x] More security checks: processes and network, hijacked libraries, lid opened
3. **Input and windows**
   - [x] Per-app mouse and scroll rules
   - [x] 3-finger middle click
   - [x] Corner dial
   - [x] Shortcut trainer
   - [x] Typing flow shield
   - [x] Mouse Jump map
   - [x] Workspaces
   - [x] Window switcher
   - [x] Previews in the window switcher
   - [x] Snapping at screen edges, move and resize from anywhere in a window
   - [x] Dock previews and Dock clicks
   - [x] Text snippets in every app
   - [x] Menu bar spacing, rules for showing hidden icons
   - [x] Second menu bar for hidden icons
   - [x] Hosts file editor
   - [x] App usage stats
4. **Apps within the app**
   - [x] Secure sticky notes, 2FA codes, password vault (AES-256-GCM + PBKDF2-SHA256 + Keychain/Touch ID, auto-clearing concealed clipboard)
   - [x] Homebrew manager: see, update, search, install and remove packages
   - [x] App updates list
   - [x] Disk image installer
   - [x] Process and port manager
   - [x] Homebrew extras: take over apps you installed yourself, save your app list for a new Mac, popular apps, third-party lists
   - [x] Notch extras: calendar, timers, downloads, accessory batteries, trackpad swipes
   - [x] More for the notch: notifications, lyrics, up next, bars that follow the music, watch an area
   - [x] Notch notifications: opt-in hide macOS's own banner via Accessibility (`hidesSystemBanner`), and click-to-play songs directly from Up Next (`NowPlayingService.playUpNext`)
   - [x] Screen recording, with trimming, smaller videos and GIFs
   - [x] Scrolling screenshots, screenshot backgrounds
   - [x] Floating notes
   - [x] Wallpaper picker
   - [x] Radial menu
   - [x] Free online wallpapers, and one picture across all displays
   - [x] Scheduled cleaning, cleanup of files saved by chat apps
   - [x] More languages
   - [x] AI usage tracker, screenshot share links (both go online, so only when turned on)
   - [x] Full command palette, Named Spaces, podcast player, Gamer & Controller Pack
   - [x] Adjustable voice isolation, voice changer (`VoiceStudioCore` + `VoiceStudioService` + `VoiceStudioView`)
5. **Need a paid Apple developer account**
   - [ ] Fan control, battery charge limit, virtual camera, outbound firewall, VPN
6. **Projects of their own**
   - [ ] Phone remote, then one keyboard and mouse across Mac, Windows and Linux
   - [x] Always on Top (live ScreenCaptureKit floating window PIP with opacity/border/click-through + Accessibility focus-raise fallback, zero private APIs)
7. **Just for fun**
   - [x] Spotify in the notch: like a song, pick a playlist, search and see the real queue (`NotchStreamingCore` + `NotchStreamingService` + `NotchMusicPage` — strictly opt-in OAuth 2.0 PKCE + Keychain).
   - [ ] Spotify sign-in without a developer ID: one Sign In button with Navaja's own Client ID. Needs Spotify's Business tier (registered business, identity check). The free Personal tier allows 5 users.
   - [x] YouTube in the notch: subscriptions, playlists and search (`NotchStreamingCore` + `NotchStreamingService` + `NotchMusicPage` — strictly opt-in Google OAuth 2.0 PKCE + Keychain).
   - [x] Notch pet (`NotchPetCore` + `NotchPetService` + `NotchPetView` — zero-background-CPU 8×8 pixel virtual pet living in the notch with 4 species, growth stages, feed/play/pat/nap)

## Shipped on `origin/main`

- [x] Crypto Donations popover (8 coins, one-click copy) + Buy Me a Coffee
- [x] Removed upstream Crisp support links while preserving MIT copyright
- [x] **Global Mic Mute** (`MicMuteService`, CoreAudio input mute, OSD, global hotkey)
- [x] **Quick Toggles** (`QuickTogglesService`: Desktop Icons, Hidden Files, Sleep Display Now)
- [x] **Mouse Wiggler / Look Active** (`MouseWigglerService`: `IOPMAssertionDeclareUserActivity` + 1 px nudge, interval + auto-stop)
- [x] **Headphone Disconnect Guard** (`AudioGuardService`: auto-mutes built-in speakers when BT/USB/AirPlay unplugs)
- [x] **World Clock** menu bar stat (`MenuBarStat.worldClock`, zero sampler overhead when solo)
- [x] **Screen-Share Safe** (snapshots & restores Desktop Icons, Mic Mute, Focus Dim across relaunches + hotkey)
- [x] **Privacy Peek Dim** (`PrivacyDimService`: click-through privacy shade across all displays + hotkey)
- [x] **Clean Keyboard Lock** (`KeyboardCleanService`: 30s/60s input lock with floating countdown + mouse Unlock)
- [x] **Screen Cleaner Blackout Mode** (`ScreenCleanerService` — full-screen matte black wipe overlay across all displays, Esc or double-click to exit)
- [x] **Private Clipboard History** (`ClipboardHistoryService`: memory-only, skips password managers, filter + Clear All)
- [x] **Color Dropper** (`ColorDropperService`: native `NSColorSampler`, HEX/RGB/SwiftUI, 8 recent swatches, hotkey)

## In Progress / Next Up

- [x] **Break / Focus / Pomodoro Timer** (`BreakTimerService` — 20-20-20 eye break, 25m Pomodoro, 50m deep work, floating reminder)
- [x] **Pixel Ruler** (`PixelRulerService` — on-demand drag-to-measure overlay, pt & Retina px, copies W×H, zero Screen Recording permission)
- [x] **Café / Flight Battery Mode** (`BatteryModeService` — one-click preset: cap brightness, disable Boost, persist/restore across relaunch)
- [x] **Keyboard "ON AIR" Light** (use Logitech RGB / external keyboard light as live mic-open indicator)
- [x] **Dock / Monitor-Triggered Automation** (auto-apply Home Desk / Café / Flight presets on connect/disconnect)
- [x] **Per-App Mouse & Scroll Rules** (scrolling and buttons for each app)
- [x] **Clickguard — Logitech Double-Click / Bounce Fix** (`ClickguardService` — opt-in debounce `CGEventTap` in Settings, `20–150 ms`, off by default; `https://github.com/Officenotfound/Clickguard`)
- [x] **Window Switcher** (fast lightweight app/window switcher)
- [x] **Family / Kid Mode DNS Filter** (1-click Cloudflare Family DNS `1.1.1.3` / `1.0.0.3` adult + malware filter, bedtime dim, volume cap)
- [x] **Apple Telemetry & Privacy Hardening** (`PrivacyHardeningService` + `PrivacyHardeningView` — reversible toggles for Apple Ads, Siri analytics, Look Up web suggestions, CrashReporter dialog, plus 1-click System Settings links)
- [x] **Private DNS Picker & Speed Test** (`DNSPickerService` + `DNSPickerView` — Cloudflare/Security/Family, Quad9, Canadian Shield Private/Protected/Family, AdGuard, Mullvad, NextDNS custom profile ID, on-demand TCP/53 latency test)
- [x] **Stretch Battery Estimator** (estimate remaining time & suggest quick savings)
- [x] **Hardware Black Box Log** (local-only disconnect/sleep/brightness event log for debugging weird monitors)
- [x] **Audio Anti-Embarrassment Fade** (smooth fade-in/out when switching audio outputs)
- [x] **Typing Flow Shield** (auto-hide distracting overlays while typing fast)
- [x] **Corner Dial** (optional corner gesture for brightness/volume/output right under pointer)
- [ ] **Silent Slow Charger & Downgraded Hub Watchdog** (alerts only on lower wattage, 120→60 Hz drop, or lost HiDPI)
- [x] **Meeting Mode (Auto-Reversible)** (detects mic use: pause media, slight key-light boost, keep awake, headset switch, auto-revert)
- [x] **Output-Switch Volume Limiter** (safe per-output ceiling before switching to HDMI/speakers)
- [x] **Pointer Teleport to Active Window** (shortcut jumps cursor to center of frontmost window or next monitor)
- [x] **Wake-Up Drift Auto-Heal** (silently restores refresh rate, color profile, or brightness after sleep)
- [x] **Quiet Low-Battery Whisper** (single alert when BT/Logitech keyboard/mouse/headset drops below 15%)
- [x] **Subtle 20-20-20 Warmth Pulse** (gentle 3s warm tint nudge every 20m, pauses in fullscreen video/calls/games)
- [x] **Thermal Pre-Empt** (dials back Extra Brightness/HDR/polling before fans spin, restores when cool)
- [x] **Windowless-Room Skylight** (subtle brightness/warmth curve calibrated across the day)
- [x] **Named Spaces + Multi-Monitor Scenarios** (`SpaceScenarioCore` + `SpaceScenarioService` + `SpaceScenarioView` — zero SIP disabled: name Spaces and capture/restore display resolution & arrangement, audio output, wallpapers, apps, and window layouts in one click or automatically when a matching monitor set connects)
- [x] **"Fix My Mac" One-Click Rescue Buttons** (`MacRescueService` — restart Menu Bar, Dock & Spaces, Finder, Notifications, QuickLook cache; zero sudo)
- [x] **DSC / HDR / Scaling Handshake Advisor** (one-line explanation when blurry/non-1:1 scaling drops HDR/120 Hz)
- [x] **USB-C Hub ↔ Bluetooth Interference Hint** (correlates BT audio stutter right after dock connect)
- [x] **Interactive Shortcut Trainer** (tiny toast showing the hotkey after manually clicking a menu item)
- [x] **Smarter Keep Awake Triggers** (while app runs, on power only, timer, battery floor)
- [x] **Per-App Audio Polish** (`AudioRouterCore` + `AudioRouterService` + `AudioRouterView` — per-app mono & stereo balance, disconnected-output indicator, and opt-in auto-switch when a headset or monitor speakers connect; system-wide per-output mono/balance in `SoundService`)
- [x] **Quick Toggles Extras** (`QuickTogglesService` + `AdvancedMenuBarTab` + Command Palette — Empty Trash with confirmation, Low Power Mode toggle, and on-demand paired Bluetooth audio connect/disconnect)
- [x] **Menu Bar Power Features** (spacing and rules for showing are done; collapsible secondary bar)
- [x] **Window Switcher with Thumbnails** (`Cmd+Tab` previews filtered by monitor/Space — Screen Recording requested only when on)
- [x] **Mole-Style App Uninstaller & Remnants Cleaner** (visual list sorted by size, date installed, last used; scans `~/Library` leftovers; safe Move to Trash)
- [x] **Mole-Style "Clean" & Cache Reclaimer** (preview-before-clean for user caches, logs, dev caches, Trash)
- [x] **Mole-Style "Optimize" Suite** (`MacOptimizeService` — rebuild LaunchServices, safe DNS flush, read-only `~/Library/LaunchAgents` inspection)
- [x] **Full Disk Analyzer** (`DiskAnalyzerService` + `DiskAnalyzerView` — on-demand folder size breakdown with proportional bars, drill-down, cancel, Reveal in Finder)
- [x] **Project Artifact Purger (Mole `mo purge`-style)** (`ArtifactPurgerService` + `ArtifactPurgerView` — finds `node_modules`, `target`, `.build`, `.venv`, `__pycache__`, `DerivedData`, `.next`, `dist` and moves to Trash)
- [x] **Leftover Installer Sweeper (Mole `mo installer`-style)** (`InstallerSweeperService` + `InstallerSweeperView` — finds `.dmg`, `.pkg`, `.iso`, `.xip` in Downloads/Desktop and moves to Trash)
- [x] **Tracker Zapper (URL Cleaner)** (`TrackerZapperService` — strips `utm_*`, `fbclid`, `gclid`, `igshid`, and tracking tags from clipboard URLs, 100% offline, zero permissions)
- [x] **OverSight-Style Mic / Camera Monitor** (`MicCameraMonitorService` — opt-in CoreAudio input activity monitor with event log, zero Microphone permission needed)
- [x] **LaunchAgent Watchdog (BlockBlock-style)** (`LaunchAgentWatchdogService` — zero-polling kqueue watch on `~/Library/LaunchAgents` with baseline, Reveal, and Allow)
- [x] **File Signature & SHA-256 Inspector** (`FileInspectorService` + `FileInspectorView` — streaming SHA-256, `codesign`, `spctl` Gatekeeper, and quarantine check)
- [x] **Grayscale Focus Toggle** (`GrayscaleService` — 1-click system grayscale display mode via CoreGraphics)
- [x] **Color Contrast Checker** (`ColorContrastService` + `ColorContrastView` — WCAG 2.1 AA/AAA ratio calculator with screen eyedropper)
- [x] **Terminal Theme Switcher** (`TerminalThemeService` + `TerminalThemeView` — Catppuccin Mocha, Tokyo Night, Dracula, Nord, Gruvbox Dark, Solarized Light for Ghostty & Terminal.app)
- [x] **Keystroke Visualizer (KeyCastr-style)** (opt-in floating overlay for streamers, teachers & screen recordings)
- [x] **Active App Shortcut Cheat Sheet (KeyClu-style)** (popup listing keyboard shortcuts for the frontmost app)
- [x] **Bulk File Renamer (Transnomino-style)** (`BulkRenamerService` + `BulkRenamerView` — find/replace, prefix/suffix, numbering, live preview, collision guard, two-phase swap)
- [x] **3-Finger Middle Click** (trackpad tap gesture for devs & designers)
- [x] **Compact Menu Bar Calendar (Itsycal-style)** (tiny month popover, zero background overhead)
- [x] **Quick Screenshot & Annotate (Shottr-style)** (later add-on pairing with Pixel Ruler & Color Dropper)
- [x] **App Usage Time Stats** (local-only opt-in screen-time per app, zero cloud)
- [ ] **Manual & Adaptive Fan Controls (SMC)** (per-Mac cooling curves & silent/balanced/max presets — like `mole.fit`, requires signed privileged SMC helper daemon)
- [ ] **Battery Charge Limiter (AlDente / `mole.fit` Battery Care)** (60%–95% cap + resume threshold + wattage curve — requires signed privileged SMC helper daemon)
- [x] **Auto Calculator on Highlighted Numbers** (highlight `125 * 1.13` or a list of numbers → instant floating result/sum)
- [x] **On-Device Private Translation** (Apple native `Translation` framework — 100% offline, zero cloud)
- [x] **Lightweight Podcast Manager & Player** (free/open-source Pocket Casts alternative — pure native Swift, zero deps, zero accounts, dormant when off)
  - OPML import/export (`XMLParser`) & conditional RSS 2.0/iTunes sync (`URLSession` ETag/`If-Modified-Since`)
  - Instant streaming + lightweight local downloads (`AVPlayer`), per-show auto-download, auto-delete played episodes, and disk cache cap
  - Variable speed (`0.5×–3×`), skip silence, per-show skip intro/outro, ±15s/30s jumps, and sleep timer
  - 100% local listening stats (total time listened, time saved via speed + silence skip, streak, completed episodes, top shows)
  - Native macOS new-episode notifications (`UNUserNotificationCenter`)
  - Plugs directly into the existing **Notch Player** (`NotchService` / `NowPlayingService`), Control Center, and media keys via `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`
- [x] **Gamer Pack & Controller Tools** (`GamerPackCore` + `GamerPackService` + `GamerPackView`, strictly opt-in `GameController` + `CoreHaptics`)
  - Rumble/vibration intensity slider, global disable, and haptic test button
  - DualSense lightbar color / battery indicator & adaptive trigger presets (via HID)
  - Stick deadzone & response curve tuning per controller (drift fix)
  - Controller → keyboard/mouse remapping with per-game profiles
  - Controller low-battery whisper & couch media mode (volume/brightness/pause)
  - Auto Game Profile (native refresh rate, Night Shift/True Tone/tint off, headset switch, mouse accel off, auto-restore on exit)
  - Accidental exit guard (block `Cmd+Q`, `Cmd+H`, `Cmd+Tab`, hot corners in fullscreen games)
  - Click-through crosshair overlay, mini thermals/power HUD, quiet polling mode, and game shader/launcher cache cleaner (Steam/Epic/CrossOver)
- [x] **Offline Command Palette (Raycast-style Core — zero AI/backend cost)** (opt-in hotkey launcher tying Navaja together, 100% offline)
  - Fuzzy app & file search with quick actions, aliases, global hotkeys, and optional Caps Lock Hyper Key
  - Built-in access to Navaja toggles, unlimited local Clipboard History (optional encrypted export), Window Snapping/Layouts, Color Dropper, DNS Picker, and System Commands (lock, sleep, trash, Dark Mode, Bluetooth, eject, quit all)
  - Snippets / text expansion with dynamic placeholders (`{date}`, `{clipboard}`, `{cursor}`) and import/export
  - Inline calculator, unit/time-zone conversions, and natural-language dates
  - Quicklinks (URLs, folders, parameterized search queries), Emoji & Symbol picker
  - Floating scratchpad Notes (unlimited local), Focus app/website blocker, quick webcam preview, custom themes, and local Script Commands (Bash/Python/Swift/AppleScript)

## Everyday Tweaks & Extras

Each one is off until turned on. We want all of them. Matching what people already know is enough; go further where it is easy.

**Small tweaks**
- [x] **Stop Music Opening by Itself** (blocks Music when a play key or headphones launch it; can open the player you choose instead)
- [x] **Quit Protection** (hold or press twice for ⌘Q and ⌘W, only in the apps you pick)
- [x] **Quit on Last Window** (closing the last window quits the app, with a list of apps to leave alone)
- [x] **Fixed Space Order** (stops macOS rearranging Spaces, explained beside our other Spaces settings)
- [x] **Green Button Fills the Screen** (no separate full screen Space; hold ⌥ for the old behavior)
- [x] **Bluetooth Off During Sleep** (headphones in a bag stop connecting; stays on when a Bluetooth keyboard or mouse is needed to wake the Mac)
- [x] **Finder Cut & Paste** (⌘X and ⌘V move files) and a **Rename Shortcut** (F2)

**Sound**
- [x] **Preferred Speakers & Microphone** (an ordered list for each; keeps the good microphone when AirPods connect)
- [x] **Switch Output Shortcut** (steps through the outputs you choose, using the safe volume limit)

**Mouse and keyboard**
- [x] **Even Scrolling** (every wheel notch moves the same distance, set for each mouse)
- [x] **Sideways Scroll Key** (hold a key to scroll sideways)
- [x] **Key Repeat Filter** (ignores accidental double letters from a worn keyboard)
- [x] **Super Key** (Caps Lock or another key becomes a full set of modifiers)
- [x] **Shortcuts on Mouse Buttons** (any key combination, hold-and-drag gestures, and more than three buttons, saved for each mouse)
- [x] **Focus Follows Mouse** (with a short delay and a list of apps to skip)

**Everyday tools**
- [x] **Tools Sorted by Page** (every tool on the page where you would look for it, a search box in Settings, and All Tools to turn each one on or off)
- [x] **Permissions Page** (what each permission is for, which tools use it, and which ones nothing needs any more)
- [x] **Settings Backup** (export and import everything in one file)
- [x] **Clipboard Images, Files & Pins** (a shortcut opens the history over any app and pastes what you choose; still only in memory, with automatic clearing)
- [x] **Text Snippets in Every App** (short triggers expand as you type; never in password fields)
- [x] **Camera Mirror** (check yourself before a call)
- [x] **System Alerts** (one quiet note for lasting heat, high processor or memory use, or a full disk)
- [x] **Keep Awake with the Lid Closed** (with a battery floor, and it stops if the Mac gets hot)
- [x] **Internet Speed Test** (`SpeedTestService`: macOS's own `networkQuality`, runs only when you press it)
- [x] **Unit Conversion** (`UnitConverter`: in the command palette and the calculator)
- [x] **Quit Several Apps** (`QuitAppsService`: pick from a list and close them together)
- [x] **All Shortcuts in One List** (`AllShortcutsView`: change any of them and see clashes)
- [x] **Scheduled Cleaning** and **Chat App Files** (old installers, caches and logs, and what chat apps left in Downloads; always to the Trash)
- [x] **More Languages**

**Windows and Dock**
- [x] **Dock Previews & Dock Clicks** (see an app's windows, click its icon to minimize or switch them)
- [x] **Snap at Screen Edges** (drag to an edge without holding ⇧, and never between two displays by accident)
- [x] **Move & Resize from Anywhere** (hold a key and drag any part of a window)

**Notch**
- [x] **Calendar, Timers & Downloads**, **Accessory Batteries**
- [x] **Swipe Gestures** (open, close and change tracks)
- [x] **Notifications**, **Lyrics & Up Next**, **Bars That Follow the Music**
- [x] **Watch an Area** (follow any part of a window and hear when it changes or finishes)

**Bigger tools**
- [x] **Screen Recording** (area, window or display, with trimming and GIF export; uses our Click Rings and Keystroke Visualizer)
- [x] **Scrolling Screenshots** and screenshot backgrounds (in Screenshot & Annotate; you scroll, it puts the page together)
- [x] **Video & GIF Compressor** (open any video in Screen Recording and save it smaller or as a GIF)
- [x] **App Updates List** (checks only when asked, since it needs the internet)
- [x] **Disk Image Installer** (installs the app inside, ejects, and moves the image to the Trash)
- [x] **Process & Port Manager** (find what is slow or holds a port, then stop it)
- [x] **Floating Notes** (over other windows, on every desktop, saved in one local file)
- [x] **Wallpaper Picker** (any folder, each display on its own)
- [x] **Free Online Wallpapers** (NASA and Wikimedia Commons, 4K or larger, very wide ones too, and one picture split across all displays; asks before going online)
- [x] **Radial Menu** (up to eight apps, tools, files and websites; by shortcut or mouse button)
- [x] **AI Usage Tracker** (`AIUsageCore` + `AIUsageService` + `AIUsageView` — local-first Claude Code `~/.claude` and Codex CLI `~/.codex` JSONL token & cost tracker, daily/monthly budgets, strictly opt-in Keychain-backed OpenAI API spend sync)
- [x] **Screenshot Share Links** (`ScreenshotShareCore` + `ScreenshotShareService` + `ScreenshotShareView` + `ScreenshotAnnotatorView` Share Link button — uploads only on explicit click, expiring Litterbox links or BYO HTTPS endpoint with Keychain Bearer token, local link history)

**Just for fun**
- [x] **Notch Pet** (a classic pocket-style virtual pet that lives in the notch: feed it, play with it, watch it grow)

## Back Burner (Future Separate / Signed Releases)

- [ ] **navaja.ca "Build Your Own Mac Utility"** site (Cloudflare Workers + D1/KV + Stripe)
  - Single notarized `Navaja.dmg` + instant signed `navaja://activate?...` feature token email
  - First 10 free features / starter packs, tiered add-on pricing, flat discounted Full Suite
  - Live counter for **first 100 lifetime Full Suite** founders
- [x] **Customizable Voice Isolation** (`VoiceStudioCore` + `VoiceStudioService` + `VoiceStudioView` — adjustable noise gate with smooth knee, isolation strength, 3-band vocal EQ, Apple Voice Processing IO)
- [x] **Real-Time On-Device Voice Changer** (`VoiceStudioCore` + `VoiceStudioService` + `VoiceStudioView` — 7 zero-download `AVAudioEngine` DSP presets: Natural, Deep, Chipmunk, Robot, Walkie-Talkie Radio, Echo Cave, Airy Whisper + pitch/reverb/grit sliders & BlackHole/headphone routing; optional RVC/ONNX AI voice packs deferred to v1.1+)
- [ ] **Looping Virtual Camera Extension** (`CMIOExtension` — requires Developer ID signing + notarization + System Extension approval)
- [x] **Local Password Vault** (`VaultCryptoCore` + `LocalVaultService` + `LocalVaultView` — AES-256-GCM + PBKDF2-HMAC-SHA256 300k rounds, optional Touch ID / Keychain unlock, CSPRNG password generator, zero cloud, 30s concealed auto-clear clipboard)
- [x] **Local 2FA / TOTP Authenticator** (`VaultCryptoCore` + `LocalVaultView` — 100% offline RFC 6238 SHA1/SHA256/SHA512 codes, `otpauth://` URI import, live countdown, 1-click concealed copy, zero cloud)
- [x] **Secure Sticky Notes** (`FloatingNote` + `FloatingNotesService` + `FloatingNoteView` — optional AES-256-GCM encrypted lock per note with Touch ID / Mac password unlock and auto-lock on screen sleep/lock)
- [ ] **LuLu-Style Outbound Firewall** (real-time approve/deny popup alerts when apps hit the internet: Allow/Block Once, Session, or Forever; per-app/domain rules & local log; `NetworkExtension` System Extension — requires Developer ID signing + notarization)
- [ ] **WireGuard & AmneziaWG VPN Client** (import your own `.conf` files, one-click connect/disconnect, kill-switch option; requires `NetworkExtension` `PacketTunnelProvider` + Developer ID signing + notarization)
- [ ] **Remote Input (Mobile Companion — iOS & Android)** (100% local LAN server with Bonjour discovery, QR/PIN pairing, trackpad/keyboard/media/couch controls & Navaja toggles — zero cloud, zero paygates; evaluate forking MIT-licensed [`omsingh02/beckon`](https://github.com/omsingh02/beckon) for its Kotlin/Compose Android app, Bluetooth HID fallback, Noise-encrypted UDP binary protocol, and Rust macOS/Linux/Windows companion, keeping MIT attribution; add SwiftUI iOS client or Phase 1 browser-based QR remote speaking the same protocol; clean-room additions inspired by CmdPalm's UX — **no AGPL code**: live **Screen Mirroring** via `ScreenCaptureKit` with pinch-to-zoom/pan, customizable **Shortcut Deck**, and **Voice Typing** dictation, all strictly opt-in/local)
- [ ] **Software KVM (macOS · Linux · Windows)** (bigger milestone sharing the same encrypted LAN input protocol as Remote Input: screen-edge cursor warp, keyboard sharing, `⌘` ↔ `Ctrl` modifier mapping, scroll direction matching, clipboard sync, zero-config QR/PIN pairing with pinned TLS/Ed25519; tiny ~2–4 MB Rust tray agent for Windows & Linux with Wayland `libei`/`uinput` + X11 support)
- [ ] **PowerToys-Inspired Utilities** (zero-sudo / offline-first unless noted)
  - [x] **Text Extractor (Offline OCR)** (drag region anywhere on screen → copy text via Apple Vision `VNRecognizeTextRequest`, 100% offline)
  - [x] **Paste as Plain Text** (global hotkey to strip formatting, fonts, and links before pasting)
  - [x] **File Locksmith ("Why won't it eject?")** (on-demand `lsof` check showing which app is locking a file, folder, or external drive)
  - [x] **Image Resizer & Converter** (batch resize, PNG/JPEG/HEIC/WebP convert, and offline EXIF/location strip)
  - [x] **Find My Mouse** (shortcut spotlights the pointer)
  - [x] **Click Highlighter** (optional click rings for demos)
  - [x] **Mouse Jump** (hotkey mini-map of all monitors to teleport cursor across multi-display/ultrawide setups)
  - [x] **Workspaces** (one-click save & restore of app sets and window layouts)
  - [x] **Hosts File Editor** (GUI toggles & backups for `/etc/hosts`; admin prompt on save)
  - [x] **Always on Top** (`AlwaysOnTopCore` + `AlwaysOnTopService` + `AlwaysOnTopView` — zero-private-API ScreenCaptureKit live floating window PIP with opacity, accent border, all-spaces, click-through, double-click to focus, plus Accessibility raise fallback)
- [x] **Pre-Release: `navaja.ca` "About / Why I Built Navaja" Story** (PowerToys-inspired origin story added to `site/index.html` and catalog synced via `scripts/build-site.py`)
  - Inspired by Windows PowerToys — born out of frustration with a cluttered menu bar, installing a dozen single-purpose apps, paying separate fees/subscriptions for each, and running background features you never asked for. One fast, offline, privacy-first app where you only turn on what you use.

## `navaja.ca` Starter Packs / Personas

- **Remote Worker**: Screen-Share Safe, Mic Mute, Mouse Wiggler, Keep Awake, Headphone Guard, *(later: Voice Isolation)*
- **Digital Nomad**: World Clock, Privacy Peek Dim, Headphone Guard, Clean Keyboard Lock, Café/Flight Battery Mode
- **Artist / Designer**: Color Dropper, Pixel Ruler, HiDPI toggle, Color Profiles, Luminance Match, Extra Dim/Boost
- **Photographer**: Color Dropper, Color Profiles, Luminance Match, Extra Dim / EDR Boost, HiDPI toggle
- **Video Editor**: Color Dropper, Virtual Display reference, GPU/Temp/Fan stats, Keep Awake, Window Snapping, EQ
- **Streamer / Podcaster**: Mic Mute, Headphone Guard, Screen-Share Safe, CPU/GPU/Upload stats, *(later: "ON AIR" light + Voice Isolation)*
- **Developer / Coder**: `crispctl` CLI, Hidden Files, Private Clipboard History, Window Snapping, Menu Bar Stats
- **Writer / Student / Focus**: Focus Dim, Menu Bar Icon Hider, Clean Keyboard Lock, Break Timer, Keep Awake, Privacy Dim
- **Digital Marketer**: Screen-Share Safe, World Clock, Private Clipboard History, Color Dropper, Break Timer, Keep Awake
- **Call Center / Support Rep**: Mic Mute, Headphone Guard, Private Clipboard History, Keep Awake, Mouse Wiggler, World Clock, Screen-Share Safe
- **Lawyer / Finance / Exec**: Privacy Peek Dim, Screen-Share Safe, Offline Memory-Only Clipboard, Mic Mute, World Clock
- **Gamer**: GPU/Temp/Fan stats, Mouse accel tweaks, Keep Awake, EDR Boost, Headphone Guard, Controller tools (rumble/deadzone/remap/LED), Auto Game Profile, Exit Guard, Crosshair overlay
- **Presenter / Teacher**: Screen-Share Safe, Virtual Displays, Mirror toggle, HiDPI scaler, Mic Mute
- **Family / Kid Mode**: Family DNS filter (`1.1.1.3`/`1.0.0.3`), Bedtime Dim, Volume Cap, Clean Keyboard Lock
