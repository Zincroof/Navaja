import AppKit
import CoreGraphics
import ApplicationServices
import os.log

// MARK: - C Event Tap Callback

/// Global C callback for the CGEventTap. `userInfo` carries an Unmanaged<BrightnessKeyService>.
/// The tap is registered on the main run loop, so this callback always fires on the main thread.
private func brightnessKeyEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let service = Unmanaged<BrightnessKeyService>.fromOpaque(userInfo).takeUnretainedValue()
    return service.handleEventFromCallback(type: type, event: event)
}

// MARK: - BrightnessKeyService

/// Intercepts macOS brightness keys and routes them to the display under the mouse cursor.
/// When the cursor is on an external display the key event is consumed and the external
/// display's brightness is adjusted via BrightnessService. When the cursor is on the
/// built-in display the event is passed through so macOS adjusts it normally.
/// Also intercepts the volume/mute keys when the default audio output is a monitor with
/// DDC speaker volume, routing them to VolumeService (see routeVolumePress).
@MainActor
final class BrightnessKeyService: @unchecked Sendable {
    static let shared = BrightnessKeyService()
    private init() {}

    // MARK: - Private State

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Retained Unmanaged reference passed into the C callback. Released in stop().
    private var selfRetained: Unmanaged<BrightnessKeyService>?
    /// Monotonic time (systemUptime) of the last tap disable. retryUntilArmed
    /// waits rearmSettleDelay past this before re-arming, to avoid the freeze
    /// a re-arm during an unresolved revoke causes. (kome)
    private var disabledAt: TimeInterval = 0
    /// The current tap has received an event. On macOS 27.3 a tap made under a
    /// "Choose Apps" grant never does (see KeyAccess).
    private var heardEvent = false
    /// Read once when the service is made at launch; false from the first time
    /// trust drops, so a later grant is not judged by a stale launch answer.
    private(set) var trustedSinceLaunch = AXIsProcessTrusted()
    /// The user turned the keys switch on this session, in the panel or the
    /// Keyboard tab, so on macOS 27.3 both show the steps until the keys work.
    var asked = false

    /// How far the keys can work, for the permission rows in the panel and the
    /// Keyboard tab.
    var access: KeyAccess {
        var split = false
        if #available(macOS 27.3, *) { split = true }
        return .resolve(
            splitPermissions: split, axTrusted: AXIsProcessTrusted(),
            postAccess: split && CGPreflightPostEventAccess(),
            heardEvent: heardEvent, trustedSinceLaunch: trustedSinceLaunch)
    }

    // MARK: - NX Media Key Constants
    // `nonisolated` (immutable Sendable constants) so the nonisolated tap
    // callback can read them without hopping to the main actor.

    /// CGEventType raw value for NSSystemDefined / NX_SYSDEFINED events (media keys).
    private nonisolated static let cgEventTypeSystemDefinedRaw: UInt32 = 14
    /// NX_SUBTYPE_AUX_CONTROL_BUTTONS, the subtype value for media/function keys.
    private nonisolated static let nxSubtypeAuxControlButtons: Int16 = 8
    /// NX_KEYTYPE_BRIGHTNESS_UP
    private nonisolated static let nxKeytypeBrightnessUp: Int = 2
    /// NX_KEYTYPE_BRIGHTNESS_DOWN
    private nonisolated static let nxKeytypeBrightnessDown: Int = 3
    /// NX_KEYTYPE_SOUND_UP / NX_KEYTYPE_SOUND_DOWN / NX_KEYTYPE_MUTE
    private nonisolated static let nxKeytypeSoundUp: Int = 0
    private nonisolated static let nxKeytypeSoundDown: Int = 1
    private nonisolated static let nxKeytypeMute: Int = 7
    /// NX_KEYTYPE_ILLUMINATION_UP / NX_KEYTYPE_ILLUMINATION_DOWN, the keyboard light keys.
    private nonisolated static let nxKeytypeIlluminationUp: Int = 21
    private nonisolated static let nxKeytypeIlluminationDown: Int = 22

