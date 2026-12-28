import AppKit
import AudioToolbox
import CoreAudio
import Foundation
import os

/// Per-app audio output router + separate Alerts/Notifications output device.
/// - Alerts → MacBook internal speakers uses CoreAudio's public
///   `kAudioHardwarePropertyDefaultSystemOutputDevice` (macOS 14.0+, zero permissions).
/// - Per-app routing uses CoreAudio Process Tap (`AudioHardwareCreateProcessTap`, macOS 14.2+),
///   with zero virtual driver, zero kernel extension, and zero sudo.
@MainActor
final class AudioRouterService: ObservableObject {
    static let shared = AudioRouterService()

    private static let configKey = "audioRouter.config"

    @Published private(set) var outputDevices: [AudioRouterCore.OutputDevice] = []
    @Published private(set) var runningApps: [RunningAppItem] = []
    @Published var config: AudioRouterCore.Config {
        didSet { saveConfig() }
    }
    @Published private(set) var lastStatus: String?
    @Published private(set) var isProcessTapSupported: Bool = {
        if #available(macOS 14.2, *) { return true }
        return false
    }()

    struct RunningAppItem: Identifiable, Equatable {
        let id: String // bundleID
        let bundleID: String
        let name: String
        let pid: pid_t
        let icon: NSImage?
    }

    /// Thread-safe, wait-free-read mix parameters shared with CoreAudio's real-time IOProc thread.
    private struct MixParams: Sendable {
        var leftGain: Float
        var rightGain: Float
        var isMono: Bool
    }

    private final class GainState: Sendable {
        private let lock: OSAllocatedUnfairLock<MixParams>

        init(volume: Float, isMuted: Bool, balance: Float, isMono: Bool) {
            let gains = AudioRouterCore.channelGains(volume: volume, isMuted: isMuted, balance: balance)
            lock = OSAllocatedUnfairLock(initialState: MixParams(leftGain: gains.left, rightGain: gains.right, isMono: isMono))
        }

        func update(volume: Float, isMuted: Bool, balance: Float, isMono: Bool) {
            let gains = AudioRouterCore.channelGains(volume: volume, isMuted: isMuted, balance: balance)
            lock.withLock {
                $0 = MixParams(leftGain: gains.left, rightGain: gains.right, isMono: isMono)
            }
        }

        /// Non-blocking read for the real-time audio thread; falls back to `fallback` if contended.
        func readIfAvailable(fallback: MixParams) -> MixParams {
            lock.withLockIfAvailable { $0 } ?? fallback
        }
    }

    private struct ActiveTap {
        let bundleID: String
        let targetUID: String
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
        let gain: GainState
    }

