import AppKit
import IOKit.hid
import os.log

/// A tap with three fingers on the trackpad clicks the middle button.
/// Listens to the trackpad only while on. The touches are looked at and forgotten.
@MainActor
final class ThreeFingerClickService: ObservableObject {
    static let shared = ThreeFingerClickService()
    private static let key = "navaja.threeFingerClick.enabled"

    @Published var isEnabled = UserDefaults.standard.bool(forKey: key) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.key)
            guard isEnabled != oldValue else { return }
            if isEnabled, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published private(set) var needsAccess = false

    /// False if a macOS update took the private calls away. The tool then hides.
    static var isAvailable: Bool { Trackpads.calls != nil }

    /// macOS has its own use for this tap.
    static var looksUpWords: Bool {
        ["com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad"].contains {
            (CFPreferencesCopyAppValue("TrackpadThreeFingerTapGesture" as CFString, $0 as CFString) as? Int ?? 0) != 0
        }
    }

    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var arrivals: IOHIDManager?
    private var later: Task<Void, Never>?

    private init() {}

    /// At start, after a change, and when the access is given or taken away.
    func update() {
        let wants = isEnabled && Self.isAvailable, trusted = AXIsProcessTrusted()
        if needsAccess != (wants && !trusted) { needsAccess = wants && !trusted }
        watch(wants)
        if wants, trusted { Trackpads.start() } else { Trackpads.stop() }
    }

    private func watch(_ on: Bool) {
        if on, tokens.isEmpty {
            let access = DistributedNotificationCenter.default(), workspace = NSWorkspace.shared.notificationCenter
            tokens = [
                (access, access.addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { ThreeFingerClickService.shared.updateSoon(startsOver: false) }
                }),
                // The trackpad goes quiet after a sleep until it is asked again.
                (workspace, workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { ThreeFingerClickService.shared.updateSoon(startsOver: true) }
                })
            ]
            // Only tells when a trackpad comes or goes: never opened.
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerSetDeviceMatching(manager, [
                kIOHIDDeviceUsagePageKey: kHIDPage_Digitizer, kIOHIDDeviceUsageKey: kHIDUsage_Dig_TouchPad
            ] as CFDictionary)
            let changed: IOHIDDeviceCallback = { _, _, _, _ in
                MainActor.assumeIsolated { ThreeFingerClickService.shared.updateSoon(startsOver: true) }
            }
            IOHIDManagerRegisterDeviceMatchingCallback(manager, changed, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, changed, nil)
            IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            arrivals = manager
        } else if !on, !tokens.isEmpty {
            for (center, token) in tokens { center.removeObserver(token) }
            tokens = []
            later?.cancel()
            if let arrivals {
                IOHIDManagerRegisterDeviceMatchingCallback(arrivals, nil, nil)
                IOHIDManagerRegisterDeviceRemovalCallback(arrivals, nil, nil)
                IOHIDManagerUnscheduleFromRunLoop(arrivals, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            }
            arrivals = nil
        }
    }

    /// The access, a wake and a new trackpad all take a moment to show.
    private func updateSoon(startsOver: Bool) {
        later?.cancel()
        later = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            if startsOver { Trackpads.stop() }
            update()
        }
    }

    fileprivate func tapped() {
        guard isEnabled, AXIsProcessTrusted(), NSEvent.pressedMouseButtons == 0 else { return }
        MouseService.middleClick()
    }
}

