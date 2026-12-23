import XCTest

final class HostsFileTests: XCTestCase {
    private let text = "##\n# Host Database\n#\n127.0.0.1\tlocalhost\n255.255.255.255\tbroadcasthost\n::1             localhost\n0.0.0.0 ads.test # mine\n# 10.0.0.2 nas nas.local\n"

    func testStaysTheSame() {
        for one in [text, "", "\n", "127.0.0.1 a", "a\r\nb"] { XCTAssertEqual(HostsFile(one).text, one) }
    }

    func testReads() {
        let rows = HostsFile(text).rows
        XCTAssertEqual(rows.map(\.entry.names), [["localhost"], ["broadcasthost"], ["localhost"], ["ads.test"], ["nas", "nas.local"]])
        XCTAssertEqual(rows.map(\.entry.isOn), [true, true, true, true, false])
        XCTAssertEqual(rows.map(\.isSystem), [true, true, true, false, false])
        XCTAssertEqual(rows[3].entry.note, "# mine")
        XCTAssertNil(HostsFile.parse("# 3 words here"))
        XCTAssertNil(HostsFile.parse("# Added by Docker Desktop"))
        XCTAssertNil(HostsFile.parse("127.0.0.1"))
        XCTAssertNotNil(HostsFile.parse("fe80::1%lo0 localhost"))
    }

    func testTurningOffAndOn() {
        var file = HostsFile(text)
        file.set(file.rows[3], isOn: false)
        XCTAssertTrue(file.text.contains("\n# 0.0.0.0\tads.test # mine\n"))
        file.set(file.rows[4], isOn: true)
        XCTAssertTrue(file.text.contains("\n10.0.0.2\tnas nas.local\n"))
        XCTAssertTrue(file.text.hasPrefix("##\n# Host Database\n#\n127.0.0.1\tlocalhost\n"))
        file.remove(file.rows[4])
        XCTAssertFalse(file.text.contains("nas"))
    }

    func testBlocking() {
        var file = HostsFile(text)
        file.block("example.com")
        XCTAssertTrue(file.text.hasSuffix("\n0.0.0.0\texample.com www.example.com\n::\texample.com www.example.com\n"))
        XCTAssertEqual(file.rows.count, 6)
        XCTAssertEqual(file.rows.last?.lines.count, 2)
        file.set(file.rows[5], isOn: false)
        XCTAssertEqual(file.rows.last?.entry.isOn, false)
        XCTAssertEqual(file.rows.count, 6)
        file.remove(file.rows[5])
        XCTAssertEqual(file.text, text)
        var bare = HostsFile("127.0.0.1 localhost")
        bare.point("a.test", to: "10.0.0.1")
        XCTAssertEqual(bare.text, "127.0.0.1 localhost\n10.0.0.1\ta.test\n")
    }

    func testNames() {
        XCTAssertEqual(HostsFile.name(from: " https://WWW.Example.com:443/page?x "), "www.example.com")
        for bad in ["", "a b", "x;rm", "'a'", "$(a)", "-a", "..", "é.com"] { XCTAssertNil(HostsFile.name(from: bad), bad) }
        for bad in ["", "1.2.3", "300.1.1.1", "a.b.c.d", "1.1.1.1 x", "%"] { XCTAssertFalse(HostsFile.isAddress(bad), bad) }
    }

    /// The real command on a file of its own, without the password.
    func testSaveCommand() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("hosts")
        try Data("old\n".utf8).write(to: file)
        for new in ["it's \"new\" $HOME\n", "newer\n"] {
            // The last two lines are about the whole Mac.
            let command = try XCTUnwrap(HostsFile.saveCommand(new, path: file.path)).components(separatedBy: "\n").dropLast(2).joined(separator: "\n")
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", command]
            try shell.run()
            shell.waitUntilExit()
            XCTAssertEqual(shell.terminationStatus, 0)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), new)
        }
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("hosts.before-navaja"), encoding: .utf8), "old\n")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["hosts", "hosts.before-navaja"])
        XCTAssertNil(HostsFile.saveCommand(String(repeating: "a", count: 100 * 1024)))
    }
}
