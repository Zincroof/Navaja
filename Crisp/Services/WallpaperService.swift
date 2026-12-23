import AppKit
import ImageIO

/// Wallpaper Picker: reads a folder only while its window is open.
@MainActor
final class WallpaperService: ObservableObject {
    static let shared = WallpaperService()
    private enum Keys { static let folders = "navaja.wallpaper.folders", folder = "navaja.wallpaper.folder", style = "navaja.wallpaper.style" }
    static let macOS = "/System/Library/Desktop Pictures", pictures = NSHomeDirectory() + "/Pictures"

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
        didSet { UserDefaults.standard.set(folder, forKey: Keys.folder) }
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
        files = []
        before = [:]
    }

    private func lookAtScreens() {
        screens = NSScreen.screens.compactMap { screen in
            Self.id(screen).map { Screen(id: $0, name: screen.localizedName, pixels: CGSize(width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)) }
        }
        for screen in NSScreen.screens { if let id = Self.id(screen) { current[id] = NSWorkspace.shared.desktopImageURL(for: screen)?.path } }
    }

    func load() async {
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

    /// Nil for all screens. macOS changes only the desktop that a screen shows now.
    func set(_ file: URL, on target: CGDirectDisplayID?) {
        message = nil
        for screen in NSScreen.screens where target == nil || Self.id(screen) == target {
            var options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
            options[.imageScaling] = NSNumber(value: style.scaling.raw)
            options[.allowClipping] = NSNumber(value: style.scaling.clips)
            change(screen, file, options)
        }
        done()
    }

    func putBack() {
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
