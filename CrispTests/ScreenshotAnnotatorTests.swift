import CoreGraphics
import Foundation
import XCTest

final class ScreenshotAnnotatorTests: XCTestCase {
    func testNormalizedRectClampsAndOrders() {
        let rect = ScreenshotAnnotatorCore.normalizedRect(
            from: CGPoint(x: 1.2, y: 0.8),
            to: CGPoint(x: -0.1, y: 0.2)
        )
        XCTAssertEqual(rect.origin.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(rect.origin.y, 0.2, accuracy: 0.0001)
        XCTAssertEqual(rect.size.width, 1.0, accuracy: 0.0001)
        XCTAssertEqual(rect.size.height, 0.6, accuracy: 0.0001)
    }

    func testExportFilenameFormat() {
        let name = ScreenshotAnnotatorCore.exportFilename(date: Date(timeIntervalSince1970: 0))
        XCTAssertTrue(name.hasPrefix("Navaja-Shot-"))
        XCTAssertTrue(name.hasSuffix(".png"))
    }

    func testRenderRedactionModifiesPixelsAndPreservesSize() throws {
        let width = 40
        let height = 40
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let whiteImage = try XCTUnwrap(ctx.makeImage())

        let redact = ScreenshotAnnotatorCore.Annotation(
            tool: .redact,
            color: .black,
            start: CGPoint(x: 0.25, y: 0.25),
            end: CGPoint(x: 0.75, y: 0.75)
        )
        let rendered = try XCTUnwrap(ScreenshotAnnotatorCore.render(image: whiteImage, annotations: [redact]))
        XCTAssertEqual(rendered.width, width)
        XCTAssertEqual(rendered.height, height)

        // Verify center pixel is dark (redacted) while corner stays white.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let readCtx = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        readCtx.draw(rendered, in: CGRect(x: 0, y: 0, width: width, height: height))

        let centerIndex = (20 * width + 20) * 4
        XCTAssertLessThan(pixels[centerIndex], 40)
        XCTAssertEqual(pixels[0], 255)
    }
}
