import SwiftUI

extension RadialItem {
    @MainActor var title: String {
        switch kind {
        case .app: AppName.of(value)
        case .action: action?.title ?? value
        case .file: FileManager.default.displayName(atPath: value)
        case .web: URLComponents(string: value)?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? value
        }
    }

    @MainActor @ViewBuilder func icon(_ size: CGFloat) -> some View {
        switch kind {
        case .app:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: value) { picture(url.path, size) } else { symbol("questionmark.app.dashed", size) }
        case .file:
            if FileManager.default.fileExists(atPath: value) { picture(value, size) } else { symbol("questionmark.folder", size) }
        case .action: symbol(action?.symbol ?? "questionmark", size)
        case .web: symbol("globe", size)
        }
    }

    @MainActor private func picture(_ path: String, _ size: CGFloat) -> some View { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: size, height: size) }
    private func symbol(_ name: String, _ size: CGFloat) -> some View { Image(systemName: name).font(.system(size: size * 0.6)).frame(width: size, height: size) }
}

extension ShortcutAction {
    var symbol: String {
        switch self {
        case .keyboardLightUp: "light.max"
        case .keyboardLightDown: "light.min"
        case .toggleExtraDim: "moon"
        case .toggleExtraBrightness: "sun.max"
        case .toggleFullScreenMenuBar: "menubar.rectangle"
        case .disconnectDisplay: "display.trianglebadge.exclamationmark"
        case .reconnectDisplays: "display.2"
        case .toggleFocusDim: "circle.dashed.inset.filled"
        case .nextFavoriteResolution: "aspectratio"
        case .toggleMicMute: "mic.slash"
        case .toggleScreenShareSafe: "eye.slash"
        case .togglePrivacyDim: "hand.raised"
        case .pickColor: "eyedropper"
        case .measurePixels: "ruler"
        case .pastePlainText: "doc.on.clipboard"
        case .extractText: "text.viewfinder"
        case .recordScreen: "record.circle"
        case .scrollingScreenshot: "arrow.up.and.down.text.horizontal"
        case .findPointer: "cursorarrow.rays"
        case .pointerToWindow: "cursorarrow.and.square.on.square.dashed"
        case .pointerToNextDisplay: "cursorarrow.motionlines"
        case .toggleClickRings: "cursorarrow.click"
        case .ejectDrives: "eject"
        case .nextOutput: "hifispeaker"
        case .showClipboardHistory: "list.clipboard"
        case .toggleCameraMirror: "web.camera"
        case .mouseJump: "map"
        case .switchWindows: "macwindow.on.rectangle"
        case .toggleHiddenIcons: "menubar.arrow.down.rectangle"
        case .newNote: "note.text.badge.plus"
        case .toggleNotes: "note.text"
        case .radialMenu: "circle.grid.cross"
        case .windowLeftHalf: "rectangle.lefthalf.filled"
        case .windowRightHalf: "rectangle.righthalf.filled"
        case .windowTopHalf: "rectangle.tophalf.filled"
        case .windowBottomHalf: "rectangle.bottomhalf.filled"
        case .windowLeftThird: "rectangle.leftthird.inset.filled"
        case .windowCenterThird: "rectangle.center.inset.filled"
        case .windowRightThird: "rectangle.rightthird.inset.filled"
        case .windowLeftTwoThirds: "rectangle.leadinghalf.inset.filled"
        case .windowRightTwoThirds: "rectangle.trailinghalf.inset.filled"
        case .windowMaximize: "rectangle.inset.filled"
        case .windowCenter: "rectangle.center.inset.filled"
        case .windowNextDisplay: "rectangle.on.rectangle"
        case .windowRestore: "arrow.uturn.backward"
        }
    }
}

struct LiveRadialRing: View {
    @ObservedObject private var service = RadialMenuService.shared
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @State private var isShown = false

    var body: some View {
        RadialRing(items: service.items, chosen: service.chosen)
            .scaleEffect(isShown || isCalm ? 1 : 0.85).opacity(isShown || isCalm ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.12)) { isShown = true } }
    }
}

struct RadialRing: View {
    let items: [RadialItem]
    let chosen: Int?

    var body: some View {
        ZStack {
            Ring().fill(.regularMaterial, style: FillStyle(eoFill: true)).shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            if let chosen, items.indices.contains(chosen) {
                Slice(index: chosen, count: items.count).fill(Color.accentColor, style: FillStyle(eoFill: true))
            }
            Ring().stroke(.primary.opacity(0.12), lineWidth: 1)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                item.icon(40).foregroundStyle(chosen == index ? Color.white : .primary)
                    .offset(RadialMenu.offset(of: index, count: items.count))
                    .accessibilityElement().accessibilityLabel(Text(verbatim: "\(index + 1), \(item.title)")).accessibilityAddTraits(chosen == index ? [.isButton, .isSelected] : .isButton)
            }
            Circle().fill(.regularMaterial).frame(width: RadialMenu.inner * 2 - 8, height: RadialMenu.inner * 2 - 8)
            if let chosen, items.indices.contains(chosen) {
                Text(verbatim: items[chosen].title).font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8).frame(width: 74)
            } else {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
            }
        }
        .frame(width: RadialMenu.outer * 2, height: RadialMenu.outer * 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Ring: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return Path { path in
            for radius in [RadialMenu.outer, RadialMenu.inner] { path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)) }
        }
    }
}

