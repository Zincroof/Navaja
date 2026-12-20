import CoreGraphics
import Foundation
import os

/// Takes the extra brightness layer off the screen if this app hangs.
///
/// The layer needs a new frame now and then or macOS may draw it as plain white. While the
/// app is stuck nothing on its main thread can hide it, so a thread of its own does, with
/// the window server's own call. It runs only while there is such a layer.
final class BoostWatchdog: @unchecked Sendable {
    static let shared = BoostWatchdog()

    private struct State {
        var windows: Set<UInt32> = []
        var lastSign: UInt64 = 0
        var isHiding = false
        var timer: (any DispatchSourceTimer)?
    }

    private typealias Connection = @convention(c) () -> Int32
    private typealias SetAlpha = @convention(c) (Int32, UInt32, Float) -> Int32
    private static let calls: (connection: Connection, setAlpha: SetAlpha)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let connection = dlsym(library, "SLSMainConnectionID"), let alpha = dlsym(library, "SLSSetWindowAlpha") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(alpha, to: SetAlpha.self))
    }()

    static let patience: UInt64 = 5_000_000_000
    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    private init() {}

    func watch(_ window: Int) {
        guard window > 0, Self.calls != nil else { return }
        state.withLockUnchecked { state in
            state.windows.insert(UInt32(window))
            state.lastSign = DispatchTime.now().uptimeNanoseconds
            guard state.timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
            timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(300))
            timer.setEventHandler { [weak self] in self?.check() }
            timer.resume()
            state.timer = timer
        }
    }

    func forget(_ window: Int) {
        state.withLockUnchecked { state in
            state.windows.remove(UInt32(clamping: window))
            guard state.windows.isEmpty else { return }
            state.timer?.cancel()
            state.timer = nil
            state.isHiding = false
        }
    }

    /// The main thread is alive.
    func sign() {
        let returning: Set<UInt32> = state.withLockUnchecked { state in
            state.lastSign = DispatchTime.now().uptimeNanoseconds  // stands still in sleep
            defer { state.isHiding = false }
            return state.isHiding ? state.windows : []
        }
        set(1, on: returning)
    }

    private func check() {
        let hiding: Set<UInt32> = state.withLockUnchecked { state in
            let now = DispatchTime.now().uptimeNanoseconds
            guard !state.isHiding, now > state.lastSign, now - state.lastSign > Self.patience else { return [] }
            state.isHiding = true
            return state.windows
        }
        if !hiding.isEmpty { Logger(subsystem: "com.crisp.app", category: "boost").error("The app hangs; extra brightness is off until it is back") }
        set(0, on: hiding)
    }

    private func set(_ alpha: Float, on windows: Set<UInt32>) {
        guard let calls = Self.calls else { return }
        for window in windows { _ = calls.setAlpha(calls.connection(), window, alpha) }
    }
}
