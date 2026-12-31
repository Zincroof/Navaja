import ApplicationServices
import SwiftUI

struct SpaceScenarioView: View {
    @ObservedObject private var service = SpaceScenarioService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var newScenarioName: String = ""
    @State private var newSpaceLabel: String = ""
    @State private var newNamedSpaceText: String = ""
    @State private var expandedScenarioID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Named Spaces & Scenarios")
                        .font(.title3.weight(.semibold))
                    Text("Capture and restore displays, audio, wallpapers, apps, and windows in one click.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            // Capture bar
            HStack(spacing: 8) {
                TextField("Scenario name (e.g. Desk Coding)", text: $newScenarioName)
                    .textFieldStyle(.roundedBorder)
                TextField("Space label (optional)", text: $newSpaceLabel)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Button {
                    let name = newScenarioName.trimmingCharacters(in: .whitespacesAndNewlines)
                    _ = service.captureCurrentScenario(
                        name: name.isEmpty ? "My Setup" : name,
                        spaceLabel: newSpaceLabel
                    )
                    newScenarioName = ""
                    newSpaceLabel = ""
                } label: {
                    Label("Capture Setup", systemImage: "camera.viewfinder")
                }
                .buttonStyle(.borderedProminent)
            }

            // Named Spaces quick bar
            VStack(alignment: .leading, spacing: 6) {
                Text("Named Spaces")
                    .font(.subheadline.weight(.medium))

                HStack(spacing: 8) {
                    TextField("Name a Space (e.g. Code, Comms, Research)", text: $newNamedSpaceText)
                        .textFieldStyle(.roundedBorder)
                    Button("Add Space") {
                        service.addNamedSpace(name: newNamedSpaceText)
                        newNamedSpaceText = ""
                    }
                    .disabled(newNamedSpaceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !service.config.namedSpaces.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(service.config.namedSpaces) { space in
                                namedSpaceChip(space)
                            }
                        }
                    }
                }
            }

            // Scenarios list
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Saved Scenarios (\(service.config.scenarios.count))")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Toggle(
                        "Auto-apply on monitor match",
                        isOn: Binding(
                            get: { service.config.autoApplyByDisplaySet },
                            set: { service.setAutoApplyByDisplaySet($0) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .font(.caption)
                }

                if service.config.scenarios.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "rectangle.3.group")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("No scenarios saved yet. Arrange your monitors, audio, and apps, then click Capture Setup.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(Color.primary.opacity(0.03))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(service.config.scenarios) { scenario in
                                scenarioRow(scenario)
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                }
            }

            if !AXIsProcessTrusted() {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Grant Accessibility permission in System Settings to also capture and restore window positions.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if let status = service.lastStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 580)
    }

    private func namedSpaceChip(_ space: SpaceScenarioCore.NamedSpace) -> some View {
        HStack(spacing: 6) {
            Button {
                Task { await service.activateNamedSpace(space) }
            } label: {
                HStack(spacing: 4) {
                    Text("Space \(space.index): \(space.name)")
                        .font(.caption.weight(.medium))
                    if space.scenarioID != nil {
                        Image(systemName: "play.fill")
                            .font(.caption2)
                    }
                }
            }
            .buttonStyle(.borderless)
            .help("Switch to Space \(space.index) (requires Mission Control ⌃\(space.index) shortcut) and apply linked scenario")
            Menu {
                Button("No Linked Scenario") {
                    var copy = space
                    copy.scenarioID = nil
                    service.updateNamedSpace(copy)
                }
                ForEach(service.config.scenarios) { scenario in
                    Button("Link: \(scenario.name)") {
                        var copy = space
                        copy.scenarioID = scenario.id
                        service.updateNamedSpace(copy)
                    }
                }
                Divider()
                Button("Remove Space", role: .destructive) {
                    service.removeNamedSpace(id: space.id)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.caption)
            }
            .accessibilityLabel("More")
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.accentColor.opacity(0.10))
        .clipShape(Capsule())
    }

    private func scenarioRow(_ scenario: SpaceScenarioCore.Scenario) -> some View {
        let isActive = service.config.activeScenarioID == scenario.id
        let isExpanded = expandedScenarioID == scenario.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: scenario.symbol)
                    .foregroundStyle(isActive ? Color.accentColor : .secondary)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(scenario.name)
                            .font(.callout.weight(.medium))
                        if !scenario.spaceLabel.isEmpty {
                            Text(scenario.spaceLabel)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.15))
                                .clipShape(Capsule())
                        }
                        if scenario.autoApplyOnDisplayTopology {
                            Image(systemName: "bolt.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .help("Auto-applies when these displays connect")
                        }
                    }
                    Text(SpaceScenarioCore.summaryLine(for: scenario))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    Task { await service.applyScenario(id: scenario.id) }
                } label: {
                    Text(isActive ? "Re-Apply" : "Apply")
                }
                .controlSize(.small)
                .disabled(service.isApplying)

                Button {
                    expandedScenarioID = isExpanded ? nil : scenario.id
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "slider.horizontal.3")
                }
                .buttonStyle(.borderless)
                .help("Configure layers").accessibilityLabel("Configure layers")
            }

            if isExpanded {
                Divider()
                HStack(spacing: 12) {
                    layerToggle("Displays", scenario: scenario, keyPath: \.restoreDisplays)
                    layerToggle("Audio", scenario: scenario, keyPath: \.restoreAudio)
                    layerToggle("Wallpapers", scenario: scenario, keyPath: \.restoreWallpapers)
                    layerToggle("Apps", scenario: scenario, keyPath: \.restoreApps)
                    layerToggle("Windows", scenario: scenario, keyPath: \.restoreWindows)
                }
                .font(.caption)

                HStack(spacing: 12) {
                    layerToggle("Hide other apps", scenario: scenario, keyPath: \.hideOtherApps)
                    layerToggle("Auto-apply when these monitors connect", scenario: scenario, keyPath: \.autoApplyOnDisplayTopology)
                    Spacer()
                    Button("Re-Capture") {
                        service.recaptureScenario(id: scenario.id)
                    }
                    .controlSize(.small)
                    Button("Delete", role: .destructive) {
                        service.deleteScenario(id: scenario.id)
                    }
                    .controlSize(.small)
                }
                .font(.caption)
            }
        }
        .padding(10)
        .background(isActive ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func layerToggle(
        _ title: String,
        scenario: SpaceScenarioCore.Scenario,
        keyPath: WritableKeyPath<SpaceScenarioCore.Scenario, Bool>
    ) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { scenario[keyPath: keyPath] },
                set: { newValue in
                    var copy = scenario
                    copy[keyPath: keyPath] = newValue
                    service.updateScenario(copy)
                }
            )
        )
        .toggleStyle(.checkbox)
    }
}
