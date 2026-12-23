import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// Wallpaper Picker: reads a folder only while its window is open.
@MainActor
final class WallpaperService: ObservableObject {
    static let shared = WallpaperService()
    private enum Keys { static let folders = "navaja.wallpaper.folders", folder = "navaja.wallpaper.folder", style = "navaja.wallpaper.style" }
    static let macOS = "/System/Library/Desktop Pictures", pictures = NSHomeDirectory() + "/Pictures"

    /// "online:" and the source. Not kept, so that opening the window never goes online by itself.
    static func online(_ source: OnlineWallpaper.Source) -> String { "online:" + source.rawValue }
    var source: OnlineWallpaper.Source? { folder.hasPrefix("online:") ? OnlineWallpaper.Source(rawValue: String(folder.dropFirst(7))) : nil }

    enum Target: Hashable { case all, split, one(CGDirectDisplayID) }

    struct Screen: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let name: String
        let pixels: CGSize
    }

    /// Added by hand, after the two that are always there.
    @Published private(set) var folders = UserDefaults.standard.stringArray(forKey: Keys.folders) ?? [] {
        didSet { UserDefaults.standard.set(folders, forKey: Keys.folders) }
    }
    @Published var folder = UserDefaults.standard.string(forKey: Keys.folder) ?? macOS {
        didSet { if source == nil { UserDefaults.standard.set(folder, forKey: Keys.folder) } }
    }
    @Published var style = Wallpaper.Style(rawValue: UserDefaults.standard.string(forKey: Keys.style) ?? "") ?? .fill {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: Keys.style) }
    }
    @Published private(set) var files: [Wallpaper.File] = []
    @Published private(set) var isLoading = false
    @Published private(set) var screens: [Screen] = []
    /// What each screen shows now.
    @Published private(set) var current: [CGDirectDisplayID: String] = [:]
    @Published private(set) var message: String?

    /// Being cut into parts for the screens.
    @Published private(set) var isSplitting = false
    /// The whole picture that the screens show parts of.
    @Published private(set) var splitSource: String?

    private struct Before { let url: URL; let options: [NSWorkspace.DesktopImageOptionKey: Any] }
    private var before: [CGDirectDisplayID: Before] = [:]
    var canPutBack: Bool { before.contains { current[$0.key] != $0.value.url.path } }

    private init() {}

    private static func id(_ screen: NSScreen) -> CGDirectDisplayID? { screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }

    /// The window opened: from here Put Back goes back to what is there now.
    func open() {
        message = nil
        before = [:]
        lookAtScreens()
        for screen in NSScreen.screens {
            guard let id = Self.id(screen), let url = NSWorkspace.shared.desktopImageURL(for: screen) else { continue }
            before[id] = Before(url: url, options: NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:])
        }
    }

    func close() {
        if source != nil { folder = UserDefaults.standard.string(forKey: Keys.folder) ?? Self.macOS }
        WallpaperDownloads.shared.close()
        files = []
        splitSource = nil
        before = [:]
    }

    private func lookAtScreens() {
        screens = NSScreen.screens.compactMap { screen in
            Self.id(screen).map { Screen(id: $0, name: screen.localizedName, pixels: CGSize(width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)) }
        }
        for screen in NSScreen.screens { if let id = Self.id(screen) { current[id] = NSWorkspace.shared.desktopImageURL(for: screen)?.path } }
    }

    /// The pixels a picture has to cover.
    func sizes(for target: Target) -> [CGSize] {
        switch target {
        case .all: return screens.map(\.pixels)
        case .one(let id): return screens.filter { $0.id == id }.map(\.pixels)
        case .split:
            let all = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }, scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 1
            return [CGSize(width: all.width * scale, height: all.height * scale)]
        }
    }

    func load() async {
        guard source == nil else {
            files = []
            return
        }
        let url = URL(fileURLWithPath: folder)
        isLoading = true
        let work = Task.detached(priority: .userInitiated) { Wallpaper.files(in: url) }
        let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        guard !Task.isCancelled else { return }
        files = found
        isLoading = false
    }

    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Add")
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        if ![Self.macOS, Self.pictures].contains(path), !folders.contains(path) { folders.append(path) }
        folder = path
    }

    func removeFolder(_ path: String) {
        folders.removeAll { $0 == path }
        if folder == path { folder = Self.macOS }
    }

    /// macOS changes only the desktop that a screen shows now.
    func set(_ file: URL, on target: Target) {
        message = nil
        if target == .split { return split(file) }
        splitSource = nil
        for screen in NSScreen.screens where target == .all || Self.id(screen).map(Target.one) == target {
            var options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
            options[.imageScaling] = NSNumber(value: style.scaling.raw)
            options[.allowClipping] = NSNumber(value: style.scaling.clips)
            change(screen, file, options)
        }
        done()
    }

    private func split(_ file: URL) {
        guard !isSplitting else { return }
        let all = NSScreen.screens, places = all.map(\.frame), pixels = all.map { CGSize(width: $0.frame.width * $0.backingScaleFactor, height: $0.frame.height * $0.backingScaleFactor) }
        isSplitting = true
        Task {
            let parts = await Task.detached(priority: .userInitiated) { Self.cut(file, places: places, pixels: pixels) }.value
            isSplitting = false
            guard let parts, NSScreen.screens.map(\.frame) == places else {
                message = parts == nil ? String(localized: "This picture could not be split.") : String(localized: "Your displays changed. Try again.")
                return
            }
            for (screen, part) in zip(NSScreen.screens, parts) {
                change(screen, part, [.imageScaling: NSNumber(value: Wallpaper.Style.fill.scaling.raw), .allowClipping: true])
            }
            done()
            splitSource = file.path
        }
    }

    /// One file for each screen, in its own pixels. Nil if any of them fails.
    nonisolated static func cut(_ file: URL, places: [CGRect], pixels: [CGSize],
                                into folder: URL = URL.applicationSupportDirectory.appendingPathComponent("Navaja/Split Wallpapers")) -> [URL]? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double,
              // Turned the right way up, and at its full size.
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                             kCGImageSourceThumbnailMaxPixelSize: max(width, height), kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let files = FileManager.default, parts = Wallpaper.parts(of: CGSize(width: picture.width, height: picture.height), over: places)
        guard parts.count == pixels.count, !parts.isEmpty, (try? files.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        // A new name for each picture and arrangement: macOS does not look again at a name it knows.
        let mark = SHA256.hash(data: Data("\(file.path) \(width) \(height) \(places) \(pixels)".utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        var made: [URL] = []
        for (index, part) in parts.enumerated() {
            let url = folder.appendingPathComponent("\(file.deletingPathExtension().lastPathComponent.prefix(60)) \(mark) \(index + 1).jpg"), size = pixels[index]
            let isDone = autoreleasepool { () -> Bool in
                let space = picture.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)
                guard let space, let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
                      let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
                context.interpolationQuality = .high
                // The whole picture is drawn, moved so that this part fills the screen.
                let scale = size.width / part.width, high = size.height / part.height
                context.draw(picture, in: CGRect(x: -part.minX * scale, y: size.height - (CGFloat(picture.height) - part.minY) * high, width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * high))
                guard let image = context.makeImage() else { return false }
                CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
                return CGImageDestinationFinalize(output)
            }
            guard isDone else { return nil }
            made.append(url)
        }
        // Other desktops can still show older ones, so many are kept, but not forever.
        let old = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
        for file in old.dropFirst(60) { try? files.removeItem(at: file) }
        return made
    }

    /// Only for downloaded ones.
    func trash(_ file: Wallpaper.File) {
        guard file.url.deletingLastPathComponent().path == WallpaperDownloads.folder.path else { return }
        do { try FileManager.default.trashItem(at: file.url, resultingItemURL: nil); files.removeAll { $0 == file } } catch { message = error.localizedDescription }
    }

    func putBack() {
        splitSource = nil
        for screen in NSScreen.screens { if let old = Self.id(screen).flatMap({ before[$0] }) { change(screen, old.url, old.options) } }
        done()
    }

    private func change(_ screen: NSScreen, _ file: URL, _ options: [NSWorkspace.DesktopImageOptionKey: Any]) {
        do { try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: options) } catch {
            message = String(localized: "macOS did not take this picture: \(error.localizedDescription)")
        }
    }

    private func done() {
        DesktopWallpaper.forget()
        lookAtScreens()
    }

    // MARK: Small pictures

    struct Preview: @unchecked Sendable { let image: CGImage; let size: CGSize }

    nonisolated static func preview(_ url: URL, edge: Int = 360) async -> Preview? {
        await Task.detached(priority: .utility) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            var size = CGSize(width: facts?[kCGImagePropertyPixelWidth] as? Double ?? 0, height: facts?[kCGImagePropertyPixelHeight] as? Double ?? 0)
            // Taken with the camera on its side.
            if let turn = facts?[kCGImagePropertyOrientation] as? Int, turn > 4 { size = CGSize(width: size.height, height: size.width) }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: edge,
                                            kCGImageSourceShouldCache: false]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { Preview(image: $0, size: size) }
        }.value
    }
}
