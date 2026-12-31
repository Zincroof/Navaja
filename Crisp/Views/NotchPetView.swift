import SwiftUI

/// Pocket-style virtual pet living inside the Notch panel.
struct NotchPetView: View {
    @ObservedObject private var pet = NotchPetService.shared

    private var tint: Color {
        switch pet.state.species {
        case .cat: return Color(red: 0.48, green: 0.92, blue: 0.72)
        case .fox: return Color(red: 1.0, green: 0.64, blue: 0.32)
        case .dragon: return Color(red: 0.72, green: 0.56, blue: 1.0)
        case .bot: return Color(red: 0.36, green: 0.82, blue: 1.0)
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            // Retro LCD pet viewport
            VStack(spacing: 6) {
                TimelineView(.periodic(from: .now, by: 0.7)) { context in
                    let frame = pet.state.isSleeping ? 0 : Int(context.date.timeIntervalSinceReferenceDate / 0.7) % 2
                    let grid = NotchPetCore.sprite(species: pet.state.species, stage: pet.state.stage, frame: frame)
                    ZStack(alignment: .topTrailing) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(tint.opacity(0.10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(tint.opacity(0.28), lineWidth: 1)
                            )
                        Canvas { ctx, size in
                            let rows = grid.count
                            let cols = grid.first?.count ?? 8
                            let cell = min(size.width / CGFloat(cols), size.height / CGFloat(rows))
                            let xOff = (size.width - cell * CGFloat(cols)) / 2
                            let yOff = (size.height - cell * CGFloat(rows)) / 2
                            for (r, row) in grid.enumerated() {
                                for (c, ch) in row.enumerated() where ch == "#" {
                                    let rect = CGRect(
                                        x: xOff + CGFloat(c) * cell + 0.5,
                                        y: yOff + CGFloat(r) * cell + 0.5,
                                        width: max(1, cell - 1),
                                        height: max(1, cell - 1)
                                    )
                                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(tint))
                                }
                            }
                        }
                        .padding(10)

                        if pet.state.isSleeping {
                            Text("zZ")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(tint.opacity(0.85))
                                .padding(6)
                        }
                    }
                    .frame(width: 84, height: 84)
                }

                HStack(spacing: 4) {
                    Text(pet.state.species.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("· \(pet.state.stage.label)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            // Vitals & Actions
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(pet.reactionText ?? pet.state.mood.label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(pet.reactionText != nil ? tint : .white)
                        .lineLimit(1)
                    Spacer()
                    Text("\(pet.state.xp) XP")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Menu {
                        ForEach(NotchPetCore.Species.allCases) { species in
                            Button(species.displayName) { pet.setSpecies(species) }
                        }
                        Divider()
                        Button("Start New Egg", role: .destructive) { pet.reset() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("More")
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                VStack(spacing: 4) {
                    vitalBar("Full", value: pet.state.hunger, color: .green)
                    vitalBar("Mood", value: pet.state.happiness, color: .pink)
                    vitalBar("Rest", value: pet.state.energy, color: .cyan)
                }

                HStack(spacing: 6) {
                    petButton("fork.knife", "Feed") { pet.feed() }
                    petButton("gamecontroller.fill", "Play") { pet.play() }
                    petButton("heart.fill", "Pat") { pet.pat() }
                    petButton(pet.state.isSleeping ? "sun.max.fill" : "moon.zzz.fill",
                              pet.state.isSleeping ? "Wake" : "Nap") { pet.toggleSleep() }
                }
            }
        }
        .padding(.vertical, 12)
        .task {
            pet.sync()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                pet.sync()
            }
        }
    }

    private func vitalBar(_ label: String, value: Double, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule()
                        .fill(value < 25 ? Color.orange : color)
                        .frame(width: max(2, geo.size.width * CGFloat(value / 100.0)))
                }
            }
            .frame(height: 5)
        }
    }

    private func petButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
