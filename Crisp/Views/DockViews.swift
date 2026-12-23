import SwiftUI

struct DockPreviewView: View {
    @ObservedObject private var service = DockService.shared

    var body: some View {
        DockPreviewList(windows: service.windows, pictures: service.pictures, columns: service.columns, icon: service.app?.icon,
                        name: service.app?.localizedName ?? "", showsPictures: service.showsPictures && WindowPictures.isAllowed,
                        choose: service.choose, close: service.close)
    }
}

struct DockPreviewList: View {
    let windows: [DockService.Window]
    let pictures: [Int: CGImage]
    let columns: Int
    let icon: NSImage?
    let name: String
    let showsPictures: Bool
    let choose: (DockService.Window) -> Void
    let close: (DockService.Window) -> Void
    @State private var hovered: Int?

    var body: some View {
        let one = showsPictures ? DockLayout.card : DockLayout.row
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(one.width), spacing: 0), count: columns), spacing: 0) {
                ForEach(windows) { window in
                    Group { if showsPictures { card(window) } else { row(window) } }
                        .frame(width: one.width, height: one.height)
                        .background(hovered == window.id ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { choose(window) }
                        .onHover { hovered = $0 ? window.id : hovered == window.id ? nil : hovered }
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(DockLayout.padding)
        }
        .scrollIndicators(.never)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func title(_ window: DockService.Window) -> some View {
        Text(verbatim: window.title.isEmpty ? name : window.title).lineLimit(1).truncationMode(.middle)
    }

    @ViewBuilder private func closeButton(_ window: DockService.Window) -> some View {
        if hovered == window.id {
            Button { close(window) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.plain).help("Close Window").accessibilityLabel("Close Window")
        }
    }

    private func row(_ window: DockService.Window) -> some View {
        HStack(spacing: 8) {
            if let icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
            title(window)
            Spacer(minLength: 8)
            if hovered == window.id { closeButton(window) } else if window.isMinimized { Text("Minimized").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 8)
    }

    private func card(_ window: DockService.Window) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                title(window).font(.callout)
                Spacer(minLength: 4)
                closeButton(window)
            }
            .frame(height: 16)
            Group {
                if let picture = pictures[window.id] {
                    Image(decorative: picture, scale: 2).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else {
                    VStack(spacing: 6) {
                        if let icon { Image(nsImage: icon).resizable().frame(width: 48, height: 48) }
                        if window.isMinimized { Text("Minimized").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(8)
    }
}

/// Settings > Windows.
struct DockRows: View {
    let tool: String
    @ObservedObject private var service = DockService.shared
    @State private var allowsPictures = WindowPictures.isAllowed

    var body: some View {
        if tool == "dock-clicks" {
            CenteredToggle(title: "Dock Clicks", detail: Text("Click an app you're using in the Dock to put its windows away. Click again to bring them back."), isOn: $service.clicksEnabled)
            if service.clicksEnabled {
                AccessNote(isNeeded: !AXIsProcessTrusted())
                Picker("When Clicked", selection: $service.hidesApp) {
                    Text("Minimize Windows").tag(false)
                    Text("Hide App").tag(true)
                }
                .padding(.leading, 16)
            }
        } else {
            CenteredToggle(title: "Dock Previews", detail: Text("Point at an app in the Dock to see its windows"), isOn: $service.previewsEnabled)
            if service.previewsEnabled {
                AccessNote(isNeeded: !AXIsProcessTrusted())
                Toggle(isOn: $service.showsPictures) {
                    Text("Show Pictures")
                    Text("Needs Screen Recording. Nothing is recorded or saved.")
                }
                .padding(.leading, 16)
                AccessNote(isNeeded: service.showsPictures && !allowsPictures, text: "Allow Navaja under Privacy & Security > Screen Recording, then open Navaja again.",
                           pane: "Privacy_ScreenCapture")
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in allowsPictures = WindowPictures.isAllowed }
            }
        }
    }
}
