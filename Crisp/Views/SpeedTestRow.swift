import SwiftUI

struct SpeedTestRow: View {
    @ObservedObject private var service = SpeedTestService.shared

    var body: some View {
        CenteredRow(title: "Internet Speed Test", detail: detail) {
            if service.state == .testing {
                Button("Stop") { service.stop() }
            } else {
                Button("Test") { service.start() }
            }
        }
    }

    private var detail: Text {
        switch service.state {
        case .idle: return Text("Tests with Apple's servers. A fast connection can use 300 MB or more.")
        case .testing: return Text("Testing… This takes about 20 seconds.")
        case .failed: return Text("The test didn't finish. Check your internet connection.")
        case .done(let result):
            let down = SpeedTestResult.speed(result.download), up = SpeedTestResult.speed(result.upload)
            let used = result.used.formatted(.byteCount(style: .decimal, spellsOutZero: false))
            guard let delay = result.delay else { return Text("Download \(down), upload \(up). Used \(used).") }
            return Text("Download \(down), upload \(up), delay \(Int(delay.rounded())) ms. Used \(used).")
        }
    }
}
