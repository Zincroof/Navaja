import SwiftUI

struct QuitAppsView: View {
    @ObservedObject private var service = QuitAppsService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Quit Several Apps", detail: "Choose the apps to quit. They can still ask you to save.")
            if service.apps.isEmpty {
                Text("No other apps are open").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(service.apps) { app in
                    Toggle(isOn: chosen(app.id)) {
                        HStack(spacing: 8) {
                            if let icon = app.running.icon { Image(nsImage: icon).resizable().frame(width: 24, height: 24) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: app.name).lineLimit(1)
                                if service.stillOpen.contains(app.id) {
                                    Text("Still open. It may be asking you to save.").font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            if service.quitting.contains(app.id) { ProgressView().controlSize(.small) }
                        }
                        .contentShape(Rectangle())
                    }
                    .toggleStyle(.checkbox)
                    .disabled(service.quitting.contains(app.id))
                }
            }
            HStack {
                Button(isAllChosen ? "Select None" : "Select All") {
                    service.chosen = isAllChosen ? [] : available
                }
                .disabled(available.isEmpty)
                Spacer()
                Button(service.chosen.isEmpty ? "Quit" : service.chosen.count == 1 ? "Quit 1 App" : "Quit \(service.chosen.count) Apps") { service.quitChosen() }
                    .buttonStyle(.borderedProminent)
                    .disabled(service.chosen.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440, height: 460)
        .onAppear { service.open() }
        .onDisappear { service.close() }
    }

    private var available: Set<pid_t> { Set(service.apps.map(\.id)).subtracting(service.quitting) }
    private var isAllChosen: Bool { !available.isEmpty && service.chosen == available }

    private func chosen(_ id: pid_t) -> Binding<Bool> {
        Binding(get: { service.chosen.contains(id) }, set: { if $0 { service.chosen.insert(id) } else { service.chosen.remove(id) } })
    }
}
