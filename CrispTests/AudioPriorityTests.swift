import XCTest

final class AudioPriorityTests: XCTestCase {
    private func choice(_ order: [String], _ present: [String], _ current: String?, added: Set<String> = [], keepsNew: Bool = false) -> String? {
        AudioPriorityCore.choice(order: order, present: present, current: current, added: added, keepsNew: keepsNew)
    }

    func testTheHighestConnectedDeviceWins() {
        XCTAssertEqual(choice(["desk", "pods", "mac"], ["mac", "pods"], "mac"), "pods")
        XCTAssertEqual(choice(["desk", "mac"], ["mac"], nil), "mac")
        XCTAssertNil(choice(["desk", "mac"], ["mac", "desk"], "desk"))
        XCTAssertNil(choice(["desk"], ["mac"], "mac"))
        XCTAssertNil(choice([], ["mac"], "mac"))
    }

    func testAirPodsDoNotTakeTheMicrophoneButNewSpeakersAreHeard() {
        XCTAssertEqual(choice(["studio", "mac"], ["mac", "studio", "pods"], "pods", added: ["pods"]), "studio")
        XCTAssertNil(choice(["studio", "mac"], ["mac", "studio", "new"], "new", added: ["new"], keepsNew: true))
        // Listed low on purpose, or not new: the order holds.
        XCTAssertEqual(choice(["studio", "new"], ["studio", "new"], "new", added: ["new"], keepsNew: true), "studio")
        XCTAssertEqual(choice(["studio"], ["studio", "tv"], "tv", added: ["pods"], keepsNew: true), "studio")
    }

    func testShortcutStepsThroughOutputs() {
        func next(_ current: String?, order: [String] = ["b", "gone"], present: [String] = ["a", "b", "c"], skipped: Set<String> = []) -> String? {
            AudioPriorityCore.next(after: current, order: order, present: present, skipped: skipped)
        }
        XCTAssertEqual(next("b"), "a")
        XCTAssertEqual(next("a"), "c")
        XCTAssertEqual(next("c"), "b")
        XCTAssertEqual(next("b", skipped: ["a"]), "c")
        XCTAssertEqual(next("a", skipped: ["a"]), "b")
        XCTAssertNil(next("a", present: ["a"]))
        XCTAssertNil(next("a", present: ["a", "b"], skipped: ["a", "b"]))
    }

    func testReordering() {
        let list = ["a", "b", "c"].map { AudioPriorityCore.Device(uid: $0, name: $0) }
        XCTAssertEqual(AudioPriorityCore.moved(list, uid: "c", up: true).map(\.uid), ["a", "c", "b"])
        XCTAssertEqual(AudioPriorityCore.moved(list, uid: "a", up: true), list)
        XCTAssertEqual(AudioPriorityCore.moved(list, uid: "c", up: false), list)
    }
}
