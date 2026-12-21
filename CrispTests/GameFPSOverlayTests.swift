import XCTest

final class GameFPSOverlayTests: XCTestCase {
    func testEnableCommandsIncludeCornerAndOptionalMinimalElements() {
        let full = GameFPSOverlayCore.Config(corner: .topLeft, minimalFPSOnly: false, restoreOnQuit: false)
        let fullCommands = GameFPSOverlayCore.enableCommands(for: full)
        XCTAssertTrue(fullCommands.contains(GameFPSOverlayCore.Command(
            executable: "/usr/bin/defaults",
            arguments: ["write", "-g", "MetalForceHudEnabled", "-bool", "YES"]
        )))
        XCTAssertTrue(fullCommands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["setenv", "MTL_HUD_ENABLED", "1"]
        )))
        XCTAssertTrue(fullCommands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["setenv", "MTL_HUD_ALIGNMENT", "topleft"]
        )))
        XCTAssertTrue(fullCommands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["unsetenv", "MTL_HUD_ELEMENTS"]
        )))

        let minimal = GameFPSOverlayCore.Config(corner: .bottomRight, minimalFPSOnly: true, restoreOnQuit: true)
        let minimalCommands = GameFPSOverlayCore.enableCommands(for: minimal)
        XCTAssertTrue(minimalCommands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["setenv", "MTL_HUD_ALIGNMENT", "bottomright"]
        )))
        XCTAssertTrue(minimalCommands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["setenv", "MTL_HUD_ELEMENTS", "fps"]
        )))
    }

    func testDisableCommandsCleanUpDefaultsAndEnvVars() {
        let commands = GameFPSOverlayCore.disableCommands()
        XCTAssertEqual(commands.count, 4)
        XCTAssertEqual(commands[0], GameFPSOverlayCore.Command(
            executable: "/usr/bin/defaults",
            arguments: ["delete", "-g", "MetalForceHudEnabled"]
        ))
        XCTAssertTrue(commands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["unsetenv", "MTL_HUD_ENABLED"]
        )))
        XCTAssertTrue(commands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["unsetenv", "MTL_HUD_ALIGNMENT"]
        )))
        XCTAssertTrue(commands.contains(GameFPSOverlayCore.Command(
            executable: "/bin/launchctl",
            arguments: ["unsetenv", "MTL_HUD_ELEMENTS"]
        )))
    }

    func testLaunchGameCommandUsesOpenEnvWithoutShell() {
        let config = GameFPSOverlayCore.Config(corner: .topCenter, minimalFPSOnly: true, restoreOnQuit: false)
        let command = GameFPSOverlayCore.launchGameCommand(appPath: "/Applications/My Game.app", config: config)
        XCTAssertEqual(command.executable, "/usr/bin/open")
        XCTAssertEqual(command.arguments, [
            "--env", "MTL_HUD_ENABLED=1",
            "--env", "MTL_HUD_ALIGNMENT=topcenter",
            "--env", "MTL_HUD_ELEMENTS=fps",
            "/Applications/My Game.app",
        ])
    }

    func testParseDefaultsBoolAndStatusSummary() {
        XCTAssertTrue(GameFPSOverlayCore.parseDefaultsBool("1\n"))
        XCTAssertTrue(GameFPSOverlayCore.parseDefaultsBool("YES"))
        XCTAssertTrue(GameFPSOverlayCore.parseDefaultsBool(" true "))
        XCTAssertFalse(GameFPSOverlayCore.parseDefaultsBool("0\n"))
        XCTAssertFalse(GameFPSOverlayCore.parseDefaultsBool(""))

        XCTAssertEqual(
            GameFPSOverlayCore.statusSummary(isEnabled: false, corner: .topRight, minimalFPSOnly: false),
            "Off — zero overhead, no permissions"
        )
        XCTAssertEqual(
            GameFPSOverlayCore.statusSummary(isEnabled: true, corner: .bottomLeft, minimalFPSOnly: true),
            "Active · Bottom Left · FPS only"
        )
    }
}
