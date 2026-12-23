import XCTest

final class WindowListTests: XCTestCase {
    private func entry(_ id: Int, _ app: String, _ state: WindowList.State = .open, depth: Int? = nil, title: String = "", pid: pid_t = 1) -> WindowList.Entry {
        .init(id: id, pid: pid, app: app, title: title, state: state, depth: depth)
    }

    func testOrder() {
        let list = [entry(0, "A", .otherDesktop), entry(1, "Z", .minimized), entry(2, "C", .minimized, title: "2"), entry(3, "C", .minimized, title: "1"),
                    entry(4, "B", depth: 3), entry(5, "Y", depth: 0), entry(6, "A"), entry(7, "H", .hidden)]
        XCTAssertEqual(WindowList.sorted(list).map(\.id), [5, 4, 6, 3, 2, 1, 7, 0])
    }

    func testStartsAtTheWindowBefore() {
        let list = [entry(0, "A", depth: 0, pid: 5), entry(1, "B", depth: 1, pid: 6)]
        XCTAssertEqual(WindowList.start(list, front: 5), 1)
        XCTAssertEqual(WindowList.start(list, front: 9), 0)
        XCTAssertEqual(WindowList.start(list, front: nil), 0)
        XCTAssertEqual(WindowList.start([list[0]], front: 5), 0)
        XCTAssertEqual(WindowList.start([entry(0, "A", .minimized, pid: 5), list[1]], front: 5), 0)
        XCTAssertEqual(WindowList.start([], front: 5), 0)
    }

    func testStepsAround() {
        XCTAssertEqual(WindowList.step(2, by: 1, count: 3), 0)
        XCTAssertEqual(WindowList.step(0, by: -1, count: 3), 2)
        XCTAssertEqual(WindowList.step(0, by: 1, count: 0), 0)
    }
}
