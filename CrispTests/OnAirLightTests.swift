import XCTest

final class OnAirLightTests: XCTestCase {
    func testOffReturnsNilEvenWhenMicIsLive() {
        let config = OnAirLightConfig(isEnabled: false)
        let result = OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: true,
            isMicMuted: false,
            isTesting: false,
            supportedEffects: [.steady, .breathing]
        )
        XCTAssertNil(result)
    }

    func testActiveMicProducesSteadyRedByDefault() {
        let config = OnAirLightConfig(isEnabled: true)
        let result = OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: true,
            isMicMuted: false,
            isTesting: false,
            supportedEffects: [.steady, .breathing]
        )
        XCTAssertEqual(result?.effect, .steady)
        XCTAssertEqual(result?.color, LogitechLighting.Color(red: 255, green: 0, blue: 0))
        XCTAssertEqual(result?.level, 1.0)
    }

    func testMutedMicSuppressesWhenOnlyWhenUnmutedIsTrue() {
        var config = OnAirLightConfig(isEnabled: true, onlyWhenUnmuted: true)
        XCTAssertNil(OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: true,
            isMicMuted: true,
            isTesting: false,
            supportedEffects: [.steady]
        ))

        config.onlyWhenUnmuted = false
        XCTAssertNotNil(OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: true,
            isMicMuted: true,
            isTesting: false,
            supportedEffects: [.steady]
        ))
    }

    func testBreathingFallsBackToSteadyWhenUnsupported() {
        let config = OnAirLightConfig(isEnabled: true, level: 0.02, breathe: true)
        let supported = OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: true,
            isMicMuted: false,
            isTesting: false,
            supportedEffects: [.steady, .breathing]
        )
        XCTAssertEqual(supported?.effect, .breathing)
        XCTAssertEqual(supported?.level, 0.15)

        let unsupported = OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: true,
            isMicMuted: false,
            isTesting: false,
            supportedEffects: [.steady]
        )
        XCTAssertEqual(unsupported?.effect, .steady)
    }

    func testTestPulseOverridesEvenWhenDisabled() {
        let config = OnAirLightConfig(isEnabled: false)
        let result = OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: false,
            isMicMuted: true,
            isTesting: true,
            supportedEffects: [.steady]
        )
        XCTAssertNotNil(result)
    }

    func testStatusSummaryCoversStates() {
        XCTAssertEqual(OnAirLightCore.statusSummary(isEnabled: false, isOnAir: false, isKeyboardConnected: false, hasInputMonitoring: false), "Off")
        XCTAssertEqual(OnAirLightCore.statusSummary(isEnabled: true, isOnAir: false, isKeyboardConnected: false, hasInputMonitoring: false), "On · Connect a Logitech keyboard")
        XCTAssertEqual(OnAirLightCore.statusSummary(isEnabled: true, isOnAir: false, isKeyboardConnected: true, hasInputMonitoring: false), "On · Needs Input Monitoring")
        XCTAssertEqual(OnAirLightCore.statusSummary(isEnabled: true, isOnAir: false, isKeyboardConnected: true, hasInputMonitoring: true), "Armed · Waiting for mic")
        XCTAssertEqual(OnAirLightCore.statusSummary(isEnabled: true, isOnAir: true, isKeyboardConnected: true, hasInputMonitoring: true), "ON AIR · Microphone live")
    }
}
