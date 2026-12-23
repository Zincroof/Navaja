import AppKit
import IOKit.pwr_mgt

/// App Usage: how long each app was in front. Kept in one file on this Mac, only while on.
/// Counts names of apps and time, never windows, websites or what is typed.
@MainActor
final class AppUsageService: ObservableObject {
    static let shared = AppUsageService()
    private enum Keys { static let on = "navaja.appUsage.enabled", skipped = "navaja.appUsage.skippedApps" }
    private static let daysKept = 90, idleLimit = 300.0, tick = 60.0

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            if isEnabled != oldValue { update() }
        }
    }
    @Published var skippedApps = UserDefaults.standard.stringArray(forKey: Keys.skipped) ?? [] {
        didSet {
            UserDefaults.standard.set(skippedApps, forKey: Keys.skipped)
            for app in Set(skippedApps).subtracting(oldValue) { log.remove(app) }
            save()
        }
    }
    @Published private(set) var log = UsageLog()

    private let file: URL
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var current: (id: String, pid: pid_t, since: Date)?
    /// Why nobody is at the Mac: asleep, locked, or another user.
    private var away: Set<String> = []
    private var lastSave = Date.distantPast

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("Navaja/app-usage.json")) {
        self.file = file
        if let data = try? Data(contentsOf: file) { log = (try? JSONDecoder().decode(UsageLog.self, from: data)) ?? UsageLog() }
        update()
    }

    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: Keys.on) { _ = shared }
    }

    private func update() {
        if isEnabled, tokens.isEmpty {
            let workspace = NSWorkspace.shared.notificationCenter, distributed = DistributedNotificationCenter.default()
            watch(workspace, NSWorkspace.didActivateApplicationNotification) { $0.count(); $0.begin() }
            pause(workspace, NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "display")
            pause(workspace, NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep")
            pause(workspace, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "user")
            pause(distributed, .init("com.apple.screenIsLocked"), .init("com.apple.screenIsUnlocked"), "lock")
            watch(.default, NSApplication.willTerminateNotification) { $0.count(); $0.save() }
            let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.ticked() } }
            timer.tolerance = 15
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            begin()
        } else if !isEnabled, !tokens.isEmpty {
            count()
            save()
            tokens.forEach { $0.0.removeObserver($0.1) }
            tokens = []
            timer?.invalidate()
            timer = nil
            current = nil
            away = []
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (AppUsageService) -> Void) {
        tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }))
    }

    private func pause(_ center: NotificationCenter, _ start: Notification.Name, _ end: Notification.Name, _ reason: String) {
        watch(center, start) { $0.count(); $0.current = nil; $0.away.insert(reason); $0.save() }
        watch(center, end) { $0.away.remove(reason); $0.begin() }
    }

    private func begin() {
        guard away.isEmpty, let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
              let id = app.bundleIdentifier, !skippedApps.contains(id) else { return current = nil }
        current = (id, app.processIdentifier, Date())
    }

    /// Adds the time since the last count.
    private func count() {
        guard let one = current else { return }
        let now = Date()
        current?.since = now
        // Longer than a tick means the Mac slept without a word.
        let start = max(one.since, now.addingTimeInterval(-1.5 * Self.tick))
        if start < now, !isIdle(one.pid) { log.add(one.id, from: start, to: now) }
    }

    private func ticked() {
        if current == nil { begin() } else { count() }
        if Date().timeIntervalSince(lastSave) > 300 { save() }
    }

    /// Nothing typed or moved for five minutes. A video or a call in this app still counts.
    private func isIdle(_ pid: pid_t) -> Bool {
        guard let any = CGEventType(rawValue: ~0), CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) > Self.idleLimit else { return false }
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess, let list = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return true }
        let keepsAwake = (list[NSNumber(value: pid)] ?? []).contains {
            [kIOPMAssertPreventUserIdleDisplaySleep as String, kIOPMAssertionTypeNoDisplaySleep as String].contains($0[kIOPMAssertionTypeKey as String] as? String ?? "")
        }
        return !keepsAwake
    }

    /// So the window shows the time up to now.
    func refresh() { count() }

    func deleteAll() {
        log = UsageLog()
        current?.since = Date()
        try? FileManager.default.removeItem(at: file)
    }

    private func save() {
        lastSave = Date()
        log.keep(Self.daysKept, until: Date())
        guard !log.days.isEmpty, let data = try? JSONEncoder().encode(log) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
