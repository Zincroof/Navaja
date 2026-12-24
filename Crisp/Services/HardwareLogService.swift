import AppKit
import IOKit.ps

/// Notes when displays come, go or change, when the Mac sleeps, and when the charger is plugged in.
/// Helps to find out why a monitor misbehaves. Kept in one small file on this Mac, only while turned on.
@MainActor
final class HardwareLogService: ObservableObject {
    static let shared = HardwareLogService()

    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let date: Date
        let text: String
    }

    private static let key = "navaja.hardwareLog.enabled"
    private static let limit = 500

    @Published var isEnabled: Bool { didSet { UserDefaults.standard.set(isEnabled, forKey: Self.key); update() } }
    @Published private(set) var entries: [Entry] = []

    private let file: URL
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var source: CFRunLoopSource?
    private var screens: [String: SystemWatchCore.Screen] = [:]
    private var wasPluggedIn: Bool?

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("Navaja/hardware-log.json")) {
        self.file = file
        isEnabled = UserDefaults.standard.bool(forKey: Self.key)
        if let data = try? Data(contentsOf: file) { entries = (try? JSONDecoder().decode([Entry].self, from: data)) ?? [] }
        update()
    }

    static func startIfEnabled() {
        if isOn { _ = shared }
    }

    /// Asks without making the service.
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    private func update() {
        if isEnabled, tokens.isEmpty {
            screens = Self.currentScreens()
            wasPluggedIn = PowerReader.battery()?.isPluggedIn
            let workspace = NSWorkspace.shared.notificationCenter
            watch(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { $0.checkScreens() }
            watch(workspace, NSWorkspace.willSleepNotification) { $0.add(String(localized: "Mac going to sleep")) }
            watch(workspace, NSWorkspace.didWakeNotification) { $0.add(String(localized: "Mac woke up")) }
            watch(workspace, NSWorkspace.screensDidSleepNotification) { $0.add(String(localized: "Displays went to sleep")) }
            watch(workspace, NSWorkspace.screensDidWakeNotification) { $0.add(String(localized: "Displays woke up")) }
            source = IOPSNotificationCreateRunLoopSource({ _ in MainActor.assumeIsolated { HardwareLogService.shared.checkPower() } }, nil)?.takeRetainedValue()
            if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
        } else if !isEnabled {
            tokens.forEach { $0.0.removeObserver($0.1) }
            tokens = []
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
            source = nil
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (HardwareLogService) -> Void) {
        tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }))
    }

    private func checkScreens() {
        let now = Self.currentScreens()
        SystemWatchCore.screenChanges(from: screens, to: now).forEach(add)
        screens = now
    }

    private func checkPower() {
        guard let isPluggedIn = PowerReader.battery()?.isPluggedIn, isPluggedIn != wasPluggedIn else { return }
        wasPluggedIn = isPluggedIn
        add(isPluggedIn ? String(localized: "Charger plugged in") : String(localized: "Charger unplugged"))
    }

    private static func currentScreens() -> [String: SystemWatchCore.Screen] {
        Dictionary(NSScreen.screens.map { screen in
            let id = screen.displayID
            let size = "\(Int(screen.frame.width)) × \(Int(screen.frame.height)), \(screen.maximumFramesPerSecond) Hz"
            return (DisplayInfo.cgDisplayUUID(id) ?? "\(id)", SystemWatchCore.Screen(name: screen.localizedName, mode: size))
        }, uniquingKeysWith: { first, _ in first })
    }

    func add(_ text: String) {
        entries.insert(Entry(id: UUID(), date: Date(), text: text), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        save()
    }

    func clear() {
        entries = []
        try? FileManager.default.removeItem(at: file)
    }

    func copy() {
        let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash).dateTimeSeparator(.space).time(includingFractionalSeconds: false).timeSeparator(.colon)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entries.map { "\($0.date.formatted(format))  \($0.text)" }.joined(separator: "\n"), forType: .string)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
