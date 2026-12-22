import Foundation

/// The decisions behind the keyboard tweaks, kept apart from macOS so they can be tested.
enum KeyTweaksCore {
    /// Drops a letter that comes again right after its key was let go, as worn switches do.
    /// Remembers only when each key was last released, and only in memory.
    struct RepeatFilter {
        static let range = 10...100
        private var released: [Int: UInt64] = [:]
        private var dropped: Set<Int> = []

        /// Times are in nanoseconds. False: the press is not passed on.
        mutating func press(_ key: Int, at time: UInt64, isRepeat: Bool, limit milliseconds: Int) -> Bool {
            if isRepeat {
                // Held on purpose after all, so its release counts again.
                dropped.remove(key)
                return true
            }
            if let last = released[key], time >= last, time - last < UInt64(milliseconds) * 1_000_000 {
                dropped.insert(key)
                return false
            }
            dropped.remove(key)
            return true
        }

        mutating func release(_ key: Int, at time: UInt64) -> Bool {
            released[key] = time
            return dropped.remove(key) == nil
        }
    }

    /// One key that stands for several modifiers while held, and can do something else on its own.
    struct SuperKey {
        static let tap = 0.4, forgotten = 10.0
        private var since: Double?
        private var last = 0.0
        private var used = false

        mutating func press(now: Double) {
            if since == nil { (since, used) = (now, false) }
            last = now
        }

        /// Whether another key gets the modifiers. A release that never came (a password field hides it) ends by itself.
        mutating func covers(now: Double) -> Bool {
            guard since != nil else { return false }
            guard now - last < Self.forgotten else {
                since = nil
                return false
            }
            (last, used) = (now, true)
            return true
        }

        /// True when it was pressed alone and briefly.
        mutating func release(now: Double) -> Bool {
            defer { since = nil }
            guard let since else { return false }
            return !used && now - since < Self.tap
        }
    }

    // MARK: Caps Lock as another key

    static let source = "HIDKeyboardModifierMappingSrc", destination = "HIDKeyboardModifierMappingDst"
    static let capsLock = 0x7_0000_0039, f18 = 0x7_0000_006D

    /// The keyboard's changed keys with Caps Lock sent as F18, or nil when something else already changes it.
    static func adding(to mapping: [[String: Int]]) -> [[String: Int]]? {
        if let current = mapping.first(where: { $0[source] == capsLock }) { return current[destination] == f18 ? mapping : nil }
        return mapping + [[source: capsLock, destination: f18]]
    }

    /// The same without ours. Everything else stays.
    static func removing(from mapping: [[String: Int]]) -> [[String: Int]] {
        mapping.filter { !($0[source] == capsLock && $0[destination] == f18) }
    }
}
