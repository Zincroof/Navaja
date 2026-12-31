import AppKit
import CoreAudio
import CoreMediaIO
import Foundation

/// Hidden, local-only privacy guard ("GoonMode").
/// Zero history, zero disk logs, zero network calls, dormant until opened or opted in.
@MainActor
final class GoonModeService: ObservableObject {
    static let shared = GoonModeService()

    private static let configKey = "navaja.goonMode.config"
    private static let statsKey = "navaja.goonMode.stats"
    private let audioQueue = DispatchQueue(label: "com.zincroof.navaja.goonmode.audio")
    private let probeQueue = DispatchQueue(label: "com.zincroof.navaja.goonmode.probe", qos: .utility)

    @Published private(set) var isActive: Bool = false
    @Published private(set) var headphonesConnected: Bool = false
    @Published private(set) var webcamActive: Bool = false
    @Published private(set) var outputMuted: Bool = false
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var stats: GoonModeCore.SessionStats
    @Published private(set) var alertMessage: String?
    @Published var config: GoonModeCore.Config {
        didSet {
            // Set again only when something changed: this runs again for every set, without end otherwise.
            let level = GoonModeCore.clampDimLevel(config.targetDimLevel)
            if level != config.targetDimLevel { config.targetDimLevel = level }
            saveConfig()
            syncAutoDetectTimer()
            if isActive && oldValue.targetDimLevel != config.targetDimLevel {
                applyDimLevel(config.targetDimLevel)
            }
        }
    }

    private var snapshot: GoonModeCore.Snapshot?
    private var sessionStartedAt: Date?
    private var sessionTimer: Timer?
    private var autoDetectTimer: Timer?
    private var webcamWatchTimer: Timer?
    private var missedMatchCount: Int = 0
    private var outputListenerBlock: AudioObjectPropertyListenerBlock?
    private let listenerState = ListenerState()
    private var isProbingBrowser = false

    private final class ListenerState: @unchecked Sendable {
        private let lock = NSLock()
        private var lastDevice: AudioObjectID?
        private var lastWasHeadphones: Bool = false

        func set(device: AudioObjectID?, wasHeadphones: Bool) {
            lock.lock()
            lastDevice = device
            lastWasHeadphones = wasHeadphones
            lock.unlock()
        }

        func update(next: AudioObjectID?, nextIsHeadphones: Bool) -> Bool {
            lock.lock()
            let dropped = lastWasHeadphones && !nextIsHeadphones && next != lastDevice
            lastDevice = next
            lastWasHeadphones = nextIsHeadphones
            lock.unlock()
            return dropped
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.configKey),
           let decoded = try? JSONDecoder().decode(GoonModeCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = GoonModeCore.Config()
        }
        if let statsData = UserDefaults.standard.data(forKey: Self.statsKey),
           let decodedStats = try? JSONDecoder().decode(GoonModeCore.SessionStats.self, from: statsData) {
            self.stats = decodedStats
        } else {
            self.stats = GoonModeCore.SessionStats()
        }
        syncAutoDetectTimer()
    }

    func refreshStatus() {
        let currentHeadphones = Self.currentOutputIsHeadphones()
        let currentOutput = HAL.defaultOutput
        headphonesConnected = currentHeadphones
        outputMuted = currentOutput.map(SystemVolume.isMuted) ?? false
        webcamActive = config.checkWebcam ? Self.isAnyCameraRunning() : false
    }

    func activate(triggeredByAutoDetect: Bool = false) {
        if isActive {
            refreshStatus()
            return
        }

        var previousDims: [String: Double] = [:]
        previousDims["privacyDim.enabled"] = PrivacyDimService.shared.isEnabled ? 1.0 : 0.0
        previousDims["privacyDim.strength"] = PrivacyDimService.shared.strength
        let defaultOutput = HAL.defaultOutput
        let previousOutputMuted = defaultOutput.map(SystemVolume.isMuted)
        MicMuteService.shared.refresh()
        let previousMicMuted = MicMuteService.shared.isMuted

        var didMuteOutput = false
        var didMuteMic = false

        let hasHeadphones = Self.currentOutputIsHeadphones()
        headphonesConnected = hasHeadphones
        if !hasHeadphones && config.muteIfNoHeadphones, let defaultOutput {
            if previousOutputMuted == false {
                Self.setOutputMuted(true, on: defaultOutput)
                didMuteOutput = true
            }
            outputMuted = true
            alertMessage = "No headphones detected — audio muted."
        } else {
            outputMuted = previousOutputMuted ?? false
        }

        if config.muteMic {
            if !previousMicMuted {
                didMuteMic = true
            }
            MicMuteService.shared.setMuted(true)
        }

        snapshot = GoonModeCore.Snapshot(
            previousDimLevels: previousDims,
            wasOutputMuted: previousOutputMuted,
            wasMicMuted: previousMicMuted,
            didMuteOutput: didMuteOutput,
            didMuteMic: didMuteMic,
            triggeredByAutoDetect: triggeredByAutoDetect
        )
        isActive = true
        alertMessage = (alertMessage == nil) ? nil : alertMessage
        missedMatchCount = 0

        if config.targetDimLevel > 0 {
            applyDimLevel(config.targetDimLevel)
        }

        if config.checkWebcam {
            let camLive = Self.isAnyCameraRunning()
            webcamActive = camLive
            if camLive {
                alertMessage = "Warning: webcam is currently active."
            }
        } else {
            webcamActive = false
        }

        startOutputListener()
        startSessionTimer()
        startWebcamWatchTimer()
    }

