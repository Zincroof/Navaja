import SwiftUI

/// Settings > General > Fine-Tune Each Display. The displays show the chosen level meanwhile.
struct CombinedTuningView: View {
    let displays: [DisplayInfo]
    @ObservedObject private var settings = SettingsService.shared
    @State private var level = CombinedTrim.Level.medium
    /// The level from before, for the way out.
    @State private var before: Double?
    @Environment(\.dismiss) private var dismiss

    private var control: CombinedBrightness { CombinedBrightness(displays: displays) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Fine-Tune Each Display").font(.headline)
                Text("Open the same white window on every display. Then move the sliders until they look alike, at all three levels.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Picker("Level", selection: $level) {
                Text("Dark").tag(CombinedTrim.Level.dark)
                Text("Medium").tag(CombinedTrim.Level.medium)
                Text("Bright").tag(CombinedTrim.Level.bright)
            }
            .pickerStyle(.segmented).labelsHidden()
            VStack(spacing: 12) { ForEach(displays, content: row) }
            if level == .bright {
                Text("A display at its maximum cannot go higher. Lower the others instead.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Reset All") {
                    displays.forEach { settings.combinedTrims[$0.displayUUID] = nil }
                    show()
                }
                .disabled(displays.allSatisfy { settings.combinedTrims[$0.displayUUID] == nil })
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            before = control.averageBrightness
            show()
        }
        .onChange(of: level) { _, _ in show() }
        .onDisappear { if let before { displays.forEach { control.setSmooth(before, for: $0) } } }
    }

    private func show() { displays.forEach { control.setSmooth(level.rawValue, for: $0) } }

    private func row(_ display: DisplayInfo) -> some View {
        let factor = settings.combinedTrims[display.displayUUID]?[level] ?? 1
        return HStack(spacing: 10) {
            Text(verbatim: display.name).lineLimit(1).frame(width: 140, alignment: .leading)
            Slider(value: Binding(get: { log2(factor) }, set: { set(abs($0) < 0.03 ? 1 : pow(2, $0), for: display) }), in: CombinedTrim.range)
                .accessibilityLabel(Text(verbatim: display.name))
            Text(factor - 1, format: .percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
    }

    private func set(_ factor: Double, for display: DisplayInfo) {
        var trim = settings.combinedTrims[display.displayUUID] ?? CombinedTrim()
        trim[level] = factor
        settings.combinedTrims[display.displayUUID] = trim == CombinedTrim() ? nil : trim
        Task { await control.setImmediate(level.rawValue, for: display) }
    }
}
