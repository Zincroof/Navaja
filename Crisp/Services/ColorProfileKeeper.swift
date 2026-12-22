import CoreGraphics
import Foundation

/// Puts a display's color profile back when macOS returns from sleep with another one.
@MainActor
enum ColorProfileKeeper {
    static let key = "navaja.keepColorProfiles"
    private static var saved: [String: (profile: URL, hdr: Bool)] = [:]

    static func remember() {
        guard UserDefaults.standard.bool(forKey: key) else { saved = [:]; return }
        for display in DisplayManagerAccessor.shared.displays where display.isOnline {
            guard let url = ColorProfileService.shared.currentProfileURL(for: display.displayID) else { continue }
            saved[display.displayUUID] = (url, BrightnessBoostService.shared.isHDREnabled(for: display))
        }
    }

    /// Runs once, after macOS has settled from waking.
    static func restore() {
        defer { saved = [:] }
        guard UserDefaults.standard.bool(forKey: key) else { return }
        for display in DisplayManagerAccessor.shared.displays where display.isOnline {
            // HDR has a profile of its own, so a change of HDR is not drift.
            guard let old = saved[display.displayUUID], old.hdr == BrightnessBoostService.shared.isHDREnabled(for: display),
                  let now = ColorProfileService.shared.currentProfileURL(for: display.displayID), now.path != old.profile.path,
                  FileManager.default.fileExists(atPath: old.profile.path),
                  let profile = ColorProfileService.makeProfile(from: old.profile) else { continue }
            if ColorProfileService.shared.setProfile(profile, for: display.displayID), HardwareLogService.isOn {
                HardwareLogService.shared.add("\(display.name) got its color profile back after sleep")
            }
        }
    }
}
