import XCTest

final class SpeedTestResultTests: XCTestCase {
    func testReadsAResult() {
        let result = SpeedTestResult(json: Data(#"{"dl_throughput": 168190080, "ul_throughput": 25067204, "base_rtt": 192.43, "dl_bytes_transferred": 265309637, "ul_bytes_transferred": 37748736}"#.utf8))
        XCTAssertEqual(result?.download, 168190080)
        XCTAssertEqual(result?.upload, 25067204)
        XCTAssertEqual(result?.delay, 192.43)
        XCTAssertEqual(result?.used, 303058373)
    }

    func testFailuresHaveNoResult() {
        for text in ["", "{}", #"{"error_code": -1009, "error_domain": "NSURLErrorDomain"}"#,
                     #"{"error_code": -1001, "dl_throughput": 5, "ul_throughput": 5}"#, #"{"dl_throughput": 0, "ul_throughput": 5}"#] {
            XCTAssertNil(SpeedTestResult(json: Data(text.utf8)), text)
        }
    }

    func testSpeeds() {
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(SpeedTestResult.speed(203_694_448, locale: english), "204 Mbps")
        XCTAssertEqual(SpeedTestResult.speed(4_560_000, locale: english), "4.6 Mbps")
        XCTAssertEqual(SpeedTestResult.speed(9_990_000, locale: english), "10 Mbps")
        XCTAssertEqual(SpeedTestResult.speed(999_700_000, locale: english), "1 Gbps")
        XCTAssertEqual(SpeedTestResult.speed(1_240_000_000, locale: english), "1.2 Gbps")
    }
}