    func deactivate() {
        guard let snap = snapshot else {
            let duration = sessionStartedAt.map { max(0, Int(Date().timeIntervalSince($0))) } ?? elapsedSeconds
        if config.trackStats {
            stats.recordSession(durationSeconds: duration)
            saveStats()
        }

        stopSessionTimer()
        stopWebcamWatchTimer()
        stopOutputListener()
            isActive = false
            alertMessage = nil
            webcamActive = false
            return
        }

        let duration = sessionStartedAt.map { max(0, Int(Date().timeIntervalSince($0))) } ?? elapsedSeconds
        if config.trackStats {
            stats.recordSession(durationSeconds: duration)
            saveStats()
        }

        stopSessionTimer()
        stopWebcamWatchTimer()
        stopOutputListener()

        let wasEnabled = (snap.previousDimLevels["privacyDim.enabled"] ?? 0) > 0.5
        if let prevStrength = snap.previousDimLevels["privacyDim.strength"] {
            PrivacyDimService.shared.strength = prevStrength
        }
        PrivacyDimService.shared.isEnabled = wasEnabled

        if let restoreOutputMute = GoonModeCore.restoreOutputMuteValue(snapshot: snap),
           let defaultOutput = HAL.defaultOutput {
            Self.setOutputMuted(restoreOutputMute, on: defaultOutput)
            outputMuted = restoreOutputMute
        }

        if let restoreMicMute = GoonModeCore.restoreMicMuteValue(snapshot: snap) {
            MicMuteService.shared.setMuted(restoreMicMute)
        }

        snapshot = nil
        isActive = false
        alertMessage = nil
        webcamActive = false
        missedMatchCount = 0
    }

    func restoreOnQuit() {
        autoDetectTimer?.invalidate()
        autoDetectTimer = nil
        if isActive {
            deactivate()
        }
    }

    private func applyDimLevel(_ level: Double) {
        let clamped = GoonModeCore.clampDimLevel(level)
        if clamped <= 0 {
            PrivacyDimService.shared.isEnabled = false
            return
        }
        PrivacyDimService.shared.strength = max(clamped, 0.35)
        PrivacyDimService.shared.isEnabled = true
    }

