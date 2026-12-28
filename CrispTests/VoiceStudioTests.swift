import XCTest

final class VoiceStudioTests: XCTestCase {
    func testGateTargetGainAndSmoothKnee() {
        // Above threshold -> unity gain
        XCTAssertEqual(VoiceStudioCore.gateTargetGain(levelDB: -30, thresholdDB: -40, strength: 0.9, enabled: true), 1.0, accuracy: 0.001)
        // Far below threshold -> floor gain (1 - strength)
        XCTAssertEqual(VoiceStudioCore.gateTargetGain(levelDB: -60, thresholdDB: -40, strength: 0.9, enabled: true), 0.1, accuracy: 0.001)
        // Mid-knee (3 dB below threshold with 6 dB knee) -> halfway between floor (0.2) and 1.0 = 0.6
        XCTAssertEqual(VoiceStudioCore.gateTargetGain(levelDB: -43, thresholdDB: -40, strength: 0.8, enabled: true), 0.6, accuracy: 0.001)
        // Disabled -> always 1.0
        XCTAssertEqual(VoiceStudioCore.gateTargetGain(levelDB: -70, thresholdDB: -30, strength: 1.0, enabled: false), 1.0, accuracy: 0.001)
    }

    func testRMSAndMeterFraction() {
        XCTAssertEqual(VoiceStudioCore.rmsDB(of: []), -80, accuracy: 0.01)
        XCTAssertEqual(VoiceStudioCore.rmsDB(of: [0, 0, 0, 0]), -80, accuracy: 0.01)
        // Full-scale DC 1.0 -> 0 dBFS
        XCTAssertEqual(VoiceStudioCore.rmsDB(of: [1, 1, 1, 1]), 0, accuracy: 0.01)
        XCTAssertEqual(VoiceStudioCore.meterFraction(for: -65), 0.0, accuracy: 0.001)
        XCTAssertEqual(VoiceStudioCore.meterFraction(for: 0), 1.0, accuracy: 0.001)
    }

    func testVoicePresetsAndStatusSummary() {
        XCTAssertLessThan(VoiceStudioCore.params(for: .deep).pitchCents, -300)
        XCTAssertGreaterThan(VoiceStudioCore.params(for: .chipmunk).pitchCents, 500)
        XCTAssertGreaterThan(VoiceStudioCore.params(for: .cave).reverbWet, 30)
        XCTAssertLessThan(VoiceStudioCore.params(for: .radio).highCutHz, 4000)

        var cfg = VoiceStudioCore.Config()
        XCTAssertTrue(VoiceStudioCore.statusSummary(isRunning: false, config: cfg).contains("voice changer"))
        cfg.preset = .robot
        let live = VoiceStudioCore.statusSummary(isRunning: true, config: cfg)
        XCTAssertTrue(live.contains("Live"))
        XCTAssertTrue(live.contains("Robot"))
    }
}
