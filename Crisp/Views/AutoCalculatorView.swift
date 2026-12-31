import AppKit
import SwiftUI

/// Compact offline calculator & list-sum sheet. Zero permissions, zero background cost.
struct AutoCalculatorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input: String = ""
    @State private var copied = false

    private var evaluation: AutoCalculatorService.Evaluation? {
        AutoCalculatorService.evaluate(input)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Calculator")
                    .font(.headline)
                Spacer()
                Button("Read Clipboard") {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        input = text
                        copied = false
                    }
                }
                .controlSize(.small)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }

            Text("Type 125 * 1.13 or 5 miles in km, or paste a list of numbers to add them up.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $input)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 110, maxHeight: 180)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.25))
                )
                .onChange(of: input) { _, _ in copied = false }

            HStack(spacing: 10) {
                if let evaluation {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(for: evaluation.kind))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(verbatim: evaluation.formatted)
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button(copied ? "Copied" : "Copy Result") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(evaluation.formatted, forType: .string)
                        copied = true
                    }
                    .controlSize(.small)
                } else {
                    Text(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "Ready."
                         : "Type a sum, a conversion, or one number per line.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .frame(minHeight: 40)
            .padding(10)
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(16)
        .frame(width: 400)
    }

    private func label(for kind: AutoCalculatorService.Evaluation.Kind) -> String {
        switch kind {
        case .expression: "Result"
        case .listSum(let count): String(localized: "Sum of \(count) numbers")
        case .conversion(let detail): detail
        }
    }
}
