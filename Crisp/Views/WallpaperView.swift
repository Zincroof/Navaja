import SwiftUI

struct WallpaperView: View {
    @ObservedObject private var service = WallpaperService.shared
    @ObservedObject private var dayNight = DayNightService.shared
    @ObservedObject private var online = WallpaperDownloads.shared
    @State private var target = WallpaperService.Target.all
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Wallpaper", detail: "Click a picture to use it. It changes the desktop you are on now.")
            HStack(spacing: 10) {
                Picker("Folder", selection: $service.folder) {
                    Text("macOS").tag(WallpaperService.macOS)
                    Text("Pictures").tag(WallpaperService.pictures)
                    if hasDownloads { Text("Downloaded").tag(WallpaperDownloads.folder.path) }
                    ForEach(service.folders, id: \.self) { Text(verbatim: ($0 as NSString).lastPathComponent).tag($0) }
                    Section("Online") {
                        Text(verbatim: "NASA").tag(WallpaperService.online(.nasa))
                        Text(verbatim: "Wikimedia Commons").tag(WallpaperService.online(.commons))
                    }
                }
                .labelsHidden().fixedSize()
                Button("Add Folder…") { service.addFolder() }
                if service.folders.contains(service.folder) { Button("Remove Folder") { service.removeFolder(service.folder) }.help("Takes it off this list. The folder itself stays.") }
                Spacer()
                if service.screens.count > 1 {
                    Picker("Display", selection: $target) {
                        Text("Same on All Displays").tag(WallpaperService.Target.all)
                        Text("Split Across Displays").tag(WallpaperService.Target.split)
                        Divider()
                        ForEach(service.screens) { Text(verbatim: $0.name).tag(WallpaperService.Target.one($0.id)) }
                    }
                    .labelsHidden().fixedSize()
                }
                Picker("Style", selection: $service.style) {
                    Text("Fill Screen").tag(Wallpaper.Style.fill)
                    Text("Fit to Screen").tag(Wallpaper.Style.fit)
                    Text("Stretch").tag(Wallpaper.Style.stretch)
                    Text("Center").tag(Wallpaper.Style.center)
                }
                .labelsHidden().fixedSize().disabled(target == .split)
            }
            if let source = service.source { onlineSearch(source) }
            if service.source != nil {
                if online.found.isEmpty {
                    Text(online.isSearching ? "Searching…" : "No pictures").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        OnlineWallpaperGrid(found: online.found, screens: service.sizes(for: target), style: style, busy: online.downloading?.id) { one in online.download(one) { service.set($0, on: target) } }.padding(2)
                        if online.hasMore { Button("Show More") { online.more() }.disabled(online.isSearching).padding(.vertical, 8) }
                    }
                }
            } else if service.files.isEmpty {
                Text(service.isLoading ? "Loading…" : "No pictures here").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    WallpaperGrid(files: service.files, used: used, screens: service.sizes(for: target), style: style, trash: trash, choose: { service.set($0.url, on: target) })
                        .padding(2)
                }
            }
            if let message = service.message ?? online.message { Text(verbatim: message).foregroundStyle(.orange) }
            HStack {
                if dayNight.settings.switchesWallpaper { Text("Day and Night Wallpapers is on, and will change it again.").font(.caption).foregroundStyle(.orange) }
                if let one = online.downloading {
                    ProgressView().controlSize(.small)
                    Text("Downloading \(Int64(one.bytes ?? 0).formatted(.byteCount(style: .file, spellsOutZero: false)))…").foregroundStyle(.secondary)
                    Button("Stop") { online.stop() }
                } else if service.isSplitting {
                    ProgressView().controlSize(.small)
                    Text("Splitting…").foregroundStyle(.secondary)
                } else if service.source != nil {
                    Text("Every picture is 4K or larger. The ones you use are saved on this Mac.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if service.source == nil { Button("Random") { if let file = service.files.filter({ !used.contains($0.id) }).randomElement() { service.set(file.url, on: target) } }.disabled(service.files.count < 2) }
                Button("Put Back") { service.putBack() }.disabled(!service.canPutBack).help("The wallpaper from before you opened this window")
            }
        }
        .padding(18)
        .frame(width: 680, height: 600)
        .onAppear { service.open() }
        .onDisappear { service.close() }
        .task(id: service.folder) { await service.load() }
        .onChange(of: service.folder) { old, _ in
            online.close()
            guard let source = service.source else { return }
            search = OnlineWallpaper.topics(source)[0].name
            // After the menu has closed: the question stops everything else.
            Task { if OnlineNotice.wallpapers.accept() { online.search(source, for: search) } else { service.folder = old.hasPrefix("online:") ? WallpaperService.macOS : old } }
        }
    }

    private var trash: ((Wallpaper.File) -> Void)? {
        guard service.folder == WallpaperDownloads.folder.path else { return nil }
        return { service.trash($0) }
    }

    private func onlineSearch(_ source: OnlineWallpaper.Source) -> some View {
        HStack(spacing: 10) {
            TextField("Search", text: $search).textFieldStyle(.roundedBorder).onSubmit { online.search(source, for: search) }
            Menu("Topics") {
                ForEach(OnlineWallpaper.topics(source)) { topic in Button(topic.title) { search = topic.name; online.search(source, for: topic.name) } }
            }
            .fixedSize()
            Toggle("Extra Wide", isOn: $online.isWide).toggleStyle(.checkbox).fixedSize().help("Twice as wide as high or more, for one picture across your displays")
                .onChange(of: online.isWide) { online.search(source, for: search) }
            Button("Search") { online.search(source, for: search) }.disabled(search.isEmpty || online.isSearching)
            if online.isSearching { ProgressView().controlSize(.small) }
        }
    }

    private var hasDownloads: Bool { service.folder == WallpaperDownloads.folder.path || FileManager.default.fileExists(atPath: WallpaperDownloads.folder.path) }
    private var style: Wallpaper.Style { target == .split ? .fill : service.style }

    private var used: Set<String> {
        switch target {
        case .all: Set(service.current.values)
        case .one(let id): Set(service.current[id].map { [$0] } ?? [])
        case .split: Set(service.splitSource.map { [$0] } ?? [])
        }
    }
}

