import AppKit
import IOKit.hid
import IOKit.hidsystem
import os.log

/// Pointer speed per mouse, and actions for the buttons past left and right.
///
/// The speed is a property macOS keeps for each mouse (how to set it: LinearMouse, MIT);
/// nothing runs while the mouse moves. The button tap exists only while a button has an
/// action, and hears no movement, scrolling, or left and right clicks.
@MainActor
final class MouseService: ObservableObject {
    static let shared = MouseService()

    struct Mouse: Identifiable, Equatable {
        let id: String  // vendor:product
        let name: String
    }

    @Published private(set) var mice: [Mouse] = []
    @Published private(set) var lastWriteFailed = false
    @Published private(set) var isTrusted = AXIsProcessTrusted()

    @Published private(set) var pointer: [String: MousePointerSettings] = load(Keys.pointer) ?? [:]
    @Published private(set) var actions: [MouseButton: MouseButtonAction] = load(Keys.actions) ?? [:]

    /// What one mouse does differently from `actions`.
    @Published private(set) var ownActions: [String: [MouseButton: MouseButtonAction]] = load(Keys.ownActions) ?? [:]
    /// Recorded keys and drags, by `extraKey`.
    @Published private(set) var extras: [String: MouseButtonExtra] = load(Keys.extras) ?? [:]
    /// Buttons past the usual three, once the user pressed them.
    @Published private(set) var moreButtons: [MouseButton] = load(Keys.moreButtons) ?? []
    @Published private(set) var names: [String: String] = load(Keys.names) ?? [:]
    /// By mouse; under `allMice` what the others use.
    @Published private(set) var scrolling: [String: ScrollSettings] = load(Keys.scrolling) ?? [:]
    static let allMice = MouseHome.all
    /// Apps with settings of their own, by bundle id.
    @Published private(set) var apps: [String] = UserDefaults.standard.stringArray(forKey: Keys.apps) ?? []

    /// False if a macOS update took the private call away; the settings then hide.
    var canSetSpeed: Bool { Self.createClient != nil }

    private enum Keys {
        static let pointer = "crisp.mouse.pointer"
        static let originals = "crisp.mouse.originals"
        static let actions = "crisp.mouse.buttons"
        static let ownActions = "crisp.mouse.ownButtons"
        static let extras = "navaja.mouse.buttonExtras"
        static let moreButtons = "navaja.mouse.moreButtons"
        static let names = "crisp.mouse.names"
        static let scrolling = "crisp.mouse.scrolling"
        static let apps = "navaja.mouse.apps"
    }

    /// What a mouse had before the app changed it. Saved first, so it survives a crash.
    private struct Original: Codable {
        var resolution: Double
        var linear: Int
    }

    private static let log = Logger(subsystem: "com.crisp.app", category: "mouse")
    private var originals: [String: Original] = load(Keys.originals) ?? [:]
    private var manager: IOHIDManager?
    private var refreshTask: Task<Void, Never>?
    private var tapRetryTask: Task<Void, Never>?
    /// Which mouse each event service belongs to, to tell whose event one is.
    private var senders: [UInt64: String] = [:]
    /// The button being held for a drag.
    private var drag: (button: Int, home: String, x: Double, y: Double, done: Bool)?
    /// The app in front when a button went down. Its release belongs there too, even if the press changed the app.
    private var pressedIn: [Int: String] = [:]
    /// The app found under the pointer, for the notches that follow at once.
    private var pointedAt: (app: String?, point: CGPoint, time: Double)?
    private nonisolated static let ownEvent: Int64 = 0x4E41_4D42
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    private init() {}

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    // MARK: - Lifecycle

