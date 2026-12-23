import AppKit
import QuartzCore

/// Wheel scrolling: the other direction than the trackpad, smooth, even or sideways. Its tap exists only
/// while a mouse uses one of them, and the frame clock only while something still glides.
/// Trackpads and Magic Mouse scroll continuously and pass untouched.
@MainActor
final class ScrollService: NSObject {
    static let shared = ScrollService()

    /// Marks this app's own events, which come by the tap again.
    private static let marker: Int64 = 0x41494F44
    /// A wheel's bare distance is short: apps expect to add their own.
    private static let baseDistance = 3.0
    /// Even notches already have their full length: about 16 pixels a line.
    private static let evenDistance = 1.6

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var vertical = ScrollSmoother()
    private var horizontal = ScrollSmoother()
    private var settings = ScrollSettings()
    private var flags: CGEventFlags = []
    private var isSideways = false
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
        guard CornerDialService.shared.dialAction(at: event.location) == .nothing else { return true }
        let settings = MouseService.shared.scroll(sentBy: event)
        guard settings.isActive else { return true }
        let key = Self.flag(settings.sidewaysKey)
        let sideways = !key.isEmpty && event.flags.contains(key)
        // The app must not see the key, or it would zoom as well.
        if sideways { event.flags.subtract(key) }
        let old = (Self.step(event, Self.down), Self.step(event, Self.across))
        let new = WheelStep.turned(down: old.0, across: old.1, by: settings, sideways: sideways)
        // Zooming with a key held stays as it is, apart from the direction and distance.
        guard settings.smooth, event.flags.isDisjoint(with: [.maskControl, .maskCommand, .maskAlternate]) else {
            if new.down != old.0 { Self.write(new.down, event, Self.down) }
            if new.across != old.1 { Self.write(new.across, event, Self.across) }
            return true
        }
        let held = event.flags.intersection(.maskShift)
        if held != flags || sideways != isSideways { stopGliding() }
        flags = held
        isSideways = sideways
        self.settings = settings
        let scale = settings.even ? Self.evenDistance : Self.baseDistance * settings.distance
        vertical.add(Self.pixels(new.down) * scale)
        horizontal.add(Self.pixels(new.across) * scale)
        guard isGliding else { return true }
        startGliding(at: event.location)
        return false
    }

    private static func flag(_ key: ScrollSettings.SidewaysKey) -> CGEventFlags {
        switch key {
        case .none: []
        case .control: .maskControl
        case .option: .maskAlternate
        case .command: .maskCommand
        }
    }

    private static func pixels(_ step: WheelStep) -> Double { step.points != 0 ? Double(step.points) : step.exact * 10 }

    private typealias Axis = (line: CGEventField, point: CGEventField, fixed: CGEventField)
    private static let down: Axis = (.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1)
    private static let across: Axis = (.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2)

    private static func step(_ event: CGEvent, _ axis: Axis) -> WheelStep {
        WheelStep(lines: event.getIntegerValueField(axis.line), points: event.getIntegerValueField(axis.point),
                  exact: event.getDoubleValueField(axis.fixed))
    }

    /// Writing the lines rewrites the other two, so they come first.
    private static func write(_ step: WheelStep, _ event: CGEvent, _ axis: Axis) {
        event.setIntegerValueField(axis.line, value: step.lines)
        event.setIntegerValueField(axis.point, value: step.points)
        event.setDoubleValueField(axis.fixed, value: step.exact)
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
