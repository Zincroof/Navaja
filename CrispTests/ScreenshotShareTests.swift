import Foundation
import XCTest

final class ScreenshotShareTests: XCTestCase {
    func testValidateEndpointURL() {
        XCTAssertNotNil(ScreenshotShareCore.validateEndpointURL("https://uploads.example.com/v1/upload"))
        XCTAssertNotNil(ScreenshotShareCore.validateEndpointURL("http://localhost:8787/upload"))
        XCTAssertNotNil(ScreenshotShareCore.validateEndpointURL("http://127.0.0.1:8080/up"))
        XCTAssertNil(ScreenshotShareCore.validateEndpointURL("http://example.com/upload"))
        XCTAssertNil(ScreenshotShareCore.validateEndpointURL("file:///etc/passwd"))
        XCTAssertNil(ScreenshotShareCore.validateEndpointURL(""))
    }

    func testBuildMultipartBodySanitizesFilename() {
        let body = ScreenshotShareCore.buildMultipartBody(
            boundary: "TESTBOUNDARY",
            fields: [(name: "time", value: "24h")],
            fileField: "file",
            filename: "shot\"\r\n.png",
            mimeType: "image/png",
            fileData: Data([0x89, 0x50, 0x4E, 0x47])
        )
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(text.contains("--TESTBOUNDARY\r\n"))
        XCTAssertTrue(text.contains("name=\"time\"\r\n\r\n24h\r\n"))
        XCTAssertTrue(text.contains("filename=\"shot.png\""))
        XCTAssertTrue(text.contains("--TESTBOUNDARY--\r\n"))
    }

    func testExtractLinkFromJSONAndPlainText() {
        let plain = Data("https://litter.catbox.moe/abc123.png\n".utf8)
        XCTAssertEqual(ScreenshotShareCore.extractLink(from: plain), "https://litter.catbox.moe/abc123.png")

        let nestedJSON = Data(#"{"ok":true,"data":{"link":"https://cdn.example.com/shot.png"}}"#.utf8)
        XCTAssertEqual(ScreenshotShareCore.extractLink(from: nestedJSON, jsonKeyPath: "data.link"), "https://cdn.example.com/shot.png")

        let bad = Data(#"{"url":"javascript:alert(1)"}"#.utf8)
        XCTAssertNil(ScreenshotShareCore.extractLink(from: bad, jsonKeyPath: "url"))
    }
}
