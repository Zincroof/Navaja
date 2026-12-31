import AVFoundation
import CoreAudio
import Foundation
import os

/// Real-time on-device Voice Isolation + Voice Changer powered by Apple's `AVAudioEngine`.
/// Strictly opt-in: zero microphone access and zero audio engine instances until explicitly started.
@MainActor
final class VoiceStudioService: ObservableObject {
    static let shared = VoiceStudioService()

    private static let storageKey = "navaja.voiceStudio.config"

    @Published var config: VoiceStudioCore.Config {
        didSet {
            saveConfig()
            syncParameters()
        }
    }
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var inputLevelDB: Float = -80
    @Published private(set) var isGateOpen: Bool = false
    @Published private(set) var outputDevices: [AudioPriorityCore.Device] = []
    @Published private(set) var lastStatus: String?

    private struct GateParams: Sendable {
        var enabled: Bool
        var thresholdDB: Float
        var strength: Float
        var outputGain: Float
    }

    private final class RealtimeGateState: Sendable {
        private let lock: OSAllocatedUnfairLock<GateParams>
        private let meterLock = OSAllocatedUnfairLock(initialState: (db: Float(-80), open: false, gain: Float(1.0)))
        private let smoothedGainLock = OSAllocatedUnfairLock(initialState: Float(1.0))

        init(_ params: GateParams) {
            lock = OSAllocatedUnfairLock(initialState: params)
        }

        func update(_ params: GateParams) {
            lock.withLock { $0 = params }
        }

        func currentParams() -> GateParams {
            lock.withLockIfAvailable { $0 } ?? GateParams(enabled: false, thresholdDB: -42, strength: 0.85, outputGain: 1.0)
        }

        func stepEnvelope(target: Float) -> Float {
            smoothedGainLock.withLockIfAvailable { current in
                let coeff: Float = target > current ? 0.35 : 0.08
                let next = current + (target - current) * coeff
                current = next
                return next
            } ?? target
        }

        func recordMeter(db: Float, open: Bool, gain: Float) {
            _ = meterLock.withLockIfAvailable { $0 = (db, open, gain) }
        }

        func readMeter() -> (db: Float, open: Bool, gain: Float) {
            meterLock.withLock { $0 }
        }
    }

