import AppKit

/// Timers started at the notch. Waits for the next one to end and does nothing in between.
@MainActor
final class NotchTimerService: ObservableObject {
    static let shared = NotchTimerService()
    static let most = 3
    private static let key = "navaja.notch.timers"

    @Published private(set) var timers: [NotchTimer] = [] { didSet { save(); wait() } }

    private var timer: Timer?
    private var wake: NSObjectProtocol?

    private init() {
        timers = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([NotchTimer].self, from: $0) } ?? []
        wait()
    }

    /// Timers go on when Navaja is opened again.
    static func startIfNeeded() { if UserDefaults.standard.data(forKey: key) != nil { _ = shared } }

    /// The one that ends first.
    var next: NotchTimer? { timers.filter(\.isRunning).min { ($0.end ?? .distantFuture) < ($1.end ?? .distantFuture) } }

    func start(minutes: Int) { if timers.count < Self.most { timers.append(NotchTimer(seconds: Double(minutes) * 60, now: Date())) } }
    func remove(_ one: NotchTimer) { timers.removeAll { $0.id == one.id } }
    func toggle(_ one: NotchTimer) { change(one) { $0.toggle(at: Date()) } }
    func addMinute(_ one: NotchTimer) { change(one) { $0.add(60, at: Date()) } }

    private func change(_ one: NotchTimer, _ edit: (inout NotchTimer) -> Void) {
        if let index = timers.firstIndex(where: { $0.id == one.id }) { edit(&timers[index]) }
    }

    private func save() {
        if timers.isEmpty { UserDefaults.standard.removeObject(forKey: Self.key) } else { UserDefaults.standard.set(try? JSONEncoder().encode(timers), forKey: Self.key) }
    }

    private func wait() {
        timer?.invalidate()
        timer = nil
        guard let end = next?.end else {
            if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
            wake = nil
            return
        }
        if wake == nil {
            // A timer stands still while the Mac sleeps.
            wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wait() }
            }
        }
        let timer = Timer(fire: max(end, Date()), interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.finish() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func finish() {
        let now = Date(), done = timers.filter { $0.end.map { $0 <= now } ?? false }
        guard let last = done.last, let end = last.end else { return wait() }
        timers.removeAll { one in done.contains { $0.id == one.id } }
        let length = Duration.seconds(last.length).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        // It ended while the Mac slept or Navaja was closed.
        guard now.timeIntervalSince(end) < 60 else {
            QuickToast.show(String(localized: "Your timer (\(length)) ended at \(end.formatted(date: .omitted, time: .shortened))"), symbol: "timer", seconds: 6)
            return
        }
        QuickToast.show(String(localized: "Time's up: \(length)"), symbol: "timer", seconds: 6)
        Task {
            for _ in 0..<3 {
                NSSound(named: "Glass")?.play()
                try? await Task.sleep(for: .seconds(1.2))
            }
        }
    }
}