    private func syncAutoDetectTimer() {
        autoDetectTimer?.invalidate()
        autoDetectTimer = nil
        guard config.autoDetectEnabled else { return }

        autoDetectTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.probeFrontmostBrowser()
            }
        }
    }

    private func probeFrontmostBrowser() {
        guard config.autoDetectEnabled, !isProbingBrowser else { return }
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleID = frontApp.bundleIdentifier,
              let browser = GoonModeCore.Browser(rawValue: bundleID),
              let scriptSource = browser.activeTabURLScript else {
            handleProbeResult(matched: false)
            return
        }

        isProbingBrowser = true
        let customKeywords = config.customKeywords
        probeQueue.async {
            let matched = Self.checkBrowserScript(scriptSource, customKeywords: customKeywords)
            DispatchQueue.main.async {
                self.isProbingBrowser = false
                self.handleProbeResult(matched: matched)
            }
        }
    }

    private func handleProbeResult(matched: Bool) {
        if matched {
            missedMatchCount = 0
            if !isActive {
                activate(triggeredByAutoDetect: true)
            } else if config.checkWebcam {
                let camLive = Self.isAnyCameraRunning()
                webcamActive = camLive
                if camLive {
                    alertMessage = "Warning: webcam is currently active."
                }
            }
            return
        }

        if isActive, snapshot?.triggeredByAutoDetect == true {
            missedMatchCount += 1
            if missedMatchCount >= 2 {
                deactivate()
            }
        }
    }

    private func startOutputListener() {
        guard outputListenerBlock == nil else { return }
        let state = listenerState
        audioQueue.async {
            let current = HAL.defaultOutput
            state.set(device: current, wasHeadphones: current.map(Self.isHeadphones(device:)) ?? false)
        }

        var addr = HAL.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            let next = HAL.defaultOutput
            let nextIsHeadphones = next.map(Self.isHeadphones(device:)) ?? false
            let droppedHeadphones = state.update(next: next, nextIsHeadphones: nextIsHeadphones)

            if droppedHeadphones, let next {
                Self.setOutputMuted(true, on: next)
            }

            DispatchQueue.main.async {
                guard let self, self.isActive else { return }
                self.headphonesConnected = nextIsHeadphones
                if droppedHeadphones {
                    self.outputMuted = true
                    self.snapshot?.didMuteOutput = true
                    if self.config.alertOnHeadphoneDisconnect {
                        self.alertMessage = "Headphones disconnected — audio muted!"
                        NSSound.beep()
                    }
                }
            }
        }
        if AudioObjectAddPropertyListenerBlock(HAL.system, &addr, audioQueue, block) == noErr {
            outputListenerBlock = block
        }
    }

    private func startSessionTimer() {
        let duration = sessionStartedAt.map { max(0, Int(Date().timeIntervalSince($0))) } ?? elapsedSeconds
        if config.trackStats {
            stats.recordSession(durationSeconds: duration)
            saveStats()
        }

        stopSessionTimer()
        sessionStartedAt = Date()
        elapsedSeconds = 0
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive, let started = self.sessionStartedAt else { return }
                self.elapsedSeconds = max(0, Int(Date().timeIntervalSince(started)))
            }
        }
    }

    private func stopSessionTimer() {
        sessionTimer?.invalidate()
        sessionTimer = nil
        sessionStartedAt = nil
        elapsedSeconds = 0
    }

    private func startWebcamWatchTimer() {
        stopWebcamWatchTimer()
        guard config.checkWebcam else { return }
        webcamWatchTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive, self.config.checkWebcam else { return }
                let camLive = Self.isAnyCameraRunning()
                self.webcamActive = camLive
                if camLive {
                    self.alertMessage = "Warning: webcam is currently active."
                } else if self.alertMessage == "Warning: webcam is currently active." {
                    self.alertMessage = nil
                }
            }
        }
    }

    private func stopWebcamWatchTimer() {
        webcamWatchTimer?.invalidate()
        webcamWatchTimer = nil
    }

    private func stopOutputListener() {
        guard let block = outputListenerBlock else { return }
        var addr = HAL.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListenerBlock(HAL.system, &addr, audioQueue, block)
        outputListenerBlock = nil
        listenerState.set(device: nil, wasHeadphones: false)
    }

    func clearStats() {
        stats = GoonModeCore.SessionStats()
        UserDefaults.standard.removeObject(forKey: Self.statsKey)
    }

    private func saveStats() {
        if let data = try? JSONEncoder().encode(stats) {
            UserDefaults.standard.set(data, forKey: Self.statsKey)
        }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }
    }

    nonisolated private static func checkBrowserScript(_ source: String, customKeywords: [String]) -> Bool {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return false }
        let result = script.executeAndReturnError(&error)
        guard error == nil, let urlString = result.stringValue else { return false }
        return GoonModeCore.matchesSensitiveHost(urlString, customKeywords: customKeywords)
    }

    nonisolated private static func currentOutputIsHeadphones() -> Bool {
        guard let output = HAL.defaultOutput else { return false }
        return isHeadphones(device: output)
    }

    nonisolated private static func isHeadphones(device: AudioObjectID) -> Bool {
        let transport: UInt32? = {
            var addr = HAL.address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr else { return nil }
            return value
        }()

        let dataSource: UInt32? = {
            var addr = HAL.address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectHasProperty(device, &addr),
                  AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr else { return nil }
            return value
        }()

        return GoonModeCore.isHeadphonesOutput(
            transportType: transport,
            bluetooth: kAudioDeviceTransportTypeBluetooth,
            bluetoothLE: kAudioDeviceTransportTypeBluetoothLE,
            usb: kAudioDeviceTransportTypeUSB,
            airPlay: kAudioDeviceTransportTypeAirPlay,
            builtIn: kAudioDeviceTransportTypeBuiltIn,
            dataSource: dataSource
        )
    }

    nonisolated private static func setOutputMuted(_ muted: Bool, on device: AudioObjectID) {
        var addr = HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &addr),
              AudioObjectIsPropertySettable(device, &addr, &settable) == noErr,
              settable.boolValue else { return }
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    /// Reads CoreMediaIO camera run state across connected video devices — zero Camera permission required.
    nonisolated static func isAnyCameraRunning() -> Bool {
        var devicesAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &devicesAddr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = Array<CMIODeviceID>(repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &devicesAddr, 0, nil, dataSize, &dataSize, &devices) == noErr else {
            return false
        }

        var runningAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for device in devices {
            guard CMIOObjectHasProperty(device, &runningAddr) else { continue }
            var running: UInt32 = 0
            let size = UInt32(MemoryLayout<UInt32>.size)
            var used: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &runningAddr, 0, nil, size, &used, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }
}
