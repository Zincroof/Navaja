import Darwin
import Foundation
import IOKit
import IOKit.pwr_mgt

/// `crispctl hold-lid`, started by Navaja only: the Mac stays awake with the lid closed while
/// Navaja holds the other end of this process's input. That end closes when Navaja lets go,
/// quits or crashes, so the Mac can never be left awake by accident.
func holdLid() -> Never {
    var info = stat()
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    var connection: io_connect_t = 0
    guard fstat(STDIN_FILENO, &info) == 0, info.st_mode & S_IFMT == S_IFIFO,
          IOServiceOpen(root, mach_task_self_, 0, &connection) == KERN_SUCCESS else { exit(1) }
    func keepAwake(_ on: Bool) -> Bool {
        var value: UInt64 = on ? 1 : 0
        return IOConnectCallScalarMethod(connection, UInt32(kPMSetClamshellSleepState), &value, 1, nil, nil) == KERN_SUCCESS
    }
    // Only the input decides when to stop.
    for sign in [SIGTERM, SIGINT, SIGHUP] { signal(sign, SIG_IGN) }
    // Again every few seconds: macOS resets it when a monitor is unplugged or the Mac wakes.
    while keepAwake(true) {
        var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        if poll(&input, 1, 5000) != 0 || getppid() == 1 { break }
    }
    exit(keepAwake(false) ? 0 : 1)
}
