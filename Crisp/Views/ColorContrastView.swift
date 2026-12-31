import SwiftUI

/// Compact WCAG 2.1 color contrast checker with native eyedropper buttons.
struct ColorContrastView: View {
    @ObservedObject private var service = ColorContrastService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Color Contrast Checker")
                        .font(.title3.weight(.semibold))
                    Text("Check if text is easy to read on its background.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 12) {
                colorField(title: "Foreground", text: $service.foregroundHex, onPick: service.pickForeground)
                Button {
                    service.swap()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .help("Swap foreground and background")
                .accessibilityLabel("Swap foreground and background")
                .padding(.top, 16)
                colorField(title: "Background", text: $service.backgroundHex, onPick: service.pickBackground)
            }

            previewBanner

            if let result = service.currentResult {
                HStack(spacing: 10) {
                    Text(verbatim: result.formattedRatio)
                        .font(.system(size: 28, weight: .semibold).monospacedDigit())
                        .fixedSize()
                    Spacer()
                    badge("AA", pass: result.aaNormal)
                    badge("AA Large", pass: result.aaLarge)
                    badge("AAA", pass: result.aaaNormal)
                    badge("AAA Large", pass: result.aaaLarge)
                }
                .padding(.top, 2)
            } else {
                Text("Enter a color code, such as #111113.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(18)
        .frame(width: 500)
    }

    private func colorField(title: LocalizedStringKey, text: Binding<String>, onPick: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: ColorContrastService.nsColor(from: text.wrappedValue)))
                    .frame(width: 24, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.15)))
                TextField("#000000", text: text)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                Button {
                    onPick()
                } label: {
                    Image(systemName: "eyedropper")
                }
                .help("Pick color from screen")
                .accessibilityLabel("Pick color from screen")
            }
        }
    }

    private var previewBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The quick brown fox jumps over the lazy dog.")
                .font(.title3.weight(.semibold))
            Text("This is how normal text looks on your background.")
                .font(.body)
        }
        .foregroundStyle(Color(nsColor: ColorContrastService.nsColor(from: service.foregroundHex)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(nsColor: ColorContrastService.nsColor(from: service.backgroundHex)), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
    }

    private func badge(_ label: String, pass: Bool) -> some View {
        Text(pass ? "\(label): Pass" : "\(label): Fail")
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background((pass ? Color.green : Color.red).opacity(0.16), in: Capsule())
            .foregroundStyle(pass ? .green : .red)
    }
}
