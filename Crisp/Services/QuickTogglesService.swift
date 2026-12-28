import Foundation
import IOBluetooth

struct BluetoothAudioDevice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isConnected: Bool
}

/// On-demand macOS quick toggles that run only when clicked and ask for permission only then.
/// Subprocess work runs off the main actor so the UI never freezes.
@MainActor
final class QuickTogglesService: ObservableObject {
    static let shared = QuickTogglesService()

    @Published private(set) var desktopIconsVisible: Bool = true
    @Published private(set) var hiddenFilesVisible: Bool = false
    @Published private(set) var screenShareSafe: Bool = false
    @Published private(set) var lowPowerModeEnabled: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var bluetoothDevices: [BluetoothAudioDevice] = []

    private struct ScreenShareSnapshot: Codable {
        let desktopIconsVisible: Bool
        let micMuted: Bool
        let focusDimEnabled: Bool
    }
    private static let snapshotKey = "navaja.screenShareSnapshot"
    private var snapshot: ScreenShareSnapshot?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.snapshotKey),
           let decoded = try? JSONDecoder().decode(ScreenShareSnapshot.self, from: data) {
            snapshot = decoded
            screenShareSafe = true
        }
        refresh()
    }

    func refresh() {
        desktopIconsVisible = readFinderBool("CreateDesktop", defaultValue: true)
        hiddenFilesVisible = readFinderBool("AppleShowAllFiles", defaultValue: false)
        lowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    func setDesktopIcons(visible: Bool) {
        setFinderBool("CreateDesktop", value: visible) { [weak self] ok in
            if ok { self?.desktopIconsVisible = visible }
        }
    }

    func setHiddenFiles(visible: Bool) {
        setFinderBool("AppleShowAllFiles", value: visible) { [weak self] ok in
            if ok { self?.hiddenFilesVisible = visible }
        }
    }

    /// Ejects every drive and disk image macOS itself offers an eject button for.
    func ejectDrives() {
        let keys: Set<URLResourceKey> = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeLocalizedNameKey]
        let drives = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).filter {
            guard let values = try? $0.resourceValues(forKeys: keys), values.volumeIsInternal != true else { return false }
            return values.volumeIsEjectable == true || values.volumeIsRemovable == true
        }
        guard !drives.isEmpty else { QuickToast.show(String(localized: "No external drives to eject"), symbol: "eject"); return }
        Task {
            var busy: [String] = []
            for drive in drives {
                let name = (try? drive.resourceValues(forKeys: keys).volumeLocalizedName) ?? drive.lastPathComponent
                do { try await FileManager.default.unmountVolume(at: drive, options: [.allPartitionsAndEjectDisk, .withoutUI]) } catch {
                    // Another partition of the same disk may already have taken this one along.
                    if FileManager.default.fileExists(atPath: drive.path) { busy.append(name) }
                }
            }
            if busy.isEmpty { QuickToast.show(String(localized: "Safe to unplug"), symbol: "eject.fill") } else { QuickToast.show(String(localized: "Still in use: \(busy.joined(separator: ", "))"), symbol: "exclamationmark.triangle") }
        }
    }

    func sleepDisplay() {
        Task.detached(priority: .userInitiated) {
            Self.run("/usr/bin/pmset", ["displaysleepnow"])
        }
    }

    /// Permanently deletes what is in the user's Trash. Callers confirm first.
    func emptyTrash() {
        Task.detached(priority: .userInitiated) {
            let (message, symbol) = Self.deleteTrashContents()
            await MainActor.run { QuickToast.show(message, symbol: symbol) }
        }
    }

    /// Returns the toast text and symbol.
    nonisolated private static func deleteTrashContents() -> (String, String) {
        let files = FileManager.default
        let items: [URL]
        do {
            let trash = try files.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            items = try files.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent != ".DS_Store" }
        } catch {
            // macOS can refuse to list the Trash; that must not read as "empty".
            return (String(localized: "Couldn't open the Trash"), "exclamationmark.triangle")
        }
        guard !items.isEmpty else { return (String(localized: "Trash is already empty"), "trash") }
        var failed = 0
        for item in items {
            do { try files.removeItem(at: item) } catch { failed += 1 }
        }
        if failed > 0 { return (String(localized: "Couldn't delete \(failed) items"), "exclamationmark.triangle") }
        return (String(localized: "Deleted \(items.count) items"), "trash")
    }

    /// macOS asks for an administrator password. Cancelling leaves everything as it was.
    func setLowPowerMode(_ enabled: Bool) {
        Task.detached(priority: .userInitiated) {
            let script = "do shell script \"/usr/bin/pmset -a lowpowermode \(enabled ? 1 : 0)\" with administrator privileges"
            let ok = Self.run("/usr/bin/osascript", ["-e", script])
            await MainActor.run { [weak self] in
                self?.lowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
                guard ok else { return }
                QuickToast.show(enabled ? String(localized: "Low Power Mode On") : String(localized: "Low Power Mode Off"), symbol: "battery.25")
            }
        }
    }

    /// Only call from a user action: the first use makes macOS ask for Bluetooth access.
    func refreshBluetoothDevices() {
        guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else { return }
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        bluetoothDevices = paired
            .filter { $0.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) }
            .compactMap { device in
                guard let address = device.addressString else { return nil }
                return BluetoothAudioDevice(id: address, name: device.name ?? address, isConnected: device.isConnected())
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func toggleBluetoothDevice(id: String) {
        Task.detached(priority: .userInitiated) {
            let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            guard let device = paired.first(where: { $0.addressString == id }) else { return }
            let name = device.name ?? id
            let disconnecting = device.isConnected()
            let ok = (disconnecting ? device.closeConnection() : device.openConnection()) == kIOReturnSuccess
            await MainActor.run { [weak self] in
                self?.refreshBluetoothDevices()
                Self.reportBluetooth(name: name, disconnecting: disconnecting, ok: ok)
            }
        }
    }

    private static func reportBluetooth(name: String, disconnecting: Bool, ok: Bool) {
        let message = switch (disconnecting, ok) {
        case (true, true): String(localized: "Disconnected \(name)")
        case (false, true): String(localized: "Connected \(name)")
        case (true, false): String(localized: "Couldn't disconnect \(name)")
        case (false, false): String(localized: "Couldn't connect \(name)")
        }
        QuickToast.show(message, symbol: ok ? "headphones" : "exclamationmark.triangle")
    }

    /// One-click call prep: saves current desktop, mic, and Focus Dim state, then hides
    /// desktop icons, mutes mic, and enables Focus Dim. Turning off restores the snapshot.
    /// Snapshot is persisted so restoring still works after an app relaunch.
    func toggleScreenShareSafe() {
        if screenShareSafe {
            screenShareSafe = false
            let snap = snapshot
            snapshot = nil
            UserDefaults.standard.removeObject(forKey: Self.snapshotKey)
            if let snap {
                if desktopIconsVisible != snap.desktopIconsVisible {
                    setDesktopIcons(visible: snap.desktopIconsVisible)
                }
                MicMuteService.shared.setMuted(snap.micMuted)
                FocusDimService.shared.isEnabled = snap.focusDimEnabled
            }
        } else {
            let snap = ScreenShareSnapshot(
                desktopIconsVisible: desktopIconsVisible,
                micMuted: MicMuteService.shared.isMuted,
                focusDimEnabled: FocusDimService.shared.isEnabled
            )
            snapshot = snap
            if let data = try? JSONEncoder().encode(snap) {
                UserDefaults.standard.set(data, forKey: Self.snapshotKey)
            }
            screenShareSafe = true
            if desktopIconsVisible {
                setDesktopIcons(visible: false)
            }
            MicMuteService.shared.setMuted(true)
            FocusDimService.shared.isEnabled = true
        }
    }

    private func setFinderBool(_ key: String, value: Bool, completion: @escaping @MainActor (Bool) -> Void) {
        Task.detached(priority: .userInitiated) {
            let ok = Self.run("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", value ? "true" : "false"])
            if ok {
                Self.run("/usr/bin/killall", ["Finder"])
            }
            await MainActor.run { completion(ok) }
        }
    }

    private func readFinderBool(_ key: String, defaultValue: Bool) -> Bool {
        let defaults = UserDefaults(suiteName: "com.apple.finder")
        guard let value = defaults?.object(forKey: key) else { return defaultValue }
        if let boolVal = value as? Bool { return boolVal }
        if let strVal = value as? String {
            return strVal.lowercased() == "true" || strVal == "1" || strVal.lowercased() == "yes"
        }
        return defaultValue
    }

    @discardableResult
    nonisolated private static func run(_ executable: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
