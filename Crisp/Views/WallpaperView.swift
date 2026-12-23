import SwiftUI

struct WallpaperView: View {
    @ObservedObject private var service = WallpaperService.shared
    @ObservedObject private var dayNight = DayNightService.shared
    @State private var target: CGDirectDisplayID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Wallpaper", detail: "Click a picture to use it. It changes the desktop you are on now.")
            HStack(spacing: 10) {
                Picker("Folder", selection: $service.folder) {
                    Text("macOS").tag(WallpaperService.macOS)
                    Text("Pictures").tag(WallpaperService.pictures)
                    ForEach(service.folders, id: \.self) { Text(verbatim: ($0 as NSString).lastPathComponent).tag($0) }
                }
                .labelsHidden().fixedSize()
                Button("Add Folder…") { service.addFolder() }
                if service.folders.contains(service.folder) { Button("Remove Folder") { service.removeFolder(service.folder) }.help("Takes it off this list. The folder itself stays.") }
                Spacer()
                if service.screens.count > 1 {
                    Picker("Display", selection: $target) {
                        Text("All Displays").tag(CGDirectDisplayID?.none)
                        ForEach(service.screens) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden().fixedSize()
                }
                Picker("Style", selection: $service.style) {
                    Text("Fill Screen").tag(Wallpaper.Style.fill)
                    Text("Fit to Screen").tag(Wallpaper.Style.fit)
                    Text("Stretch").tag(Wallpaper.Style.stretch)
                    Text("Center").tag(Wallpaper.Style.center)
                }
                .labelsHidden().fixedSize()
            }
            if service.files.isEmpty {
                Text(service.isLoading ? "Loading…" : "No pictures here").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    WallpaperGrid(files: service.files, used: used, screens: service.screens.filter { target == nil || $0.id == target }.map(\.pixels), style: service.style) { service.set($0.url, on: target) }
                        .padding(2)
                }
            }
            if let message = service.message { Text(verbatim: message).foregroundStyle(.orange) }
            HStack {
                if dayNight.settings.switchesWallpaper { Text("Day and Night Wallpapers is on, and will change it again.").font(.caption).foregroundStyle(.orange) }
                Spacer()
                Button("Random") { if let file = service.files.filter({ !used.contains($0.id) }).randomElement() { service.set(file.url, on: target) } }.disabled(service.files.count < 2)
                Button("Put Back") { service.putBack() }.disabled(!service.canPutBack).help("The wallpaper from before you opened this window")
            }
        }
        .padding(18)
        .frame(width: 680, height: 600)
        .onAppear { service.open() }
        .onDisappear { service.close() }
        .task(id: service.folder) { await service.load() }
    }

    private var used: Set<String> { Set(service.current.filter { target == nil || $0.key == target }.values) }
}

struct WallpaperGrid: View {
    let files: [Wallpaper.File]
    let used: Set<String>
    let screens: [CGSize]
    let style: Wallpaper.Style
    var previews: [String: WallpaperService.Preview] = [:]
    let choose: (Wallpaper.File) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
            ForEach(files) { file in
                WallpaperCell(file: file, isUsed: used.contains(file.id), screens: screens, style: style, preview: previews[file.id]) { choose(file) }
            }
        }
    }
}

private struct WallpaperCell: View {
    let file: Wallpaper.File
    let isUsed: Bool
    let screens: [CGSize]
    let style: Wallpaper.Style
    @State var preview: WallpaperService.Preview?
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 5) {
                Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                    .overlay { if let preview { Image(decorative: preview.image, scale: 2).resizable().scaledToFill() } else { Rectangle().fill(.quaternary) } }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isUsed ? Color.accentColor : .primary.opacity(0.1), lineWidth: isUsed ? 3 : 1) }
                Text(verbatim: file.name).font(.caption).lineLimit(1).truncationMode(.middle)
                Text(isSoft ? "Too small, may look blurry" : " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(Text(verbatim: file.name))
        .accessibilityAddTraits(isUsed ? .isSelected : [])
        // Only for the ones on screen, and gone with them.
        .task { if preview == nil { preview = await WallpaperService.preview(file.url) } }
        .onDisappear { preview = nil }
    }

    private var isSoft: Bool { !file.isPlainColor && (preview.map { one in screens.contains { Wallpaper.isSoft(one.size, on: $0, style: style) } } ?? false) }
    private var help: String { preview.map { "\(file.url.lastPathComponent), \(Int($0.size.width)) × \(Int($0.size.height))" } ?? file.url.lastPathComponent }
}