/// The trackpads' own reports, through a private macOS framework.
private enum Trackpads {
    typealias Report = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    struct Calls: @unchecked Sendable {
        let list: @convention(c) () -> Unmanaged<CFArray>?
        let size: @convention(c) (AnyObject, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
        let register: @convention(c) (AnyObject, Report) -> Void
        let unregister: @convention(c) (AnyObject, Report) -> Void
        let start: @convention(c) (AnyObject, Int32) -> Int32
        let stop: @convention(c) (AnyObject) -> Int32
    }

    static let calls: Calls? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY) else { return nil }
        func find<T>(_ name: String, _: T.Type = T.self) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
        guard let list = find("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self),
              let size = find("MTDeviceGetSensorSurfaceDimensions", (@convention(c) (AnyObject, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self),
              let register = find("MTRegisterContactFrameCallback", (@convention(c) (AnyObject, Report) -> Void).self),
              let unregister = find("MTUnregisterContactFrameCallback", (@convention(c) (AnyObject, Report) -> Void).self),
              let start = find("MTDeviceStart", (@convention(c) (AnyObject, Int32) -> Int32).self),
              let stop = find("MTDeviceStop", (@convention(c) (AnyObject) -> Int32).self) else { return nil }
        return Calls(list: list, size: size, register: register, unregister: unregister, start: start, stop: stop)
    }()

    private static let log = Logger(subsystem: "com.crisp.app", category: "trackpad")
    @MainActor private static var running: [AnyObject] = []

    @MainActor static func start() {
        guard running.isEmpty, let calls, let all = calls.list()?.takeRetainedValue() as [AnyObject]? else { return }
        // A Magic Mouse reports touches too, but is taller than wide.
        running = all.filter { device in
            var width: Int32 = 0, height: Int32 = 0
            return calls.size(device, &width, &height) == 0 && width > height
        }
        state.withLock { $0 = State() }
        for device in running {
            calls.register(device, report)
            if calls.start(device, 0) != 0 { log.error("A trackpad did not start") }
        }
    }

    @MainActor static func stop() {
        guard let calls else { return }
        for device in running {
            calls.unregister(device, report)
            _ = calls.stop(device)
        }
        running = []
    }

    private struct State {
        /// By trackpad.
        var taps: [UnsafeRawPointer?: FingerTap] = [:]
        var clicks: UInt32 = 0
        var hasReported = false
        /// The reports look different from what is known, so nothing is read from them.
        var isStrange = false
    }
    private static let state = OSAllocatedUnfairLock(uncheckedState: State())

    /// Each touch takes 96 bytes: its number at 16, its state at 20 and its place at 32 and 36.
    private static let report: Report = { device, touches, count, time, _ in
        guard (0...20).contains(count) else { return 0 }
        var fingers: [FingerTap.Finger] = [], isStrange = false
        if let touches {
            for index in 0..<Int(count) {
                let touch = touches + index * 96
                let state = touch.loadUnaligned(fromByteOffset: 20, as: Int32.self)
                let x = touch.loadUnaligned(fromByteOffset: 32, as: Float.self), y = touch.loadUnaligned(fromByteOffset: 36, as: Float.self)
                guard (0...7).contains(state), (-0.5...1.5).contains(x), (-0.5...1.5).contains(y) else { isStrange = true; break }
                // 3 to 5: on the surface. The others hover or have just left.
                if (3...5).contains(state) {
                    fingers.append(.init(id: touch.loadUnaligned(fromByteOffset: 16, as: Int32.self), x: Double(x), y: Double(y)))
                }
            }
        }
        let clicks = CGEventSource.counterForEventType(.combinedSessionState, eventType: .leftMouseDown)
            &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: .rightMouseDown)
        let tapped = state.withLockUnchecked { state -> Bool in
            if !state.hasReported, count > 0 {
                state.hasReported = true
                log.notice("The trackpad reports touches")
            }
            if isStrange, !state.isStrange {
                state.isStrange = true
                log.error("The trackpad's reports are not as expected")
            }
            guard !state.isStrange else { return false }
            let isNew = state.taps[device] == nil
            if isNew { state.clicks = clicks }
            let done = state.taps[device, default: FingerTap()].add(fingers, at: time)
            if fingers.isEmpty { state.taps[device] = nil }
            // Pressing the trackpad down is a click already.
            return done && clicks == state.clicks
        }
        if tapped { Task { @MainActor in ThreeFingerClickService.shared.tapped() } }
        return 0
    }
}
