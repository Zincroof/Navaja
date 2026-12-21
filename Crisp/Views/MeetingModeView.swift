import SwiftUI

/// Clean one-click, auto-reversible Meeting Mode configuration & live control sheet.
struct MeetingModeView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = MeetingModeService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Meeting Mode", systemImage: "video.badge.checkmark")
                    .font(.headline)
                Spacer()
                Text(service.isActive ? "Active" : "Auto-reversible")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(service.isActive ? Color.green : Color.secondary)
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            if let snapshot = service.snapshot {
                activeCard(snapshot: snapshot)
            } else {
                setupControls
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func activeCard(snapshot: MeetingModeCore.Snapshot) -> some View {
        let items = MeetingModeCore.activeRestoreItems(for: snapshot)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ready for your call")
                        .font(.subheadline.weight(.semibold))
                    Text(items.isEmpty ? "No system settings were changed." : "Will restore: \(items.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let remaining = service.remainingSeconds {
                    Text(MeetingModeCore.formatRemaining(remaining))
                        .font(.title3.monospacedDigit().weight(.semibold))
                }
            }
            .padding(12)
            .background(Color.green.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.green.opacity(0.25))
            )

            HStack(spacing: 8) {
                if snapshot.autoEndMinutes > 0 {
                    Button("+15 min") {
                        service.extend(minutes: 15)
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button("End & Restore") {
                    service.stop()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var setupControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Snapshots your current settings and restores every change when you end Meeting Mode (or quit Navaja).")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Keep Mac awake", isOn: $service.options.keepAwake)
            Toggle("Disable grayscale for accurate color", isOn: $service.options.disableGrayscale)
            Toggle("Start with microphone muted", isOn: $service.options.muteMicOnStart)
            Toggle("Hide desktop icons (restarts Finder)", isOn: $service.options.hideDesktopIcons)

            HStack {
                Text("Auto-end timer")
                    .font(.subheadline)
                Spacer()
                Picker("Auto-end timer", selection: $service.options.autoEndMinutes) {
                    Text("Manual").tag(0)
                    ForEach(MeetingModeCore.allowedAutoEndChoices.filter { $0 > 0 }, id: \.self) { minutes in
                        Text("\(minutes) min").tag(minutes)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }
            .padding(.top, 4)

            HStack {
                let tags = MeetingModeCore.summaryTags(for: service.options)
                Text(tags.isEmpty ? "Select at least one action" : tags.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Start Meeting Mode") {
                    service.start()
                }
                .buttonStyle(.borderedProminent)
                .disabled(MeetingModeCore.summaryTags(for: service.options).isEmpty)
            }
            .padding(.top, 4)
        }
    }
}
