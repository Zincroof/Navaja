import XCTest

final class DiskImageTests: XCTestCase {
    func testPickingTheApp() {
        XCTAssertEqual(DiskImage.app(in: ["Firefox.app", "Applications", ".DS_Store", ".background"]), "Firefox.app")
        XCTAssertEqual(DiskImage.app(in: ["Tool.app", "Uninstall Tool.app", "Read Me.txt"]), "Tool.app")
        XCTAssertEqual(DiskImage.app(in: ["Installous.app"]), "Installous.app")
        for none in [["A.app", "B.app"], ["Install Tool.app"], ["Tool Installer.app"], ["CapCut-Downloader.app"], ["Tool.pkg"], [".Hidden.app"], []] { XCTAssertNil(DiskImage.app(in: none), "\(none)") }
    }

    func testWhichImages() {
        XCTAssertTrue(DiskImage.isPersonal("/Volumes/Data/Downloads/Tool 1.2.DMG"))
        XCTAssertTrue(DiskImage.isPersonal("/Volumes/Stick/Tool.dmg"))
        for other in ["/Volumes/Data/Library/Caches/x/Tool.dmg", "/private/var/folders/x/Tool.dmg", "/tmp/Tool.dmg", "/Volumes/Data/Tool.iso", "/Volumes/Data/.cache/Tool.dmg"] { XCTAssertFalse(DiskImage.isPersonal(other), other) }
    }

    func testFindingTheFile() throws {
        let info: [String: Any] = ["images": [
            ["image-path": "/a.dmg", "system-entities": [["dev-entry": "/dev/disk4"], ["mount-point": "/Volumes/A"]]],
            ["image-path": "/b.dmg", "system-entities": [["mount-point": "/Volumes/B"]]]
        ]]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        XCTAssertEqual(DiskImage.file(ofDisk: "/Volumes/B", in: data), "/b.dmg")
        XCTAssertNil(DiskImage.file(ofDisk: "/Volumes/C", in: data))
        XCTAssertNil(DiskImage.file(ofDisk: "/Volumes/A", in: Data()))
    }

    func testMakers() {
        let one = DiskImage.Maker.known(name: "One", team: "111"), two = DiskImage.Maker.known(name: "Two", team: "222")
        XCTAssertFalse(DiskImage.isOtherMaker(new: one, old: one))
        XCTAssertTrue(DiskImage.isOtherMaker(new: two, old: one))
        XCTAssertTrue(DiskImage.isOtherMaker(new: .unknown, old: one))
        XCTAssertFalse(DiskImage.isOtherMaker(new: one, old: .unknown))
    }
}
