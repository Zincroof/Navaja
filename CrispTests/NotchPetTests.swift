import XCTest

final class NotchPetTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testAdvanceDecaysAwakeAndRecoversWhileSleeping() {
        let awake = NotchPetCore.PetState(hunger: 80, happiness: 80, energy: 80, isSleeping: false, xp: 0, lastUpdated: start, bornAt: start)
        let afterTwoHours = NotchPetCore.advance(awake, to: start.addingTimeInterval(7200))
        XCTAssertEqual(afterTwoHours.hunger, 72, accuracy: 0.01)
        XCTAssertEqual(afterTwoHours.happiness, 74, accuracy: 0.01)
        XCTAssertEqual(afterTwoHours.energy, 75, accuracy: 0.01)

        var sleepy = afterTwoHours
        sleepy.energy = 86 // needs exactly 1 hour to reach 100
        sleepy.isSleeping = true
        let afterThreeHours = NotchPetCore.advance(sleepy, to: afterTwoHours.lastUpdated.addingTimeInterval(3 * 3600))
        // 1h sleeping (+14 energy -> 100, -2 hunger) + 2h awake (-5 energy -> 95, -8 hunger)
        XCTAssertEqual(afterThreeHours.energy, 95, accuracy: 0.01)
        XCTAssertEqual(afterThreeHours.hunger, 62, accuracy: 0.01)
        XCTAssertFalse(afterThreeHours.isSleeping, "Pet wakes automatically once fully rested")

        // Pat XP cooldown prevents instant spam-leveling
        let lowMood = NotchPetCore.PetState(hunger: 80, happiness: 40, energy: 80, isSleeping: false, xp: 0, lastUpdated: start, bornAt: start)
        let (patted1, _) = NotchPetCore.pat(lowMood, at: start)
        let (patted2, _) = NotchPetCore.pat(patted1, at: start.addingTimeInterval(10))
        XCTAssertEqual(patted1.xp, 3)
        XCTAssertEqual(patted2.xp, 3, "Repeated pats inside 10 min cooldown do not grant extra XP")
    }

    func testFeedPlayPatAndGrowthStages() {
        var pet = NotchPetCore.PetState(hunger: 50, happiness: 50, energy: 50, isSleeping: false, xp: 0, lastUpdated: start, bornAt: start)
        XCTAssertEqual(pet.stage, .egg)

        let (fed, feedRes) = NotchPetCore.feed(pet, at: start)
        XCTAssertEqual(feedRes, .fed)
        XCTAssertEqual(fed.hunger, 78, accuracy: 0.01)
        XCTAssertEqual(fed.xp, 6)

        let (played, playRes) = NotchPetCore.play(fed, at: start)
        XCTAssertEqual(playRes, .played)
        XCTAssertEqual(played.xp, 15)
        XCTAssertEqual(played.stage, .baby)

        var exhausted = played
        exhausted.energy = 5
        let (_, tiredRes) = NotchPetCore.play(exhausted, at: start)
        XCTAssertEqual(tiredRes, .tooTired)

        pet.xp = 125
        XCTAssertEqual(pet.stage, .adult)
    }

    func testSpritesAreUniform8x8Grids() {
        for species in NotchPetCore.Species.allCases {
            for stage in [NotchPetCore.Stage.egg, .adult] {
                for frame in 0...1 {
                    let grid = NotchPetCore.sprite(species: species, stage: stage, frame: frame)
                    XCTAssertEqual(grid.count, 8)
                    XCTAssertTrue(grid.allSatisfy { $0.count == 8 })
                }
            }
        }
    }
}
