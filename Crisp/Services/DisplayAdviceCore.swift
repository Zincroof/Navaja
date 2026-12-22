import Foundation

/// Explains in plain words why a display is slower or less sharp than it could be.
enum DisplayAdviceCore {
    struct Mode: Equatable, Sendable {
        var id: Int32
        var width: Int, height: Int
        var pixelWidth: Int
        var refresh: Double
        var isHiDPI: Bool { pixelWidth > width }
        fileprivate func isSameSize(as other: Mode) -> Bool { width == other.width && height == other.height }
    }

    enum Note: Equatable, Sendable {
        /// The same picture, only smoother.
        case faster(Mode)
        /// Faster only at another size, so the link probably cannot carry this one at that speed.
        case fasterAtOtherSize(Mode)
        /// The same size, drawn with more pixels.
        case sharper(Mode)
        /// The picture is drawn at `from` pixels and scaled to the panel's `to`.
        case scaled(from: Int, to: Int)
    }

    static func notes(current: Mode, modes: [Mode], nativeWidth: Int, isBuiltin: Bool) -> [Note] {
        var notes: [Note] = []
        let sameSize = modes.filter { $0.isSameSize(as: current) }
        // 0 means "the display's own", so nothing can be said about it.
        if current.refresh > 0 {
            let clearlyFaster = { (mode: Mode) in mode.refresh > current.refresh + 5 }
            if let best = sameSize.filter({ $0.pixelWidth == current.pixelWidth && clearlyFaster($0) }).max(by: { $0.refresh < $1.refresh }) {
                notes.append(.faster(best))
            } else if let best = modes.filter({ clearlyFaster($0) && $0.width * 2 >= current.width })
                .max(by: { ($0.refresh.rounded(), $0.width, $0.pixelWidth) < ($1.refresh.rounded(), $1.width, $1.pixelWidth) }) {
                notes.append(.fasterAtOtherSize(best))
            }
        }
        if !current.isHiDPI, let sharp = sameSize.filter({ $0.isHiDPI && ($0.refresh == 0 || $0.refresh > current.refresh - 1) }).max(by: { $0.refresh < $1.refresh }) {
            notes.append(.sharper(sharp))
        }
        // Built-in panels are made to run scaled.
        if !isBuiltin, nativeWidth > 0, current.pixelWidth != nativeWidth, current.pixelWidth * 2 != nativeWidth {
            notes.append(.scaled(from: current.pixelWidth, to: nativeWidth))
        }
        return notes
    }

    /// USB 3 radio noise sits on the same band as Bluetooth.
    static func mayDisturbBluetooth(usbSpeeds: [UInt64], playsOverBluetooth: Bool) -> Bool {
        playsOverBluetooth && usbSpeeds.contains { $0 >= 5_000_000_000 }
    }
}
