import CoreAudio
import Foundation

/// When sound moves to another speaker or headphone, keeps it below a limit and fades it in.
/// Listens only while turned on.
@MainActor
final class OutputSwitchService: ObservableObject {
    static let shared = OutputSwitchService()

    private enum Keys {
        static let limits = "navaja.outputSwitch.limits", limit = "navaja.outputSwitch.limit", fades = "navaja.outputSwitch.fades"
    }

    @Published var limits: Bool { didSet { UserDefaults.standard.set(limits, forKey: Keys.limits); update() } }
    @Published var limit: Double { didSet { UserDefaults.standard.set(limit, forKey: Keys.limit) } }
    @Published var fades: Bool { didSet { UserDefaults.standard.set(fades, forKey: Keys.fades); update() } }

    var isOn: Bool { limits || fades }

    private var listener: AudioObjectPropertyListenerBlock?
    private var lastDevice: AudioObjectID?
    private var fade: Task<Void, Never>?
    /// What a running fade still owes its output.
    private var pending: (device: AudioObjectID, level: Double)?

    private init() {
        let defaults = UserDefaults.standard
        limits = defaults.bool(forKey: Keys.limits)
        limit = defaults.object(forKey: Keys.limit) as? Double ?? 50
        fades = defaults.bool(forKey: Keys.fades)
        update()
    }

    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: Keys.limits) || UserDefaults.standard.bool(forKey: Keys.fades) { _ = shared }
    }

    private func update() {
        var address = HAL.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        if isOn, listener == nil {
            lastDevice = HAL.defaultOutput
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.outputChanged() }
            }
            if AudioObjectAddPropertyListenerBlock(HAL.system, &address, .main, block) == noErr { listener = block }
        } else if !isOn, let block = listener {
            AudioObjectRemovePropertyListenerBlock(HAL.system, &address, .main, block)
            listener = nil
            finishFade()
        }
    }

    private func outputChanged() {
        guard let device = HAL.defaultOutput, device != lastDevice else { return }
        lastDevice = device
        finishFade()
        // No volume of its own (HDMI), or muted on purpose: leave it alone.
        guard SystemVolume.device == device, !SystemVolume.isMuted(device),
              let target = AlertsCore.volumeAfterSwitch(current: SystemVolume.level(of: device), limit: limits ? limit : nil, fades: fades)
        else { return }
        guard fades else { SystemVolume.setLevel(target, on: device); return }
        pending = (device, target)
        SystemVolume.setLevel(0, on: device)
        fade = Task {
            for level in AlertsCore.fadeSteps(to: target, count: 16) {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                SystemVolume.setLevel(level, on: device)  // never touches mute: the headphone guard may have set it
            }
            pending = nil
        }
    }

    /// Ends a fade at its proper volume. Also runs on quit, so an output never stays quiet.
    func finishFade() {
        fade?.cancel()
        fade = nil
        guard let pending else { return }
        SystemVolume.setLevel(pending.level, on: pending.device)
        self.pending = nil
    }
}
