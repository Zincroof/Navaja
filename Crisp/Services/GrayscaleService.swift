import CoreGraphics
import Darwin
import Foundation

/// One-click system grayscale focus toggle using macOS CoreGraphics.
/// Zero background timers, zero permissions. Degrades cleanly if the symbol is unavailable.
@MainActor
final class GrayscaleService: ObservableObject {
    static let shared = GrayscaleService()

    private typealias ForceToGrayFn = @convention(c) (Bool) -> Void
    private typealias UsesForceToGrayFn = @convention(c) () -> Bool

    private let forceToGray: ForceToGrayFn?
    private let usesForceToGray: UsesForceToGrayFn?

    @Published private(set) var isSupported: Bool
    @Published private(set) var isEnabled: Bool = false

    private init() {
        let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)
        if let handle,
           let setSym = dlsym(handle, "CGDisplayForceToGray"),
           let getSym = dlsym(handle, "CGDisplayUsesForceToGray") {
            let setFn = unsafeBitCast(setSym, to: ForceToGrayFn.self)
            let getFn = unsafeBitCast(getSym, to: UsesForceToGrayFn.self)
            self.forceToGray = setFn
            self.usesForceToGray = getFn
            self.isSupported = true
            self.isEnabled = getFn()
        } else {
            self.forceToGray = nil
            self.usesForceToGray = nil
            self.isSupported = false
        }
    }

    func refresh() {
        guard let usesForceToGray else { return }
        isEnabled = usesForceToGray()
    }

    func setEnabled(_ enabled: Bool) {
        guard let forceToGray else { return }
        forceToGray(enabled)
        isEnabled = usesForceToGray?() ?? enabled
    }
}
