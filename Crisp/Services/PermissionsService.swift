import AppKit
@preconcurrency import AVFoundation
@preconcurrency import CoreBluetooth
@preconcurrency import CoreLocation
@preconcurrency import EventKit
@preconcurrency import UserNotifications

/// Reads what macOS has allowed, without ever asking. Runs only when the page opens or the
/// app comes back to the front, never on a timer.
@MainActor
final class PermissionsService: ObservableObject {
    static let shared = PermissionsService()

    @Published private(set) var entries: [PermissionEntry] = []
    private var notificationState: PermissionGrantState = .notRequested

    /// Tools that use a permission although the catalog does not list it for them.
    private static let extraTools: [PermissionKind: [String]] = [
        .inputMonitoring: ["displays"],
        .microphone: ["screen-recording"],
        .calendars: ["mini-calendar"],
        .location: ["displays"],
        .notifications: ["break-timer", "power-alerts", "system-alerts", "security-check"],
        .fullDiskAccess: ["quick-toggles", "disk-cleaner", "scheduled-cleaning"],
    ]

    private init() { refresh() }

    func refresh() {
        entries = PermissionKind.allCases.map { PermissionEntry(kind: $0, state: state(of: $0), tools: tools(for: $0)) }
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            let mapped: PermissionGrantState = switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: .granted
            case .denied: .denied
            default: .notRequested
            }
            guard mapped != notificationState else { return }
            notificationState = mapped
            entries = entries.map { $0.kind == .notifications ? PermissionEntry(kind: .notifications, state: mapped, tools: $0.tools) : $0 }
        }
    }

    func openSettings(for kind: PermissionKind) {
        if let url = URL(string: kind.settingsURLString) { NSWorkspace.shared.open(url) }
    }

    private func tools(for kind: PermissionKind) -> [PermissionToolUsage] {
        let title = String(localized: String.LocalizationValue(kind.title))
        var ids = FeatureCatalog.features.filter { $0.permission == title }.map(\.id)
        for id in Self.extraTools[kind] ?? [] where !ids.contains(id) { ids.append(id) }
        return ids.compactMap { id in
            FeatureCatalog.featuresByID[id].map { PermissionToolUsage(id: id, name: $0.name, isActive: ModuleStore.shared.isEnabled(id)) }
        }
    }

    private func state(of kind: PermissionKind) -> PermissionGrantState {
        switch kind {
        case .accessibility: return AXIsProcessTrusted() ? .granted : .notRequested
        case .inputMonitoring: return CGPreflightListenEventAccess() ? .granted : .notRequested
        case .screenRecording: return CGPreflightScreenCaptureAccess() ? .granted : .notRequested
        case .systemAudio: return .systemManaged
        case .camera: return Self.map(AVCaptureDevice.authorizationStatus(for: .video))
        case .microphone: return Self.map(AVCaptureDevice.authorizationStatus(for: .audio))
        case .bluetooth:
            switch CBManager.authorization {
            case .allowedAlways: return .granted
            case .denied, .restricted: return .denied
            default: return .notRequested
            }
        case .calendars:
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: return .granted
            case .denied, .restricted: return .denied
            default: return .notRequested
            }
        case .location:
            switch CLLocationManager().authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse: return .granted
            case .denied, .restricted: return .denied
            default: return .notRequested
            }
        case .notifications: return notificationState
        case .fullDiskAccess:
            let fd = Darwin.open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
            guard fd >= 0 else { return .notRequested }
            Darwin.close(fd)
            return .granted
        }
    }

    private static func map(_ status: AVAuthorizationStatus) -> PermissionGrantState {
        switch status {
        case .authorized: .granted
        case .denied, .restricted: .denied
        default: .notRequested
        }
    }
}
