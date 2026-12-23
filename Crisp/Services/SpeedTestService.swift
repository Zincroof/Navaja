import Combine
import Foundation

/// Runs macOS's own speed test, against Apple's servers. Only when asked.
@MainActor
final class SpeedTestService: ObservableObject {
    static let shared = SpeedTestService()
    private init() {}

    enum State: Equatable {
        case idle, testing, failed
        case done(SpeedTestResult)
    }

    @Published private(set) var state = State.idle
    private var process: Process?

    func start() {
        guard process == nil, OnlineNotice.speedTest.accept() else { return }
        run(["-c", "-M", "15"])
    }

    func stop() {
        let old = process
        process = nil
        state = .idle
        old?.terminate()
    }

    private func run(_ arguments: [String]) {
        let test = Process(), output = Pipe()
        test.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        test.arguments = arguments
        test.standardOutput = output
        test.standardError = FileHandle.nullDevice
        guard (try? test.run()) != nil else { state = .failed; return }
        process = test
        state = .testing
        Task {
            let (data, status) = await Task.detached {
                let data = output.fileHandleForReading.readDataToEndOfFile()
                test.waitUntilExit()
                return (data, test.terminationStatus)
            }.value
            // Stopped, or stopped and started again.
            guard process === test else { return }
            process = nil
            if let result = SpeedTestResult(json: data) {
                state = .done(result)
            } else if status != 0, data.isEmpty, arguments.count > 1 {
                run(["-c"])  // a macOS without the time limit
            } else {
                state = .failed
            }
        }
    }
}
