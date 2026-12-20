import AppKit
import SwiftUI

/// On-demand screen color dropper using macOS's native NSColorSampler.
/// Zero background cost, zero timers, and zero Screen Recording permission required.
@MainActor
final class ColorDropperService: ObservableObject {
    static let shared = ColorDropperService()

    enum OutputFormat: String, CaseIterable, Identifiable {
        case hex = "HEX"
        case rgb = "RGB"
        case swiftUI = "SwiftUI"

        var id: String { rawValue }
    }

    struct Swatch: Identifiable, Equatable {
        let id: UUID
        let hex: String
        let rgb: String
        let swiftUI: String
        let red: Double
        let green: Double
        let blue: Double

        func value(for format: OutputFormat) -> String {
            switch format {
            case .hex: hex
            case .rgb: rgb
            case .swiftUI: swiftUI
            }
        }
    }

    private static let formatKey = "navaja.colorDropper.format"
    private static let maxSwatches = 8

    @Published var format: OutputFormat = {
        let raw = UserDefaults.standard.string(forKey: formatKey) ?? OutputFormat.hex.rawValue
        return OutputFormat(rawValue: raw) ?? .hex
    }() {
        didSet {
            UserDefaults.standard.set(format.rawValue, forKey: Self.formatKey)
        }
    }

    @Published private(set) var recent: [Swatch] = []
    @Published private(set) var isSampling = false

    private let sampler = NSColorSampler()

    private init() {}

    func pickColor() {
        guard !isSampling else { return }
        isSampling = true
        sampler.show { [weak self] selected in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSampling = false
                guard let color = selected?.usingColorSpace(.sRGB) else { return }
                let r = Double(min(max(color.redComponent, 0), 1))
                let g = Double(min(max(color.greenComponent, 0), 1))
                let b = Double(min(max(color.blueComponent, 0), 1))
                let ri = Int((r * 255).rounded())
                let gi = Int((g * 255).rounded())
                let bi = Int((b * 255).rounded())
                let swatch = Swatch(
                    id: UUID(),
                    hex: String(format: "#%02X%02X%02X", ri, gi, bi),
                    rgb: "rgb(\(ri), \(gi), \(bi))",
                    swiftUI: String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b),
                    red: r,
                    green: g,
                    blue: b
                )
                self.recent.removeAll { $0.hex == swatch.hex }
                self.recent.insert(swatch, at: 0)
                if self.recent.count > Self.maxSwatches {
                    self.recent.removeLast(self.recent.count - Self.maxSwatches)
                }
                self.copy(swatch)
            }
        }
    }

    func copy(_ swatch: Swatch) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(swatch.value(for: format), forType: .string)
    }

    func clear() {
        recent.removeAll()
    }
}
