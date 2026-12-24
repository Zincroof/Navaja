import CoreGraphics
import Foundation

/// How to record the screen.
struct RecordingOptions: Codable, Equatable {
    enum Source: String, Codable, CaseIterable, Identifiable {
        case area, window, display
        var id: String { rawValue }
    }

    var source = Source.area
    var framesPerSecond = 30
    var hasSound = false
    var hasMicrophone = false
    var showsPointer = true
    var showsClicks = false
    var showsKeys = false
    var countsDown = true

    var checked: RecordingOptions {
        var options = self
        if ![30, 60].contains(framesPerSecond) { options.framesPerSecond = 30 }
        return options
    }
}

enum RecordingPlan {
    /// H.264 plays everywhere, but Macs only make it up to this size.
    static let longestH264 = 4096, longest = 8192

    /// Even numbers, which video needs, and small enough to encode.
    static func pixels(_ size: CGSize, scale: Double) -> (width: Int, height: Int) {
        let width = max(size.width * scale, 2), height = max(size.height * scale, 2)
        let fit = min(1, Double(longest) / max(width, height))
        func even(_ value: Double) -> Int { max(2, Int((value * fit / 2).rounded(.down)) * 2) }
        return (even(width), even(height))
    }

    static func usesHEVC(_ pixels: (width: Int, height: Int)) -> Bool { max(pixels.width, pixels.height) > longestH264 }

    static func bitRate(_ pixels: (width: Int, height: Int), framesPerSecond: Int) -> Int {
        min(max(Int(Double(pixels.width * pixels.height * framesPerSecond) * 0.09), 2_000_000), 60_000_000)
    }

    /// AppKit counts from the bottom of all screens, recording from the top of one.
    static func onDisplay(_ area: CGRect, screen: CGRect) -> CGRect {
        let area = area.intersection(screen)
        guard !area.isNull else { return .zero }
        return CGRect(x: area.minX - screen.minX, y: screen.maxY - area.maxY, width: area.width, height: area.height).integral
            .intersection(CGRect(origin: .zero, size: screen.size))
    }

    static func between(_ a: CGPoint, _ b: CGPoint) -> CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }

    static func fileName(_ date: Date, timeZone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Navaja Recording \(format.string(from: date)).mp4"
    }
}

/// The frames of a GIF, which counts time in hundredths of a second.
struct GIFPlan: Equatable {
    static let most = 600
    let delay: Double
    let times: [Double]

    /// nil if it would have too many pictures.
    init?(from start: Double, to end: Double, framesPerSecond: Double) {
        guard end > start, framesPerSecond > 0 else { return nil }
        delay = max(0.02, (100 / framesPerSecond).rounded() / 100)
        let count = max(1, Int(((end - start) / delay).rounded()))
        guard count <= Self.most else { return nil }
        times = (0..<count).map { [delay] in start + Double($0) * delay }
    }

    static func longest(framesPerSecond: Double) -> Int { Int(Double(most) * (100 / framesPerSecond).rounded() / 100) }
}
