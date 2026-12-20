import AppKit
import Combine
import os.log

/// Puts the displays back where they were when macOS mixes them up after a reconnect or sleep.
@MainActor
final class LayoutGuardService: ObservableObject {
    static let shared = LayoutGuardService()

    private enum Keys { static let enabled = "crisp.layoutGuard", layouts = "crisp.layoutGuard.layouts" }
    private static let log = Logger(subsystem: "com.crisp.app", category: "layout")

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            update()
        }
    }

    private var layouts: [String: DisplayLayout] = UserDefaults.standard.data(forKey: Keys.layouts)
        .flatMap { try? JSONDecoder().decode([String: DisplayLayout].self, from: $0) } ?? [:]
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var pending: Task<Void, Never>?
    private var lastKey: String?
    private var justWoke = false
    private var presets: AnyCancellable?
    private var changedByPreset = false

    private init() {}

    func start() { if isEnabled { update() } }

    private func update() {
        guard isEnabled else {
            pending?.cancel()
            observers.forEach { $0.0.removeObserver($0.1) }
            observers = []
            presets = nil
            lastKey = nil
            return
        }
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        func listen(_ center: NotificationCenter, _ name: Notification.Name, woke: Bool) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if woke { self?.justWoke = true }
                    self?.checkSoon()
                }
            }))
        }
        listen(.default, NSApplication.didChangeScreenParametersNotification, woke: false)
        listen(workspace, NSWorkspace.didWakeNotification, woke: true)
        listen(workspace, NSWorkspace.screensDidWakeNotification, woke: true)
        // A preset can turn displays on and place them: its arrangement is the user's choice.
        presets = PresetService.shared.$isApplying.dropFirst().filter { $0 }.sink { [weak self] _ in
            self?.changedByPreset = true
            self?.checkSoon()
        }
        checkSoon()
    }

    /// Once the displays have settled: a reconnect is a storm of changes.
    private func checkSoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { await self?.check() }
        }
    }

    private func current() -> (layout: DisplayLayout, displays: [String: DisplayInfo])? {
        let displays = DisplayManagerAccessor.shared.displays.filter(\.isOnline)
        guard displays.count > 1 else { return nil }
        var spots: [String: DisplayLayout.Spot] = [:], byUUID: [String: DisplayInfo] = [:]
        for display in displays {
            // A mirrored or sleeping set has no arrangement of its own.
            guard CGDisplayIsInMirrorSet(display.displayID) == 0, CGDisplayIsAsleep(display.displayID) == 0,
                  let mode = DisplayMode.currentMode(for: display.displayID), spots[display.presetUUID] == nil else { return nil }
            let origin = CGDisplayBounds(display.displayID).origin
            spots[display.presetUUID] = .init(x: Int(origin.x), y: Int(origin.y), width: mode.width, height: mode.height,
                                              isHiDPI: mode.isHiDPI, refreshRate: mode.refreshRate)
            byUUID[display.presetUUID] = display
        }
        return (DisplayLayout(spots: spots), byUUID)
    }

    private func check() async {
        guard isEnabled else { return }
        guard !PresetService.shared.isApplying else { return checkSoon() }
        guard let (layout, displays) = current() else {
            lastKey = ""  // one display or a mirror: what comes next is a new set
            justWoke = false
            return
        }
        let byPreset = changedByPreset
        changedByPreset = false
        let step = byPreset ? .save : DisplayLayout.step(current: layout, saved: layouts[layout.key],
                                      setChanged: lastKey.map { $0 != layout.key } ?? false, justWoke: justWoke)
        lastKey = layout.key
        justWoke = false
        switch step {
        case .keep: break
        case .save: save(layout)
        case .restore:
            guard let saved = layouts[layout.key] else { return }
            await restore(saved, from: layout, displays)
        }
    }

    private func save(_ layout: DisplayLayout) {
        layouts[layout.key] = layout
        UserDefaults.standard.set(try? JSONEncoder().encode(layouts), forKey: Keys.layouts)
    }

    private func restore(_ saved: DisplayLayout, from now: DisplayLayout, _ displays: [String: DisplayInfo]) async {
        Self.log.notice("Restoring the arrangement of \(saved.spots.count) displays")
        // Sizes first, since the places depend on them.
        for (uuid, spot) in saved.spots where now.spots[uuid]?.hasSameMode(as: spot) == false {
            guard let display = displays[uuid] else { continue }
            let modes = display.availableModes.filter { $0.width == spot.width && $0.height == spot.height && $0.isHiDPI == spot.isHiDPI }
            guard let mode = modes.first(where: { ResolutionService.refreshMatches($0.refreshRate, spot.refreshRate) }) ?? modes.first,
                  await ResolutionService.shared.setDisplayMode(mode, for: display.displayID) else {
                // Places for other sizes would overlap: leave what macOS chose.
                Self.log.error("A saved resolution is not available; the arrangement stays")
                return
            }
            display.currentDisplayMode = mode
        }
        let origins = saved.spots.compactMap { uuid, spot in displays[uuid].map { (id: $0.displayID, x: spot.x, y: spot.y) } }
        let isDone = await ArrangementService.shared.restore(origins)
        if !isDone { Self.log.error("macOS refused the saved arrangement") }
        // The change this makes must not count as the user's, even where macOS moved it a little.
        pending?.cancel()
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        pending?.cancel()
    }
}
