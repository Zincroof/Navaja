import AppKit
import QuartzCore

/// Wheel scrolling: the other direction than the trackpad, and smooth. Its tap exists only
/// while a mouse uses one of them, and the frame clock only while something still glides.
/// Trackpads and Magic Mouse scroll continuously and pass untouched.
@MainActor
final class ScrollService: NSObject {
    static let shared = ScrollService()

    /// Marks this app's own events, which come by the tap again.
    private static let marker: Int64 = 0x41494F44
    /// A wheel's bare distance is short: apps expect to add their own.
    private static let baseDistance = 3.0

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var vertical = ScrollSmoother()
    private var horizontal = ScrollSmoother()
    private var settings = ScrollSettings()
    private var flags: CGEventFlags = []
    private var link: CADisplayLink?
    private var linkScreen: CGDirectDisplayID = 0
    private var lastFrame = 0.0
    private let source: CGEventSource? = {
        let source = CGEventSource(stateID: .privateState)
        source?.localEventsSuppressionInterval = 0
        source?.pixelsPerLine = 10
        return source
    }()

    func update(needed: Bool) {
        if needed, AXIsProcessTrusted() {
            if tap == nil { install() }
        } else {
            remove()
        }
    }

    private func install() {
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.scrollWheel.rawValue),
            callback: { _, type, event, _ in ScrollService.handle(type: type, event: event) }, userInfo: nil) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        tapSource = source
    }

    private func remove() {
        stopGliding()
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        tapSource = nil
    }

    /// Called on the main run loop, where the tap is scheduled.
    private nonisolated static func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Not switched back on here, as in MouseService.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    shared.remove()
                    MouseService.shared.updateTapsSoon()
                }
            }
            return Unmanaged.passUnretained(event)
        }
        nonisolated(unsafe) let event = event
        return MainActor.assumeIsolated { shared.handle(event) } ? Unmanaged.passUnretained(event) : nil
    }

    /// Whether the event goes on to the app.
    private func handle(_ event: CGEvent) -> Bool {
        guard event.getIntegerValueField(.eventSourceUserData) != Self.marker,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return true }
        let settings = MouseService.shared.scroll(sentBy: event)
        guard settings.isActive else { return true }
        // Zooming with a key held stays as it is, apart from the direction.
        guard settings.smooth, event.flags.isDisjoint(with: [.maskControl, .maskCommand, .maskAlternate]) else {
            if settings.reversed { Self.reverse(event) }
            return true
        }
        let held = event.flags.intersection(.maskShift)
        if held != flags { stopGliding() }
        flags = held
        self.settings = settings
        let scale = Self.baseDistance * settings.distance * (settings.reversed ? -1 : 1)
        vertical.add(Self.pixels(event, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1) * scale)
        horizontal.add(Self.pixels(event, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2) * scale)
        guard isGliding else { return true }
        startGliding(at: event.location)
        return false
    }

    private static func pixels(_ event: CGEvent, _ point: CGEventField, _ fixed: CGEventField) -> Double {
        let points = Double(event.getIntegerValueField(point))
        return points != 0 ? points : event.getDoubleValueField(fixed) * 10
    }

    private static func reverse(_ event: CGEvent) {
        let axes: [(CGEventField, CGEventField, CGEventField)] = [
            (.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1),
            (.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2)
        ]
        for (line, point, fixed) in axes {
            // Writing the lines rewrites the other two, so all are read first.
            let lines = event.getIntegerValueField(line), points = event.getIntegerValueField(point)
            let exact = event.getDoubleValueField(fixed)
            event.setIntegerValueField(line, value: -lines)
            event.setIntegerValueField(point, value: -points)
            event.setDoubleValueField(fixed, value: -exact)
        }
    }

    // MARK: - Gliding

    private var isGliding: Bool { vertical.remaining != 0 || horizontal.remaining != 0 }

    /// The clock runs at the rate of the display under the pointer.
    private func startGliding(at point: CGPoint) {
        var display = CGMainDisplayID(), count: UInt32 = 0
        _ = CGGetDisplaysWithPoint(point, 1, &display, &count)
        guard link == nil || display != linkScreen else { return }
        link?.invalidate()
        self.link = nil
        linkScreen = 0
        guard let screen = NSScreen.screen(for: display) ?? NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(frame))
        let most = Float(max(30, screen.maximumFramesPerSecond))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, most), maximum: most, preferred: most)
        link.add(to: .main, forMode: .common)
        if self.link == nil { lastFrame = ProcessInfo.processInfo.systemUptime }
        self.link = link
        linkScreen = display
    }

    private func stopGliding() {
        link?.invalidate()
        link = nil
        linkScreen = 0
        vertical.reset()
        horizontal.reset()
    }

    @objc private func frame() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastFrame
        lastFrame = now
        guard elapsed < 0.5 else { return stopGliding() }  // after a sleep nothing old goes on
        let down = vertical.step(seconds: elapsed, glide: settings.glide)
        let across = horizontal.step(seconds: elapsed, glide: settings.glide)
        if down != 0 || across != 0, let event = CGEvent(
            scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: down, wheel2: across, wheel3: 0) {
            event.flags = flags
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            event.post(tap: .cgSessionEventTap)
        }
        if !isGliding { stopGliding() }
    }
}
