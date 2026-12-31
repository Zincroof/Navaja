import SwiftUI

/// Always on Top manager UI: pin any window into a live floating preview or raise it via Accessibility.
struct AlwaysOnTopView: View {
    @ObservedObject private var service = AlwaysOnTopService.shared
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(
                title: "Always on Top",
                detail: "Keep any window floating above your workspace. Double-click a floating preview to jump to its app."
            )

            Picker("Mode", selection: $service.config.mode) {
                ForEach(AlwaysOnTopMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.radioGroup)

            if service.config.mode == .livePIP {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Opacity")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: $service.config.opacity, in: 0.25...1.0, step: 0.05)
                        Text("\(Int(round(service.config.opacity * 100)))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 38, alignment: .trailing)
                    }
                    HStack(spacing: 16) {
                        Toggle("Accent border", isOn: $service.config.showBorder)
                        Toggle("All desktops", isOn: $service.config.showOnAllSpaces)
                        Toggle("Click-through", isOn: $service.config.clickThrough)
                    }
                    .font(.caption)
                }
                .padding(10)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if !service.pinned.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Pinned (\(service.pinned.count))")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if service.config.mode == .focusRaise {
                            Button("Bring All to Front") { service.raiseAllPinned() }
                                .controlSize(.small)
                        }
                        Button("Unpin All") { service.unpinAll() }
                            .controlSize(.small)
                    }
                    ForEach(service.pinned) { item in
                        HStack(spacing: 8) {
                            Image(systemName: "pin.fill").foregroundStyle(.tint)
                            Text(verbatim: item.displayLabel).lineLimit(1)
                            Spacer()
                            Button("Focus") { service.focusSourceWindow(item) }
                                .controlSize(.small)
                            Button("Unpin") { service.unpin(item.windowID) }
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            HStack {
                TextField("Filter open windows…", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button {
                    service.refreshCandidates()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }

            if filteredCandidates.isEmpty {
                Text(search.isEmpty ? "No open windows found. Click Refresh to scan." : "No results")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredCandidates) { item in
                            let pinned = service.isPinned(item.windowID)
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: item.displayLabel).lineLimit(1)
                                    Text("\(Int(item.bounds.width)) × \(Int(item.bounds.height))")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(pinned ? "Unpin" : "Pin on Top") {
                                    service.togglePin(item)
                                }
                                .controlSize(.small)
                                .buttonStyle(.borderedProminent)
                                .tint(pinned ? .secondary : .accentColor)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }

            if let msg = service.statusMessage {
                Text(verbatim: msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 520, height: 520)
        .onAppear { service.refreshCandidates() }
    }

    private var filteredCandidates: [PinnedWindowTarget] {
        guard !search.isEmpty else { return service.candidates }
        return service.candidates.filter {
            $0.appName.localizedStandardContains(search) || $0.title.localizedStandardContains(search)
        }
    }
}
