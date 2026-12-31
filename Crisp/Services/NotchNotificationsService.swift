import AppKit
import ApplicationServices
import Combine

/// Reads the notifications macOS shows, through Accessibility, to show them at the notch as well.
/// They stay in memory only, until the Mac is locked or this is switched off.
@MainActor
final class NotchNotificationsService: ObservableObject {
    static let shared = NotchNotificationsService()
    private static let center = "com.apple.notificationcenterui"

    @Published private(set) var notices: [NotchNotice] = []
    /// Opt-in: dismisses macOS's own notification banner via Accessibility right after capturing it.
    var hidesSystemBanner = false {
        didSet {
            if !hidesSystemBanner {
                dismissTask?.cancel()
                dismissTask = nil
            }
        }
    }

    fileprivate struct Element: @unchecked Sendable { let element: AXUIElement }
    private var banners: [UUID: Element] = [:]
    private var icons: [String: NSImage] = [:]
    /// What the banners on screen say, so that each counts once.
    private var seen: Set<String> = []
    private var isWanted = false
    private var observer: AXObserver?
    private var watching: [AnyCancellable] = []
    private var ended: DispatchSourceProcess?
    private var restart: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func run(_ on: Bool) {
        guard on != isWanted else { return }
        isWanted = on
        guard on else {
            detach()
            watching = []
            return clear()
        }
        let system = DistributedNotificationCenter.default()
        watching = [
            system.publisher(for: Notification.Name("com.apple.screenIsLocked")).sink { [weak self] _ in MainActor.assumeIsolated { self?.clear() } },
            // Sent when an app is allowed or refused; the new answer is there a moment later.
            system.publisher(for: Notification.Name("com.apple.accessibility.api")).delay(for: 1, scheduler: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.attach() } }
        ]
        attach()
    }

    func clear() {
        notices = []
        banners = [:]
    }

    func remove(_ notice: NotchNotice) {
        notices.removeAll { $0.id == notice.id }
        banners[notice.id] = nil
    }

    func icon(of notice: NotchNotice) -> NSImage? {
        guard !notice.app.isEmpty else { return nil }
        if let icon = icons[notice.app] { return icon }
        guard let icon = app(of: notice)?.icon else { return nil }
        icons[notice.app] = icon
        return icon
    }

    private func app(of notice: NotchNotice) -> NSRunningApplication? {
        let found = NSWorkspace.shared.runningApplications.filter { $0.localizedName == notice.app }
        return found.first { $0.activationPolicy == .regular } ?? found.first
    }

    /// Like a click on the banner while it is there. Later, only its app can be opened.
    func open(_ notice: NotchNotice) {
        let banner = banners[notice.id], app = app(of: notice)
        remove(notice)
        Task {
            let isDone = await Task.detached { banner.map { AXUIElementPerformAction($0.element, kAXPressAction as CFString) == .success } ?? false }.value
            if !isDone { app?.activate() }
        }
    }

    // MARK: - Reading

    private func attach() {
        guard isWanted, observer == nil, AXIsProcessTrusted(),
              let center = NSRunningApplication.runningApplications(withBundleIdentifier: Self.center).first else { return }
        var new: AXObserver?
        guard AXObserverCreate(center.processIdentifier, { _, _, _, _ in
            MainActor.assumeIsolated { NotchNotificationsService.shared.readSoon() }
        }, &new) == .success, let new else { return }
        let app = AXUIElementCreateApplication(center.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        for name in [kAXWindowCreatedNotification, kAXLayoutChangedNotification, kAXUIElementDestroyedNotification] {
            AXObserverAddNotification(new, app, name as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(new), .commonModes)
        observer = new
        // macOS starts it again when it ends.
        // Watched by number: observing the NSRunningApplication crashes once nothing else holds it.
        let source = DispatchSource.makeProcessSource(identifier: center.processIdentifier, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.detach()
                self?.restart = Task {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                    self?.attach()
                }
            }
        }
        source.resume()
        ended = source
        readSoon()
    }

    private func detach() {
        reading?.cancel()
        reading = nil
        dismissTask?.cancel()
        dismissTask = nil
        restart?.cancel()
        restart = nil
        ended?.cancel()
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        (observer, ended, seen) = (nil, nil, [])
    }

    private func readSoon() {
        guard isWanted, reading == nil else { return }
        reading = Task {
            // A banner is there first and has its words a moment later.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .utility) { Self.read() }.value
            guard !Task.isCancelled else { return }
            reading = nil
            guard let found else { return }
            let new = found.banners.filter { !seen.contains($0.key) }
            seen = Set(found.banners.map(\.key))
            // The open Notification Center lists old ones, which the user is looking at anyway.
            guard !found.isOpen, !new.isEmpty else { return }
            for one in new { banners[one.notice.id] = one.element }
            notices = NotchNotice.add(new.map(\.notice), to: notices)
            banners = banners.filter { entry in notices.contains { $0.id == entry.key } }
            if let last = new.last { NotchService.shared.show(last.notice) }
            if hidesSystemBanner {
                let toDismiss = new.map(\.element)
                dismissTask?.cancel()
                dismissTask = Task.detached(priority: .utility) {
                    for banner in toDismiss {
                        guard !Task.isCancelled else { return }
                        Self.dismissBanner(banner.element)
                    }
                }
            }
        }
    }

    private struct Banner: Sendable { let key: String, notice: NotchNotice, element: Element }

    private nonisolated static func read() -> (isOpen: Bool, banners: [Banner])? {
        guard let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return nil }
        let app = AXUIElementCreateApplication(center.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var banners: [Banner] = [], left = 600
        func look(_ element: AXUIElement, _ depth: Int) {
            guard depth < 14, left > 0 else { return }
            left -= 1
            if let kind = value(element, kAXSubroleAttribute) as? String, ["AXNotificationCenterBanner", "AXNotificationCenterAlert"].contains(kind) {
                var words: [(name: String, value: String)] = []
                collect(element, 0, &words)
                let id = value(element, kAXIdentifierAttribute) as? String ?? "", about = value(element, kAXDescriptionAttribute) as? String ?? ""
                if let notice = NotchNotice(words: words, description: about, date: Date()) {
                    banners.append(Banner(key: [id, notice.app, notice.title, notice.text].joined(separator: "\n"), notice: notice, element: Element(element: element)))
                }
                return
            }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { look(child, depth + 1) }
        }
        func collect(_ element: AXUIElement, _ depth: Int, _ words: inout [(name: String, value: String)]) {
            guard depth < 6, words.count < 12, left > 0 else { return }
            left -= 1
            if value(element, kAXRoleAttribute) as? String == kAXStaticTextRole, let text = value(element, kAXValueAttribute) as? String {
                words.append((value(element, kAXIdentifierAttribute) as? String ?? "", text))
            }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { collect(child, depth + 1, &words) }
        }
        for window in value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { look(window, 0) }
        return (value(app, kAXFocusedWindowAttribute) != nil, banners)
    }

    private nonisolated static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private nonisolated static func dismissBanner(_ element: AXUIElement) {
        var namesRef: CFArray?
        if AXUIElementCopyActionNames(element, &namesRef) == .success,
           let actions = namesRef as? [String],
           let dismiss = NotchNotice.dismissAction(from: actions),
           AXUIElementPerformAction(element, dismiss as CFString) == .success {
            return
        }
        // Fallback: look for a close button child inside the banner.
        var budget = 40
        func findClose(_ node: AXUIElement, _ depth: Int) -> AXUIElement? {
            guard depth < 5, budget > 0 else { return nil }
            budget -= 1
            let role = value(node, kAXRoleAttribute) as? String ?? ""
            let subrole = value(node, kAXSubroleAttribute) as? String ?? ""
            let desc = (value(node, kAXDescriptionAttribute) as? String ?? "").lowercased()
            if role == kAXButtonRole && (subrole == kAXCloseButtonSubrole || desc == "close" || desc == "clear") {
                return node
            }
            for child in value(node, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if let match = findClose(child, depth + 1) { return match }
            }
            return nil
        }
        if let closeButton = findClose(element, 0) {
            _ = AXUIElementPerformAction(closeButton, kAXPressAction as CFString)
        }
    }
}