    func start() {
        // Only tells when a mouse comes or goes: never opened, so it hears no input.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse
        ] as CFDictionary)
        let changed: IOHIDDeviceCallback = { _, _, _, _ in
            MainActor.assumeIsolated { MouseService.shared.refreshSoon() }
        }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, changed, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, changed, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.manager = manager

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refreshSoon() } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updateTap() } }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updateTapSoon() } }
        refresh()
        updateTap()
    }

    /// Every mouse back to how macOS had it. The settings stay for the next launch.
    func restore() {
        removeTap()
        ScrollService.shared.update(needed: false)
        for (id, service) in services() { putBack(id, service) }
    }

    /// The event system lists a mouse a moment after the device shows up.
    private func refreshSoon() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func refresh() {
        var found: [Mouse] = []
        senders = [:]
        for (id, service) in services() {
            if let registry = IOHIDServiceClientGetRegistryID(service) as? NSNumber { senders[registry.uint64Value] = id }
            if !found.contains(where: { $0.id == id }) {
                found.append(Mouse(id: id, name: Self.property(service, kIOHIDProductKey) as? String ?? String(localized: "Mouse")))
            }
            if let settings = pointer[id] { write(settings, id, service) }
        }
        found.sort { $0.name < $1.name }
        if found != mice { mice = found }
    }

    // MARK: - Pointer

    func settings(for id: String) -> MousePointerSettings { pointer[id] ?? MousePointerSettings() }

    func set(_ settings: MousePointerSettings, for id: String) {
        pointer[id] = settings.isStandard ? nil : settings
        Self.save(pointer, Keys.pointer)
        for (found, service) in services() where found == id {
            if settings.isStandard { putBack(id, service) } else { write(settings, id, service) }
        }
    }

    private func write(_ settings: MousePointerSettings, _ id: String, _ service: IOHIDServiceClient) {
        if originals[id] == nil {
            originals[id] = Original(
                resolution: Self.fixed(service, kIOHIDPointerResolutionKey) ?? 400,
                linear: Self.property(service, Self.linearKey) as? Int ?? 0)
            Self.save(originals, Keys.originals)
        }
        guard let original = originals[id] else { return }
        apply(resolution: settings.resolution(from: original.resolution),
              linear: settings.noAcceleration ? 1 : original.linear, service)
    }

    private func putBack(_ id: String, _ service: IOHIDServiceClient) {
        guard let original = originals[id] else { return }
        if apply(resolution: original.resolution, linear: original.linear, service) {
            originals[id] = nil
            Self.save(originals, Keys.originals)
        }
    }

    @discardableResult
    private func apply(resolution: Double, linear: Int, _ service: IOHIDServiceClient) -> Bool {
        var done = IOHIDServiceClientSetProperty(service, kIOHIDPointerResolutionKey as CFString,
                                                 Int(resolution * 65_536) as CFNumber)
        done = IOHIDServiceClientSetProperty(service, Self.linearKey as CFString, linear as CFNumber) && done
        // A new resolution counts only once the acceleration is written again.
        let type = Self.property(service, kIOHIDPointerAccelerationTypeKey) as? String ?? kIOHIDMouseAccelerationTypeKey
        if let acceleration = Self.property(service, type) as? NSNumber {
            done = IOHIDServiceClientSetProperty(service, type as CFString, acceleration) && done
        }
        if !done { Self.log.error("macOS refused a pointer setting") }
        if lastWriteFailed == done { lastWriteFailed = !done }
        return done
    }

    // MARK: - Event system

    private static let linearKey = "HIDUseLinearScalingMouseAcceleration"

    /// The public "simple" client may read these properties but not write them.
    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
    private static let createClient: CreateClient? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "IOHIDEventSystemClientCreate"
    ).map { unsafeBitCast($0, to: CreateClient.self) }

    private lazy var client: IOHIDEventSystemClient? = Self.createClient?(kCFAllocatorDefault)?.takeRetainedValue()

    /// The connected mice, without trackpads, which macOS scales in its own way.
    private func services() -> [(String, IOHIDServiceClient)] {
        guard let client, let all = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return [] }
        return all.compactMap { service in
            guard IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse)) != 0,
                  Self.property(service, kIOHIDPointerAccelerationTypeKey) as? String != kIOHIDTrackpadAccelerationType,
                  let vendor = Self.property(service, kIOHIDVendorIDKey) as? Int, vendor != 0,
                  let product = Self.property(service, kIOHIDProductIDKey) as? Int else { return nil }
            return ("\(vendor):\(product)", service)
        }
    }

    private static func property(_ service: IOHIDServiceClient, _ key: String) -> Any? {
        IOHIDServiceClientCopyProperty(service, key as CFString)
    }

    private static func fixed(_ service: IOHIDServiceClient, _ key: String) -> Double? {
        (property(service, key) as? NSNumber).map { $0.doubleValue / 65_536 }
    }

    // MARK: - Buttons

    func action(for button: MouseButton) -> MouseButtonAction { actions[button] ?? .standard }

    func set(_ action: MouseButtonAction, for button: MouseButton) {
        actions[button] = action == .standard ? nil : action
        Self.save(actions, Keys.actions)
        updateTap()
    }

    /// nil: as all mice.
    func ownAction(for button: MouseButton, of id: String) -> MouseButtonAction? { ownActions[id]?[button] }

    func setOwn(_ action: MouseButtonAction?, for button: MouseButton, of id: String) {
        ownActions[id, default: [:]][button] = action
        if ownActions[id]?.isEmpty == true { ownActions[id] = nil }
        Self.save(ownActions, Keys.ownActions)
        updateTap()
    }

    /// `home` is a mouse's id, or all of them.
    private static func extraKey(_ button: MouseButton, _ home: String) -> String { "\(home)/\(button.rawValue)" }

    func extra(for button: MouseButton, of home: String) -> MouseButtonExtra { extras[Self.extraKey(button, home)] ?? MouseButtonExtra() }

    func setExtra(_ extra: MouseButtonExtra, for button: MouseButton, of home: String) {
        extras[Self.extraKey(button, home)] = extra
        Self.save(extras, Keys.extras)
    }

    func offer(_ button: MouseButton) {
        guard button.isOffered, !MouseButton.usual.contains(button), !moreButtons.contains(button) else { return }
        moreButtons = (moreButtons + [button]).sorted { $0.rawValue < $1.rawValue }
        Self.save(moreButtons, Keys.moreButtons)
    }

    /// Takes the button off the list, with everything it did.
    func forget(_ button: MouseButton) {
        moreButtons.removeAll { $0 == button }
        Self.save(moreButtons, Keys.moreButtons)
        set(.standard, for: button)
        for id in ownActions.keys { setOwn(nil, for: button, of: id) }
        extras = extras.filter { !$0.key.hasSuffix("/\(button.rawValue)") }
        Self.save(extras, Keys.extras)
    }

    // MARK: - Names and scrolling

    func name(of mouse: Mouse) -> String { names[mouse.id] ?? mouse.name }

    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        names[id] = name.isEmpty ? nil : name
        Self.save(names, Keys.names)
    }

    /// The mouse's own answer, unless the user chose a name.
    func learnName(_ name: String, for id: String) { if names[id] == nil { rename(id, to: name) } }

    func scroll(for id: String) -> ScrollSettings { scrolling[id] ?? scrolling[Self.allMice] ?? ScrollSettings() }
    func hasOwnScroll(_ id: String) -> Bool { scrolling[id] != nil }

    /// nil for a mouse: as all mice.
    func setScroll(_ settings: ScrollSettings?, for id: String) {
        scrolling[id] = settings
        Self.save(scrolling, Keys.scrolling)
        updateTap()
    }

    func scroll(sentBy event: CGEvent) -> ScrollSettings {
        let app = apps.contains { hasOwnScroll(MouseHome.app($0)) } ? app(at: event.location) : nil
        return scroll(for: MouseHome.first(app: app, mouse: sender(of: event), where: hasOwnScroll))
    }

    /// Scrolling goes to the window under the pointer, not to the app in front.
    private func app(at point: CGPoint) -> String? {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = pointedAt, now - last.time < 0.25, hypot(last.point.x - point.x, last.point.y - point.y) < 8 { return last.app }
        let app = FocusFollowsService.app(at: point) ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        pointedAt = (app, point, now)
        return app
    }

    // MARK: - Apps

    func add(app: String) {
        guard !apps.contains(app) else { return }
        apps.append(app)
        UserDefaults.standard.set(apps, forKey: Keys.apps)
    }

    /// The app goes back to the settings of the mouse.
    func remove(app: String) {
        let home = MouseHome.app(app)
        apps.removeAll { $0 == app }
        UserDefaults.standard.set(apps, forKey: Keys.apps)
        ownActions[home] = nil
        Self.save(ownActions, Keys.ownActions)
        extras = extras.filter { !$0.key.hasPrefix(home + "/") }
        Self.save(extras, Keys.extras)
        setScroll(nil, for: home)
    }

    private typealias CopyHIDEvent = @convention(c) (CGEvent) -> Unmanaged<AnyObject>?
    private typealias GetSender = @convention(c) (AnyObject) -> UInt64
    private static let copyHIDEvent: CopyHIDEvent? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "CGEventCopyIOHIDEvent"
    ).map { unsafeBitCast($0, to: CopyHIDEvent.self) }
    private static let getSender: GetSender? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "IOHIDEventGetSenderID"
    ).map { unsafeBitCast($0, to: GetSender.self) }

    /// nil if macOS does not say (a private call, as LinearMouse uses): the settings for all then count.
    private func sender(of event: CGEvent) -> String? {
        guard let getSender = Self.getSender, let origin = Self.copyHIDEvent?(event)?.takeRetainedValue() else { return nil }
        return senders[getSender(origin)]
    }

    /// AXIsProcessTrusted() lags its own notification by a second or two.
    func updateTapsSoon() { updateTapSoon() }

    private func updateTapSoon() {
        tapRetryTask?.cancel()
        tapRetryTask = Task { [weak self] in
            for _ in 0..<3 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.updateTap()
            }
        }
    }

    private func updateTap() {
        let trusted = AXIsProcessTrusted()
        if trusted != isTrusted { isTrusted = trusted }
        ScrollService.shared.update(needed: scrolling.values.contains(where: \.isActive))
        if !trusted || (actions.isEmpty && ownActions.isEmpty) { removeTap() } else if tap == nil { installTap() }
    }

    private func installTap() {
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged]
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | CGEventMask(1 << $1.rawValue) },
            callback: { _, type, event, _ in MouseService.shared.handle(type: type, event: event) },
            userInfo: nil) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        tapSource = source
    }

    private func removeTap() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        tapSource = nil
        drag = nil
        pressedIn = [:]
    }

    /// Called on the main run loop, where the tap is scheduled.
    nonisolated func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Not switched back on here: after a revoked grant that can freeze clicks.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.removeTap()
                    self.updateTapSoon()
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent else { return Unmanaged.passUnretained(event) }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        let isPress = type == .otherMouseDown
        nonisolated(unsafe) let event = event
        let passes = MainActor.assumeIsolated { () -> Bool in
            // What was pressed for a drag stays one, whatever the settings are by now.
            if !isPress, self.drag?.button == button {
                self.follow(event, isRelease: type == .otherMouseUp)
                return false
            }
            // Held down for the radial menu: letting go chooses.
            if !isPress, RadialMenuService.shared.heldButton == button {
                self.pressedIn[button] = nil
                if type == .otherMouseUp { RadialMenuService.shared.release(button: button) } else { RadialMenuService.shared.dragged() }
                return false
            }
            let kind = MouseButton(rawValue: button)
            if isPress {
                self.pressedIn[button] = self.apps.isEmpty ? nil : NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            }
            let app = self.pressedIn[button]
            if type == .otherMouseUp { self.pressedIn[button] = nil }
            let sender = self.ownActions.isEmpty ? nil : self.sender(of: event)
            let home = MouseHome.first(app: app, mouse: sender) { self.ownActions[$0]?[kind] != nil }
            let action = self.ownActions[home]?[kind] ?? self.actions[kind]
            switch MouseButtonVerdict.of(button: button, isPress: isPress, actions: action.map { [kind: $0] } ?? [:]) {
            case .pass:
                return true
            case .swallow:
                return false
            case .middle:
                event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(MouseButton.middle.rawValue))
                return true
            case .follow:
                // A release whose press came before the tap goes on as it is.
                guard isPress else { return true }
                self.drag = (button, home, 0, 0, false)
                return false
            case .perform(.radialMenu):
                RadialMenuService.shared.press(button: button)
                return false
            case .perform(let action):
                Task { @MainActor in self.perform(action, .click, of: MouseButton(rawValue: button), home) }
                return false
            }
        }
        return passes ? Unmanaged.passUnretained(event) : nil
    }

    private func follow(_ event: CGEvent, isRelease: Bool) {
        guard var drag else { return }
        let button = MouseButton(rawValue: drag.button), home = drag.home, point = event.location
        var slot: MouseButtonSlot?
        if isRelease {
            self.drag = nil
            if !drag.done { slot = .click }
        } else if !drag.done {
            // The way the hand moved: at the edge of the screen the pointer itself stands still.
            drag.x += event.getDoubleValueField(.mouseEventDeltaX)
            drag.y += event.getDoubleValueField(.mouseEventDeltaY)
            slot = MouseButtonSlot.drag(drag.x, drag.y)
            drag.done = slot != nil
            self.drag = drag
        }
        guard let slot else { return }
        Task { @MainActor in
            switch self.extra(for: button, of: home).drags[slot] ?? .standard {
            case .standard: if slot == .click { Self.click(button, at: point) }
            case .middleClick: if slot == .click { Self.click(.middle, at: point) }
            case let action: self.perform(action, slot, of: button, home)
            }
        }
    }

    /// A plain middle click where the pointer is, whatever that button is set to do.
    static func middleClick() {
        if let point = CGEvent(source: nil)?.location { click(.middle, at: point) }
    }

    /// The click that was held back while it could still become a drag.
    private static func click(_ button: MouseButton, at point: CGPoint) {
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .center)
            event?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button.rawValue))
            event?.setIntegerValueField(.eventSourceUserData, value: ownEvent)
            event?.post(tap: .cgSessionEventTap)
        }
    }

    private func perform(_ action: MouseButtonAction, _ slot: MouseButtonSlot, of button: MouseButton, _ home: String) {
        switch action {
        case .back: press(33)      // Command-[
        case .forward: press(30)   // Command-]
        case .copy: press(8)
        case .paste: press(9)
        case .missionControl: Self.dock("com.apple.expose.awake")
        case .appWindows: Self.dock("com.apple.expose.front.awake")
        case .showDesktop: Self.dock("com.apple.showdesktop.awake")
        // Control and an arrow, which macOS takes only as from the real arrow keys.
        case .spaceLeft: press(123, [.maskControl, .maskSecondaryFn])
        case .spaceRight: press(124, [.maskControl, .maskSecondaryFn])
        case .playPause: playPause()
        case .brighter: BrightnessKeyService.shared.adjustFromShortcut(up: true)
        case .dimmer: BrightnessKeyService.shared.adjustFromShortcut(up: false)
        case .radialMenu: RadialMenuService.shared.press()
        case .shortcut:
            guard let keys = extra(for: button, of: home).shortcuts[slot] else { return }
            press(CGKeyCode(keys.keyCode), keys.eventFlags)
        case .standard, .middleClick, .gestures, .nothing: break
        }
    }

    private func press(_ key: CGKeyCode, _ flags: CGEventFlags = .maskCommand) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cgSessionEventTap)
        }
    }

    private func playPause() {
        for state in [0xA, 0xB] {  // down, up
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (16 << 16) | (state << 8), data2: -1
            )?.cgEvent?.post(tap: .cgSessionEventTap)
        }
    }

    private typealias DockSend = @convention(c) (CFString, Int32) -> Int32
    private static let dockSend: DockSend? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification"
    ).map { unsafeBitCast($0, to: DockSend.self) }

    private static func dock(_ name: String) {
        guard let dockSend else { NSSound.beep(); return }
        _ = dockSend(name as CFString, 0)
    }
}

private extension KeyboardShortcut {
    var eventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if carbonModifiers & Self.carbonCommand != 0 { flags.insert(.maskCommand) }
        if carbonModifiers & Self.carbonShift != 0 { flags.insert(.maskShift) }
        if carbonModifiers & Self.carbonOption != 0 { flags.insert(.maskAlternate) }
        if carbonModifiers & Self.carbonControl != 0 { flags.insert(.maskControl) }
        // Arrows and the F keys carry this from a real keyboard, and shortcuts look for it.
        if [96, 97, 98, 99, 100, 101, 103, 109, 111, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126].contains(keyCode) {
            flags.insert(.maskSecondaryFn)
        }
        return flags
    }
}
