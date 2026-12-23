import Foundation
import IOKit

/// Keeps the Mac awake with the lid closed. A small helper does it, and stops by itself when
/// Navaja quits or crashes (Sources/crispctl/LidHold.swift).
@MainActor
enum LidHold {
    private static var helper: (process: Process, input: Pipe)?

    /// Only MacBooks have a lid.
    static let isSupported = lid != nil
    static var isLidClosed: Bool { lid ?? false }

    private static var lid: Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }

    static var isOn: Bool { helper?.process.isRunning ?? false }

    static func set(_ on: Bool) {
        guard on != isOn else { return }
        if on {
            guard isSupported, let url = Bundle.main.url(forAuxiliaryExecutable: "crispctl") else { return }
            let process = Process(), input = Pipe()
            process.executableURL = url
            process.arguments = ["hold-lid"]
            process.standardInput = input
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return }
            helper = (process, input)
        } else if let old = helper {
            helper = nil
            try? old.input.fileHandleForWriting.close()
            // It answers at once, and must be done before another one starts.
            old.process.waitUntilExit()
        }
    }
}
