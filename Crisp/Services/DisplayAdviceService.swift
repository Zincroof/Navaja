import CoreAudio
import Foundation

/// Looks at the connected displays when asked and says what could be better.
@MainActor
final class DisplayAdviceService: ObservableObject {
    static let shared = DisplayAdviceService()
    private init() {}

    struct Advice: Identifiable {
        let display: DisplayInfo
        let mode: DisplayAdviceCore.Mode
        let notes: [DisplayAdviceCore.Note]
        var id: CGDirectDisplayID { display.displayID }
    }

    @Published private(set) var advice: [Advice] = []
    @Published private(set) var bluetoothHint = false
    /// The mode before the last change made here, per display.
    @Published private(set) var previous: [CGDirectDisplayID: DisplayMode] = [:]
    @Published private(set) var isApplying = false
    @Published private(set) var failed = false

    func check() {
        advice = DisplayManagerAccessor.shared.displays.filter(\.isOnline).compactMap { display in
            guard let current = ResolutionService.shared.currentMode(for: display.displayID) else { return nil }
            let modes = ResolutionService.shared.availableModes(for: display.displayID)
            let native = modes.filter { !$0.isHiDPI }.map(\.pixelWidth).max() ?? 0
            let mode = Self.simple(current)
            return Advice(display: display, mode: mode, notes: DisplayAdviceCore.notes(
                current: mode, modes: modes.map(Self.simple), nativeWidth: native, isBuiltin: display.isBuiltin))
        }
        Task {
            bluetoothHint = await Task.detached {
                let transport = HAL.defaultOutput.flatMap { HAL.value($0, kAudioDevicePropertyTransportType, UInt32(0)) }
                let isBluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
                return DisplayAdviceCore.mayDisturbBluetooth(usbSpeeds: isBluetooth ? PowerReader.usbDevices().compactMap(\.speed) : [],
                                                             playsOverBluetooth: isBluetooth)
            }.value
        }
    }

    func use(_ mode: DisplayAdviceCore.Mode, on display: DisplayInfo) {
        guard let target = ResolutionService.shared.availableModes(for: display.displayID).first(where: { $0.id == mode.id }) else { return }
        let old = ResolutionService.shared.currentMode(for: display.displayID)
        apply(target, on: display.displayID) { self.previous[display.displayID] = old }
    }

    func undo(on display: DisplayInfo) {
        guard let old = previous[display.displayID] else { return }
        apply(old, on: display.displayID) { self.previous[display.displayID] = nil }
    }

    private func apply(_ mode: DisplayMode, on id: CGDirectDisplayID, then done: @escaping () -> Void) {
        guard !isApplying else { return }
        isApplying = true
        failed = false
        Task {
            if await ResolutionService.shared.setDisplayMode(mode, for: id) { done() } else { failed = true }
            try? await Task.sleep(for: .milliseconds(800))
            isApplying = false
            check()
        }
    }

    private static func simple(_ mode: DisplayMode) -> DisplayAdviceCore.Mode {
        .init(id: mode.id, width: mode.width, height: mode.height, pixelWidth: mode.pixelWidth, refresh: mode.refreshRate)
    }
}
