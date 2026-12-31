import AppKit
import ApplicationServices
import CoreGraphics
import CoreHaptics
import Foundation
import GameController
import os
import SwiftUI

/// Strictly opt-in Gamer Pack & Controller Tools service.
/// Zero background work (no controller observers, event taps, or overlays) when disabled.
@MainActor
final class GamerPackService: ObservableObject {
    static let shared = GamerPackService()

    private static let storageKey = "navaja.gamerPack.config"

    struct ConnectedController: Identifiable, Equatable {
        let id: String
        let name: String
        let vendor: String
        let batteryLevel: Float?
        let isCharging: Bool
        let hasLightbar: Bool
        let hasHaptics: Bool
        let isDualSense: Bool
    }

    struct ScannedCache: Identifiable, Equatable {
        var id: String { path }
        let name: String
        let path: String
        let bytes: Int64
    }

    @Published var config: GamerPackCore.Config {
        didSet {
            saveConfig()
            applyConfig()
        }
    }
    @Published private(set) var controllers: [ConnectedController] = []
    @Published private(set) var scannedCaches: [ScannedCache] = []
    @Published private(set) var isScanningCaches: Bool = false
    @Published private(set) var lastStatus: String?

    private var controllerObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
    private var accessObserver: NSObjectProtocol?
    private var batteryTask: Task<Void, Never>?
    /// Lightbar colors from before, put back when this is turned off.
    private var originalLights: [ObjectIdentifier: GCColor] = [:]
    private var whisperedControllers: Set<String> = []
    private var crosshairWindow: NSWindow?
    private var exitGuardTap: CFMachPort?
    private var exitGuardSource: CFRunLoopSource?
    private var lastToastTime: Date = .distantPast
    private var hapticEngine: CHHapticEngine?
    private var hapticStopTask: Task<Void, Never>?
    private nonisolated static let exitGuardConfigLock = OSAllocatedUnfairLock(initialState: GamerPackCore.ExitGuardConfig())

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(GamerPackCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = GamerPackCore.Config()
        }
    }

    func startIfEnabled() {
        guard config.isEnabled else { return }
        applyConfig()
    }

    func stopOnQuit() {
        guard config.isEnabled else { return }
        teardownAll()
    }

    // MARK: - Lifecycle & Configuration

    private func applyConfig() {
        let nextGuard = config.isEnabled ? config.exitGuard : GamerPackCore.ExitGuardConfig()
        Self.exitGuardConfigLock.withLock { $0 = nextGuard }
        guard config.isEnabled else {
            teardownAll()
            return
        }
        installControllerObserversIfNeeded()
        installSystemObserversIfNeeded()
        startBatteryWatchIfNeeded()
        refreshControllers()
        updateCrosshairWindow()
        updateExitGuardTap()
    }

    private func teardownAll() {
        Self.exitGuardConfigLock.withLock { $0 = GamerPackCore.ExitGuardConfig() }
        GCController.shouldMonitorBackgroundEvents = false
        for gc in GCController.controllers() {
            if let pad = gc.extendedGamepad {
                clearHandlers(on: pad)
            }
        }
        removeControllerObservers()
        removeSystemObservers()
        batteryTask?.cancel()
        batteryTask = nil
        resetDualSenseTriggers()
        for gc in GCController.controllers() {
            if let color = originalLights[ObjectIdentifier(gc)] { gc.light?.color = color }
        }
        originalLights = [:]
        controllers = []
        whisperedControllers = []
        stopHapticEngine()
        closeCrosshairWindow()
        removeExitGuardTap()
    }

    private func stopHapticEngine() {
        hapticStopTask?.cancel()
        hapticStopTask = nil
        hapticEngine?.stop(completionHandler: nil)
        hapticEngine = nil
    }

    // MARK: - Controllers (GameController + CoreHaptics)

    private func installControllerObserversIfNeeded() {
        guard controllerObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let connect = center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshControllers() }
        }
        let disconnect = center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshControllers() }
        }
        controllerObservers = [connect, disconnect]
    }

    private func removeControllerObservers() {
        controllerObservers.forEach { NotificationCenter.default.removeObserver($0) }
        controllerObservers.removeAll()
    }

    /// GameController posts nothing when a battery drains, so look once a minute.
    private func startBatteryWatchIfNeeded() {
        guard batteryTask == nil else { return }
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled, let self else { return }
                if !self.controllers.isEmpty { self.refreshControllers() }
            }
        }
    }

    /// The crosshair follows screen changes; the exit guard starts when Accessibility is allowed later.
    private func installSystemObserversIfNeeded() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateCrosshairWindow() }
        }
        accessObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            // The new answer is not there yet when the notification arrives.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self?.updateExitGuardTap()
            }
        }
    }

    private func removeSystemObservers() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let accessObserver { DistributedNotificationCenter.default().removeObserver(accessObserver) }
        screenObserver = nil
        accessObserver = nil
    }

    func refreshControllers() {
        guard config.isEnabled else {
            GCController.shouldMonitorBackgroundEvents = false
            controllers = []
            return
        }
        GCController.shouldMonitorBackgroundEvents = config.couchMediaMode || config.remaps.values.contains { $0 != .none }
        let live = GCController.controllers()
        if live.isEmpty {
            stopHapticEngine()
        }
        var list: [ConnectedController] = []
        var liveIDs = Set<String>()

        for gc in live {
            let vendor = gc.vendorName ?? "Controller"
            let id = String(UInt(bitPattern: ObjectIdentifier(gc)))
            liveIDs.insert(id)
            let batteryLevel: Float? = gc.battery.map { $0.batteryLevel >= 0 ? $0.batteryLevel : nil } ?? nil
            let isCharging = gc.battery?.batteryState == .charging
            let isDualSense = gc.extendedGamepad is GCDualSenseGamepad

            list.append(ConnectedController(
                id: id,
                name: gc.productCategory,
                vendor: vendor,
                batteryLevel: batteryLevel,
                isCharging: isCharging,
                hasLightbar: gc.light != nil,
                hasHaptics: gc.haptics != nil,
                isDualSense: isDualSense
            ))

            applyLightbar(to: gc, batteryLevel: batteryLevel)
            applyTriggers(to: gc)
            attachInputHandlers(to: gc)

            if config.lowBatteryWhisper,
               let level = batteryLevel,
               !isCharging,
               level < 0.15,
               !whisperedControllers.contains(id) {
                whisperedControllers.insert(id)
                let pct = Int((level * 100).rounded())
                QuickToast.show(String(localized: "\(vendor) battery low (\(pct)%)"), symbol: "gamecontroller.fill")
            }
        }
        whisperedControllers = whisperedControllers.intersection(liveIDs)
        controllers = list
    }

    private func applyLightbar(to controller: GCController, batteryLevel: Float?) {
        guard let light = controller.light else { return }
        let id = ObjectIdentifier(controller)
        if originalLights[id] == nil { originalLights[id] = light.color }
        let rgb: GamerPackCore.RGBColor
        switch config.lightbarMode {
        case .off:
            rgb = .off
        case .customColor:
            rgb = config.lightbarColor
        case .batteryLevel:
            rgb = GamerPackCore.batteryColor(level: batteryLevel ?? 1.0)
        }
        light.color = GCColor(red: Float(rgb.r), green: Float(rgb.g), blue: Float(rgb.b))
    }

    private func applyTriggers(to controller: GCController) {
        guard let ds = controller.extendedGamepad as? GCDualSenseGamepad else { return }
        switch config.triggerPreset {
        case .off:
            ds.leftTrigger.setModeOff()
            ds.rightTrigger.setModeOff()
        case .softClick:
            ds.leftTrigger.setModeFeedbackWithStartPosition(0.35, resistiveStrength: 0.35)
            ds.rightTrigger.setModeFeedbackWithStartPosition(0.35, resistiveStrength: 0.35)
        case .weaponResist:
            ds.leftTrigger.setModeFeedbackWithStartPosition(0.25, resistiveStrength: 0.55)
            ds.rightTrigger.setModeWeaponWithStartPosition(0.30, endPosition: 0.72, resistiveStrength: 0.80)
        case .racingPedal:
            ds.leftTrigger.setModeSlopeFeedback(startPosition: 0.15, endPosition: 0.90, startStrength: 0.25, endStrength: 0.85)
            ds.rightTrigger.setModeSlopeFeedback(startPosition: 0.10, endPosition: 0.95, startStrength: 0.15, endStrength: 0.70)
        }
    }

    private func resetDualSenseTriggers() {
        for gc in GCController.controllers() {
            if let ds = gc.extendedGamepad as? GCDualSenseGamepad {
                ds.leftTrigger.setModeOff()
                ds.rightTrigger.setModeOff()
            }
        }
    }

    func testHaptics() {
        guard config.isEnabled else { return }
        guard let gc = GCController.controllers().first,
              let haptics = gc.haptics else {
            lastStatus = String(localized: "No haptic-capable controller connected.")
            return
        }
        stopHapticEngine()
        guard let engine = haptics.createEngine(withLocality: .default) else {
            lastStatus = String(localized: "Could not start controller haptics.")
            return
        }
        hapticEngine = engine
        do {
            try engine.start()
            let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(min(max(config.rumbleIntensity, 0.05), 1.0)))
            let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [intensity, sharpness], relativeTime: 0, duration: 0.28)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            hapticStopTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.stopHapticEngine()
            }
            lastStatus = String(localized: "Sent haptic test pulse to \(gc.vendorName ?? "controller").")
        } catch {
            stopHapticEngine()
            lastStatus = String(localized: "Haptic test failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Couch Media Mode & Remaps

    private func attachInputHandlers(to controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        let couch = config.couchMediaMode
        let remaps = config.remaps
        let active = couch || remaps.values.contains { $0 != .none }
        guard active else {
            clearHandlers(on: pad)
            return
        }

        func bind(_ button: GCControllerButtonInput, _ key: GamerPackCore.ControllerButton, couchAction: GamerPackCore.RemapAction? = nil) {
            let chosen = remaps[key] ?? .none
            let action = chosen != .none ? chosen : (couch ? (couchAction ?? .none) : .none)
            guard action != .none else {
                button.pressedChangedHandler = nil
                return
            }
            button.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    self?.performRemapAction(action)
                }
            }
        }

        bind(pad.buttonA, .a, couchAction: .playPause)
        bind(pad.buttonB, .b)
        bind(pad.buttonX, .x)
        bind(pad.buttonY, .y)
        bind(pad.leftShoulder, .l1, couchAction: .volumeDown)
        bind(pad.rightShoulder, .r1, couchAction: .volumeUp)
        bind(pad.dpad.up, .dpadUp, couchAction: .volumeUp)
        bind(pad.dpad.down, .dpadDown, couchAction: .volumeDown)
        bind(pad.dpad.left, .dpadLeft)
        bind(pad.dpad.right, .dpadRight)
    }

    private func clearHandlers(on pad: GCExtendedGamepad) {
        pad.buttonA.pressedChangedHandler = nil
        pad.buttonB.pressedChangedHandler = nil
        pad.buttonX.pressedChangedHandler = nil
        pad.buttonY.pressedChangedHandler = nil
        pad.leftShoulder.pressedChangedHandler = nil
        pad.rightShoulder.pressedChangedHandler = nil
        pad.dpad.up.pressedChangedHandler = nil
        pad.dpad.down.pressedChangedHandler = nil
        pad.dpad.left.pressedChangedHandler = nil
        pad.dpad.right.pressedChangedHandler = nil
    }

    private func performRemapAction(_ action: GamerPackCore.RemapAction) {
        switch action {
        case .none:
            return
        case .playPause:
            NowPlayingService.shared.toggle()
        case .volumeUp:
            Self.postAuxKey(0) // NX_KEYTYPE_SOUND_UP
        case .volumeDown:
            Self.postAuxKey(1) // NX_KEYTYPE_SOUND_DOWN
        case .space:
            Self.postKey(49)
        case .enter:
            Self.postKey(36)
        case .escape:
            Self.postKey(53)
        case .leftClick:
            Self.postMouseClick(right: false)
        case .rightClick:
            Self.postMouseClick(right: true)
        }
    }

    private static func postKey(_ keyCode: CGKeyCode) {
        guard AXIsProcessTrusted(),
              let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else { return }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private static func postMouseClick(right: Bool) {
        guard AXIsProcessTrusted(),
              let src = CGEventSource(stateID: .hidSystemState) else { return }
        let loc = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first else { return }
        let cgPoint = CGPoint(x: loc.x, y: screen.frame.maxY - loc.y)
        let downType: CGEventType = right ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = right ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = right ? .right : .left
        CGEvent(mouseEventSource: src, mouseType: downType, mouseCursorPosition: cgPoint, mouseButton: button)?.post(tap: .cghidEventTap)
        CGEvent(mouseEventSource: src, mouseType: upType, mouseCursorPosition: cgPoint, mouseButton: button)?.post(tap: .cghidEventTap)
    }

    private static func postAuxKey(_ key: Int32) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((key << 16) | (down ? 0xa00 : 0xb00))
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) {
                ev.cgEvent?.post(tap: .cghidEventTap)
            }
        }
    }

    // MARK: - Click-Through Crosshair Overlay

    private func updateCrosshairWindow() {
        guard config.isEnabled && config.crosshair.isEnabled else {
            closeCrosshairWindow()
            return
        }
        let cfg = config.crosshair
        let side = max(60, cfg.size * 2 + 24)
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.frame else { return }
        let rect = NSRect(
            x: frame.midX - side / 2,
            y: frame.midY - side / 2,
            width: side,
            height: side
        )

        let window: NSWindow
        if let existing = crosshairWindow {
            window = existing
            window.setFrame(rect, display: true)
        } else {
            let panel = NSPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            crosshairWindow = panel
            window = panel
        }
        window.contentView = NSHostingView(rootView: CrosshairCanvasView(config: cfg))
        window.orderFrontRegardless()
    }

    private func closeCrosshairWindow() {
        crosshairWindow?.orderOut(nil)
        crosshairWindow = nil
    }

    // MARK: - Accidental Exit Guard

    private func updateExitGuardTap() {
        let wantsTap = config.isEnabled && config.exitGuard.isEnabled && AXIsProcessTrusted()
        guard wantsTap else {
            removeExitGuardTap()
            return
        }
        guard exitGuardTap == nil else { return }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated {
                    if let tap = GamerPackService.shared.exitGuardTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == .keyDown else { return Unmanaged.passUnretained(event) }
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            let guardCfg = GamerPackService.exitGuardConfigLock.withLock { $0 }
            // Fast-path skip non-matching keys without touching MainActor or Accessibility.
            guard GamerPackCore.shouldBlockShortcut(
                keyCode: keyCode,
                hasCommand: flags.contains(.maskCommand),
                hasOption: flags.contains(.maskAlternate),
                hasControl: flags.contains(.maskControl),
                isFullscreen: true,
                config: guardCfg
            ) else {
                return Unmanaged.passUnretained(event)
            }
            let shouldBlock = MainActor.assumeIsolated { () -> Bool in
                let service = GamerPackService.shared
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier {
                    return false
                }
                let isFS = service.isFrontmostWindowFullscreen()
                let block = GamerPackCore.shouldBlockShortcut(
                    keyCode: keyCode,
                    hasCommand: flags.contains(.maskCommand),
                    hasOption: flags.contains(.maskAlternate),
                    hasControl: flags.contains(.maskControl),
                    isFullscreen: isFS,
                    config: service.config.exitGuard
                )
                if block {
                    service.noteExitGuardBlock(keyCode: keyCode)
                }
                return block
            }
            return shouldBlock ? nil : Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: nil
        ) else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        exitGuardTap = tap
        exitGuardSource = source
    }

    private func removeExitGuardTap() {
        if let tap = exitGuardTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = exitGuardSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        exitGuardTap = nil
        exitGuardSource = nil
    }

    private func isFrontmostWindowFullscreen() -> Bool {
        if let win = AXWindow.focused, win.isFullScreen {
            return true
        }
        return false
    }

    private func noteExitGuardBlock(keyCode: UInt16) {
        guard Date.now.timeIntervalSince(lastToastTime) > 1.5 else { return }
        lastToastTime = .now
        let label: String
        switch keyCode {
        case GamerPackCore.keyCodeQ: label = "⌘Q"
        case GamerPackCore.keyCodeH: label = "⌘H"
        case GamerPackCore.keyCodeTab: label = "⌘Tab"
        default: label = "Shortcut"
        }
        QuickToast.show(String(localized: "Exit Guard blocked \(label)"), symbol: "shield.lefthalf.filled")
    }

    // MARK: - Game Cache Scanner & Cleaner

    func scanGameCaches() {
        guard !isScanningCaches else { return }
        isScanningCaches = true
        let home = NSHomeDirectory()
        let locations = GamerPackCore.knownGameCachePaths(homePath: home)

        Task.detached(priority: .utility) {
            var found: [ScannedCache] = []
            let fm = FileManager.default
            for loc in locations where fm.fileExists(atPath: loc.path) {
                let bytes = Self.directorySize(atPath: loc.path)
                if bytes > 0 {
                    found.append(ScannedCache(name: loc.name, path: loc.path, bytes: bytes))
                }
            }
            let result = found
            await MainActor.run {
                self.scannedCaches = result
                self.isScanningCaches = false
                if result.isEmpty {
                    self.lastStatus = String(localized: "No Steam, Epic, or CrossOver shader caches found.")
                } else {
                    let total = ByteCountFormatter.string(fromByteCount: result.reduce(0) { $0 + $1.bytes }, countStyle: .file)
                    self.lastStatus = String(localized: "Found \(result.count) game cache folder(s) totaling \(total).")
                }
            }
        }
    }

    func trashGameCache(_ cache: ScannedCache) {
        let home = NSHomeDirectory()
        let allowedPaths = Set(GamerPackCore.knownGameCachePaths(homePath: home).map(\.path))
        guard allowedPaths.contains(cache.path) else {
            lastStatus = String(localized: "Skipped unrecognized cache path.")
            return
        }
        let url = URL(fileURLWithPath: cache.path)
        let libraryRoot = URL(fileURLWithPath: home).appendingPathComponent("Library").resolvingSymlinksInPath().path + "/"
        if let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
            lastStatus = String(localized: "Skipped symlink at \(cache.name) for safety.")
            return
        }
        let resolved = url.resolvingSymlinksInPath().path
        guard resolved.hasPrefix(libraryRoot) else {
            lastStatus = String(localized: "Skipped cache outside ~/Library for safety.")
            return
        }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            scannedCaches.removeAll { $0.path == cache.path }
            lastStatus = String(localized: "Moved \(cache.name) to Trash.")
        } catch {
            lastStatus = String(localized: "Could not move \(cache.name): \(error.localizedDescription)")
        }
    }

    private nonisolated static func directorySize(atPath path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

/// Click-through crosshair rendering view used both in the live overlay and the Settings preview.
struct CrosshairCanvasView: View {
    let config: GamerPackCore.CrosshairConfig

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let color = Color(red: config.color.r, green: config.color.g, blue: config.color.b)
                .opacity(config.opacity)
            let t = CGFloat(config.thickness)
            let s = CGFloat(config.size)
            let g = CGFloat(config.gap)

            switch config.style {
            case .dot:
                let r = max(2, t * 1.6)
                ctx.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), with: .color(color))
            case .cross:
                let arm = max(3, s / 2 - g)
                let rects = [
                    CGRect(x: center.x - t / 2, y: center.y - g - arm, width: t, height: arm),
                    CGRect(x: center.x - t / 2, y: center.y + g, width: t, height: arm),
                    CGRect(x: center.x - g - arm, y: center.y - t / 2, width: arm, height: t),
                    CGRect(x: center.x + g, y: center.y - t / 2, width: arm, height: t)
                ]
                for r in rects { ctx.fill(Path(r), with: .color(color)) }
            case .circleDot:
                let radius = s / 2
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: s, height: s)),
                    with: .color(color),
                    lineWidth: t
                )
                let dotR = max(1.5, t)
                ctx.fill(Path(ellipseIn: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(color))
            case .chevron:
                var path = Path()
                path.move(to: CGPoint(x: center.x - s / 2, y: center.y + s / 3))
                path.addLine(to: CGPoint(x: center.x, y: center.y - s / 4))
                path.addLine(to: CGPoint(x: center.x + s / 2, y: center.y + s / 3))
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: t, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
