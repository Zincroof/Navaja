import Foundation

enum ProfileChoice: Codable, Hashable {
    /// The headphones' own profile, if the device's name tells which they are.
    case automatic
    case flat, graphic
    case named(String)
}

/// What one output does to everything it plays. Saved by device, so it returns with it.
struct OutputSound: Codable, Equatable {
    var boost = 1.0
    var profile = ProfileChoice.automatic
    var graphic = Array(repeating: 0.0, count: SoundProfile.graphicFrequencies.count)
    /// Both sides play the same.
    var isMono = false
    /// -1 is only the left side, 1 only the right.
    var balance = 0.0

    init() {}

    /// Keeps what was saved before a setting was added.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        boost = try saved.decodeIfPresent(Double.self, forKey: .boost) ?? boost
        profile = try saved.decodeIfPresent(ProfileChoice.self, forKey: .profile) ?? profile
        graphic = try saved.decodeIfPresent([Double].self, forKey: .graphic) ?? graphic
        isMono = try saved.decodeIfPresent(Bool.self, forKey: .isMono) ?? isMono
        balance = min(1, max(-1, try saved.decodeIfPresent(Double.self, forKey: .balance) ?? balance))
    }
}
