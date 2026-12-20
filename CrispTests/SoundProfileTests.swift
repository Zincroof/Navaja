import XCTest

final class SoundProfileTests: XCTestCase {
    private let text = """
    Preamp: -6.3 dB
    Filter 1: ON LSC Fc 105 Hz Gain 6.5 dB Q 0.70
    Filter 2: ON PK Fc 1000 Hz Gain -2.7 dB Q 0.55
    Filter 3: OFF PK Fc 8445 Hz Gain 3.3 dB Q 1.61
    Filter 4: ON HSC Fc 10000 Hz Gain -3.1 dB Q 0.70
    """

    func testReadsTheTextFormat() throws {
        let profile = try XCTUnwrap(SoundProfile(text: text))
        XCTAssertEqual(profile.preamp, -6.3)
        XCTAssertEqual(profile.bands.map(\.kind), [.lowShelf, .peak, .highShelf])
        XCTAssertNil(SoundProfile(text: "hello\nthere"))
        XCTAssertEqual(SoundProfile(packed: "-6.3;L 105 6.5 0.70;P 1000 -2.7 0.55;H 10000 -3.1 0.70"), profile)
    }

    func testBandsDoWhatTheySay() {
        let peak = SoundProfile(bands: [SoundBand(kind: .peak, frequency: 1000, gain: 6, q: 1.41)])
        XCTAssertEqual(peak.response(at: 1000), 6, accuracy: 0.01)
        XCTAssertEqual(peak.response(at: 20), 0, accuracy: 0.1)
        let low = SoundProfile(bands: [SoundBand(kind: .lowShelf, frequency: 200, gain: 5, q: 0.7)])
        XCTAssertEqual(low.response(at: 10), 5, accuracy: 0.1)
        XCTAssertEqual(low.response(at: 15000), 0, accuracy: 0.1)
        let high = SoundProfile(bands: [SoundBand(kind: .highShelf, frequency: 4000, gain: -5, q: 0.7)])
        XCTAssertEqual(high.response(at: 20), 0, accuracy: 0.1)
        XCTAssertEqual(high.response(at: 22000), -5, accuracy: 0.2)
    }

    func testGraphicTurnsDownByItsHighestBand() {
        XCTAssertEqual(SoundProfile.graphic([0, 4, 0, 0, 0, 0, 0, 0, 0, -3]).preamp, -4)
        XCTAssertEqual(SoundProfile.graphic(Array(repeating: 0, count: 10)), SoundProfile())
    }

    func testFindsHeadphonesByDeviceName() {
        let names = ["Sony WH-1000XM4", "Sony WH-1000XM4 (ANC Off)", "Sony WF-1000XM4", "Sony WH-1000XM3", "Apple AirPods Pro",
                     "Apple AirPods", "Anker Soundcore Life Q30 (ANC off)", "Anker Soundcore Life Q30 (ANC on)", "Anker Soundcore P25i",
                     "Anker Soundcore P40i", "Bose 700", "Apple EarPods"]
        XCTAssertEqual(HeadphoneMatch.best(for: "WH-1000XM4", in: names), "Sony WH-1000XM4")
        XCTAssertEqual(HeadphoneMatch.best(for: "Ana's AirPods Pro", in: names), "Apple AirPods Pro")
        XCTAssertEqual(HeadphoneMatch.best(for: "Soundcore Life Q30", in: names), "Anker Soundcore Life Q30 (ANC on)")
        XCTAssertEqual(HeadphoneMatch.best(for: "EarPods (USB-C)", in: names), "Apple EarPods")
        XCTAssertEqual(HeadphoneMatch.best(for: "EarPods", in: names), "Apple EarPods")
        for other in ["soundcore P31i", "soundcore V20i", "soundcore Boom 2", "MacBook Pro Speakers", "External Headphones", "VA24EHF", "Soundcore"] {
            XCTAssertNil(HeadphoneMatch.best(for: other, in: names))
        }
    }

    func testGainAndLimiter() {
        XCTAssertEqual(SoundGain.factor(1), 1)
        XCTAssertEqual(SoundGain.factor(0), 0)
        XCTAssertEqual(SoundGain.factor(0.5), 0.25)
        XCTAssertEqual(SoundGain.factor(3), 3)
        XCTAssertEqual(SoundGain.limited(0.5), 0.5)
        XCTAssertLessThanOrEqual(SoundGain.limited(4), 1)
        XCTAssertEqual(SoundGain.limited(-4), -SoundGain.limited(4))
    }

    func testVolumeKeysGoIntoTheBoostAndBack() {
        var now = (level: 93.75, boost: 1.0), seen: [Double] = []
        for _ in 0..<6 {
            now = VolumeScale.step(level: now.level, boost: now.boost, up: true, fine: false)
            seen.append(VolumeScale.position(level: now.level, boost: now.boost))
        }
        XCTAssertEqual(seen, [0.75, 0.8125, 0.875, 0.9375, 1, 1])
        for _ in 0..<4 { now = VolumeScale.step(level: now.level, boost: now.boost, up: false, fine: false) }
        XCTAssertEqual(now.boost, 1)
        now = VolumeScale.step(level: now.level, boost: now.boost, up: false, fine: false)
        XCTAssertEqual(now.level, 93.75)
        XCTAssertEqual(VolumeScale.step(level: 50, boost: 2, up: false, fine: false).boost, 1)
        XCTAssertEqual(VolumeScale.split(0.76).boost, 1)
        XCTAssertEqual(VolumeScale.split(1).boost, 2)
        XCTAssertEqual(VolumeScale.split(0.375).level, 50)
    }
}
