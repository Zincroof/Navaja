import Foundation

/// Every macOS permission Navaja can use, with plain words for why. Pure data, no system calls.
enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case accessibility, inputMonitoring, screenRecording, systemAudio, camera, microphone
    case bluetooth, calendars, location, notifications, fullDiskAccess

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .inputMonitoring: "Input Monitoring"
        case .screenRecording: "Screen Recording"
        case .systemAudio: "System Audio Recording"
        case .camera: "Camera"
        case .microphone: "Microphone"
        case .bluetooth: "Bluetooth"
        case .calendars: "Calendars"
        case .location: "Location"
        case .notifications: "Notifications"
        case .fullDiskAccess: "Full Disk Access"
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .inputMonitoring: "keyboard"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .systemAudio: "waveform"
        case .camera: "camera"
        case .microphone: "mic"
        case .bluetooth: "wave.3.right"
        case .calendars: "calendar"
        case .location: "location"
        case .notifications: "bell.badge"
        case .fullDiskAccess: "externaldrive.badge.checkmark"
        }
    }

    var whyNeeded: String {
        switch self {
        case .accessibility: "Lets tools watch shortcuts, switch text fields, hide menu bar icons, snap windows, and lock the keyboard."
        case .inputMonitoring: "Lets brightness and volume keys work on external displays and keyboards."
        case .screenRecording: "Used for screenshots, scrolling capture, screen recording, text extraction, the color dropper, and watching an area."
        case .systemAudio: "Used to send apps to their own speakers, change app volumes, and move the bars at the notch to the music. Nothing is recorded or sent."
        case .camera: "Used only while Camera Mirror is open. Nothing is recorded or sent."
        case .microphone: "Used only while you record the screen with the microphone switched on."
        case .bluetooth: "Used to turn Bluetooth off during sleep, or to connect paired headphones when you click."
        case .calendars: "Used only to show today and tomorrow in the notch. Events are never changed or sent."
        case .location: "Used for sunrise and sunset times, only when you click Use My Location."
        case .notifications: "Used for optional alerts such as break timers, system alerts and security warnings."
        case .fullDiskAccess: "Optional. Lets Empty Trash and cleanup look inside protected folders such as the Trash."
        }
    }

    var settingsURLString: String {
        switch self {
        case .accessibility: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .inputMonitoring: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        case .screenRecording: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .systemAudio: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
        case .camera: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        case .microphone: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .bluetooth: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        case .calendars: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
        case .location: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices"
        case .notifications: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        case .fullDiskAccess: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        }
    }
}

enum PermissionGrantState: String, Equatable, Sendable {
    case granted, denied, notRequested
    /// macOS offers no way to ask without prompting, so it cannot be shown.
    case systemManaged
}

struct PermissionToolUsage: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isActive: Bool
}

struct PermissionEntry: Identifiable, Equatable, Sendable {
    let kind: PermissionKind
    let state: PermissionGrantState
    let tools: [PermissionToolUsage]

    var id: String { kind.rawValue }
    var activeTools: [PermissionToolUsage] { tools.filter(\.isActive) }
    var hasActiveTool: Bool { !activeTools.isEmpty }
}

struct PermissionsSummary: Equatable, Sendable {
    /// A tool that is on needs it, and it is not allowed.
    let missingForActiveTools: [PermissionEntry]
    /// Allowed, but nothing that is on uses it any more.
    let grantedButUnused: [PermissionEntry]
    let activeAndGranted: [PermissionEntry]
    let notNeeded: [PermissionEntry]

    static func classify(_ entries: [PermissionEntry]) -> PermissionsSummary {
        PermissionsSummary(
            missingForActiveTools: entries.filter { $0.hasActiveTool && ($0.state == .denied || $0.state == .notRequested) },
            grantedButUnused: entries.filter { $0.state == .granted && !$0.hasActiveTool },
            activeAndGranted: entries.filter { $0.hasActiveTool && ($0.state == .granted || $0.state == .systemManaged) },
            notNeeded: entries.filter { !$0.hasActiveTool && $0.state != .granted }
        )
    }
}
