import AppKit
import ApplicationServices

/// One window of any app, through Accessibility. Frames have a top left origin.
@MainActor
struct AXWindow {
    let element: AXUIElement

    /// Links Accessibility to the window server's ids. Private, so it may be gone one day:
    /// `id` is then nil and remembered positions switch off.
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindow? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow"
    ).map { unsafeBitCast($0, to: GetWindow.self) }
    static var hasIDs: Bool { getWindow != nil }

    static var focused: AXWindow? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = application(app.processIdentifier)
        guard let window = value(element, kAXFocusedWindowAttribute) ?? value(element, kAXMainWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return AXWindow(element: window as! AXUIElement) // swiftlint:disable:this force_cast - checked above
    }

    static func all(of pid: pid_t) -> [AXWindow] {
        (value(application(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []).map(AXWindow.init)
    }

    private static func application(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.3)  // a hung app must not hang this one
        return element
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    var id: CGWindowID? {
        var id: CGWindowID = 0
        guard let getWindow = Self.getWindow, getWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// A normal window, not a panel, sheet or splash screen.
    var isStandard: Bool { Self.value(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }

    /// The window whose green button is at this point, in top left coordinates.
    static func withFullScreenButton(at point: CGPoint) -> AXWindow? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.3)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &found) == .success, let found,
              value(found, kAXSubroleAttribute) as? String == "AXFullScreenButton",
              let window = value(found, kAXWindowAttribute) ?? value(found, kAXParentAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return AXWindow(element: window as! AXUIElement) // swiftlint:disable:this force_cast - checked above
    }

    /// The window at this point, in top left coordinates. Not one of Navaja's own.
    static func at(_ point: CGPoint) -> AXWindow? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.3)
        var found: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &found) == .success, let found,
              AXUIElementGetPid(found, &pid) == .success, pid != getpid() else { return nil }
        if value(found, kAXRoleAttribute) as? String == kAXWindowRole { return AXWindow(element: found) }
        guard let window = value(found, kAXWindowAttribute), CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return AXWindow(element: window as! AXUIElement) // swiftlint:disable:this force_cast - checked above
    }

    /// The app a click at this point would reach, in top left coordinates.
    static func owner(at point: CGPoint) -> pid_t? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, 0.3)
        var found: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &found) == .success, let found,
              AXUIElementGetPid(found, &pid) == .success else { return nil }
        return pid
    }

    /// Whether the app's keyboard focus is somewhere text is typed. Nil when the app does not answer.
    static func isTyping(in pid: pid_t) -> Bool? {
        guard let focus = value(application(pid), kAXFocusedUIElementAttribute), CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
        let role = value(focus as! AXUIElement, kAXRoleAttribute) as? String // swiftlint:disable:this force_cast - checked above
        return [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role ?? "")
    }

    /// All of the app, also when its windows are on another desktop: macOS then goes there.
    static func bringAppForward(_ pid: pid_t) {
        AXUIElementSetAttributeValue(application(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    static func isPasswordField(in pid: pid_t) -> Bool {
        guard let focus = value(application(pid), kAXFocusedUIElementAttribute), CFGetTypeID(focus) == AXUIElementGetTypeID() else { return false }
        return value(focus as! AXUIElement, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole // swiftlint:disable:this force_cast - checked above
    }

    /// Only this window, not all of the app's.
    func bringForward() {
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return }
        AXUIElementSetAttributeValue(Self.application(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    var title: String? { Self.value(element, kAXTitleAttribute) as? String }
    func minimize() { AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue) }
    func pressClose() {
        guard let button = Self.value(element, kAXCloseButtonAttribute), CFGetTypeID(button) == AXUIElementGetTypeID() else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) // swiftlint:disable:this force_cast - checked above
    }
    static func text(_ element: AXUIElement, _ name: String) -> String? { value(element, name) as? String }
    static func url(_ element: AXUIElement) -> URL? { value(element, kAXURLAttribute) as? URL }
    func restore() { AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
    var isMinimized: Bool { Self.value(element, kAXMinimizedAttribute) as? Bool ?? false }
    var isFullScreen: Bool { Self.value(element, "AXFullScreen") as? Bool ?? false }

    func enterFullScreen() { AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, kCFBooleanTrue) }

    var frame: CGRect? {
        guard let position = Self.value(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = Self.value(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, extent = CGSize.zero
        // swiftlint:disable force_cast - checked above
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        // swiftlint:enable force_cast
        return CGRect(origin: origin, size: extent)
    }

    /// Size, place, size again: an app limits the size by the screen the window is on when asked.
    func setFrame(_ frame: CGRect) {
        guard !isFullScreen else { return }
        var origin = frame.origin, size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, extent)
    }
}

/// Tells when the window in front changes, moves or is resized. Runs only while a feature
/// listens, and only on the app in front, so nothing happens while the user does nothing.
@MainActor
final class FrontWindowObserver {
    static let shared = FrontWindowObserver()
    enum Change { case front, moved }

    private var listeners: [String: (Change) -> Void] = [:]
    private var observer: AXObserver?
    private var pid: pid_t = 0
    private var tokens: [NSObjectProtocol] = []

    private init() {}

    func listen(_ name: String, _ listener: ((Change) -> Void)?) {
        listeners[name] = listener
        if listeners.isEmpty { stop() } else if tokens.isEmpty { start() }
    }

    private func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didHideApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.follow()
                    self?.tell(.front)
                }
            })
        }
        follow()
    }

    private func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        detach()
    }

    private func detach() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        pid = 0
    }

    private func follow() {
        guard let app = NSWorkspace.shared.frontmostApplication, AXIsProcessTrusted() else { return detach() }
        guard app.processIdentifier != pid || observer == nil else { return }
        detach()
        var created: AXObserver?
        guard AXObserverCreate(app.processIdentifier, { _, _, name, _ in
            let moved = [kAXWindowMovedNotification, kAXWindowResizedNotification].contains(name as String)
            MainActor.assumeIsolated { FrontWindowObserver.shared.tell(moved ? .moved : .front) }
        }, &created) == .success, let created else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
                     kAXWindowMiniaturizedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification] {
            AXObserverAddNotification(created, element, name as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        pid = app.processIdentifier
    }

    private func tell(_ change: Change) { listeners.values.forEach { $0(change) } }
}
