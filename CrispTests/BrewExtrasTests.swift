import XCTest

final class BrewExtrasTests: XCTestCase {
    func testNamesThatAreNotPackages() {
        for bad in ["--force", "-y", "Users/me/Downloads/evil.rb", "evil.rb", "a/b/c/d", "a//b", "../x", "a b", "x;rm", "$(id)", "x\nvlc", "/etc/x", "~/x", ""] { XCTAssertFalse(BrewList.isToken(bad), bad) }
        for good in ["vlc", "python@3.13", "gtk+", "some/list/thing", "font-fira-code"] { XCTAssertTrue(BrewList.isToken(good), good) }
    }

    private func package(_ token: String, app: Bool, installed: String? = "1", wanted: Bool = true) -> BrewList.Package {
        BrewList.Package(token: token, isApp: app, name: token, installed: installed, isWanted: wanted)
    }

    func testAppListGoesThereAndBack() {
        let here = [package("wget", app: false), package("aom", app: false, wanted: false), package("firefox", app: true), package("own/list/tool", app: true), package("vlc", app: true, installed: nil)]
        let text = BrewExtras.file(here, lists: ["some/other"])
        XCTAssertEqual(BrewExtras.read(text), BrewExtras.AppList(lists: ["own/list", "some/other"], tools: ["wget"], apps: ["firefox", "own/list/tool"]))
        XCTAssertTrue(BrewExtras.missing(BrewExtras.read(text), installed: here).isEmpty)
        XCTAssertEqual(BrewExtras.missing(BrewExtras.read(text), installed: []).map(\.token), ["firefox", "own/list/tool", "wget"])
    }

    func testReadsOnlyNames() {
        let list = BrewExtras.read("""
        # a note
        tap 'homebrew/bundle'
        tap "nolist"
        brew "mysql@8.0", restart_service: true
          cask("firefox")
        cask "firefox"
        cask "--force"
        mas "Xcode", id: 497799835
        system "rm -rf /"
        """)
        XCTAssertEqual(list, BrewExtras.AppList(lists: ["homebrew/bundle"], tools: ["mysql@8.0"], apps: ["firefox"], skipped: 4))
        XCTAssertTrue(BrewExtras.read("").isEmpty)
    }

    func testMissingIgnoresWhereItCameFrom() {
        let list = BrewExtras.AppList(apps: ["own/list/tool"])
        XCTAssertTrue(BrewExtras.missing(list, installed: [package("tool", app: true)]).isEmpty)
        XCTAssertEqual(BrewExtras.missing(list, installed: [package("tool", app: false)]).count, 1)
    }

    func testListNames() {
        XCTAssertEqual(BrewExtras.listName(" Owner/Name "), "owner/name")
        XCTAssertEqual(BrewExtras.listName("https://github.com/owner/homebrew-name.git"), "owner/name")
        XCTAssertEqual(BrewExtras.listName("brew tap owner/name"), "owner/name")
        for bad in ["", "name", "a/b/c", "--force/x", "a/", "a/../b", "a b/c", "https://example.com/a/b"] { XCTAssertNil(BrewExtras.listName(bad), bad) }
        XCTAssertEqual(BrewExtras.list(of: "a/b/c"), "a/b")
        XCTAssertNil(BrewExtras.list(of: "firefox"))
    }

    func testLists() {
        let data = Data(#"[{"name":"homebrew/core","official":true},{"name":"b/x","official":false,"trusted":false,"remote":"https://github.com/b/homebrew-x","formula_names":["b/x/one"],"cask_tokens":["b/x/two"]},{"name":"a/y","trusted":true,"remote":"git@host:a"}]"#.utf8)
        let lists = BrewExtras.lists(data)
        XCTAssertEqual(lists.map(\.name), ["a/y", "b/x"])
        XCTAssertEqual(lists.map(\.isTrusted), [true, false])
        XCTAssertEqual(lists[1].count, 2)
        XCTAssertNil(lists[0].website)
        XCTAssertTrue(BrewExtras.lists(Data("Error".utf8)).isEmpty)
    }

    func testGuesses() {
        let names = ["visual-studio-code", "visual-studio-code@insiders", "iterm2", "docker-desktop", "docker-compose-app", "vlc"]
        XCTAssertEqual(BrewExtras.guesses(for: "Visual Studio Code", in: names), ["visual-studio-code"])
        XCTAssertEqual(BrewExtras.guesses(for: "iTerm", in: names), ["iterm2"])
        XCTAssertEqual(BrewExtras.guesses(for: "Docker", in: names), ["docker-desktop", "docker-compose-app"])
        XCTAssertTrue(BrewExtras.guesses(for: "映", in: names).isEmpty)
    }

    func testOwnApps() {
        let info = Data("""
        {"formulae":[],"casks":[
         {"token":"one","name":["One"],"version":"2.0,20","auto_updates":true,"artifacts":[{"app":["One.app"]},{"zap":[{"trash":["~/Library/Caches/com.maker.one"]}]}]},
         {"token":"two","name":["Two"],"version":"2.0","artifacts":[{"app":["Two.app"]}]},
         {"token":"three","name":["Three"],"version":"3.0","artifacts":[{"app":["Three.app"]}]},
         {"token":"four","name":["Four"],"version":"1","artifacts":[{"app":["Four.app"]}]}]}
        """.utf8)
        func app(_ name: String, _ version: String, store: Bool = false, id: String? = nil) -> AppUpdates.App {
            AppUpdates.App(path: "/Applications/\(name).app", bundleID: id ?? "com.maker.\(name.lowercased())", version: version, build: "9", isFromStore: store)
        }
        func own(_ apps: [AppUpdates.App]) -> [BrewExtras.Own] { BrewExtras.own(apps, info: info, owned: ["four"], system: [27], tag: nil) }
        XCTAssertEqual(own([app("One", "1.0"), app("Two", "1.0"), app("Three", "3.0"), app("Four", "1")]).map(\.token), ["one", "two", "three"])
        XCTAssertEqual(own([app("One", "1.0"), app("Two", "1.0"), app("Three", "3.0")]).map(\.isReady), [true, false, true])
        // From the App Store, or another app with the same name.
        XCTAssertTrue(own([app("One", "1.0", store: true), app("One", "1.0", id: "org.other.one")]).isEmpty)
        XCTAssertTrue(BrewExtras.own([app("One", "1")], info: Data(), owned: [], system: [27], tag: nil).isEmpty)
    }

    func testPopularNamesAreSafe() {
        XCTAssertTrue(BrewExtras.popular.allSatisfy(BrewList.isToken))
        XCTAssertEqual(Set(BrewExtras.popular).count, BrewExtras.popular.count)
    }
}
