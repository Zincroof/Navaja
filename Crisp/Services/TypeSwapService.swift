import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

/// Tracks recently focused text-input spaces in RAM only (never reads typed text)
/// and cycles directly back into them with a single hotkey.
@MainActor
final class TypeSwapService: ObservableObject {
    static let shared = TypeSwapService()

    private static let enabledKey = "typeSwap.enabled"
    private static let configKey = "typeSwap.config"

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                start()
            } else {
                stop()
            }
        }
    }

    @Published var config: TypeSwapCore.Config {
        didSet {
            saveConfig()
            if isEnabled {
                reregisterHotkey()
            }
        }
    }

    @Published private(set) var hasAccessibility: Bool = AXIsProcessTrusted()
    @Published private(set) var slots: [TypeSwapCore.InputSlot] = []
    @Published private(set) var statusMessage: String?

    private var tracker = TypeSwapCore.MRUTracker()
    private var elementCache: [String: (window: AXUIElement?, input: AXUIElement?)] = [:]

    private var workspaceObservers: [NSObjectProtocol] = []
    private var axObserver: AXObserver?
    private var observedPID: pid_t = 0

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: OSType(0x5459_5053), id: 1) // "TYPS"

    private var cycleSnapshot: [TypeSwapCore.InputSlot] = []
    private var cycleIndex: Int?
    private var hudDismissTimer: Timer?
    private var hudPanel: NSPanel?

    private init() {
        let savedEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        if let data = UserDefaults.standard.data(forKey: Self.configKey),
           let decoded = try? JSONDecoder().decode(TypeSwapCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = TypeSwapCore.Config()
        }
        self.isEnabled = savedEnabled
        if savedEnabled {
            start()
        }
    }

    /// The one in use, recorded or picked from the list.
    var shortcut: KeyboardShortcut {
        KeyboardShortcut(keyCode: config.activeKeyCode, carbonModifiers: config.activeCarbonModifiers,
                         keyLabel: config.customKeyLabel ?? String(config.activeShortcutTitle.drop { "⌃⌥⇧⌘ +".contains($0) }))
    }

    /// nil goes back to the one picked from the list.
    func setCustomShortcut(_ new: KeyboardShortcut?) {
        var config = config
        config.customKeyCode = new?.keyCode
        config.customCarbonModifiers = new?.carbonModifiers
        config.customKeyLabel = new?.keyLabel
        config.customKeyDisplay = new?.display
        self.config = config
    }

    func refreshAccessibility() {
        let trusted = AXIsProcessTrusted()
        let wasTrusted = hasAccessibility
        hasAccessibility = trusted
        if trusted && !wasTrusted && isEnabled && hotKeyRef == nil {
            start()
        }
    }

    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refreshAccessibility()
        }
    }

    func startIfEnabled() {
        if isEnabled {
            start()
        }
    }

    func start() {
        refreshAccessibility()
        guard hasAccessibility else {
            statusMessage = String(localized: "Allow Accessibility in System Settings to use this.")
            return
        }
        statusMessage = nil
        installObservers()
        reregisterHotkey()
        captureFrontmostInputIfEditable()
    }

    func stop() {
        hudDismissTimer?.invalidate()
        hudDismissTimer = nil
        hideHUD()
        cycleSnapshot = []
        cycleIndex = nil

        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        detachAXObserver()
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        elementCache.removeAll()
        tracker.clear()
        slots = []
    }

    func clearHistory() {
        tracker.clear()
        elementCache.removeAll()
        cycleSnapshot = []
        cycleIndex = nil
        slots = []
        hideHUD()
    }

    func jump(to slot: TypeSwapCore.InputSlot) {
        activate(slot)
        hideHUD()
    }

    func triggerCycle() {
        guard isEnabled else { return }
        refreshAccessibility()
        guard hasAccessibility else {
            statusMessage = String(localized: "Accessibility permission required.")
            return
        }

        // Capture current focus before cycling so it lands at index 0.
        if cycleSnapshot.isEmpty {
            captureFrontmostInputIfEditable()
            pruneDeadPIDs()
            cycleSnapshot = tracker.available(includeTerminals: config.includeTerminals, maxSlots: config.clampedMaxSlots)
            cycleIndex = nil
        }

        guard !cycleSnapshot.isEmpty else {
            NSSound.beep()
            statusMessage = String(localized: "No text boxes yet. Click in one first.")
            return
        }

        guard let nextIdx = TypeSwapCore.nextCycleIndex(currentIndex: cycleIndex, count: cycleSnapshot.count) else {
            return
        }
        cycleIndex = nextIdx
        let target = cycleSnapshot[nextIdx]
        activate(target)

        if config.showHUD {
            showHUD(items: cycleSnapshot, selectedIndex: nextIdx)
        }
        scheduleCycleCommit()
    }

    // MARK: - Private: Hotkey

    private func reregisterHotkey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            config.activeKeyCode,
            config.activeCarbonModifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRef = ref
            statusMessage = nil
        } else {
            if let handlerRef {
                RemoveEventHandler(handlerRef)
                self.handlerRef = nil
            }
            statusMessage = String(localized: "Another app already uses \(config.activeShortcutTitle).")
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var hkID = EventHotKeyID()
            GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if hkID.signature == OSType(0x5459_5053) {
                Task { @MainActor in
                    TypeSwapService.shared.triggerCycle()
                }
            }
            return noErr
        }, 1, &spec, nil, &handlerRef)
        if status != noErr {
            statusMessage = String(localized: "Could not set the shortcut. Try again.")
        }
    }

    // MARK: - Private: Observers

    private func installObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter

        let activateObs = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.followFrontmostApp()
                self.captureFrontmostInputIfEditable()
            }
        }
        let terminateObs = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated {
                self?.removePID(pid)
            }
        }
        workspaceObservers = [activateObs, terminateObs]
        followFrontmostApp()
    }

    private func followFrontmostApp() {
        guard let app = NSWorkspace.shared.frontmostApplication, hasAccessibility else {
            detachAXObserver()
            return
        }
        let pid = app.processIdentifier
        guard pid != observedPID || axObserver == nil else { return }
        detachAXObserver()

        var created: AXObserver?
        let err = AXObserverCreate(pid, { _, _, _, _ in
            Task { @MainActor in
                TypeSwapService.shared.captureFrontmostInputIfEditable()
            }
        }, &created)
        guard err == .success, let observer = created else { return }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        let addErr = AXObserverAddNotification(observer, appElement, kAXFocusedUIElementChangedNotification as CFString, nil)
        guard addErr == .success || addErr == .notificationAlreadyRegistered else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        axObserver = observer
        observedPID = pid
    }

    private func detachAXObserver() {
        if let axObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(axObserver), .commonModes)
        }
        axObserver = nil
        observedPID = 0
    }

    // MARK: - Private: AX Tracking & Focus Restore

    private func captureFrontmostInputIfEditable() {
        guard isEnabled, hasAccessibility,
              let app = NSWorkspace.shared.frontmostApplication else { return }
        let pid = app.processIdentifier
        // Never track Navaja itself as a TypeSwap target.
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }

        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.25)

        let bundleID = app.bundleIdentifier ?? ""
        let isTerminal = TypeSwapCore.isTerminalBundleID(bundleID)

        var focusedRef: CFTypeRef?
        let hasFocused = AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success
        let focusedEl: AXUIElement? = (hasFocused && focusedRef != nil && CFGetTypeID(focusedRef!) == AXUIElementGetTypeID())
            ? (focusedRef as! AXUIElement)
            : nil

        let shouldTrack: Bool
        let role: String
        if isTerminal {
            shouldTrack = true
            role = "Terminal"
        } else if let focusedEl {
            role = Self.stringAttr(focusedEl, kAXRoleAttribute) ?? ""
            let subrole = Self.stringAttr(focusedEl, kAXSubroleAttribute)
            let editable = Self.boolAttr(focusedEl, "AXEditable") ?? false
            shouldTrack = TypeSwapCore.isTextInputRole(role, subrole: subrole, editable: editable)
        } else {
            shouldTrack = false
            role = ""
        }

        guard shouldTrack else { return }

        var winRef: CFTypeRef?
        let winEl: AXUIElement?
        if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
           let w = winRef, CFGetTypeID(w) == AXUIElementGetTypeID() {
            winEl = (w as! AXUIElement)
        } else if AXUIElementCopyAttributeValue(appEl, kAXMainWindowAttribute as CFString, &winRef) == .success,
                  let w = winRef, CFGetTypeID(w) == AXUIElementGetTypeID() {
            winEl = (w as! AXUIElement)
        } else {
            winEl = nil
        }

        let windowID = winEl.flatMap { AXWindow(element: $0).id }
        let windowTitle = winEl.flatMap { Self.stringAttr($0, kAXTitleAttribute) } ?? ""
        let appName = app.localizedName ?? bundleID
        let id = TypeSwapCore.InputSlot.makeID(pid: pid, windowID: windowID, windowTitle: windowTitle)

        let slot = TypeSwapCore.InputSlot(
            id: id,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            windowTitle: windowTitle,
            windowID: windowID,
            role: role,
            isTerminal: isTerminal,
            lastFocusedAt: Date()
        )
        tracker.record(slot, maxSlots: config.clampedMaxSlots)
        elementCache[id] = (window: winEl, input: focusedEl)
        pruneElementCache()
        syncPublishedSlots()
    }

    private func activate(_ slot: TypeSwapCore.InputSlot) {
        guard let app = NSRunningApplication(processIdentifier: slot.pid) else {
            tracker.remove(id: slot.id)
            elementCache.removeValue(forKey: slot.id)
            syncPublishedSlots()
            return
        }
        app.activate(options: [])

        if let cached = elementCache[slot.id] {
            if let winEl = cached.window {
                AXUIElementSetMessagingTimeout(winEl, 0.25)
                AXUIElementPerformAction(winEl, kAXRaiseAction as CFString)
            }
            if let inputEl = cached.input {
                AXUIElementSetMessagingTimeout(inputEl, 0.25)
                AXUIElementSetAttributeValue(inputEl, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            }
        }
    }

    private func removePID(_ pid: Int32) {
        let removedIDs = tracker.slots.filter { $0.pid == pid }.map(\.id)
        tracker.remove(pid: pid)
        for id in removedIDs { elementCache.removeValue(forKey: id) }
        syncPublishedSlots()
    }

    private func pruneDeadPIDs() {
        let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        let deadIDs = tracker.slots.filter { !running.contains($0.pid) }.map(\.id)
        tracker.prune(runningPIDs: running)
        for id in deadIDs { elementCache.removeValue(forKey: id) }
        syncPublishedSlots()
    }

    private func pruneElementCache() {
        let liveIDs = Set(tracker.slots.map(\.id))
        elementCache = elementCache.filter { liveIDs.contains($0.key) }
    }

    private func syncPublishedSlots() {
        slots = tracker.available(includeTerminals: config.includeTerminals, maxSlots: config.clampedMaxSlots)
    }

    private func scheduleCycleCommit() {
        hudDismissTimer?.invalidate()
        hudDismissTimer = Timer.scheduledTimer(withTimeInterval: config.cycleWindowSeconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let idx = self.cycleIndex, idx < self.cycleSnapshot.count {
                    var selected = self.cycleSnapshot[idx]
                    selected.lastFocusedAt = Date()
                    self.tracker.record(selected, maxSlots: self.config.clampedMaxSlots)
                    self.syncPublishedSlots()
                }
                self.cycleSnapshot = []
                self.cycleIndex = nil
                self.hideHUD()
            }
        }
    }

    // MARK: - Private: Floating HUD

    private func showHUD(items: [TypeSwapCore.InputSlot], selectedIndex: Int) {
        let hudView = TypeSwapHUDView(items: items, selectedIndex: selectedIndex)
        let hosting = NSHostingView(rootView: hudView)
        let width: CGFloat = 340
        let height = CGFloat(min(items.count, 8) * 34 + 34)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)

        let panel: NSPanel
        if let existing = hudPanel {
            panel = existing
            panel.contentView = hosting
        } else {
            panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            panel.contentView = hosting
            hudPanel = panel
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let f = screen.visibleFrame
            panel.setFrame(
                NSRect(x: f.midX - width / 2, y: f.midY - height / 2, width: width, height: height),
                display: true
            )
        }
        panel.orderFrontRegardless()
    }

    private func hideHUD() {
        hudPanel?.orderOut(nil)
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }
    }

    private static func stringAttr(_ element: AXUIElement, _ name: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func boolAttr(_ element: AXUIElement, _ name: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? Bool
    }
}

private struct TypeSwapHUDView: View {
    let items: [TypeSwapCore.InputSlot]
    let selectedIndex: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "arrow.left.arrow.right.square.fill")
                    .foregroundStyle(.white.opacity(0.9))
                Text("TypeSwap")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("release to focus")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 2)

            ForEach(Array(items.prefix(8).enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 8) {
                    Image(systemName: item.isTerminal ? "terminal" : "text.cursor")
                        .font(.caption)
                        .foregroundStyle(index == selectedIndex ? .white : .white.opacity(0.65))
                        .frame(width: 16)
                    Text(TypeSwapCore.displayLabel(for: item))
                        .font(.system(size: 12, weight: index == selectedIndex ? .semibold : .regular))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(index == selectedIndex ? Color.accentColor.opacity(0.85) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 6)
            }
        }
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}
