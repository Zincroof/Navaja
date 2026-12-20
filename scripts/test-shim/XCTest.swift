// Just enough XCTest to run CrispTests with the Command Line Tools, which ship no
// XCTest. Used by scripts/test.sh only when Xcode is missing; CI uses the real one.
@_exported import Foundation

nonisolated(unsafe) public var failureCount = 0

public func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    failureCount += 1
    print("\(file):\(line): error: \(message.isEmpty ? "failed" : message)")
}

@objcMembers open class XCTestCase: NSObject {
    public required override init() { super.init() }
    open func setUp() {}
    open func tearDown() {}
    open func setUpWithError() throws {}
    open func tearDownWithError() throws {}
}

private func check(_ ok: @autoclosure () throws -> Bool, _ what: @autoclosure () -> String, _ message: () -> String,
                   _ file: StaticString, _ line: UInt) {
    do {
        if try !ok() { XCTFail("\(what()) \(message())", file: file, line: line) }
    } catch { XCTFail("threw \(error) \(message())", file: file, line: line) }
}

public func XCTAssert(_ a: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String = "",
                      file: StaticString = #filePath, line: UInt = #line) { check(try a(), "not true", m, file, line) }
public func XCTAssertTrue(_ a: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String = "",
                          file: StaticString = #filePath, line: UInt = #line) { check(try a(), "not true", m, file, line) }
public func XCTAssertFalse(_ a: @autoclosure () throws -> Bool, _ m: @autoclosure () -> String = "",
                           file: StaticString = #filePath, line: UInt = #line) { check(try !a(), "not false", m, file, line) }
public func XCTAssertNil(_ a: @autoclosure () throws -> Any?, _ m: @autoclosure () -> String = "",
                         file: StaticString = #filePath, line: UInt = #line) { check(try a() == nil, "not nil", m, file, line) }
public func XCTAssertNotNil(_ a: @autoclosure () throws -> Any?, _ m: @autoclosure () -> String = "",
                            file: StaticString = #filePath, line: UInt = #line) { check(try a() != nil, "nil", m, file, line) }

private func compare<T>(_ a: () throws -> T, _ b: () throws -> T, _ op: String, _ message: () -> String,
                        _ file: StaticString, _ line: UInt, _ ok: (T, T) -> Bool) {
    do {
        let x = try a(), y = try b()
        if !ok(x, y) { XCTFail("\(x) \(op) \(y) does not hold \(message())", file: file, line: line) }
    } catch { XCTFail("threw \(error) \(message())", file: file, line: line) }
}

public func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                         _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, "==", m, file, line, ==)
}
public func XCTAssertNotEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                            _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, "!=", m, file, line, !=)
}
public func XCTAssertEqual<T: FloatingPoint>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, accuracy: T,
                                             _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, "~=", m, file, line) { abs($0 - $1) <= accuracy }
}
public func XCTAssertLessThan<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                             _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, "<", m, file, line, <)
}
public func XCTAssertLessThanOrEqual<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                                    _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, "<=", m, file, line, <=)
}
public func XCTAssertGreaterThan<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                                _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, ">", m, file, line, >)
}
public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
                                                       _ m: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line) {
    compare(a, b, ">=", m, file, line, >=)
}
public func XCTAssertThrowsError<T>(_ a: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "",
                                    file: StaticString = #filePath, line: UInt = #line, _ handler: (Error) -> Void = { _ in }) {
    do { _ = try a(); XCTFail("did not throw \(m())", file: file, line: line) } catch { handler(error) }
}
public func XCTAssertNoThrow<T>(_ a: @autoclosure () throws -> T, _ m: @autoclosure () -> String = "",
                                file: StaticString = #filePath, line: UInt = #line) {
    do { _ = try a() } catch { XCTFail("threw \(error) \(m())", file: file, line: line) }
}
public struct UnwrapError: Error {}
public func XCTUnwrap<T>(_ a: @autoclosure () throws -> T?, _ m: @autoclosure () -> String = "",
                         file: StaticString = #filePath, line: UInt = #line) throws -> T {
    if let value = try a() { return value }
    XCTFail("nil \(m())", file: file, line: line)
    throw UnwrapError()
}

/// Runs every `test…` method of every XCTestCase subclass in the executable.
public func runAllTests() -> Never {
    setvbuf(stdout, nil, _IOLBF, 0)
    var count: UInt32 = 0
    var ran = 0
    let names = objc_copyClassNamesForImage(class_getImageName(XCTestCase.self)!, &count)!
    for i in 0..<Int(count) {
        guard let type = objc_getClass(names[i]) as? XCTestCase.Type, type != XCTestCase.self else { continue }
        var methodCount: UInt32 = 0
        guard let methods = class_copyMethodList(type, &methodCount) else { continue }
        for j in 0..<Int(methodCount) {
            let selector = method_getName(methods[j]), name = NSStringFromSelector(selector)
            guard name.hasPrefix("test") else { continue }
            let test = type.init(), before = failureCount
            test.setUp()
            let implementation = method_getImplementation(methods[j])
            if name.hasSuffix("WithCompletionHandler:") {  // async, not throwing
                typealias Async = @convention(c) (AnyObject, Selector, @escaping @convention(block) () -> Void) -> Void
                let done = DispatchSemaphore(value: 0)
                unsafeBitCast(implementation, to: Async.self)(test, selector) { done.signal() }
                let deadline = Date().addingTimeInterval(30)
                while done.wait(timeout: .now()) == .timedOut {
                    guard Date() < deadline else { XCTFail("\(type).\(name) timed out"); break }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.005))
                }
            } else if name.hasSuffix("AndReturnError:") {
                typealias Throwing = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> Bool
                var error: NSError?
                if !unsafeBitCast(implementation, to: Throwing.self)(test, selector, &error) {
                    XCTFail("\(type).\(name) threw \(String(describing: error))")
                }
            } else {
                typealias Plain = @convention(c) (AnyObject, Selector) -> Void
                unsafeBitCast(implementation, to: Plain.self)(test, selector)
            }
            test.tearDown()
            ran += 1
            if failureCount > before { print("FAILED \(type).\(name)") }
        }
    }
    print("\(ran) tests, \(failureCount) failures")
    exit(failureCount == 0 && ran > 0 ? 0 : 1)
}
