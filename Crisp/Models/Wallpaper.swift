import Foundation

enum Wallpaper {
    /// How a picture covers the screen, with macOS's own names.
    enum Style: String, CaseIterable {
        case fill, fit, stretch, center

        /// The numbers of NSImageScaling, and if edges may be cut off.
        var scaling: (raw: UInt, clips: Bool) {
            switch self {
            case .fill: (3, true)
            case .fit: (3, false)
            case .stretch: (1, false)
            case .center: (2, false)
            }
        }
    }

    static func isPicture(_ name: String) -> Bool {
        !name.hasPrefix(".") && ["heic", "heif", "jpg", "jpeg", "png", "tif", "tiff", "webp", "avif"].contains((name as NSString).pathExtension.lowercased())
    }

    /// Smaller than the screen once it covers it, so it would look soft. A little is not visible.
    static func isSoft(_ picture: CGSize, on screen: CGSize, style: Style) -> Bool {
        guard style != .center, picture.width > 0, picture.height > 0 else { return false }
        let wide = screen.width / picture.width, high = screen.height / picture.height
        return (style == .fit ? min(wide, high) : max(wide, high)) > 1.5
    }

    /// In iCloud or another cloud drive, and not on this Mac. Reading it would download it.
    static func isInCloud(_ url: URL) -> Bool {
        var facts = stat()
        return lstat(url.path, &facts) == 0 && facts.st_flags & UInt32(bitPattern: SF_DATALESS) != 0
    }

    /// One picture over all screens, as if they were windows onto it: the part each one shows, in the picture's own pixels from its top left.
    /// Screens are as macOS places them, counted from the bottom.
    static func parts(of picture: CGSize, over screens: [CGRect]) -> [CGRect] {
        let all = screens.reduce(CGRect.null) { $0.union($1) }
        guard !all.isEmpty, picture.width > 0, picture.height > 0 else { return [] }
        let scale = min(picture.width / all.width, picture.height / all.height)
        let left = (picture.width - all.width * scale) / 2, top = (picture.height - all.height * scale) / 2
        return screens.map { CGRect(x: left + ($0.minX - all.minX) * scale, y: top + (all.maxY - $0.maxY) * scale, width: $0.width * scale, height: $0.height * scale) }
    }

    struct File: Identifiable, Equatable {
        let url: URL
        let date: Date
        var id: String { url.path }
        var name: String { url.deletingPathExtension().lastPathComponent }
        /// One of macOS's plain colors, which look the same at any size.
        var isPlainColor: Bool { url.pathComponents.dropLast().last == "Solid Colors" }
    }

    /// The pictures of a folder and the folders in it, the newest first. Photo libraries and what is only in the cloud are left alone.
    static func files(in folder: URL, most: Int = 1000) -> [File] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [File] = [], looked = 0
        for case let url as URL in all {
            looked += 1
            // A huge folder must not keep the Mac busy.
            if looked > 50_000 || Task.isCancelled { break }
            if isInCloud(url) {
                all.skipDescendants()
                continue
            }
            guard isPicture(url.lastPathComponent), let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            found.append(File(url: url, date: values.contentModificationDate ?? .distantPast))
        }
        return Array(found.sorted { $0.date == $1.date ? $0.url.path < $1.url.path : $0.date > $1.date }.prefix(most))
    }
}
