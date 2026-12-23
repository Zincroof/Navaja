import Foundation

/// Which disk images Navaja offers to install from.
enum DiskImage {
    /// The image file behind a disk, from `hdiutil info -plist`.
    static func file(ofDisk mount: String, in info: Data) -> String? {
        guard let all = (try? PropertyListSerialization.propertyList(from: info, format: nil)) as? [String: Any],
              let images = all["images"] as? [[String: Any]] else { return nil }
        return images.first { image in
            ((image["system-entities"] as? [[String: Any]]) ?? []).contains { $0["mount-point"] as? String == mount }
        }?["image-path"] as? String
    }

    /// One a person opened, not one that an updater works with behind the scenes.
    static func isPersonal(_ path: String) -> Bool {
        path.lowercased().hasSuffix(".dmg") && !["/Library/", "/private/", "/tmp/", "/var/", "/System/", "/."].contains { path.contains($0) }
    }

    /// The one app to copy. Nil for several apps, and for installers, which have to be opened instead.
    static func app(in names: [String]) -> String? {
        let apps = names.filter { $0.lowercased().hasSuffix(".app") && !$0.hasPrefix(".") }
        let own = apps.filter { !words($0).contains { $0.hasPrefix("uninstall") || $0.hasPrefix("remove") } }
        guard own.count == 1, let app = own.first,
              !words(app).contains(where: { ["install", "installer", "setup", "downloader", "updater"].contains($0) }) else { return nil }
        return app
    }

    private static func words(_ name: String) -> [String] {
        name.lowercased().dropLast(".app".count).split { !$0.isLetter }.map(String.init)
    }

    enum Maker: Equatable {
        /// The team is Apple's number for the developer.
        case known(name: String, team: String?), unknown
        var team: String? { if case .known(_, let team) = self { team } else { nil } }
    }

    /// Someone else made the new one than the one it replaces.
    static func isOtherMaker(new: Maker, old: Maker) -> Bool {
        guard let team = old.team else { return false }
        return new.team != team
    }
}
