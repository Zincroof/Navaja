import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Captures and restores Named Spaces & Multi-Monitor Scenarios (resolution, arrangement,
/// audio output, wallpapers, apps, and window frames) using only public macOS APIs.
@MainActor
final class SpaceScenarioService: ObservableObject {
    static let shared = SpaceScenarioService()

    private static let storageKey = "navaja.spaceScenarios.config"

    @Published var config: SpaceScenarioCore.Config {
        didSet { saveConfig() }
    }
    @Published private(set) var isApplying: Bool = false
    @Published private(set) var lastStatus: String?

    private var screenObserver: NSObjectProtocol?
    private var settleTask: Task<Void, Never>?
    private var lastAppliedTopology: String?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(SpaceScenarioCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = SpaceScenarioCore.Config()
        }
    }

    func startIfNeeded() {
        updateDisplayObserver()
    }

    func setAutoApplyByDisplaySet(_ enabled: Bool) {
        config.autoApplyByDisplaySet = enabled
        updateDisplayObserver()
    }

    // MARK: - Capture

    @discardableResult
    func captureCurrentScenario(
        name: String,
        symbol: String = "rectangle.3.group",
        spaceLabel: String = ""
    ) -> SpaceScenarioCore.Scenario {
        let unique = SpaceScenarioCore.uniqueName(name, existing: config.scenarios.map(\.name))
        let snap = snapshotCurrentState()
        let scenario = SpaceScenarioCore.Scenario(
            name: unique,
            symbol: symbol,
            spaceLabel: spaceLabel.trimmingCharacters(in: .whitespacesAndNewlines),
            displays: snap.displays,
            audioOutputUID: snap.audioUID,
            audioOutputName: snap.audioName,
            wallpapers: snap.wallpapers,
            apps: snap.apps,
            windows: snap.windows
        )
        config.scenarios.append(scenario)
        lastStatus = String(localized: "Captured \"\(scenario.name)\" (\(SpaceScenarioCore.summaryLine(for: scenario))).")
        updateDisplayObserver()
        return scenario
    }

    func recaptureScenario(id: UUID) {
        guard let idx = config.scenarios.firstIndex(where: { $0.id == id }) else { return }
        let snap = snapshotCurrentState()
        config.scenarios[idx].displays = snap.displays
        config.scenarios[idx].audioOutputUID = snap.audioUID
        config.scenarios[idx].audioOutputName = snap.audioName
        config.scenarios[idx].wallpapers = snap.wallpapers
        config.scenarios[idx].apps = snap.apps
        config.scenarios[idx].windows = snap.windows
        let name = config.scenarios[idx].name
        lastStatus = String(localized: "Updated \"\(name)\" from current setup.")
        updateDisplayObserver()
    }

    func updateScenario(_ updated: SpaceScenarioCore.Scenario) {
        guard let idx = config.scenarios.firstIndex(where: { $0.id == updated.id }) else { return }
        config.scenarios[idx] = updated
        updateDisplayObserver()
    }

    func deleteScenario(id: UUID) {
        config.scenarios.removeAll { $0.id == id }
        if config.activeScenarioID == id { config.activeScenarioID = nil }
        for idx in config.namedSpaces.indices where config.namedSpaces[idx].scenarioID == id {
            config.namedSpaces[idx].scenarioID = nil
        }
        updateDisplayObserver()
    }

    // MARK: - Named Spaces

    func addNamedSpace(name: String, scenarioID: UUID? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextIndex = (config.namedSpaces.map(\.index).max() ?? 0) + 1
        config.namedSpaces.append(SpaceScenarioCore.NamedSpace(index: nextIndex, name: trimmed, scenarioID: scenarioID))
    }

    func updateNamedSpace(_ space: SpaceScenarioCore.NamedSpace) {
        guard let idx = config.namedSpaces.firstIndex(where: { $0.id == space.id }) else { return }
        config.namedSpaces[idx] = space
    }

    func removeNamedSpace(id: UUID) {
        config.namedSpaces.removeAll { $0.id == id }
    }

    /// Switches to macOS Desktop `space.index` (1–9, via standard ⌃1–⌃9 Mission Control shortcut
    /// when Accessibility is granted) and applies any linked scenario.
    func activateNamedSpace(_ space: SpaceScenarioCore.NamedSpace) async {
        Self.switchToDesktopSpace(index: space.index)
        if let scenarioID = space.scenarioID {
            try? await Task.sleep(for: .milliseconds(350))
            await applyScenario(id: scenarioID)
        } else {
            lastStatus = String(localized: "Switched to Space \(space.index): \(space.name)")
            QuickToast.show("Space \(space.index): \(space.name)", symbol: "rectangle.3.group")
        }
    }

    private static let numberKeyCodes: [Int: CGKeyCode] = [
        1: 18, 2: 19, 3: 20, 4: 21, 5: 23, 6: 22, 7: 26, 8: 28, 9: 25
    ]

    private static func switchToDesktopSpace(index: Int) {
        guard AXIsProcessTrusted(), let keyCode = numberKeyCodes[index] else { return }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = .maskControl
        up.flags = .maskControl
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    // MARK: - Apply

    func applyScenario(id: UUID) async {
        guard !isApplying, let idx = config.scenarios.firstIndex(where: { $0.id == id }) else { return }
        let scenario = config.scenarios[idx]
        isApplying = true
        defer { isApplying = false }

        var appliedParts: [String] = []

        // 1. Displays (resolution first, then arrangement)
        if scenario.restoreDisplays && !scenario.displays.isEmpty {
            let count = await applyDisplays(scenario.displays)
            if count > 0 {
                appliedParts.append(count == 1 ? String(localized: "1 display") : String(localized: "\(count) displays"))
            }
        }

        // 2. Audio output
        if scenario.restoreAudio, let uid = scenario.audioOutputUID {
            if AudioPriorityService.use(uid, .output) {
                AudioPriorityService.shared.ruleChoseOutput()
                appliedParts.append(String(localized: "Audio"))
            }
        }

        // 3. Wallpapers
        if scenario.restoreWallpapers && !scenario.wallpapers.isEmpty {
            let count = applyWallpapers(scenario.wallpapers)
            if count > 0 {
                appliedParts.append(count == 1 ? String(localized: "1 wallpaper") : String(localized: "\(count) wallpapers"))
            }
        }

        // 4. Apps
        var launchedBundles: Set<String> = []
        if scenario.restoreApps && !scenario.apps.isEmpty {
            let result = await applyApps(scenario.apps, hideOthers: scenario.hideOtherApps)
            launchedBundles = result.launchedBundles
            if !launchedBundles.isEmpty {
                let count = launchedBundles.count
                appliedParts.append(count == 1 ? String(localized: "1 app opened") : String(localized: "\(count) apps opened"))
            }
        }

        // 5. Window positions (requires Accessibility permission; retries briefly for newly launched apps)
        if scenario.restoreWindows && !scenario.windows.isEmpty && AXIsProcessTrusted() {
            var pending = Set(scenario.windows.map(\.bundleID))
            var totalMoved = 0
            let delaysMs: [Int] = launchedBundles.isEmpty ? [0] : [400, 500, 600, 800]
            for delay in delaysMs {
                if delay > 0 {
                    try? await Task.sleep(for: .milliseconds(delay))
                }
                let result = applyWindows(scenario.windows, onlyBundles: pending)
                totalMoved += result.moved
                pending.subtract(result.matchedBundles)
                if pending.isEmpty || pending.isDisjoint(with: launchedBundles) {
                    break
                }
            }
            if totalMoved > 0 {
                appliedParts.append(totalMoved == 1 ? String(localized: "1 window") : String(localized: "\(totalMoved) windows"))
            }
        }

        if let freshIdx = config.scenarios.firstIndex(where: { $0.id == id }) {
            config.scenarios[freshIdx].lastAppliedAt = Date()
        }
        config.activeScenarioID = id

        let detail = appliedParts.isEmpty ? String(localized: "Already matched") : appliedParts.joined(separator: " · ")
        lastStatus = String(localized: "Applied \"\(scenario.name)\": \(detail)")
        QuickToast.show(scenario.name, symbol: scenario.symbol)
    }

    // MARK: - Snapshot & Restore Helpers

    private struct RawSnapshot {
        let displays: [SpaceScenarioCore.DisplaySnapshot]
        let audioUID: String?
        let audioName: String?
        let wallpapers: [SpaceScenarioCore.WallpaperSnapshot]
        let apps: [SpaceScenarioCore.AppSnapshot]
        let windows: [SpaceScenarioCore.WindowSnapshot]
    }

    private func snapshotCurrentState() -> RawSnapshot {
        let onlineDisplays = DisplayManagerAccessor.shared.displays.filter(\.isOnline)
        let displaySnaps: [SpaceScenarioCore.DisplaySnapshot] = onlineDisplays.compactMap { display in
            guard let mode = DisplayMode.currentMode(for: display.displayID) else { return nil }
            let origin = CGDisplayBounds(display.displayID).origin
            return SpaceScenarioCore.DisplaySnapshot(
                presetUUID: display.presetUUID,
                name: display.name,
                width: mode.width,
                height: mode.height,
                isHiDPI: mode.isHiDPI,
                refreshRate: mode.refreshRate,
                originX: Int(origin.x),
                originY: Int(origin.y)
            )
        }

        let audioUID = AudioPriorityService.current(.output)
        let audioName = audioUID.flatMap { uid in
            AudioPriorityService.devices(.output).first { $0.uid == uid }?.name
        }

        let displayByID = Dictionary(uniqueKeysWithValues: onlineDisplays.map { ($0.displayID, $0.presetUUID) })
        let wallpapers: [SpaceScenarioCore.WallpaperSnapshot] = NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let uuid = displayByID[id],
                  let url = NSWorkspace.shared.desktopImageURL(for: screen),
                  url.isFileURL else { return nil }
            return SpaceScenarioCore.WallpaperSnapshot(displayUUID: uuid, filePath: url.path)
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != myPID
        }
        let appSnaps: [SpaceScenarioCore.AppSnapshot] = regularApps.compactMap { app in
            guard let bundleID = app.bundleIdentifier,
                  let name = app.localizedName, !name.isEmpty else { return nil }
            return SpaceScenarioCore.AppSnapshot(bundleID: bundleID, name: name)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        var windowSnaps: [SpaceScenarioCore.WindowSnapshot] = []
        if AXIsProcessTrusted() {
            for app in regularApps {
                guard let bundleID = app.bundleIdentifier,
                      let appName = app.localizedName else { continue }
                for win in AXWindow.all(of: app.processIdentifier) {
                    guard !win.isMinimized, !win.isFullScreen, let frame = win.frame,
                          frame.width >= 60, frame.height >= 40 else { continue }
                    let title = AXWindow.text(win.element, kAXTitleAttribute) ?? ""
                    windowSnaps.append(SpaceScenarioCore.WindowSnapshot(
                        bundleID: bundleID,
                        appName: appName,
                        title: title,
                        x: frame.origin.x,
                        y: frame.origin.y,
                        width: frame.size.width,
                        height: frame.size.height
                    ))
                }
            }
        }

        return RawSnapshot(
            displays: displaySnaps,
            audioUID: audioUID,
            audioName: audioName,
            wallpapers: wallpapers,
            apps: appSnaps,
            windows: windowSnaps
        )
    }

    private func applyDisplays(_ saved: [SpaceScenarioCore.DisplaySnapshot]) async -> Int {
        let online = Dictionary(
            DisplayManagerAccessor.shared.displays.filter(\.isOnline).map { ($0.presetUUID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var applied = 0
        var origins: [SpaceScenarioCore.DisplayOrigin] = []

        for snap in saved {
            guard let display = online[snap.presetUUID] else { continue }
            applied += 1
            let modes = display.availableModes.filter {
                $0.width == snap.width && $0.height == snap.height && $0.isHiDPI == snap.isHiDPI
            }
            if let mode = modes.first(where: { ResolutionService.refreshMatches($0.refreshRate, snap.refreshRate) }) ?? modes.first {
                let current = DisplayMode.currentMode(for: display.displayID)
                let needsChange = current == nil ||
                    current?.width != mode.width ||
                    current?.height != mode.height ||
                    current?.isHiDPI != mode.isHiDPI ||
                    !ResolutionService.refreshMatches(current?.refreshRate ?? 0, mode.refreshRate)
                if needsChange, await ResolutionService.shared.setDisplayMode(mode, for: display.displayID) {
                    display.currentDisplayMode = mode
                }
            }
            origins.append(SpaceScenarioCore.DisplayOrigin(id: display.displayID, x: snap.originX, y: snap.originY))
        }

        if origins.count > 1 {
            let normalized = SpaceScenarioCore.normalizedOrigins(origins).map { (id: CGDirectDisplayID($0.id), x: $0.x, y: $0.y) }
            _ = await ArrangementService.shared.restore(normalized)
        }
        return applied
    }

    private func applyWallpapers(_ saved: [SpaceScenarioCore.WallpaperSnapshot]) -> Int {
        let online = Dictionary(
            DisplayManagerAccessor.shared.displays.filter(\.isOnline).map { ($0.presetUUID, $0.displayID) },
            uniquingKeysWith: { first, _ in first }
        )
        let screensByID = Dictionary(
            NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, NSScreen)? in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
                return (id, screen)
            },
            uniquingKeysWith: { first, _ in first }
        )

        var applied = 0
        for wp in saved {
            guard FileManager.default.fileExists(atPath: wp.filePath),
                  let displayID = online[wp.displayUUID],
                  let screen = screensByID[displayID] else { continue }
            let url = URL(fileURLWithPath: wp.filePath)
            if NSWorkspace.shared.desktopImageURL(for: screen)?.path == url.path { continue }
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
                applied += 1
            } catch {
                continue
            }
        }
        return applied
    }

    private func applyApps(_ saved: [SpaceScenarioCore.AppSnapshot], hideOthers: Bool) async -> (launchedBundles: Set<String>, hidden: Int) {
        let runningByBundle = Dictionary(
            NSWorkspace.shared.runningApplications.compactMap { app -> (String, NSRunningApplication)? in
                guard let id = app.bundleIdentifier else { return nil }
                return (id, app)
            },
            uniquingKeysWith: { first, _ in first }
        )

        var launchedBundles = Set<String>()
        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = false
        for snap in saved where runningByBundle[snap.bundleID] == nil {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: snap.bundleID) else { continue }
            if (try? await NSWorkspace.shared.openApplication(at: url, configuration: openConfig)) != nil {
                launchedBundles.insert(snap.bundleID)
            }
        }

        var hidden = 0
        if hideOthers {
            let keep = Set(saved.map(\.bundleID))
            let myBundle = Bundle.main.bundleIdentifier
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                guard let bundle = app.bundleIdentifier,
                      bundle != myBundle,
                      bundle != "com.apple.finder",
                      !keep.contains(bundle) else { continue }
                if app.hide() { hidden += 1 }
            }
        }
        return (launchedBundles, hidden)
    }

    private func applyWindows(
        _ saved: [SpaceScenarioCore.WindowSnapshot],
        onlyBundles: Set<String>
    ) -> (moved: Int, matchedBundles: Set<String>) {
        let grouped = Dictionary(grouping: saved.filter { onlyBundles.contains($0.bundleID) }, by: \.bundleID)
        var moved = 0
        var matchedBundles = Set<String>()

        for (bundleID, snapshots) in grouped {
            guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
                continue
            }
            let openWindows = AXWindow.all(of: app.processIdentifier).filter { !$0.isMinimized && !$0.isFullScreen }
            guard !openWindows.isEmpty else { continue }
            let candidates = openWindows.enumerated().map { idx, win in
                SpaceScenarioCore.WindowCandidate(index: idx, title: AXWindow.text(win.element, kAXTitleAttribute) ?? "")
            }
            let plan = SpaceScenarioCore.planWindowAssignments(snapshots: snapshots, candidates: candidates)
            for item in plan {
                guard openWindows.indices.contains(item.candidateIndex) else { continue }
                let rect = CGRect(
                    x: item.snapshot.x,
                    y: item.snapshot.y,
                    width: item.snapshot.width,
                    height: item.snapshot.height
                )
                openWindows[item.candidateIndex].setFrame(rect)
                moved += 1
            }
            if !plan.isEmpty {
                matchedBundles.insert(bundleID)
            }
        }
        return (moved, matchedBundles)
    }

    // MARK: - Display Topology Auto-Apply

    private func updateDisplayObserver() {
        let needsObserver = config.autoApplyByDisplaySet && config.scenarios.contains(where: \.autoApplyOnDisplayTopology)
        if needsObserver && screenObserver == nil {
            lastAppliedTopology = currentTopologyKey()
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleTopologyCheck() }
            }
        } else if !needsObserver, let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
            settleTask?.cancel()
            settleTask = nil
        }
    }

    private func scheduleTopologyCheck() {
        guard !isApplying else { return }
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, !self.isApplying else { return }
            let key = self.currentTopologyKey()
            guard key != self.lastAppliedTopology else { return }
            if let match = SpaceScenarioCore.matchingAutoScenario(for: key, in: self.config) {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.applyScenario(id: match.id)
                    self.lastAppliedTopology = self.currentTopologyKey()
                }
            } else {
                self.lastAppliedTopology = key
            }
        }
    }

    private func currentTopologyKey() -> String {
        let uuids = DisplayManagerAccessor.shared.displays.filter(\.isOnline).map(\.presetUUID)
        return SpaceScenarioCore.displayTopologyKey(uuids: uuids)
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