struct WallpaperGrid: View {
    let files: [Wallpaper.File]
    let used: Set<String>
    let screens: [CGSize]
    let style: Wallpaper.Style
    var previews: [String: WallpaperService.Preview] = [:]
    var trash: ((Wallpaper.File) -> Void)?
    let choose: (Wallpaper.File) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
            ForEach(files) { file in
                WallpaperCell(file: file, isUsed: used.contains(file.id), screens: screens, style: style, preview: previews[file.id]) { choose(file) }
                    .contextMenu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                        if let trash { Button("Move to Trash") { trash(file) }.disabled(used.contains(file.id)) }
                    }
            }
        }
    }
}

struct OnlineWallpaperGrid: View {
    let found: [OnlineWallpaper]
    let screens: [CGSize]
    let style: Wallpaper.Style
    /// The one being downloaded.
    var busy: String?
    var previews: [String: CGImage] = [:]
    let choose: (OnlineWallpaper) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
            ForEach(found) { one in
                OnlineCell(one: one, isBusy: busy == one.id, isSoft: screens.contains { Wallpaper.isSoft(one.size, on: $0, style: style) }, preview: previews[one.id]) { choose(one) }
            }
        }
    }
}

private struct OnlineCell: View {
    let one: OnlineWallpaper
    let isBusy: Bool
    let isSoft: Bool
    @State var preview: CGImage?
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 5) {
            Button(action: choose) {
                WallpaperPicture(image: preview, isUsed: false).overlay { if isBusy { ProgressView().controlSize(.small).padding(8).background(.regularMaterial, in: Circle()) } }
            }
            .buttonStyle(.plain)
            .help("\(one.title), \(Int(one.size.width)) × \(Int(one.size.height))")
            .accessibilityLabel(Text(verbatim: one.title))
            Text(verbatim: one.title).font(.caption).lineLimit(1).truncationMode(.middle)
            Link(destination: one.page) { Text(verbatim: one.credit).lineLimit(1) }.font(.caption2).buttonStyle(.plain).foregroundStyle(.secondary).help("By \(one.credit). Opens its page in your browser.")
            Text(isSoft ? "Too small, may look blurry" : " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .task { if preview == nil { preview = await WallpaperDownloads.shared.preview(one) } }
    }
}

private struct WallpaperPicture: View {
    let image: CGImage?
    let isUsed: Bool

    var body: some View {
        Color.clear.aspectRatio(16 / 10, contentMode: .fit)
            .overlay { if let image { Image(decorative: image, scale: 2).resizable().scaledToFill() } else { Rectangle().fill(.quaternary) } }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isUsed ? Color.accentColor : .primary.opacity(0.1), lineWidth: isUsed ? 3 : 1) }
            .contentShape(Rectangle())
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
                WallpaperPicture(image: preview?.image, isUsed: isUsed)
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
