import XCTest

final class BrewListTests: XCTestCase {
    private let info = Data("""
    {"formulae":[
      {"name":"wget","full_name":"wget","desc":"Internet file retriever","homepage":"https://www.gnu.org","versions":{"stable":"1.25"},"installed":[{"version":"1.24","installed_on_request":true}],"outdated":false,"pinned":false,"deprecated":false,"disabled":false},
      {"name":"aom","full_name":"aom","desc":null,"homepage":"file:///etc","versions":{"stable":"3"},"installed":[{"version":"3","installed_on_request":false}],"deprecated":true}],
     "casks":[{"token":"firefox","full_token":"firefox","name":["Mozilla Firefox"],"desc":"Web browser","homepage":"https://firefox.com","version":"159.0,77","installed":"158.0,76","artifacts":[{"uninstall":[{"quit":"x"}]},{"app":["Firefox.app"],"target":"/Applications/Firefox.app"},{"zap":[]}]},
      {"token":"stats","name":["Stats"],"version":"2","installed":null}]}
    """.utf8)

    func testReads() throws {
        let list = try BrewList.packages(info)
        XCTAssertEqual(list.map(\.token), ["aom", "firefox", "stats", "wget"])
        XCTAssertEqual(list.map(\.isWanted), [false, true, true, true])
        XCTAssertEqual(list[1].name, "Mozilla Firefox")
        XCTAssertEqual(list[1].installed, "158.0")
        XCTAssertEqual(list[1].bundle, "Firefox.app")
        XCTAssertNil(list[2].installed)
        XCTAssertNil(list[0].homepage)
        XCTAssertTrue(list[0].isRetired)
        XCTAssertThrowsError(try BrewList.packages(Data("Error".utf8)))
    }

    func testOutdated() throws {
        let old = Data("""
        {"formulae":[{"name":"wget","installed_versions":["1.24"],"current_version":"1.25_1","pinned":true}],"casks":[{"name":"firefox","current_version":"160.0,80"}]}
        """.utf8)
        let list = try BrewList.mark(BrewList.packages(info), outdated: old)
        XCTAssertEqual(list.filter(\.isOutdated).map(\.token), ["firefox", "wget"])
        XCTAssertEqual(list.filter(\.canUpdate).map(\.token), ["firefox"])
        XCTAssertEqual(list[1].latest, "160.0")
        XCTAssertEqual(list[3].latest, "1.25_1")
    }

    func testFromAnotherList() throws {
        let info = Data(#"{"formulae":[],"casks":[{"token":"tool","full_token":"owner/list/tool","name":["Tool"],"version":"1","installed":"1"}]}"#.utf8)
        let old = Data(#"{"formulae":[],"casks":[{"name":"tool","current_version":"2"}]}"#.utf8)
        let list = try BrewList.mark(BrewList.packages(info), outdated: old)
        XCTAssertEqual(list.map(\.token), ["owner/list/tool"])
        XCTAssertTrue(list[0].canUpdate)
    }

    func testSearchOrder() {
        XCTAssertEqual(BrewList.found("awget\nwget2\nwget\n==> Formulae\n\n--evil\n", for: "wget"), ["wget", "wget2", "awget"])
        XCTAssertEqual(BrewList.found("a1\na2\na3", for: "a", most: 2).count, 2)
    }

    func testNames() {
        for good in ["wget", "python@3.14", "homebrew/core/wget", "g++", "7zip"] { XCTAssertTrue(BrewList.isToken(good), good) }
        for bad in ["", "--cask", "-f", "a b", "a;b", "$(a)", "../a", "/etc", "a..b", "é"] { XCTAssertFalse(BrewList.isToken(bad), bad) }
    }

    func testProblems() {
        XCTAssertEqual(BrewList.problem("==> Downloading\nError: No such keg: /opt/a\nmore"), "No such keg: /opt/a")
        XCTAssertEqual(BrewList.problem("Error: Refusing to uninstall a\nbecause it is required by b"), "Refusing to uninstall a")
        XCTAssertEqual(BrewList.problem("Error: These are needed:\nb\nc"), "These are needed: b c")
        XCTAssertNil(BrewList.problem("fine"))
        XCTAssertTrue(BrewList.needsTerminal("x\nsudo: a terminal is required to read the password; use\n"))
        XCTAssertFalse(BrewList.needsTerminal("sudo is mentioned"))
    }
}
