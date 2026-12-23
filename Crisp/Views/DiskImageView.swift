import SwiftUI

/// The question when a disk image with an app opens.
struct DiskImageView: View {
    @ObservedObject private var service = DiskImageService.shared

    var body: some View {
        if let offer = service.offer {
            DiskImageCard(offer: offer, state: service.state, isAccepted: service.isAccepted, keepsImage: $service.keepsImage,
                          install: service.install, open: service.openApp, close: service.close)
        }
    }
}

struct DiskImageCard: View {
    let offer: DiskImageService.Offer
    let state: DiskImageService.State
    let isAccepted: Bool?
    @Binding var keepsImage: Bool
    let install: () -> Void
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: state == .done ? offer.target.path : offer.app.path)).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).foregroundStyle(.secondary)
                    if state == .asking { maker }
                }
                Spacer(minLength: 0)
            }
            if case .failed(let reason) = state {
                Text(verbatim: reason).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else if state == .asking {
                ForEach(warnings, id: \.self) { Label(LocalizedStringKey($0), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                Toggle("Move the disk image to the Trash after", isOn: Binding(get: { !keepsImage }, set: { keepsImage = !$0 })).toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                switch state {
                case .asking:
                    Button("Not Now", action: close).keyboardShortcut(.cancelAction)
                    Button(offer.oldVersion == nil ? "Install" : "Replace", action: install).buttonStyle(.borderedProminent)
                case .working(let text):
                    ProgressView().controlSize(.small)
                    Text(verbatim: text).foregroundStyle(.secondary)
                case .done:
                    Button("Done", action: close)
                    Button("Open", action: open).buttonStyle(.borderedProminent)
                case .failed:
                    Button("Close", action: close)
                    Button("Try Again", action: install).buttonStyle(.borderedProminent)
                }
            }
            .frame(height: 24)
        }
        .padding(20).padding(.top, 8)
        .frame(width: 420)
    }

    private var title: LocalizedStringKey {
        if state == .done { return "\(offer.name) is installed" }
        return offer.oldVersion == nil ? "Install \(offer.name)?" : "Replace \(offer.name)?"
    }

    private var detail: LocalizedStringKey {
        if state == .done { return "Version \(offer.version), in Applications" }
        if let old = offer.oldVersion, !old.isEmpty { return "You have version \(old). This one is \(offer.version)." }
        return "Version \(offer.version)"
    }

    @ViewBuilder private var maker: some View {
        if case .known(let name, _) = offer.maker { Text("Signed by \(name)").font(.caption).foregroundStyle(.secondary) }
        if isAccepted == nil { Text("Checking the app…").font(.caption).foregroundStyle(.secondary) }
    }

    private var warnings: [String] {
        var list: [String] = []
        if offer.isOtherApp { list.append(String(localized: "Another app with this name is in Applications. It would go to the Trash.")) }
        if offer.isOtherMaker { list.append(String(localized: "Someone else signed the one you have. Install this only if you know why.")) }
        if offer.maker == .unknown { list.append(String(localized: "It isn't signed by a developer Apple knows.")) } else if isAccepted == false { list.append(String(localized: "Apple has not checked this app, so macOS may not open it.")) }
        return list
    }
}

/// Settings > Cleanup.
struct DiskImageRow: View {
    @ObservedObject private var service = DiskImageService.shared

    var body: some View {
        CenteredToggle(title: "Install from Disk Images", detail: Text("Open a .dmg and press Install. Navaja copies the app to Applications and ejects the image."), isOn: $service.isEnabled)
        if service.isEnabled {
            Toggle("Move the disk image to the Trash after", isOn: Binding(get: { !service.keepsImage }, set: { service.keepsImage = !$0 })).padding(.leading, 16)
        }
    }
}
