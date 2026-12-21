import SwiftUI

struct FamilyModeView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var displayManager: DisplayManager
    @ObservedObject private var family = FamilyModeService.shared

    @State private var newPIN = ""
    @State private var unlockPIN = ""
    @State private var showingPINPrompt = false
    @State private var pendingAction: PendingPINAction?

    private enum PendingPINAction {
        case stop
        case extend
        case removePIN
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Form {
                statusSection
                timerSection
                dnsSection
                safetySection
                pinSection
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
        .frame(width: 520, height: 620)
        .sheet(isPresented: $showingPINPrompt) {
            pinPromptSheet
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Family & Kid Mode")
                    .font(.headline)
                Text("Safe DNS profile generator, session timer, ear-safe volume cap, and bedtime wind-down.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(14)
    }

    private var statusSection: some View {
        Section {
            HStack {
                Circle()
                    .fill(family.isActive ? Color.green : Color.secondary.opacity(0.35))
                    .frame(width: 9, height: 9)
                Text(family.isActive ? "Active" : "Inactive")
                    .fontWeight(.medium)
                Spacer()
                if family.isActive && family.timerEnabled {
                    Text(FamilyModeCore.formatRemaining(family.secondsRemaining))
                        .font(.title3.monospacedDigit().weight(.semibold))
                }
            }
            if let warning = family.warningBanner {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if let status = family.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var timerSection: some View {
        Section("Session Timer") {
            Toggle("Enable Session Timer", isOn: $family.timerEnabled)
                .disabled(family.isActive)
            if family.timerEnabled {
                Picker("Duration", selection: $family.durationMinutes) {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { mins in
                        Text("\(mins) minutes").tag(mins)
                    }
                }
                .disabled(family.isActive)
                Picker("When Time's Up", selection: $family.expiryAction) {
                    ForEach(FamilyModeCore.ExpiryAction.allCases) { action in
                        Text(action.title).tag(action)
                    }
                }
                .disabled(family.isActive)
                if family.isActive {
                    HStack {
                        Text("Need a bit more time?")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("+10 min") {
                            requestAction(.extend)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var dnsSection: some View {
        Section {
            Picker("Filter Preset", selection: $family.dnsPreset) {
                ForEach(FamilyModeCore.DNSPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            if family.dnsPreset == .nextDNS {
                TextField("NextDNS Profile ID (e.g. a1b2c3)", text: $family.nextDNSID)
                    .textFieldStyle(.roundedBorder)
            }
            Toggle("Lock profile removal (for Standard accounts)", isOn: $family.disallowProfileRemoval)
            HStack {
                Button("Apply DNS Now") {
                    family.applySelectedDNS()
                }
                Spacer()
                Button("Export .mobileconfig…") {
                    family.exportMobileConfig()
                }
            }
        } header: {
            Text("Tamper-Resistant DNS")
        } footer: {
            Text("For tamper-proof blocking, export the .mobileconfig file, install it once as Admin in System Settings → Profiles, and have your child use a Standard (non-admin) macOS account.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var safetySection: some View {
        Section("Ear Safety & Wind-Down") {
            Toggle("Volume Ceiling", isOn: $family.volumeCeilingEnabled)
                .disabled(family.isActive)
            if family.volumeCeilingEnabled {
                LabeledContent("Max Volume: \(family.volumeCeilingPercent)%") {
                    Slider(
                        value: Binding(
                            get: { Double(family.volumeCeilingPercent) },
                            set: { family.volumeCeilingPercent = Int($0.rounded()) }
                        ),
                        in: 20...100,
                        step: 5
                    )
                    .frame(width: 150)
                }
            }
            Toggle("Bedtime Brightness Cap", isOn: $family.bedtimeDimEnabled)
                .disabled(family.isActive)
            if family.bedtimeDimEnabled {
                LabeledContent("Max Brightness: \(family.bedtimeDimPercent)%") {
                    Slider(
                        value: Binding(
                            get: { Double(family.bedtimeDimPercent) },
                            set: { family.bedtimeDimPercent = Int($0.rounded()) }
                        ),
                        in: 15...80,
                        step: 5
                    )
                    .frame(width: 150)
                }
                .disabled(family.isActive)
            }
            if GrayscaleService.shared.isSupported {
                Toggle("Grayscale Wind-Down", isOn: $family.grayscaleEnabled)
                    .disabled(family.isActive)
            }
        }
    }

    private var pinSection: some View {
        Section {
            if family.hasPIN {
                HStack {
                    Label("Parent PIN is enabled", systemImage: "lock.fill")
                        .font(.caption)
                    Spacer()
                    Button("Remove PIN") {
                        requestAction(.removePIN)
                    }
                    .controlSize(.small)
                }
            } else {
                HStack {
                    SecureField("Set 4+ digit parent PIN", text: $newPIN)
                        .textFieldStyle(.roundedBorder)
                    Button("Save PIN") {
                        if family.setPIN(newPIN) {
                            newPIN = ""
                        }
                    }
                    .disabled(newPIN.trimmingCharacters(in: .whitespacesAndNewlines).count < 4)
                }
            }
        } header: {
            Text("Parent PIN")
        } footer: {
            Text("Stored locally as a salted SHA-256 hash. Required to stop Family Mode or add +10 min when set.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack {
            Text("100% offline · zero permissions")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if family.isActive {
                Button("Stop Family Mode") {
                    requestAction(.stop)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button("Start Family Mode") {
                    family.start(displays: displayManager.displays)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
    }

    private var pinPromptSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enter Parent PIN")
                .font(.headline)
            SecureField("Parent PIN", text: $unlockPIN)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") {
                    unlockPIN = ""
                    pendingAction = nil
                    showingPINPrompt = false
                }
                Button("Confirm") {
                    performPendingAction(with: unlockPIN)
                    unlockPIN = ""
                    pendingAction = nil
                    showingPINPrompt = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(unlockPIN.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 280)
    }

    private func requestAction(_ action: PendingPINAction) {
        if family.hasPIN {
            pendingAction = action
            unlockPIN = ""
            showingPINPrompt = true
        } else {
            pendingAction = action
            performPendingAction(with: "")
            pendingAction = nil
        }
    }

    private func performPendingAction(with pin: String) {
        guard let action = pendingAction else { return }
        switch action {
        case .stop:
            _ = family.stop(pin: pin, displays: displayManager.displays)
        case .extend:
            _ = family.extendTimer(minutes: 10, pin: pin)
        case .removePIN:
            _ = family.removePIN(currentPIN: pin)
        }
    }
}
