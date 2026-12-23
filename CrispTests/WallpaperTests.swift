import XCTest

final class WallpaperTests: XCTestCase {
    func testPictures() {
        for yes in ["a.jpg", "B.HEIC", "c.d.png"] { XCTAssertTrue(Wallpaper.isPicture(yes), yes) }
        for no in [".hidden.jpg", "a.mov", "a.madesktop", "jpg", "a.gif"] { XCTAssertFalse(Wallpaper.isPicture(no), no) }
    }

    func testSoftness() {
        let screen = CGSize(width: 3840, height: 2160)
        XCTAssertFalse(Wallpaper.isSoft(CGSize(width: 3840, height: 2160), on: screen, style: .fill))
        XCTAssertFalse(Wallpaper.isSoft(CGSize(width: 3000, height: 2000), on: screen, style: .fill))
        XCTAssertTrue(Wallpaper.isSoft(CGSize(width: 1920, height: 1080), on: screen, style: .fill))
        // A tall one covers the width only when it is cut.
        XCTAssertTrue(Wallpaper.isSoft(CGSize(width: 1000, height: 2160), on: screen, style: .fill))
        XCTAssertFalse(Wallpaper.isSoft(CGSize(width: 1000, height: 2160), on: screen, style: .fit))
        XCTAssertFalse(Wallpaper.isSoft(CGSize(width: 10, height: 10), on: screen, style: .center))
        XCTAssertFalse(Wallpaper.isSoft(.zero, on: screen, style: .fill))
    }

    func testPlainColors() {
        XCTAssertTrue(Wallpaper.File(url: URL(fileURLWithPath: "/System/Library/Desktop Pictures/Solid Colors/Black.png"), date: .now).isPlainColor)
        XCTAssertFalse(Wallpaper.File(url: URL(fileURLWithPath: "/Volumes/Data/Black.png"), date: .now).isPlainColor)
    }

    func testReadingAFolder() throws {
        let files = FileManager.default, folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        for inner in ["Trip", "Photos Library.photoslibrary"] { try files.createDirectory(at: folder.appendingPathComponent(inner), withIntermediateDirectories: true) }
        for (index, name) in ["old.jpg", "Trip/new.png", "note.txt", ".secret.jpg"].enumerated() {
            let url = folder.appendingPathComponent(name)
            try Data().write(to: url)
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index) * 1000)], ofItemAtPath: url.path)
        }
        XCTAssertEqual(Wallpaper.files(in: folder).map(\.name), ["new", "old"])
        XCTAssertFalse(Wallpaper.isInCloud(folder.appendingPathComponent("old.jpg")))
        XCTAssertEqual(Wallpaper.files(in: folder, most: 1).map(\.name), ["new"])
        XCTAssertTrue(Wallpaper.files(in: folder.appendingPathComponent("none")).isEmpty)
    }
}
