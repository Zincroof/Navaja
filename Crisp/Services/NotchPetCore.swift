import Foundation

/// Pure Foundation simulation for the Notch Pet — a lightweight, zero-background-CPU
/// pocket virtual pet whose vitals update from elapsed wall-clock time whenever viewed.
enum NotchPetCore {
    enum Species: String, Codable, CaseIterable, Identifiable, Sendable {
        case cat, fox, dragon, bot
        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .cat: return String(localized: "Cat")
            case .fox: return String(localized: "Fox")
            case .dragon: return String(localized: "Dragon")
            case .bot: return String(localized: "Bot")
            }
        }
    }

    enum Stage: String, Codable, Equatable, Sendable {
        case egg, baby, teen, adult

        var label: String {
            switch self {
            case .egg: return String(localized: "Egg")
            case .baby: return String(localized: "Baby")
            case .teen: return String(localized: "Teen")
            case .adult: return String(localized: "Adult")
            }
        }
    }

    enum Mood: String, Equatable, Sendable {
        case sleeping, hungry, tired, bored, ecstatic, happy

        var label: String {
            switch self {
            case .sleeping: return String(localized: "Napping…")
            case .hungry: return String(localized: "Hungry")
            case .tired: return String(localized: "Sleepy")
            case .bored: return String(localized: "Wants to play")
            case .ecstatic: return String(localized: "Thriving!")
            case .happy: return String(localized: "Content")
            }
        }
    }

    struct PetState: Codable, Equatable, Sendable {
        var name: String = "Pip"
        var species: Species = .cat
        /// 0...100 (100 = full)
        var hunger: Double = 80
        /// 0...100 (100 = overjoyed)
        var happiness: Double = 80
        /// 0...100 (100 = well rested)
        var energy: Double = 85
        var isSleeping: Bool = false
        var xp: Int = 0
        var lastUpdated: Date = Date()
        var bornAt: Date = Date()
        var lastPatAt: Date? = nil

        var stage: Stage {
            switch xp {
            case ..<15: return .egg
            case ..<50: return .baby
            case ..<120: return .teen
            default: return .adult
            }
        }

        var mood: Mood {
            if isSleeping { return .sleeping }
            if hunger < 25 { return .hungry }
            if energy < 25 { return .tired }
            if happiness < 25 { return .bored }
            if hunger >= 80 && happiness >= 80 && energy >= 75 { return .ecstatic }
            return .happy
        }
    }

    enum ActionResult: Equatable, Sendable {
        case fed
        case played
        case patted
        case tooTired
        case slept
        case woke
    }

    static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    /// Advances vitals based on elapsed wall-clock time since `lastUpdated`.
    /// Gentle rates ensure the pet feels alive without ever punishing the user.
    static func advance(_ state: PetState, to now: Date) -> PetState {
        let elapsedHours = max(0, now.timeIntervalSince(state.lastUpdated) / 3600.0)
        guard elapsedHours > 0 else { return state }

        var next = state
        if next.isSleeping {
            let hoursToFull = max(0, (100.0 - next.energy) / 14.0)
            let sleepHours = min(elapsedHours, hoursToFull)
            next.energy = clamp(next.energy + sleepHours * 14.0)
            next.hunger = clamp(next.hunger - sleepHours * 2.0)
            next.happiness = clamp(next.happiness - sleepHours * 1.0)
            if elapsedHours >= hoursToFull {
                next.isSleeping = false
                let awakeHours = elapsedHours - sleepHours
                if awakeHours > 0 {
                    next.hunger = clamp(next.hunger - awakeHours * 4.0)
                    next.happiness = clamp(next.happiness - awakeHours * 3.0)
                    next.energy = clamp(next.energy - awakeHours * 2.5)
                }
            }
        } else {
            next.hunger = clamp(next.hunger - elapsedHours * 4.0)
            next.happiness = clamp(next.happiness - elapsedHours * 3.0)
            next.energy = clamp(next.energy - elapsedHours * 2.5)
        }
        next.lastUpdated = now
        return next
    }

    static func feed(_ state: PetState, at now: Date) -> (PetState, ActionResult) {
        var next = advance(state, to: now)
        let neededFood = next.hunger < 95
        next.isSleeping = false
        next.hunger = clamp(next.hunger + 28)
        next.happiness = clamp(next.happiness + 5)
        if neededFood {
            next.xp += 6
        }
        next.lastUpdated = now
        return (next, .fed)
    }

    static func play(_ state: PetState, at now: Date) -> (PetState, ActionResult) {
        var next = advance(state, to: now)
        guard next.energy >= 12 else {
            return (next, .tooTired)
        }
        next.isSleeping = false
        next.happiness = clamp(next.happiness + 24)
        next.energy = clamp(next.energy - 12)
        next.hunger = clamp(next.hunger - 6)
        next.xp += 9
        next.lastUpdated = now
        return (next, .played)
    }

    static func pat(_ state: PetState, at now: Date) -> (PetState, ActionResult) {
        var next = advance(state, to: now)
        let neededLove = next.happiness < 96
        let cooldownElapsed = next.lastPatAt.map { now.timeIntervalSince($0) >= 600 } ?? true
        next.happiness = clamp(next.happiness + 10)
        if neededLove && cooldownElapsed {
            next.xp += 3
            next.lastPatAt = now
        }
        next.lastUpdated = now
        return (next, .patted)
    }

    static func toggleSleep(_ state: PetState, at now: Date) -> (PetState, ActionResult) {
        var next = advance(state, to: now)
        next.isSleeping.toggle()
        next.lastUpdated = now
        return (next, next.isSleeping ? .slept : .woke)
    }

    /// 8×8 monochrome pixel grid for each species / egg stage (each string is 8 chars: '#' = lit pixel).
    static func sprite(species: Species, stage: Stage, frame: Int) -> [String] {
        let bounce = frame % 2 == 1
        if stage == .egg {
            return bounce ? [
                "........",
                "...##...",
                "..####..",
                ".##..##.",
                ".######.",
                ".######.",
                "..####..",
                "........"
            ] : [
                "........",
                "........",
                "...##...",
                "..####..",
                ".##..##.",
                ".######.",
                ".######.",
                "..####.."
            ]
        }
        switch species {
        case .cat:
            return bounce ? [
                ".#....#.",
                ".##..##.",
                ".######.",
                ".#.##.#.",
                ".######.",
                "..####..",
                ".#.##.#.",
                "........"
            ] : [
                "........",
                ".#....#.",
                ".##..##.",
                ".######.",
                ".#.##.#.",
                ".######.",
                "..####..",
                ".#....#."
            ]
        case .fox:
            return bounce ? [
                "#......#",
                "##....##",
                ".######.",
                ".#.##.#.",
                "..####..",
                "...##...",
                "..#..#..",
                "........"
            ] : [
                "........",
                "#......#",
                "##....##",
                ".######.",
                ".#.##.#.",
                "..####..",
                "...##...",
                ".#....#."
            ]
        case .dragon:
            return bounce ? [
                "..#..#..",
                ".######.",
                "##.##.##",
                ".######.",
                "..####..",
                ".#.##.#.",
                "#......#",
                "........"
            ] : [
                "........",
                "..#..#..",
                ".######.",
                "##.##.##",
                ".######.",
                "..####..",
                ".#....#.",
                "..#..#.."
            ]
        case .bot:
            return bounce ? [
                "...##...",
                ".######.",
                ".#.##.#.",
                ".######.",
                ".#....#.",
                ".######.",
                "..#..#..",
                "........"
            ] : [
                "........",
                "...##...",
                ".######.",
                ".#.##.#.",
                ".######.",
                ".######.",
                "..#..#..",
                "..#..#.."
            ]
        }
    }
}
