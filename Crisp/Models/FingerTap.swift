import Foundation

/// Tells a short tap with three fingers from swipes, clicks and resting hands.
struct FingerTap {
    struct Finger: Equatable {
        let id: Int32
        /// 0...1 across the trackpad.
        let x: Double, y: Double
    }

    static let fingers = 3
    /// From the first finger down to the last one up.
    static let longest = 0.35
    /// About 5 mm. A swipe goes further.
    static let farthest = 0.035

    private var began: Double?
    private var starts: [Int32: Finger] = [:]
    private var most = 0
    private var isSpoiled = false

    /// One report of the trackpad. True when it completes a tap.
    mutating func add(_ now: [Finger], at time: Double) -> Bool {
        guard !now.isEmpty else {
            defer { self = FingerTap() }
            guard let began else { return false }
            return !isSpoiled && most == Self.fingers && starts.count == Self.fingers && time - began <= Self.longest
        }
        if began == nil { began = time }
        most = max(most, now.count)
        for finger in now {
            guard let start = starts[finger.id] else { starts[finger.id] = finger; continue }
            if hypot(finger.x - start.x, finger.y - start.y) > Self.farthest { isSpoiled = true }
        }
        return false
    }
}
