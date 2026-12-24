import Foundation

/// One thing in the radial menu.
struct RadialItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case app, action, file, web }

    var id = UUID()
    let kind: Kind
    /// A bundle ID, the name of a shortcut action, a path or an address.
    let value: String

    /// The actions that make sense here. The window switcher needs its keys held down.
    static let actions = ShortcutAction.allCases.filter { $0 != .switchWindows && $0 != .radialMenu }

    var action: ShortcutAction? { kind == .action ? ShortcutAction(rawValue: value) : nil }

    /// Only an ordinary website, with https in front if nothing else is there.
    static func web(_ text: String) -> RadialItem? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), full = text.contains("://") ? text : "https://" + text
        guard let address = URLComponents(string: full), ["http", "https"].contains(address.scheme?.lowercased()), let host = address.host, host.contains(".") || host == "localhost" else { return nil }
        return RadialItem(kind: .web, value: full)
    }

    /// What this Navaja does not know, from a newer one, is left out.
    static func read(_ data: Data) -> [RadialItem] {
        struct Maybe: Decodable {
            let item: RadialItem?
            init(from decoder: Decoder) { item = try? RadialItem(from: decoder) }
        }
        let list = ((try? JSONDecoder().decode([Maybe].self, from: data)) ?? []).compactMap(\.item)
        return Array(list.filter { $0.kind != .action || $0.action.map(actions.contains) == true }.prefix(RadialMenu.most))
    }

    static let first = [RadialItem(kind: .app, value: "com.apple.finder"), RadialItem(kind: .action, value: ShortcutAction.pickColor.rawValue),
                        RadialItem(kind: .action, value: ShortcutAction.extractText.rawValue), RadialItem(kind: .app, value: "com.apple.systempreferences"),
                        RadialItem(kind: .action, value: ShortcutAction.mouseJump.rawValue), RadialItem(kind: .action, value: ShortcutAction.nextOutput.rawValue)]
}

/// The shape of the ring. The first item is at the top, and the others follow clockwise.
enum RadialMenu {
    static let most = 8
    static let outer = 150.0, inner = 48.0, middle = 101.0

    /// Degrees from the top, clockwise.
    static func angle(of index: Int, count: Int) -> Double { count > 0 ? 360 / Double(count) * Double(index) : 0 }

    /// From the center, down is positive.
    static func offset(of index: Int, count: Int) -> CGSize {
        let turn = angle(of: index, count: count) * .pi / 180
        return CGSize(width: sin(turn) * middle, height: -cos(turn) * middle)
    }

    /// The item in the direction of a point, however far out it is. Nil in the middle.
    static func item(at x: Double, _ y: Double, count: Int) -> Int? {
        guard count > 0, hypot(x, y) >= inner else { return nil }
        let turn = atan2(x, -y) * 180 / .pi, step = 360 / Double(count)
        return Int(((turn + 360 + step / 2) / step).rounded(.down)) % count
    }

    enum Release: Equatable { case choose(Int), stay, close }

    /// The key or button that opened it was let go. A short press leaves it open for a click.
    static func release(over item: Int?, after seconds: Double) -> Release {
        if let item { return .choose(item) }
        return seconds < 0.35 ? .stay : .close
    }

    /// The center, moved so that the ring fits on the screen.
    static func center(for pointer: CGPoint, in area: CGRect) -> CGPoint {
        func fit(_ value: Double, _ low: Double, _ high: Double) -> Double { high - low < outer * 2 ? (low + high) / 2 : min(max(value, low + outer), high - outer) }
        return CGPoint(x: fit(pointer.x, area.minX, area.maxX), y: fit(pointer.y, area.minY, area.maxY))
    }
}
