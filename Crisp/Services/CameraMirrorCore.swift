import Foundation

/// Which camera the mirror shows. Kept apart from the cameras so it can be tested.
enum CameraMirrorCore {
    struct Camera: Equatable, Identifiable {
        let id: String
        let name: String
        var isBuiltIn = false
        /// An iPhone or iPad. Never chosen by itself: it would light up in someone's pocket.
        var isPhone = false
        /// The lid is closed over it.
        var isCovered = false
    }

    /// The one chosen earlier, else the Mac's own, else one that is plugged in, else a phone.
    static func pick(_ cameras: [Camera], chosen: String?) -> Camera? {
        let usable = cameras.filter { !$0.isCovered }
        return usable.first { $0.id == chosen } ?? usable.first(where: \.isBuiltIn) ?? usable.first { !$0.isPhone } ?? usable.first
    }

    /// The window's shape. Some cameras report none until they run.
    static func shape(width: Int32, height: Int32) -> CGSize {
        width > 0 && height > 0 ? CGSize(width: Int(width), height: Int(height)) : CGSize(width: 16, height: 9)
    }
}
