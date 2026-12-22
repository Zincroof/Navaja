import XCTest

final class CameraMirrorTests: XCTestCase {
    private let own = CameraMirrorCore.Camera(id: "own", name: "FaceTime HD Camera", isBuiltIn: true)
    private let usb = CameraMirrorCore.Camera(id: "usb", name: "Webcam")
    private let phone = CameraMirrorCore.Camera(id: "phone", name: "iPhone Camera", isPhone: true)

    func testPicksTheRightCamera() {
        XCTAssertNil(CameraMirrorCore.pick([], chosen: "usb"))
        XCTAssertEqual(CameraMirrorCore.pick([phone, usb, own], chosen: nil), own)
        XCTAssertEqual(CameraMirrorCore.pick([phone, usb, own], chosen: "phone"), phone)
        XCTAssertEqual(CameraMirrorCore.pick([phone, usb], chosen: "gone"), usb)
        XCTAssertEqual(CameraMirrorCore.pick([phone], chosen: nil), phone)
    }

    func testACoveredCameraIsLeftOut() {
        var covered = own
        covered.isCovered = true
        XCTAssertEqual(CameraMirrorCore.pick([covered, usb], chosen: "own"), usb)
        XCTAssertNil(CameraMirrorCore.pick([covered], chosen: "own"))
    }

    func testShape() {
        XCTAssertEqual(CameraMirrorCore.shape(width: 1920, height: 1080), CGSize(width: 1920, height: 1080))
        XCTAssertEqual(CameraMirrorCore.shape(width: 0, height: 0), CGSize(width: 16, height: 9))
    }
}
