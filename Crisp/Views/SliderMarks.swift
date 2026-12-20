import SwiftUI

/// Small upright lines on a slider where the hardware's own range starts and ends, so
/// going below or above it is visible. Positions run 0...1 between the insets.
struct SliderMarks: View {
    let positions: [Double]
    /// Half the knob's width on a live slider, whose centre never reaches the track's ends.
    var inset: CGFloat = 0
    var height: CGFloat = 8
    var color = Color.secondary.opacity(0.55)

    var body: some View {
        GeometryReader { geo in
            ForEach(positions, id: \.self) { position in
                RoundedRectangle(cornerRadius: 0.75)
                    .fill(color)
                    .frame(width: 1.5, height: height)
                    .position(x: inset + (geo.size.width - inset * 2) * position, y: geo.size.height / 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