    private var engine: AVAudioEngine?
    private var eqNode: AVAudioUnitEQ?
    private var pitchNode: AVAudioUnitTimePitch?
    private var distortionNode: AVAudioUnitDistortion?
    private var reverbNode: AVAudioUnitReverb?
    private var gateState: RealtimeGateState?
    private var meterTask: Task<Void, Never>?
    private var configObserver: NSObjectProtocol?
    /// Loading a factory preset resets the unit, so only on a change of voice.
    private var loadedPreset: VoiceStudioCore.VoicePreset?
    private var pendingStart: Bool = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(VoiceStudioCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = VoiceStudioCore.Config()
        }
        refreshDevices()
    }

    func refreshDevices() {
        outputDevices = AudioPriorityService.devices(.output)
    }

    func applyPreset(_ preset: VoiceStudioCore.VoicePreset) {
        let p = VoiceStudioCore.params(for: preset)
        var next = config
        next.preset = preset
        next.pitchCents = p.pitchCents
        next.reverbWet = p.reverbWet
        next.distortionWet = p.distortionWet
        next.lowCutHz = p.lowCutHz
        next.presenceGainDB = p.presenceGainDB
        config = next
    }

    func toggleEngine() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isRunning else { return }
        pendingStart = true

        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor in
                    guard let self, self.pendingStart else { return }
                    self.pendingStart = false
                    if granted {
                        self.startEngineInternal()
                    } else {
                        self.lastStatus = String(localized: "Microphone permission is required for Voice Studio.")
                    }
                }
            }
        case .authorized:
            pendingStart = false
            startEngineInternal()
        case .denied, .restricted:
            pendingStart = false
            lastStatus = String(localized: "Allow Microphone access in System Settings → Privacy & Security → Microphone.")
        @unknown default:
            pendingStart = false
            lastStatus = String(localized: "Microphone access is unavailable.")
        }
    }

    func stop() {
        pendingStart = false
        meterTask?.cancel()
        meterTask = nil
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
            configObserver = nil
        }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        eqNode = nil
        pitchNode = nil
        distortionNode = nil
        reverbNode = nil
        gateState = nil
        loadedPreset = nil
        isRunning = false
        inputLevelDB = -80
        isGateOpen = false
        lastStatus = String(localized: "Voice Studio stopped.")
    }

    func stopOnQuit() {
        if isRunning { stop() }
    }

    // MARK: - Engine Setup

    private func startEngineInternal() {
        stop()

        let engine = AVAudioEngine()
        let input = engine.inputNode

        if config.appleVoiceProcessing {
            try? input.setVoiceProcessingEnabled(true)
        } else {
            try? input.setVoiceProcessingEnabled(false)
        }

        // Route output to chosen device (e.g. BlackHole 2ch or headphones) if specified
        var routingWarning: String?
        if let targetUID = config.targetOutputUID {
            if let deviceID = Self.audioDeviceID(forUID: targetUID),
               let audioUnit = engine.outputNode.audioUnit {
                var devID = deviceID
                let status = AudioUnitSetProperty(
                    audioUnit,
                    kAudioOutputUnitProperty_CurrentDevice,
                    kAudioUnitScope_Global,
                    0,
                    &devID,
                    UInt32(MemoryLayout<AudioDeviceID>.size)
                )
                if status != noErr {
                    routingWarning = String(localized: "Could not route to chosen output (error \(status)); using system default.")
                }
            } else {
                routingWarning = String(localized: "Selected output is not connected; using system default.")
            }
        }

        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 && inputFormat.channelCount > 0 else {
            lastStatus = String(localized: "No active microphone input found.")
            return
        }

        let eq = AVAudioUnitEQ(numberOfBands: 4)
        let pitch = AVAudioUnitTimePitch()
        let distortion = AVAudioUnitDistortion()
        let reverb = AVAudioUnitReverb()

        engine.attach(eq)
        engine.attach(pitch)
        engine.attach(distortion)
        engine.attach(reverb)

        engine.connect(input, to: eq, format: inputFormat)
        engine.connect(eq, to: pitch, format: inputFormat)
        engine.connect(pitch, to: distortion, format: inputFormat)
        engine.connect(distortion, to: reverb, format: inputFormat)
        engine.connect(reverb, to: engine.mainMixerNode, format: inputFormat)

        let gateState = RealtimeGateState(GateParams(
            enabled: config.voiceIsolationEnabled,
            thresholdDB: config.noiseGateThresholdDB,
            strength: config.isolationStrength,
            outputGain: config.outputGain
        ))

        input.installTap(onBus: 0, bufferSize: 512, format: inputFormat,
                         block: Self.meterTap(gateState))

        self.engine = engine
        self.eqNode = eq
        self.pitchNode = pitch
        self.distortionNode = distortion
        self.reverbNode = reverb
        self.gateState = gateState

        syncParameters()

        do {
            try engine.start()
            let engineID = ObjectIdentifier(engine)
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                // Later, not inside the notification: releasing the engine there can deadlock.
                Task { @MainActor in
                    guard let self, self.isRunning, self.engine.map(ObjectIdentifier.init) == engineID else { return }
                    self.stop()
                    self.lastStatus = String(localized: "Audio device changed — Voice Studio stopped. Click Start to reconnect.")
                }
            }
            isRunning = true
            startMeterLoop()
            lastStatus = routingWarning ?? String(localized: "Voice Studio live (\(config.preset.label)).")
        } catch {
            stop()
            lastStatus = String(localized: "Could not start Voice Studio: \(error.localizedDescription)")
        }
    }

    /// Built outside the main actor: audio calls it on a realtime thread.
    private nonisolated static func meterTap(
        _ gateState: RealtimeGateState
    ) -> @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { buffer, _ in
            guard let channelData = buffer.floatChannelData else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }
            let ptr = channelData[0]
            var sumSq: Float = 0
            for i in 0..<frameCount {
                let s = ptr[i]
                sumSq += s * s
            }
            let rms = sqrt(sumSq / Float(frameCount))
            let db: Float = rms > 1e-4 ? max(-80, 20 * log10(rms)) : -80
            let params = gateState.currentParams()
            let target = VoiceStudioCore.gateTargetGain(
                levelDB: db,
                thresholdDB: params.thresholdDB,
                strength: params.strength,
                enabled: params.enabled
            )
            let smoothed = gateState.stepEnvelope(target: target)
            let desiredGain = min(max(smoothed * params.outputGain, 0), 2.0)
            gateState.recordMeter(db: db, open: db >= params.thresholdDB, gain: desiredGain)
        }
    }

    private func syncParameters() {
        gateState?.update(GateParams(
            enabled: config.voiceIsolationEnabled,
            thresholdDB: config.noiseGateThresholdDB,
            strength: config.isolationStrength,
            outputGain: config.outputGain
        ))

        if let eq = eqNode {
            let presetParams = VoiceStudioCore.params(for: config.preset)
            let sampleRate = Float(engine?.inputNode.outputFormat(forBus: 0).sampleRate ?? 48_000)
            let maxFreq = max(1200, sampleRate * 0.45)

            // Band 0: High-pass rumble cut
            let hp = eq.bands[0]
            hp.filterType = .highPass
            hp.frequency = min(min(max(config.lowCutHz, 60), 400), maxFreq)
            hp.bypass = false

            // Band 1: Vocal presence peaking filter
            let mid = eq.bands[1]
            mid.filterType = .parametric
            mid.frequency = min(2800, maxFreq)
            mid.bandwidth = 1.1
            mid.gain = min(max(config.presenceGainDB, -6), 10)
            mid.bypass = false

            // Band 2: Air / de-ess high shelf
            let air = eq.bands[2]
            air.filterType = .highShelf
            air.frequency = min(8500, maxFreq)
            air.gain = min(max(config.airGainDB, -8), 6)
            air.bypass = false

            // Band 3: Low-pass for radio/robot character
            let lp = eq.bands[3]
            lp.filterType = .lowPass
            lp.frequency = min(presetParams.highCutHz, maxFreq)
            lp.bypass = presetParams.highCutHz >= min(15000, maxFreq)
        }

        if let pitch = pitchNode {
            pitch.pitch = VoiceStudioCore.clampedPitch(config.pitchCents)
            pitch.overlap = 8
        }

        let presetChanged = loadedPreset != config.preset
        if distortionNode != nil { loadedPreset = config.preset }

        if let distortion = distortionNode {
            if presetChanged { distortion.loadFactoryPreset(config.preset == .radio ? .speechRadioTower : .speechCosmicInterference) }
            distortion.wetDryMix = min(max(config.distortionWet, 0), 60)
            distortion.bypass = config.distortionWet < 1
        }

        if let reverb = reverbNode {
            if presetChanged { reverb.loadFactoryPreset(config.preset == .cave ? .cathedral : .mediumRoom) }
            reverb.wetDryMix = min(max(config.reverbWet, 0), 80)
            reverb.bypass = config.reverbWet < 1
        }
    }

    private func startMeterLoop() {
        meterTask?.cancel()
        meterTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, let self, let state = self.gateState else { return }
                let (db, open, gain) = state.readMeter()
                self.engine?.mainMixerNode.outputVolume = gain
                self.inputLevelDB = db
                self.isGateOpen = open
            }
        }
    }

    private static func audioDeviceID(forUID uid: String) -> AudioDeviceID? {
        HAL.list(HAL.system, kAudioHardwarePropertyDevices)
            .first { HAL.string($0, kAudioDevicePropertyDeviceUID) == uid }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
