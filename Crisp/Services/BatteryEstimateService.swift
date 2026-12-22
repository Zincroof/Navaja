import Foundation

/// Time left at the Mac's present power use, and the apps using the most. Measures for a few seconds when asked.
@MainActor
final class BatteryEstimateService: ObservableObject {
    static let shared = BatteryEstimateService()
    private init() {}

    struct Estimate: Sendable {
        /// nil while plugged in.
        let minutes: Int?
        let watts: Double?
        let users: [SystemWatchCore.PowerUser]
    }

    @Published private(set) var estimate: Estimate?
    @Published private(set) var isMeasuring = false

    func measure() {
        guard !isMeasuring else { return }
        isMeasuring = true
        Task {
            estimate = await Task.detached(priority: .userInitiated) { Self.read() }.value
            isMeasuring = false
        }
    }

    nonisolated static func read() -> Estimate {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        process.arguments = ["-l", "2", "-s", "3", "-n", "12", "-o", "power", "-stats", "power,command"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        var users: [SystemWatchCore.PowerUser] = []
        if (try? process.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            users = SystemWatchCore.powerUsers(top: String(decoding: data, as: UTF8.self))
        }
        guard let battery = PowerReader.battery() else { return Estimate(minutes: nil, watts: nil, users: users) }
        let watts = abs(battery.watts)
        let minutes = battery.isPluggedIn ? nil
            : PowerReader.milliampHoursLeft().flatMap { SystemWatchCore.minutesLeft(milliampHours: $0, volts: battery.volts, watts: watts) }
        return Estimate(minutes: minutes, watts: battery.isPluggedIn ? battery.systemWatts : watts, users: users)
    }
}
