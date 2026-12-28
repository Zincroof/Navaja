import Foundation

/// Persists and drives the Notch Pet state. Performs zero background polling —
/// vitals advance lazily from elapsed wall-clock time whenever the pet is viewed or interacted with.
@MainActor
final class NotchPetService: ObservableObject {
    static let shared = NotchPetService()

    private static let storageKey = "navaja.notch.petState"

    @Published private(set) var state: NotchPetCore.PetState {
        didSet { save() }
    }
    @Published private(set) var reactionText: String?

    private var reactionTask: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(NotchPetCore.PetState.self, from: data) {
            self.state = decoded
        } else {
            self.state = NotchPetCore.PetState()
        }
    }

    func sync(now: Date = Date()) {
        let updated = NotchPetCore.advance(state, to: now)
        if updated != state {
            state = updated
        }
    }

    func feed() {
        let (next, result) = NotchPetCore.feed(state, at: Date())
        state = next
        showReaction(result)
    }

    func play() {
        let (next, result) = NotchPetCore.play(state, at: Date())
        state = next
        showReaction(result)
    }

    func pat() {
        let (next, result) = NotchPetCore.pat(state, at: Date())
        state = next
        showReaction(result)
    }

    func toggleSleep() {
        let (next, result) = NotchPetCore.toggleSleep(state, at: Date())
        state = next
        showReaction(result)
    }

    func setSpecies(_ species: NotchPetCore.Species) {
        sync()
        var copy = state
        copy.species = species
        state = copy
    }

    func reset(species: NotchPetCore.Species? = nil) {
        let now = Date()
        state = NotchPetCore.PetState(
            name: state.name,
            species: species ?? state.species,
            lastUpdated: now,
            bornAt: now
        )
        showBriefText(String(localized: "A fresh egg appeared!"))
    }

    private func showReaction(_ result: NotchPetCore.ActionResult) {
        switch result {
        case .fed: showBriefText(String(localized: "Yum! +Fullness"))
        case .played: showBriefText(String(localized: "Fun! +XP"))
        case .patted: showBriefText(String(localized: "Happy ♥"))
        case .tooTired: showBriefText(String(localized: "Too sleepy — needs a nap"))
        case .slept: showBriefText(String(localized: "Zzz…"))
        case .woke: showBriefText(String(localized: "Good morning!"))
        }
    }

    private func showBriefText(_ text: String) {
        reactionTask?.cancel()
        reactionText = text
        reactionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.reactionText = nil
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
