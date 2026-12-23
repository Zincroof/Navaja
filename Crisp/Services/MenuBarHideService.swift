import AppKit
import ApplicationServices
import IOKit.ps
import os.log

/// Asks macOS 27 to leave chosen icons out of the menu bar.
///
/// The menu bar's own "only these items" mode does it, so nothing covers or moves icons, and
/// macOS ends it by itself when this app quits. The calls are private and follow MenuBarHider
/// (MIT, see ACKNOWLEDGMENTS.md); if one is missing the feature is not offered.
@MainActor
private final class MenuBarRestriction {
    @objc private protocol Assertion {
        @objc(activateWithConfiguration:completionHandler:)
        func activate(with configuration: AnyObject, completionHandler: @escaping @Sendable (NSError?) -> Void)
        func invalidate()
    }

    private static let makeSelector = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    private let classes: (assertion: NSObject.Type, configuration: NSObject.Type)?
    private var active: Assertion?
    private var pending: Assertion?

    init() {
        guard dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW) != nil,
              let assertion = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type,
              let configuration = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
              assertion.instancesRespond(to: #selector(Assertion.activate(with:completionHandler:))),
              assertion.instancesRespond(to: #selector(Assertion.invalidate)),
              configuration.instancesRespond(to: Self.makeSelector) else {
            classes = nil
            return
        }
        classes = (assertion, configuration)
    }

    var isAvailable: Bool { classes != nil }

    func allow(system: [NSNumber], apps: [String], failed: @escaping @MainActor () -> Void) {
        guard let classes,
              let blank = (classes.configuration as AnyObject).perform(NSSelectorFromString("alloc"))?.takeUnretainedValue(),
              let configuration = blank.perform(Self.makeSelector, with: system as NSArray, with: apps as NSArray)?.takeRetainedValue()
        else { return failed() }
        pending?.invalidate()
        let assertion = unsafeBitCast(classes.assertion.init(), to: Assertion.self)
        pending = assertion
        let request = ObjectIdentifier(assertion)
        assertion.activate(with: configuration) { [weak self] error in
            let isRefused = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let pending = self.pending, ObjectIdentifier(pending) == request else { return }
                    self.pending = nil
                    if isRefused {
                        pending.invalidate()
                        failed()
                    } else {
                        // The old one goes once the new one holds, so nothing flashes.
                        self.active?.invalidate()
                        self.active = pending
                    }
                }
            }
        }
    }

    func end() {
        pending?.invalidate()
        active?.invalidate()
        (pending, active) = (nil, nil)
    }
}

@MainActor
final class MenuBarHideService: ObservableObject {
    static let shared = MenuBarHideService()

    struct Icon: Identifiable, Equatable {
        /// A bundle identifier, or "system:" and the item's number.
        let id: String
        let name: String
        var path: String?
        var symbol: String?
    }

    /// The numbers macOS gives its own items. The clock and Control Center cannot be hidden.
    private static let systemIcons: [Icon] = [
        Icon(id: "system:0", name: String(localized: "Battery"), symbol: "battery.100percent"),
        Icon(id: "system:1", name: String(localized: "Bluetooth"), symbol: "dot.radiowaves.left.and.right"),
        Icon(id: "system:3", name: String(localized: "Display"), symbol: "display"),
        Icon(id: "system:4", name: String(localized: "Keyboard Brightness"), symbol: "keyboard"),
        Icon(id: "system:5", name: String(localized: "Sound"), symbol: "speaker.wave.2.fill"),
        Icon(id: "system:6", name: String(localized: "Wi-Fi"), symbol: "wifi"),
        Icon(id: "system:7", name: String(localized: "Screen Mirroring"), symbol: "rectangle.on.rectangle")
    ]
    private static let alwaysAllowed: Set<String> = ["com.apple.controlcenter", "com.apple.MenuBarAgent", "com.apple.systemuiserver"]

    private enum Keys {
        static let hidden = "crisp.menuBar.hiddenIcons"
        static let hover = "crisp.menuBar.showsHiddenOnHover"
        static let rules = "navaja.menuBar.rules"
    }