private struct Slice: Shape {
    let index: Int
    let count: Int

    func path(in rect: CGRect) -> Path {
        // One alone is the whole ring.
        guard count > 1 else { return Ring().path(in: rect) }
        let center = CGPoint(x: rect.midX, y: rect.midY), half = 180 / Double(count), middle = RadialMenu.angle(of: index, count: count) - 90
        return Path { path in
            path.addArc(center: center, radius: RadialMenu.outer - 4, startAngle: .degrees(middle - half + 1), endAngle: .degrees(middle + half - 1), clockwise: false)
            path.addArc(center: center, radius: RadialMenu.inner + 4, startAngle: .degrees(middle + half - 3), endAngle: .degrees(middle - half + 3), clockwise: true)
            path.closeSubpath()
        }
    }
}

/// Settings > Everyday > Radial Menu > Edit.
struct RadialMenuEditor: View {
    @ObservedObject private var service = RadialMenuService.shared
    @State private var shown: Int?
    @State private var isAddingWeb = false
    @State private var address = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Radial Menu", detail: "Choose up to eight apps, tools, files and websites.")
            HStack(alignment: .top, spacing: 18) {
                RadialRing(items: service.items, chosen: shown).frame(width: RadialMenu.outer * 2 + 10, height: RadialMenu.outer * 2 + 10)
                VStack(alignment: .leading, spacing: 10) {
                    RadialItemRows(items: $service.items, shown: $shown)
                    HStack {
                        add.disabled(service.items.count >= RadialMenu.most)
                        Spacer()
                        Button("Restore Defaults") { service.items = RadialItem.first }.disabled(service.items == RadialItem.first)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 700, height: 420, alignment: .top)
        .alert("Add a Website", isPresented: $isAddingWeb) {
            TextField("example.com", text: $address)
            Button("Add") { if let item = RadialItem.web(address) { service.items.append(item) } else { NSSound.beep() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It opens in your browser.") }
    }

    private var add: some View {
        Menu("Add") {
            Button("App…") {
                if let path = choose(in: "/Applications", apps: true), let id = Bundle(path: path)?.bundleIdentifier { service.items.append(RadialItem(kind: .app, value: id)) }
            }
            Button("File or Folder…") { if let path = choose(in: NSHomeDirectory(), apps: false) { service.items.append(RadialItem(kind: .file, value: path)) } }
            Button("Website…") {
                address = ""
                isAddingWeb = true
            }
            Divider()
            ForEach(ShortcutGroup.allCases, id: \.self) { group in
                let actions = RadialItem.actions.filter { $0.group == group }
                if !actions.isEmpty {
                    Menu(LocalizedStringKey(group.rawValue)) {
                        ForEach(actions, id: \.self) { one in
                            Button { service.items.append(RadialItem(kind: .action, value: one.rawValue)) } label: { Label(LocalizedStringKey(one.title), systemImage: one.symbol) }
                        }
                    }
                }
            }
        }
        .fixedSize()
    }

    private func choose(in folder: String, apps: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: folder)
        if apps { panel.allowedContentTypes = [.application] } else { panel.canChooseDirectories = true }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

struct RadialItemRows: View {
    @Binding var items: [RadialItem]
    @Binding var shown: Int?

    var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty { Text("Nothing here yet").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20) }
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 8) {
                    item.icon(20)
                    Text(verbatim: item.title).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Button { items.swapAt(index, index - 1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0).accessibilityLabel("Move Up")
                    Button { items.swapAt(index, index + 1) } label: { Image(systemName: "chevron.down") }.disabled(index == items.count - 1).accessibilityLabel("Move Down")
                    Button { items.remove(at: index); shown = nil } label: { Image(systemName: "minus.circle") }.accessibilityLabel("Remove")
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 10).frame(height: 32)
                .background(shown == index ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))
                .onHover { shown = $0 ? index : (shown == index ? nil : shown) }
                if index < items.count - 1 { Divider().padding(.leading, 38) }
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Settings > Everyday.
struct RadialMenuRow: View {
    @ObservedObject private var service = RadialMenuService.shared

    var body: some View {
        CenteredToggle(title: "Radial Menu", detail: Text("Open a ring of your apps and tools around the pointer"), isOn: $service.isEnabled)
        if service.isEnabled {
            LabeledContent("What's in It") {
                HStack {
                    Button("Edit…") { ToolWindow.shared.open("radial-menu") }
                    Button("Try It") { service.press() }
                }
            }
            .padding(.leading, 16)
            ActionShortcutRow(label: "Radial Menu Shortcut", action: .radialMenu).padding(.leading, 16)
            Text("Press the shortcut and click an item. Or hold it, point at an item and let go. To open it with a mouse button, choose Radial Menu for that button in Settings > Mouse.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.leading, 16)
        }
    }
}
