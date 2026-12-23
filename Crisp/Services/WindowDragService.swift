import AppKit
import os

/// Move and Resize from Anywhere: hold the chosen keys and drag any part of a window.
/// Hears mouse buttons only while on.
@MainActor
final class WindowDragService: ObservableObject {
    static let shared = WindowDragService()
    private enum Keys { static let on = "navaja.windowDrag.enabled", keys = "navaja.windowDrag.keys" }

    enum HoldKeys: String, CaseIterable {
        case controlCommand, controlOption, optionCommand

        var flags: CGEventFlags {
            switch self {
            case .controlCommand: [.maskControl, .maskCommand]
            case .controlOption: [.maskControl, .maskAlternate]
            case .optionCommand: [.maskAlternate, .maskCommand]
            }
        }
        var label: String {
            switch self {
            case .controlCommand: "⌃⌘"
            case .controlOption: "⌃⌥"
            case .optionCommand: "⌥⌘"
            }
        }
    }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            guard isEnabled != oldValue else { return }
            if isEnabled, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published var keys = UserDefaults.standard.string(forKey: Keys.keys).flatMap(HoldKeys.init) ?? .controlCommand {
        didSet { UserDefaults.standard.set(keys.rawValue, forKey: Keys.keys) }
    }
    @Published private(set) var needsAccess = false

    private var tap: Tap?
    private var mover: WindowMover?
    /// The button that began the drag. Its events stay away from the app until it is let go.
    private var button: CGEventType?
    private var token: NSObjectProtocol?
    private var later: Task<Void, Never>?

    private init() {}

    /// At start, after a change, and when the access is given or taken away.
    func update() {
        let trusted = AXIsProcessTrusted()
        if needsAccess != (isEnabled && !trusted) { needsAccess = isEnabled && !trusted }
        if !isEnabled || !trusted {
            tap = nil; mover = nil; button = nil
        } else if tap == nil {
            tap = Tap(events: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged, .rightMouseUp]) {
                WindowDragService.shared.heard($0, $1)
            }
        }
        let center = DistributedNotificationCenter.default()
        if isEnabled, token == nil {
            token = center.addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { WindowDragService.shared.updateSoon() }
            }
        } else if !isEnabled, let token {
            center.removeObserver(token)
            self.token = nil
            later?.cancel()
        }
    }

    /// The access takes a moment to show.
    private func updateSoon() {
        later?.cancel()
        later = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { update() }
        }
    }

    /// False keeps the event from the app.
    private func heard(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .leftMouseDown, .rightMouseDown:
            guard button == nil else { return true }
            let held = event.flags.intersection([.maskControl, .maskCommand, .maskAlternate, .maskShift])
            guard held == keys.flags, let window = AXWindow.at(event.location), !window.isFullScreen, let frame = window.frame else { return true }
            button = type
            mover = WindowMover(window.element, WindowDrag(action: type == .leftMouseDown ? .move : .resize, frame: frame, start: event.location))
            return false
        case .leftMouseDragged where button == .leftMouseDown, .rightMouseDragged where button == .rightMouseDown:
            mover?.go(to: event.location)
            return false
        case .leftMouseUp where button == .leftMouseDown, .rightMouseUp where button == .rightMouseDown:
            mover?.go(to: event.location)
            mover = nil
            button = nil
            return false
        default:
            return true
        }
    }
}

/// Moves the window away from the main thread, so a slow app never slows down the pointer.
/// Only the newest place counts.
private final class WindowMover: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "navaja.windowDrag", qos: .userInteractive)
    private let element: AXUIElement
    private let drag: WindowDrag
    private let next = OSAllocatedUnfairLock<CGPoint?>(initialState: nil)

    init(_ element: AXUIElement, _ drag: WindowDrag) {
        self.element = element
        self.drag = drag
        AXUIElementSetMessagingTimeout(element, 0.3)
    }

    func go(to point: CGPoint) {
        let isWaiting = next.withLock { old in
            defer { old = point }
            return old != nil
        }
        if !isWaiting { Self.queue.async { self.apply() } }
    }

    private func apply() {
        guard let point = next.withLock({ old in
            defer { old = nil }
            return old
        }) else { return }
        let frame = drag.frame(at: point)
        guard drag.action == .resize else { return set(kAXPositionAttribute, .cgPoint, frame.origin) }
        set(kAXSizeAttribute, .cgSize, frame.size)
        guard drag.pullsLeft || drag.pullsTop else { return }
        var value: CFTypeRef?, size = frame.size
        if AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success, let value, CFGetTypeID(value) == AXValueGetTypeID() {
            AXValueGetValue(value as! AXValue, .cgSize, &size) // swiftlint:disable:this force_cast - checked above
        }
        set(kAXPositionAttribute, .cgPoint, drag.origin(for: size))
    }

    private func set<T: BitwiseCopyable>(_ name: String, _ type: AXValueType, _ value: T) {
        var value = value
        if let new = AXValueCreate(type, &value) { AXUIElementSetAttributeValue(element, name as CFString, new) }
    }
}