    /// Tap lifecycle at notice: #57 lost a round trip on a silently dead tap.
    private nonisolated static let log = Logger(subsystem: "com.crisp.app", category: "keys")

    // MARK: - Start / Stop

    /// Starts the tap whenever trust is effective, not only at launch: after an upgrade
    /// the launch-time check can read false while macOS re-validates the bundle (vx44).
    func startIfTrusted() {
        if AXIsProcessTrusted() { start() }
    }

    /// Installs the event tap. Requires Accessibility permissions.
    /// Safe to call multiple times, a running tap will not be re-created.
    func start() {
        guard eventTap == nil else { return }

        // Try creating the tap directly, AXIsProcessTrusted can be unreliable
        // with ad-hoc signed Debug builds (TCC entry invalidates after each rebuild).
        let retained = Unmanaged.passRetained(self)
        selfRetained = retained

        // Also tap keyDown (type 10), not just NX_SYSDEFINED. When there is no built-in display to
        // target (e.g. clamshell) macOS can suppress the brightness NX_SYSDEFINED aux event while
        // the raw keyDown still flows, so a SYSDEFINED-only tap goes dead there. See the keyDown
        // fallback in handleEventFromCallback. (issue #21)
        let mask = CGEventMask(1 << Self.cgEventTypeSystemDefinedRaw)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)

        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: brightnessKeyEventCallback,
            userInfo: retained.toOpaque()
        )

        guard let tap else {
            retained.release()
            selfRetained = nil
            retryUntilArmed()
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        heardEvent = false
        stopRetrying()
        startTrustWatchdog()
        Self.log.notice("key tap armed")
    }

    /// Removes the event tap and releases the retained self reference.
    func stop() {
        stopTrustWatchdog()
        if let tap = eventTap {
            Self.log.notice("key tap removed")
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
        }
        eventTap = nil
        runLoopSource = nil

        selfRetained?.release()
        selfRetained = nil
    }

    // MARK: - Accessibility retry
    // Polls only while the user is likely in System Settings. After that the Accessibility
    // notification (see Trust watchdog) and app activation still arm the tap, so a late
    // grant works without a restart and nothing runs meanwhile.

    private static let retryPolls = 60
    private var pollsLeft = 0

    private var pollTimer: Timer?
    private var activationObserver: NSObjectProtocol?

    private func retryUntilArmed() {
        startTrustWatchdog()
        if pollTimer == nil {
            pollsLeft = Self.retryPolls
            Self.log.notice("key tap refused (Accessibility not granted for this build?), retrying every 2 s")
            pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] timer in
                // The timer stays out of the main-actor block below. Handing it in reads as
                // a race even though both halves run on the main run loop.
                guard let self else { timer.invalidate(); return }
                // Scheduled from the main actor, so it fires on the main run loop.
                MainActor.assumeIsolated {
                    self.armIfSettled()
                    self.pollsLeft -= 1
                    if self.pollsLeft <= 0 {
                        self.pollTimer?.invalidate()
                        self.pollTimer = nil
                    }
                }
            }
        }
        if activationObserver == nil {
            activationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.armIfSettled() }
            }
        }
    }

    /// Long enough to outlast the AXIsProcessTrusted()/TCC lag that follows a
    /// revoke; re-arming before that churns and freezes input. (kome)
    private static let rearmSettleDelay: TimeInterval = 3.0

    /// disabledAt is 0 on the initial grant flow, so this arms immediately then.
    private func armIfSettled() {
        guard ProcessInfo.processInfo.systemUptime - disabledAt >= Self.rearmSettleDelay else { return }
        let trusted = AXIsProcessTrusted()
        // A removal can disable the tap before the watchdog sees trust drop.
        if !trusted { trustedSinceLaunch = false }
        // On macOS 27.3 a "Choose Apps" grant with no app set to Always lets the tap be
        // made while trust reads false; the watchdog then tears it down, every 4 s.
        if #available(macOS 27.3, *), !trusted { return }
        start()
    }

    private func stopRetrying() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let obs = activationObserver {
            NotificationCenter.default.removeObserver(obs)
            activationObserver = nil
        }
    }

    // MARK: - Trust watchdog
    // A revoke freezes clicks system-wide for ~1s while WindowServer force-times-out the tap,
    // so the tap has to come down the moment trust drops. Upstream polled twice a second for
    // that; macOS announces every Accessibility change instead, so nothing runs while idle.

    /// Sent to every app when any app's Accessibility access changes. Undocumented; without
    /// it the tap's own timeout event still tears it down, after the freeze.
    private static let trustChanged = Notification.Name("com.apple.accessibility.api")
    private var trustObserver: NSObjectProtocol?
    private var trustChecks: Task<Void, Never>?

    private func startTrustWatchdog() {
        guard trustObserver == nil else { return }
        trustObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.trustChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkTrustSoon() }
        }
    }

    /// The notification can arrive before AXIsProcessTrusted() catches up, so it is read a
    /// few times over the next four seconds (past rearmSettleDelay).
    private func checkTrustSoon() {
        trustChecks?.cancel()
        trustChecks = Task { @MainActor [weak self] in
            for _ in 0..<40 {
                guard let self, !Task.isCancelled else { return }
                if self.eventTap == nil {
                    self.armIfSettled()
                    if self.eventTap != nil { return }
                } else if !AXIsProcessTrusted() {
                    Self.log.notice("Accessibility trust dropped, tearing the key tap down")
                    self.trustedSinceLaunch = false
                    self.disabledAt = ProcessInfo.processInfo.systemUptime
                    self.stop()
                    self.retryUntilArmed()
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func stopTrustWatchdog() {
        if let trustObserver { DistributedNotificationCenter.default().removeObserver(trustObserver) }
        trustObserver = nil
    }

    // MARK: - Event Handling
    // Called from the C callback which runs on the main run loop thread.
    // We use nonisolated so Swift 6 doesn't complain about CGEvent (non-Sendable) crossing
    // actor boundaries; all actual state access is done synchronously on the main thread.

    /// Returns nil to consume the event, or a passthrough of `event` to let it
    /// continue. Separated from the callback to keep the C-bridging function minimal.
    nonisolated func handleEventFromCallback(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // The system disabled the tap. Never re-enable it here: after a revoke,
        // AXIsProcessTrusted() keeps returning a cached true for a second or
        // two, and re-enabling in that window churns and freezes clicks
        // system-wide. Tear it down instead and let retryUntilArmed re-install
        // it once trust has actually resolved. (kome)
        if type.rawValue == CGEventType.tapDisabledByTimeout.rawValue ||
           type.rawValue == CGEventType.tapDisabledByUserInput.rawValue {
            Self.log.notice("key tap disabled by the system (\(type.rawValue == CGEventType.tapDisabledByTimeout.rawValue ? "timeout" : "user input", privacy: .public)), re-arming after settle")
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.disabledAt = ProcessInfo.processInfo.systemUptime
                    self.stop()
                    self.retryUntilArmed()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // Any event proves the tap is live, which a "Choose Apps" grant on 27.3 never gives.
        MainActor.assumeIsolated {
            if !self.heardEvent {
                self.heardEvent = true
                Self.log.notice("key tap heard its first event")
            }
        }

        // Fallback: raw keyDown for brightness (144/145). In clamshell mode macOS can suppress
        // the NX_SYSDEFINED aux event while the raw keyDown still flows (issue #21). Third-party
        // keyboards in media-key mode send the pair as F14/F15 (107/113) with no SYSDEFINED
        // event at all (issue #69).
        if type.rawValue == CGEventType.keyDown.rawValue {
            let kc = event.getIntegerValueField(.keyboardEventKeycode)
            switch kc {
            case 144, 113:
                return routeBrightnessPress(up: true, event: event)
            case 145, 107:
                return routeBrightnessPress(up: false, event: event)
            default:
                return Unmanaged.passUnretained(event)
            }
        }

        guard type.rawValue == Self.cgEventTypeSystemDefinedRaw else {
            return Unmanaged.passUnretained(event)
        }

        // Convert to NSEvent to inspect media-key subtype.
        guard let nsEvent = NSEvent(cgEvent: event) else { return Unmanaged.passUnretained(event) }
        guard nsEvent.subtype.rawValue == Self.nxSubtypeAuxControlButtons else {
            return Unmanaged.passUnretained(event)
        }

        let data1 = nsEvent.data1
        let keyCode = (data1 >> 16) & 0xFF
        let isKeyDown = (data1 & 0x0100) == 0   // bit 8 clear → key down

        switch keyCode {
        case Self.nxKeytypeBrightnessUp, Self.nxKeytypeBrightnessDown:
            // For key-up events always pass through, only consume key-down on external displays.
            guard isKeyDown else { return Unmanaged.passUnretained(event) }
            return routeBrightnessPress(up: keyCode == Self.nxKeytypeBrightnessUp, event: event)
        case Self.nxKeytypeSoundUp, Self.nxKeytypeSoundDown, Self.nxKeytypeMute:
            guard isKeyDown else { return Unmanaged.passUnretained(event) }
            return routeVolumePress(keyCode: keyCode, event: event)
        case Self.nxKeytypeIlluminationUp, Self.nxKeytypeIlluminationDown:
            guard isKeyDown else { return Unmanaged.passUnretained(event) }
            let up = keyCode == Self.nxKeytypeIlluminationUp
            // With the app's slider off, macOS keeps its own sixteen steps and their HUD.
            guard MainActor.assumeIsolated({
                KeyboardLightService.shared.ownsStep(up: up) || (KeyboardLightService.shared.isAvailable
                    && SettingsService.shared.ownBrightnessSlider && !Self.isScreenLocked)
            })
            else { return Unmanaged.passUnretained(event) }
            Task { @MainActor in self.adjustKeyboardLight(up: up) }
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Shared routing for a brightness key-down, from both the media-key and the
    /// raw-keyDown path. Returns nil to consume when we adjusted a display
    /// ourselves, or a pass-through of `event` otherwise.
    nonisolated private func routeBrightnessPress(up: Bool, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Option alone: with Shift it stays the finer step.
        let modifiers = event.flags.intersection([.maskAlternate, .maskShift, .maskControl, .maskCommand])
        if modifiers == .maskAlternate, MainActor.assumeIsolated({
            SettingsService.shared.optionKeysAdjustKeyboard && !Self.isScreenLocked
                && (KeyboardLightService.shared.isAvailable || ExternalKeyboardLightService.shared.isActive)
        }) {
            Task { @MainActor in self.adjustKeyboardLight(up: up) }
            return nil
        }
        let fine = event.flags.contains([.maskAlternate, .maskShift])
        // Explicit targets (allDisplays/selected) win; only underCursor (or a
        // selected set with nothing attached) falls through below. The tap
        // runs on the main run loop, so assumeIsolated is safe here.
        let hasExplicitTargets = MainActor.assumeIsolated { self.explicitTargets() != nil }
        if hasExplicitTargets {
            Task { @MainActor in
                if let targets = self.explicitTargets() { self.adjustDisplays(targets, up: up, fine: fine) }
            }
            // Consume: we adjust every target (built-in included) ourselves, so
            // macOS must not also bump the built-in on top.
            return nil
        }

        let mouseLocation = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }),
              let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else {
            return Unmanaged.passUnretained(event)
        }

        // Consume only when we can confirm the cursor is on a live, controllable
        // external display: leaving clamshell briefly leaves NSScreen reporting a
        // stale external Crisp has already dropped, and consuming there swallowed
        // the press (built-in dead until macOS settled, ~30s). Fail safe: pass
        // through if we can't confirm a live external. (issue #12)
        let displayID = screenNumber
        let handlesPress = MainActor.assumeIsolated {
            guard let display = DisplayManagerAccessor.shared.displays.first(where: { $0.displayID == displayID })
            else { return false }
            if !display.isBuiltin || self.isOutsideNativeRange(display, up: up) { return true }
            // Over the lock screen only macOS can draw its slider.
            return SettingsService.shared.ownBrightnessSlider && !Self.isScreenLocked
        }
        guard handlesPress else {
            return Unmanaged.passUnretained(event)
        }

        Task { @MainActor in
            let displays = DisplayManagerAccessor.shared.displays
            guard let display = displays.first(where: { $0.displayID == displayID }) else { return }
            self.adjustDisplays([display], up: up, fine: fine)
        }

        // Return nil to consume (suppress) the event so macOS doesn't also adjust built-in brightness.
        return nil
    }

    /// Routes a volume/mute key-down to DDC speaker volume, only when the
    /// default audio output is that monitor (issue #23): HDMI/DP audio has no
    /// macOS volume control otherwise, and any other route passes through.
    nonisolated private func routeVolumePress(keyCode: Int, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Resolved synchronously on the main thread (this tap runs on the main run
        // loop): consume only when a live DDC-volume display owns the audio output.
        let targets = MainActor.assumeIsolated {
            VolumeService.shared.volumeKeyTargets(in: DisplayManagerAccessor.shared.displays)
        }
        // Option+Shift moves a quarter of a stop, the same finer grid the brightness
        // keys use. Read off the event here, where the flags still are.
        let fine = event.flags.contains([.maskAlternate, .maskShift])
        guard let primary = targets.first else {
            // Option alone opens Sound settings, and Shift asks for the click sound.
            let modifiers = event.flags.intersection([.maskAlternate, .maskShift, .maskControl, .maskCommand])
            let up: Bool? = keyCode == Self.nxKeytypeMute ? nil : keyCode == Self.nxKeytypeSoundUp
            let isTaken = (modifiers.isEmpty || fine) && MainActor.assumeIsolated {
                !Self.isScreenLocked && NotchService.shared.takeVolumeKey(up: up, fine: fine)
            }
            return isTaken ? nil : Unmanaged.passUnretained(event)
        }
        Task { @MainActor in
            let service = VolumeService.shared
            // Several targets (identical monitors, a selection) each step from their own level.
            for target in targets {
                // The boost belongs to the Mac's one output, so only one of them steps it.
                if target === primary, keyCode != Self.nxKeytypeMute {
                    service.setVolume(SoundService.shared.volume(after: target.volume, up: keyCode == Self.nxKeytypeSoundUp, fine: fine), for: target)
                    continue
                }
                switch keyCode {
                case Self.nxKeytypeMute:
                    service.toggleMute(for: target)
                case Self.nxKeytypeSoundUp:
                    service.setVolume(BrightnessKeySteps.next(from: target.volume, up: true, fine: fine), for: target)
                default:
                    service.setVolume(BrightnessKeySteps.next(from: target.volume, up: false, fine: fine), for: target)
                }
            }
            if let screen = NSScreen.screens.first(where: {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == primary.displayID
            }) {
                SoundService.shared.showVolume(primary.volume, isMuted: primary.volume <= 0, on: screen)
            }
        }
        // Consume: macOS must not also show its "no volume control" OSD on top.
        return nil
    }

    /// The Brightness Keys target setting's displays, or nil to leave the
    /// choice to the pointer (underCursor, or a selected set with none
    /// attached, so a press still does something instead of being dead).
    private func explicitTargets() -> [DisplayInfo]? {
        let displays = DisplayManagerAccessor.shared.displays
        switch SettingsService.shared.brightnessKeyTarget {
        case .allDisplays:
            return displays
        case .selected:
            let selected = SettingsService.shared.brightnessKeySelectedDisplayUUIDs
            let targets = displays.filter { selected.contains($0.displayUUID) }
            return targets.isEmpty ? nil : targets
        case .underCursor:
            return nil
        }
    }

    /// Steps brightness for a shortcut bound in Settings > Keyboard Shortcuts
    /// (issue #160), for keyboards whose brightness keys are missing or taken.
    /// Same stops, fades, banner and targets as the keys, except it moves the
    /// built-in itself under the cursor: a shortcut has no event to pass through.
    func adjustFromShortcut(up: Bool) {
        if let targets = explicitTargets() {
            adjustDisplays(targets, up: up)
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let display = DisplayManagerAccessor.shared.displays.first(where: { $0.displayID == displayID })
        else { return }
        adjustDisplays([display], up: up)
    }

    /// Volume shortcuts from Settings > Keyboard Shortcuts (#23, #160) press the
    /// real volume keys, so macOS steps whatever output is selected and draws its
    /// own banner, and the tap above still routes a DDC monitor's press. Posting
    /// needs Accessibility, like the brightness keys.
    func adjustVolumeFromShortcut(up: Bool) {
        postMediaKey(up ? Self.nxKeytypeSoundUp : Self.nxKeytypeSoundDown)
    }

    func toggleVolumeMuteFromShortcut() {
        postMediaKey(Self.nxKeytypeMute)
    }

    /// One key down and up as NX_SYSDEFINED events (subtype 8, the media keys),
    /// with no modifier flags, so a held shortcut modifier does not turn the press
    /// into Option+Volume (Sound settings) or a fine step.
    private func postMediaKey(_ key: Int) {
        // Not CGPreflightPostEventAccess: it kept answering false after a grant
        // until relaunch, while this one follows the grant live.
        guard AXIsProcessTrusted() else {
            Self.log.notice("volume shortcut: no Accessibility, key press not posted")
            return
        }
        for state in [0xa, 0xb] {
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: (key << 16) | (state << 8), data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    /// Moves each display to its next stop through BrightnessService's smooth
    /// fade, and shows the HUD. Backs every key mode and the shortcuts; `fine`
    /// is the quarter step Option+Shift asks for (a shortcut always moves a
    /// whole stop).
    @MainActor
    private func adjustDisplays(_ displays: [DisplayInfo], up: Bool, fine: Bool = false) {
        for display in displays {
            step(display, up: up, fine: fine)
            showBrightnessHUD(for: display)
        }
    }

    /// One key step along the display's whole scale, also for the sun buttons in the panel.
    func step(_ display: DisplayInfo, up: Bool, fine: Bool = false) {
        // Option+Shift always lands on macOS's own quarter steps.
        let stops = fine ? BrightnessKeySteps.stops * 4 : Double(SettingsService.shared.brightnessKeyStops)
        if let level = ExtraDimService.shared.nextLevel(for: display, up: up, stops: stops) {
            ExtraDimService.shared.setLevel(level, for: display)
            return
        }
        // Step from the fade's target while one is running, not from the value
        // it is passing through, or a held key never gets past the first stop.
        let from = BrightnessService.shared.inFlightTarget(for: display.displayID) ?? display.brightness
        var target = max(0.0, min(display.maxBrightness, BrightnessKeySteps.next(from: from, up: up, fine: fine, stops: stops)))
        // Between off and its lowest step a MacBook panel has nothing to show.
        let floor = ExtraDimMath.floor(isBuiltin: display.isBuiltin)
        if target > 0.01, target < floor - 0.01 { target = up ? floor : 0 }
        BrightnessService.shared.setBrightnessSmooth(target, for: display)
    }
}

extension BrightnessKeyService {
    /// Built-in display only: macOS handles its 0...100 itself, the app the presses that
    /// go below (extra dim) or above (extra brightness).
    private func isOutsideNativeRange(_ display: DisplayInfo, up: Bool) -> Bool {
        if ExtraDimService.shared.nextLevel(for: display, up: up, stops: BrightnessKeySteps.stops) != nil { return true }
        guard display.maxBrightness > 100 else { return false }
        return up ? display.brightness >= 99.5 : display.brightness > 100.5
    }

    func nextFavoriteResolutionUnderPointer() {
        if let display = displayUnderPointer() { FavoriteResolutions.shared.switchToNext(on: display) }
    }

    private func displayUnderPointer() -> DisplayInfo? {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return nil }
        return DisplayManagerAccessor.shared.displays.first { NSScreen.screen(for: $0.displayID) == screen }
    }

    private func showBrightnessHUD(for display: DisplayInfo) {
        guard let screen = NSScreen.screen(for: display.displayID) else { return }
        BrightnessHUDService.shared.show(
            brightness: ExtraDimService.shared.position(for: display, heading: true) * 100,
            marks: ExtraDimService.shared.scale(for: display).nativeMarks, on: screen)
    }

    private static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// One keyboard light stop, from its shortcut or the keyboard light keys, on the
    /// built-in keyboard and an external one under the app's control.
    func adjustKeyboardLight(up: Bool) {
        let service = KeyboardLightService.shared, external = ExternalKeyboardLightService.shared
        guard service.isAvailable || external.isActive else { NSSound.beep(); return }
        service.step(up: up)
        if external.isActive { external.step(up: up) }
        if let display = displayUnderPointer(), let screen = NSScreen.screen(for: display.displayID) {
            BrightnessHUDService.shared.show(level: (service.isAvailable ? service.fraction : external.level) * 100, image: .keyboardLight,
                                             marks: service.isAvailable ? service.nativeMarks : [], on: screen)
        }
    }

    func toggleExtraDimUnderPointer() {
        guard let display = displayUnderPointer() else { return }
        ExtraDimService.shared.toggle(for: display)
        showBrightnessHUD(for: display)
    }

    /// Beeps where the panel offers no switch either: the last screen, or a virtual one.
    func disconnectDisplayUnderPointer() {
        let service = PhysicalDisplayToggleService.shared
        guard let display = displayUnderPointer(), service.isSupported,
              !VirtualDisplayService.shared.isVirtualDisplay(display.displayID),
              !service.wouldLeaveNoActiveDisplay(display.displayID) else { NSSound.beep(); return }
        Task { @MainActor in
            if case .failure = await service.disconnect(display) { NSSound.beep() }
            service.displayManager?.refreshDisplays()
        }
    }

    func toggleExtraBrightnessUnderPointer() {
        guard let display = displayUnderPointer() else { return }
        let boost = BrightnessBoostService.shared
        guard boost.isEligible(display) else { NSSound.beep(); return }
        Task { @MainActor in
            if await !boost.setEnabled(!boost.isEnabled(for: display), for: display) { NSSound.beep() }
        }
    }
}

extension BrightnessKeyService {
    /// Arms the key tap and asks for Accessibility: the system prompt, plus the exact
    /// System Settings pane, since the one-shot prompt may already be gone. Nothing is
    /// asked at launch; the panel's Settings and Advanced Settings > Keyboard call this.
    static func requestAccess() {
        shared.asked = true
        shared.start()
        // kAXTrustedCheckOptionPrompt is a global var in the Command Line Tools SDK;
        // name the key outright rather than string-literal it.
        // On macOS 27.3 this shows no dialog, but it puts Crisp under + > Recently
        // Requested in System & App Protection Override.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openSettings()
    }

    /// Privacy & Security > Accessibility, which macOS 27.3 renamed System & App
    /// Protection Override (the anchor still lands there).
    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