    /// Identifier to name, so that one whose app is closed can still be listed.
    @Published private(set) var hidden = UserDefaults.standard.dictionary(forKey: Keys.hidden) as? [String: String] ?? [:]
    @Published private(set) var icons: [Icon] = []
    @Published private(set) var wasRefused = false
    /// Hidden ones come back while the pointer is anywhere in the menu bar, not only at the clock.
    @Published var showsOnHover = UserDefaults.standard.object(forKey: Keys.hover) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showsOnHover, forKey: Keys.hover)
            pointerMoved()
        }
    }
    @Published var rules = UserDefaults.standard.data(forKey: Keys.rules).flatMap { try? JSONDecoder().decode(MenuBarRules.self, from: $0) } ?? MenuBarRules() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: Keys.rules)
            guard rules != oldValue, !monitors.isEmpty else { return }
            listenForRules()
            rulesChanged()
        }
    }
    /// With the shortcut, until it is pressed again.
    @Published private(set) var isShownByHand = false

    private lazy var restriction = MenuBarRestriction()
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var isLifted = false
    private var isPointerThere = false
    private var ruleShowsAll = false
    private var showsBattery = false
    private var ruleObservers: [(NotificationCenter, NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?
    private var pending: Task<Void, Never>?

    var isSupported: Bool { if #available(macOS 27, *) { restriction.isAvailable } else { false } }

    private init() {}

    func start() {
        guard !hidden.isEmpty, isSupported else { return }
        apply()
    }

    func stop() {
        pending?.cancel()
        listen(false)
        restriction.end()
    }

    func set(_ icon: Icon, hidden isHidden: Bool) {
        hidden[icon.id] = isHidden ? icon.name : nil
        UserDefaults.standard.set(hidden, forKey: Keys.hidden)
        wasRefused = false
        hidden.isEmpty ? stop() : apply()
    }

    private func apply() {
        listen(true)
        guard !isLifted else { return }
        let system = (0..<256).filter { hidden["system:\($0)"] == nil || ($0 == 0 && showsBattery) }.map { NSNumber(value: $0) }
        var apps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)).subtracting(hidden.keys)
        apps.formUnion(Self.alwaysAllowed)
        if let own = Bundle.main.bundleIdentifier { apps.insert(own) }
        restriction.allow(system: system, apps: apps.sorted()) { [weak self] in
            Logger(subsystem: "com.crisp.app", category: "menubar").error("macOS refused to hide menu bar icons")
            self?.wasRefused = true
        }
    }

    private func listen(_ on: Bool) {
        guard on == monitors.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        guard on else {
            monitors.forEach(NSEvent.removeMonitor)
            observers.forEach(center.removeObserver)
            (monitors, observers, isLifted, isPointerThere, isShownByHand) = ([], [], false, false, false)
            listenForRules(false)
            return
        }
        // The list says who may show, so it has to learn of every app that opens.
        observers = [center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applySoon() }
        }]
        let moved = { [weak self] (_: NSEvent) -> Void in MainActor.assumeIsolated { self?.pointerMoved() } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: moved) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { moved($0); return $0 }) { monitors.append(local) }
        listenForRules()
        rulesChanged()
    }

    // MARK: Rules

    /// Hears only what the rules in use need.
    private func listenForRules(_ on: Bool = true) {
        ruleObservers.forEach { $0.0.removeObserver($0.1) }
        ruleObservers = []
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        powerSource = nil
        guard on else { (ruleShowsAll, showsBattery) = (false, false); return }
        func observe(_ center: NotificationCenter, _ name: Notification.Name) {
            ruleObservers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rulesChanged() }
            }))
        }
        if rules.withExternalDisplay { observe(.default, NSApplication.didChangeScreenParametersNotification) }
        if !rules.apps.isEmpty { observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification) }
        if rules.batteryWhenLow {
            powerSource = IOPSNotificationCreateRunLoopSource({ _ in MainActor.assumeIsolated { MenuBarHideService.shared.rulesChanged() } }, nil)?.takeRetainedValue()
            if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        }
    }

    private func rulesChanged() {
        guard !monitors.isEmpty else { return }
        let hasExternal = rules.withExternalDisplay && NSScreen.screens.contains { CGDisplayIsBuiltin($0.displayID) == 0 }
        ruleShowsAll = rules.showsAll(hasExternalDisplay: hasExternal, front: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        let battery = rules.batteryWhenLow ? PowerReader.battery() : nil
        let shows = rules.showsBattery(percent: battery?.percent, isPluggedIn: battery?.isPluggedIn ?? false)
        if shows != showsBattery {
            showsBattery = shows
            applySoon()
        }
        lift()
    }

    func toggleByHand() {
        guard isSupported, !hidden.isEmpty else {
            QuickToast.show(String(localized: "No menu bar icons are hidden"), symbol: "menubar.rectangle")
            return
        }
        isShownByHand.toggle()
        lift()
    }

    private func applySoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled { self?.apply() }
        }
    }

    /// macOS closes Notification Center to everyone while icons are hidden, so they return
    /// whenever the pointer is at the clock.
    private func pointerMoved() {
        guard !hidden.isEmpty, !monitors.isEmpty else { return }
        let point = NSEvent.mouseLocation
        isPointerThere = NSScreen.screens.contains { screen in
            let height = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            guard screen.frame.insetBy(dx: 0, dy: -1).contains(point), point.y > screen.frame.maxY - height else { return false }
            return showsOnHover || point.x > screen.frame.maxX - 190
        }
        lift()
    }

    private func lift() {
        let lifts = isPointerThere || isShownByHand || ruleShowsAll
        guard lifts != isLifted else { return }
        isLifted = lifts
        pending?.cancel()
        if lifts {
            restriction.end()
        } else {
            // A moment later, so that passing along the edge does not make them flicker.
            pending = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 600_000_000)
                if !Task.isCancelled { self?.apply() }
            }
        }
    }

    /// Looks for icons, for the settings page. Needs Accessibility.
    func refresh() async {
        guard isSupported, AXIsProcessTrusted() else { return }
        let own = getpid()
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> (pid: pid_t, icon: Icon)? in
            guard app.processIdentifier != own, app.activationPolicy != .prohibited, let id = app.bundleIdentifier,
                  !Self.alwaysAllowed.contains(id) else { return nil }
            return (app.processIdentifier, Icon(id: id, name: app.localizedName ?? id, path: app.bundleURL?.path))
        }
        let pids = apps.map(\.pid)
        let having = await Task.detached { Set(pids.filter(Self.hasIcon)) }.value
        var found: [String: Icon] = [:]
        for app in apps where having.contains(app.pid) || hidden[app.icon.id] != nil { found[app.icon.id] = app.icon }
        for (id, name) in hidden where found[id] == nil && !id.hasPrefix("system:") { found[id] = Icon(id: id, name: name) }
        let list = found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } + Self.systemIcons
        if list != icons { icons = list }
    }

    private nonisolated static func hasIcon(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)  // one that hangs must not hold up the list
        var bar: CFTypeRef?, count: CFIndex = 0
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return false }
        return AXUIElementGetAttributeValueCount(bar as! AXUIElement, kAXChildrenAttribute as CFString, &count) == .success && count > 0
    }
}
