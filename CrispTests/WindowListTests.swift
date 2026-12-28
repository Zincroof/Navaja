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

    func testScopeFiltering() {
        let list = [
            WindowList.Entry(id: 0, pid: 1, app: "A", title: "Main", state: .open, depth: 0, displayID: 10),
            WindowList.Entry(id: 1, pid: 2, app: "B", title: "Side", state: .open, depth: 1, displayID: 20),
            WindowList.Entry(id: 2, pid: 3, app: "C", title: "Min", state: .minimized, depth: nil, displayID: 10),
            WindowList.Entry(id: 3, pid: 4, app: "D", title: "", state: .otherDesktop, depth: nil, displayID: nil)
        ]

        XCTAssertEqual(WindowList.filtered(list, scope: .all, currentDisplayID: 10).map(\.id), [0, 1, 2, 3])
        XCTAssertEqual(WindowList.filtered(list, scope: .currentSpace, currentDisplayID: 10).map(\.id), [0, 1, 2])
        XCTAssertEqual(WindowList.filtered(list, scope: .currentDisplay, currentDisplayID: 10).map(\.id), [0, 2])
        XCTAssertEqual(WindowList.filtered(list, scope: .currentDisplay, currentDisplayID: 20).map(\.id), [1])
        XCTAssertEqual(WindowList.filtered(list, scope: .currentDisplay, currentDisplayID: nil).map(\.id), [0, 1, 2])
    }

    func testGridLayoutCapsColumnsAndHeight() {
        let single = WindowList.gridLayout(count: 1, maxWidth: 940, maxHeight: 600)
        XCTAssertEqual(single.columns, 1)

        let six = WindowList.gridLayout(count: 6, maxWidth: 940, maxHeight: 600)
        XCTAssertEqual(six.columns, 4)
        XCTAssertLessThanOrEqual(six.size.width, 940)
        XCTAssertLessThanOrEqual(six.size.height, 600)

        let narrow = WindowList.gridLayout(count: 6, maxWidth: 480, maxHeight: 300)
        XCTAssertEqual(narrow.columns, 2)
        XCTAssertLessThanOrEqual(narrow.size.height, 300)
    }
}
