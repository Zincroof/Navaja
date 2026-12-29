import CoreGraphics
import Foundation

/// Says so once when the Mac stays hot, busy or short of memory, or when the disk is nearly full.
/// Looks once a minute, at the disk once an hour, and only while one of them is turned on.
@MainActor
final class SystemAlertsService: ObservableObject {
    static let shared = SystemAlertsService()

    private enum Keys {
        static let heat = "navaja.systemAlerts.heat", processor = "navaja.systemAlerts.processor"
        static let memory = "navaja.systemAlerts.memory", disk = "navaja.systemAlerts.disk", diskLimit = "navaja.systemAlerts.diskLimit"
        static let switches = [heat, processor, memory, disk]
    }

    static let diskLimits = [10, 20, 50, 100]

    @Published var watchesHeat: Bool { didSet { save(watchesHeat, Keys.heat) } }
    @Published var watchesProcessor: Bool { didSet { save(watchesProcessor, Keys.processor) } }
    @Published var watchesMemory: Bool { didSet { save(watchesMemory, Keys.memory) } }
    @Published var watchesDisk: Bool { didSet { save(watchesDisk, Keys.disk) } }
    /// Free gigabytes below which the disk counts as nearly full.
    @Published var diskLimit: Int { didSet { save(diskLimit, Keys.diskLimit) } }

    var isOn: Bool { watchesHeat || watchesProcessor || watchesMemory || watchesDisk }

    private var timer: Timer?
    private var sampler: SystemSampler?
    private var alerts = AlertsCore.SystemWatch()
    private var lastDiskCheck: Date?
    private var diskFree: Int64?
    private var isChecking = false

    private init() {
        let defaults = UserDefaults.standard
        watchesHeat = defaults.bool(forKey: Keys.heat)
        watchesProcessor = defaults.bool(forKey: Keys.processor)
        watchesMemory = defaults.bool(forKey: Keys.memory)
        watchesDisk = defaults.bool(forKey: Keys.disk)
        let limit = defaults.integer(forKey: Keys.diskLimit)
        diskLimit = Self.diskLimits.contains(limit) ? limit : 20
        update()
    }

    static func startIfEnabled() {
        if Keys.switches.contains(where: UserDefaults.standard.bool(forKey:)) { _ = shared }
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
        update()
    }

    private func update() {
        timer?.invalidate()
        timer = nil
        alerts = .init()
        lastDiskCheck = nil
        diskFree = nil
        guard isOn else {
            sampler = nil
            return
        }
        if sampler == nil { sampler = SystemSampler() }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        guard !isChecking, let sampler else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            let now = Date()
            var problems: Set<AlertsCore.SystemProblem> = []
            let thermal = ProcessInfo.processInfo.thermalState
            if watchesHeat, thermal == .serious || thermal == .critical { problems.insert(.heat) }
            if watchesProcessor, await sampler.processorLoad() >= 0.8 { problems.insert(.processor) }
            if watchesMemory, SystemSampler.memoryIsLow() { problems.insert(.memory) }
            if watchesDisk {
                if lastDiskCheck.map({ now.timeIntervalSince($0) >= 3600 }) ?? true {
                    lastDiskCheck = now
                    diskFree = await sampler.freeDisk()
                }
                if let diskFree, diskFree < Int64(diskLimit) * 1_000_000_000 { problems.insert(.disk) }
            }
            // Read every minute while something is wrong, so there are two readings to compare.
            let busiest = problems.isDisjoint(with: [.heat, .processor]) ? nil : await sampler.busiestProcess()
            guard let problem = alerts.next(problems, at: now, canTell: Self.canTell) else { return }
            QuickToast.show(await text(for: problem, busiest: busiest), symbol: Self.symbol(problem), seconds: 7)
        }
    }

    /// Someone is at the Mac, and there is no call, film or game to disturb.
    static var canTell: Bool {
        let recentInput = [CGEventType.keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel].contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < 120
        }
        return recentInput
            && !WarmPulse.isFullScreenAppInFront && !MicCameraMonitorService.isMicrophoneRunning()
            && !TypingFlowShieldService.shared.shouldSuppressInterruptions
    }

    private func text(for problem: AlertsCore.SystemProblem, busiest: SystemSample.Process?) async -> String {
        // Named only if it keeps a core busy by itself: macOS hides what its own processes use.
        let app = busiest.flatMap { process in
            process.cpu >= 0.8 ? SoundService.appPath(of: process.id).map(SoundService.appName) ?? process.name : nil
        }
        let busy = app.map { " Busiest: \($0)" } ?? ""
        return switch problem {
        case .heat: String(localized: "Your Mac is hot and may slow down.") + busy
        case .processor: String(localized: "The processor has been busy for 5 minutes.") + busy
        case .memory: String(localized: "Memory is running low.") + (await largestApp().map { " Using the most: \($0)" } ?? "")
        case .disk: String(localized: "Your disk is nearly full. \((diskFree ?? 0).formatted(.byteCount(style: .file, spellsOutZero: false))) left.")
        }
    }

    /// With its helpers, such as a browser's tabs.
    private func largestApp() async -> String? {
        guard let use = await sampler?.memoryUse() else { return nil }
        var apps: [String: UInt64] = [:]
        for (pid, bytes) in use {
            if let path = SoundService.appPath(of: pid) { apps[path, default: 0] += bytes }
        }
        return apps.max { $0.value < $1.value }.map { SoundService.appName($0.key) }
    }

    private static func symbol(_ problem: AlertsCore.SystemProblem) -> String {
        switch problem {
        case .heat: "thermometer.high"
        case .processor: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        }
    }
}