    private var activeTaps: [String: ActiveTap] = [:]
    private var savedAlertsDeviceID: AudioDeviceID?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var deviceListenerBlock: AudioObjectPropertyListenerBlock?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.configKey),
           let decoded = try? JSONDecoder().decode(AudioRouterCore.Config.self, from: data) {
            self.config = decoded
        } else {
            self.config = AudioRouterCore.Config()
        }
        outputDevices = Self.fetchOutputDevices()
        runningApps = Self.fetchRunningApps()
    }

    func startIfNeeded() {
        guard config.isActive else { return }
        installObserversIfNeeded()
        if config.alertsToBuiltIn {
            applyAlertsToBuiltIn(true)
        }
        if !config.routes.isEmpty {
            syncAllTaps()
        }
    }

    func refresh() {
        outputDevices = Self.fetchOutputDevices()
        runningApps = Self.fetchRunningApps()
        if config.isActive {
            installObserversIfNeeded()
        }
    }

    func setAlertsToBuiltIn(_ enabled: Bool) {
        config.alertsToBuiltIn = enabled
        if config.isActive { installObserversIfNeeded() } else { removeObservers() }
        applyAlertsToBuiltIn(enabled)
    }

    func setAutoSwitchOnHeadsetConnect(_ enabled: Bool) {
        config.autoSwitchOnHeadsetConnect = enabled
        if config.isActive {
            outputDevices = Self.fetchOutputDevices()
            installObserversIfNeeded()
        } else {
            removeObservers()
        }
    }

    func setAutoSwitchOnMonitorConnect(_ enabled: Bool) {
        config.autoSwitchOnMonitorConnect = enabled
        if config.isActive {
            outputDevices = Self.fetchOutputDevices()
            installObserversIfNeeded()
        } else {
            removeObservers()
        }
    }

    func setRoute(for app: RunningAppItem, targetDeviceUID: String?) {
        guard let targetDeviceUID, !targetDeviceUID.isEmpty else {
            config.routes = AudioRouterCore.removeRoute(bundleID: app.bundleID, from: config.routes)
            teardownTap(for: app.bundleID)
            if !config.isActive { removeObservers() }
            lastStatus = "\(app.name) uses the Mac's output again."
            return
        }

        let existing = config.routes.first { $0.bundleID == app.bundleID }
        let route = AudioRouterCore.AppRoute(
            bundleID: app.bundleID,
            appName: app.name,
            targetDeviceUID: targetDeviceUID,
            volume: existing?.volume ?? 1.0,
            isMuted: existing?.isMuted ?? false,
            balance: existing?.balance ?? 0.0,
            isMono: existing?.isMono ?? false
        )
        config.routes = AudioRouterCore.upsertRoute(route, in: config.routes)
        installObserversIfNeeded()
        attachOrUpdateTap(for: route, pid: app.pid)
    }

    func updateVolume(bundleID: String, volume: Float) {
        guard var route = config.routes.first(where: { $0.bundleID == bundleID }) else { return }
        route.volume = AudioRouterCore.clampedVolume(volume)
        config.routes = AudioRouterCore.upsertRoute(route, in: config.routes)
        activeTaps[bundleID]?.gain.update(volume: route.volume, isMuted: route.isMuted, balance: route.balance, isMono: route.isMono)
    }

    func toggleMute(bundleID: String) {
        guard var route = config.routes.first(where: { $0.bundleID == bundleID }) else { return }
        route.isMuted.toggle()
        config.routes = AudioRouterCore.upsertRoute(route, in: config.routes)
        activeTaps[bundleID]?.gain.update(volume: route.volume, isMuted: route.isMuted, balance: route.balance, isMono: route.isMono)
    }

    func updateBalance(bundleID: String, balance: Float) {
        guard var route = config.routes.first(where: { $0.bundleID == bundleID }) else { return }
        route.balance = AudioRouterCore.clampedBalance(balance)
        config.routes = AudioRouterCore.upsertRoute(route, in: config.routes)
        activeTaps[bundleID]?.gain.update(volume: route.volume, isMuted: route.isMuted, balance: route.balance, isMono: route.isMono)
    }

    func toggleMono(bundleID: String) {
        guard var route = config.routes.first(where: { $0.bundleID == bundleID }) else { return }
        route.isMono.toggle()
        config.routes = AudioRouterCore.upsertRoute(route, in: config.routes)
        activeTaps[bundleID]?.gain.update(volume: route.volume, isMuted: route.isMuted, balance: route.balance, isMono: route.isMono)
    }

    func resetAll() {
        for bundleID in Array(activeTaps.keys) {
            teardownTap(for: bundleID)
        }
        config.routes = []
        if config.alertsToBuiltIn {
            setAlertsToBuiltIn(false)
        }
        if !config.isActive { removeObservers() }
        lastStatus = String(localized: "All apps use the Mac's output again.")
    }

    func restoreOnQuit() {
        for bundleID in Array(activeTaps.keys) {
            teardownTap(for: bundleID)
        }
        if let saved = savedAlertsDeviceID {
            Self.setDefaultSystemOutputDevice(saved)
            savedAlertsDeviceID = nil
        }
        removeObservers()
    }

    // MARK: - Alerts Device

    private func applyAlertsToBuiltIn(_ enabled: Bool) {
        if enabled {
            guard let builtIn = outputDevices.first(where: \.isBuiltIn) else {
                lastStatus = String(localized: "This Mac has no built-in speakers.")
                return
            }
            if savedAlertsDeviceID == nil {
                savedAlertsDeviceID = Self.getDefaultSystemOutputDevice()
            }
            if Self.setDefaultSystemOutputDevice(AudioDeviceID(builtIn.id)) {
                lastStatus = String(localized: "Alerts now play on \(builtIn.name).")
            } else {
                lastStatus = String(localized: "Could not play alerts on \(builtIn.name).")
            }
        } else if let saved = savedAlertsDeviceID {
            _ = Self.setDefaultSystemOutputDevice(saved)
            savedAlertsDeviceID = nil
            lastStatus = String(localized: "Alerts are back on their earlier output.")
        }
    }

    // MARK: - CoreAudio Process Tap (macOS 14.2+)

    private func syncAllTaps() {
        let appsByBundle = Dictionary(grouping: Self.fetchRunningApps(), by: \.bundleID)
            .compactMapValues(\.first)
        for route in config.routes {
            if let app = appsByBundle[route.bundleID] {
                attachOrUpdateTap(for: route, pid: app.pid)
            } else {
                teardownTap(for: route.bundleID)
            }
        }
    }

    private func attachOrUpdateTap(for route: AudioRouterCore.AppRoute, pid: pid_t) {
        guard #available(macOS 14.2, *) else {
            lastStatus = String(localized: "Needs macOS 14.2 or later.")
            return
        }

        let targetDevice = outputDevices.first { $0.uid == route.targetDeviceUID }
        guard let targetDevice else {
            teardownTap(for: route.bundleID)
            lastStatus = String(localized: "The output for \(route.appName) is not connected.")
            return
        }

        if let existing = activeTaps[route.bundleID], existing.targetUID == route.targetDeviceUID {
            existing.gain.update(volume: route.volume, isMuted: route.isMuted, balance: route.balance, isMono: route.isMono)
            return
        }

        teardownTap(for: route.bundleID)

        guard let processObjectID = Self.translatePIDToProcessObject(pid) else {
            lastStatus = "\(route.appName) is not playing sound. Play something, then try again."
            return
        }

        let description = CATapDescription(stereoMixdownOfProcesses: [processObjectID])
        description.uuid = UUID()
        description.name = "Navaja Route: \(route.appName)"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var tapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(description, &tapID)
        guard tapStatus == noErr, tapID != kAudioObjectUnknown else {
            lastStatus = String(localized: "Could not get the sound of \(route.appName). Allow System Audio Recording if macOS asks. (Error \(String(tapStatus)))")
            return
        }

        let aggregateUID = "dev.zincroof.navaja.audiorouter.\(UUID().uuidString)"
        let aggregateDict: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "Navaja (\(route.appName))",
            kAudioAggregateDeviceUIDKey as String: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey as String: targetDevice.uid,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceSubDeviceListKey as String: [
                [kAudioSubDeviceUIDKey as String: targetDevice.uid]
            ],
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapDriftCompensationKey as String: true,
                    kAudioSubTapUIDKey as String: description.uuid.uuidString
                ]
            ]
        ]

        var aggregateID: AudioObjectID = kAudioObjectUnknown
        let aggStatus = AudioHardwareCreateAggregateDevice(aggregateDict as CFDictionary, &aggregateID)
        guard aggStatus == noErr, aggregateID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(tapID)
            lastStatus = String(localized: "Could not send \(route.appName) to \(targetDevice.name). (Error \(String(aggStatus)))")
            return
        }

        let gain = GainState(volume: route.volume, isMuted: route.isMuted, balance: route.balance, isMono: route.isMono)
        let initialGains = AudioRouterCore.channelGains(volume: route.volume, isMuted: route.isMuted, balance: route.balance)
        let fallbackMix = MixParams(leftGain: initialGains.left, rightGain: initialGains.right, isMono: route.isMono)
        var procID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &procID,
            aggregateID,
            nil
        ) { @Sendable _, inInputData, _, outOutputData, _ in
            let mix = gain.readIfAvailable(fallback: fallbackMix)
            let silent = mix.leftGain <= 0 && mix.rightGain <= 0
            let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

            // Non-interleaved stereo (2 mono buffers)
            if outBuffers.count >= 2,
               inBuffers.count >= 2,
               outBuffers[0].mNumberChannels == 1,
               outBuffers[1].mNumberChannels == 1,
               inBuffers[0].mNumberChannels == 1,
               inBuffers[1].mNumberChannels == 1,
               let outLData = outBuffers[0].mData,
               let outRData = outBuffers[1].mData {
                let outLBytes = Int(outBuffers[0].mDataByteSize)
                let outRBytes = Int(outBuffers[1].mDataByteSize)
                if silent || inBuffers[0].mData == nil || inBuffers[1].mData == nil {
                    memset(outLData, 0, outLBytes)
                    memset(outRData, 0, outRBytes)
                    return
                }
                let srcL = inBuffers[0].mData!.assumingMemoryBound(to: Float.self)
                let srcR = inBuffers[1].mData!.assumingMemoryBound(to: Float.self)
                let dstL = outLData.assumingMemoryBound(to: Float.self)
                let dstR = outRData.assumingMemoryBound(to: Float.self)
                let outLCount = outLBytes / MemoryLayout<Float>.size
                let outRCount = outRBytes / MemoryLayout<Float>.size
                let inLCount = Int(inBuffers[0].mDataByteSize) / MemoryLayout<Float>.size
                let inRCount = Int(inBuffers[1].mDataByteSize) / MemoryLayout<Float>.size
                let frames = min(min(inLCount, inRCount), min(outLCount, outRCount))
                for f in 0..<frames {
                    var l = srcL[f]
                    var r = srcR[f]
                    if mix.isMono {
                        let m = (l + r) * 0.5
                        l = m
                        r = m
                    }
                    dstL[f] = l * mix.leftGain
                    dstR[f] = r * mix.rightGain
                }
                if frames < outLCount {
                    memset(dstL.advanced(by: frames), 0, (outLCount - frames) * MemoryLayout<Float>.size)
                }
                if frames < outRCount {
                    memset(dstR.advanced(by: frames), 0, (outRCount - frames) * MemoryLayout<Float>.size)
                }
                return
            }

            // Interleaved stereo or fallback
            for idx in 0..<outBuffers.count {
                let outBuf = outBuffers[idx]
                guard let outData = outBuf.mData else { continue }
                let outBytes = Int(outBuf.mDataByteSize)
                let outSamples = outBytes / MemoryLayout<Float>.size
                let dst = outData.assumingMemoryBound(to: Float.self)
                guard !silent, idx < inBuffers.count, let inData = inBuffers[idx].mData else {
                    memset(outData, 0, outBytes)
                    continue
                }
                let inSamples = Int(inBuffers[idx].mDataByteSize) / MemoryLayout<Float>.size
                let copySamples = min(inSamples, outSamples)
                let src = inData.assumingMemoryBound(to: Float.self)
                if outBuf.mNumberChannels == 2 && inBuffers[idx].mNumberChannels == 2 {
                    let frames = copySamples / 2
                    for f in 0..<frames {
                        let i = f * 2
                        var l = src[i]
                        var r = src[i + 1]
                        if mix.isMono {
                            let m = (l + r) * 0.5
                            l = m
                            r = m
                        }
                        dst[i] = l * mix.leftGain
                        dst[i + 1] = r * mix.rightGain
                    }
                    let written = frames * 2
                    if written < outSamples {
                        memset(dst.advanced(by: written), 0, (outSamples - written) * MemoryLayout<Float>.size)
                    }
                } else {
                    let monoGain = max(mix.leftGain, mix.rightGain)
                    for s in 0..<copySamples {
                        dst[s] = src[s] * monoGain
                    }
                    if copySamples < outSamples {
                        memset(dst.advanced(by: copySamples), 0, (outSamples - copySamples) * MemoryLayout<Float>.size)
                    }
                }
            }
        }

        guard ioStatus == noErr, let ioProcID = procID else {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tapID)
            lastStatus = String(localized: "Could not play the sound of \(route.appName). (Error \(String(ioStatus)))")
            return
        }

        let startStatus = AudioDeviceStart(aggregateID, ioProcID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            AudioHardwareDestroyAggregateDevice(aggregateID)
            AudioHardwareDestroyProcessTap(tapID)
            lastStatus = String(localized: "Could not play on \(targetDevice.name). (Error \(String(startStatus)))")
            return
        }

        activeTaps[route.bundleID] = ActiveTap(
            bundleID: route.bundleID,
            targetUID: targetDevice.uid,
            tapID: tapID,
            aggregateDeviceID: aggregateID,
            ioProcID: ioProcID,
            gain: gain
        )
        lastStatus = "\(route.appName) now plays on \(targetDevice.name)."
    }

    private func teardownTap(for bundleID: String) {
        guard let tap = activeTaps.removeValue(forKey: bundleID) else { return }
        AudioDeviceStop(tap.aggregateDeviceID, tap.ioProcID)
        AudioDeviceDestroyIOProcID(tap.aggregateDeviceID, tap.ioProcID)
        AudioHardwareDestroyAggregateDevice(tap.aggregateDeviceID)
        if #available(macOS 14.2, *) {
            AudioHardwareDestroyProcessTap(tap.tapID)
        }
    }

    // MARK: - Observers

    private func installObserversIfNeeded() {
        if workspaceObservers.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            let launch = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.runningApps = Self.fetchRunningApps()
                    self.syncAllTaps()
                }
            }
            let term = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let bundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let bundleID { self.teardownTap(for: bundleID) }
                    self.runningApps = Self.fetchRunningApps()
                }
            }
            workspaceObservers = [launch, term]
        }

        if deviceListenerBlock == nil {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let previous = self.outputDevices
                    let current = Self.fetchOutputDevices()
                    self.outputDevices = current
                    if let target = AudioRouterCore.autoSwitchTarget(
                        previous: previous,
                        current: current,
                        autoSwitchHeadset: self.config.autoSwitchOnHeadsetConnect,
                        autoSwitchMonitor: self.config.autoSwitchOnMonitorConnect
                    ) {
                        if AudioPriorityService.current(.output) != target.uid,
                           Self.setDefaultOutputDevice(AudioDeviceID(target.id)) {
                            AudioPriorityService.shared.ruleChoseOutput()
                            self.lastStatus = String(localized: "Switched output to \(target.name).")
                            QuickToast.show(String(localized: "Audio → \(target.name)"), symbol: target.kind.symbol)
                        }
                    }
                    if self.config.alertsToBuiltIn {
                        self.applyAlertsToBuiltIn(true)
                    }
                    self.syncAllTaps()
                }
            }
            deviceListenerBlock = block
            AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                DispatchQueue.main,
                block
            )
        }
    }

    private func removeObservers() {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        if let block = deviceListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                DispatchQueue.main,
                block
            )
            deviceListenerBlock = nil
        }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }
    }

    // MARK: - CoreAudio Queries

    private static func fetchRunningApps() -> [RunningAppItem] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != myPID }
            .compactMap { app -> RunningAppItem? in
                guard let bundleID = app.bundleIdentifier,
                      let name = app.localizedName, !name.isEmpty else { return nil }
                return RunningAppItem(id: bundleID, bundleID: bundleID, name: name, pid: app.processIdentifier, icon: app.icon)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func translatePIDToProcessObject(_ pid: pid_t) -> AudioObjectID? {
        guard #available(macOS 14.2, *) else { return nil }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var targetPID = pid
        var processObj: AudioObjectID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            UInt32(MemoryLayout<pid_t>.size),
            &targetPID,
            &size,
            &processObj
        )
        guard status == noErr, processObj != kAudioObjectUnknown else { return nil }
        return processObj
    }

    private static func getDefaultSystemOutputDevice() -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        return (status == noErr && devID != kAudioObjectUnknown) ? devID : nil
    }

    @discardableResult
    private static func setDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &id) == noErr
    }

    @discardableResult
    private static func setDefaultSystemOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &id) == noErr
    }

    private static func fetchOutputDevices() -> [AudioRouterCore.OutputDevice] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        return ids.compactMap { id -> AudioRouterCore.OutputDevice? in
            guard outputChannelCount(for: id) > 0,
                  let uid = stringProperty(id, selector: kAudioDevicePropertyDeviceUID),
                  let name = stringProperty(id, selector: kAudioObjectPropertyName),
                  !uid.hasPrefix("dev.zincroof.navaja.audiorouter.") else { return nil }
            let transport = uint32Property(id, selector: kAudioDevicePropertyTransportType) ?? 0
            return AudioRouterCore.OutputDevice(
                id: id,
                uid: uid,
                name: name,
                isBuiltIn: AudioRouterCore.isBuiltInTransport(transport),
                isBluetooth: AudioRouterCore.isBluetoothTransport(transport),
                kind: AudioRouterCore.classifyOutput(transportType: transport, name: name)
            )
        }
    }

    private static func outputChannelCount(for deviceID: AudioObjectID) -> Int {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = raw.assumingMemoryBound(to: AudioBufferList.self)
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func stringProperty(_ objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &value) == noErr,
              let cfStr = value?.takeRetainedValue() else { return nil }
        return cfStr as String
    }

    private static func uint32Property(_ objectID: AudioObjectID, selector: AudioObjectPropertySelector) -> UInt32? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
}
