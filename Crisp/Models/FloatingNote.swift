import Foundation

struct FloatingNote: Codable, Identifiable, Equatable {
    enum Tint: String, Codable, CaseIterable { case yellow, orange, pink, purple, blue, green, gray }
    enum Size: Double, Codable, CaseIterable { case small = 12, medium = 14, large = 18, huge = 24 }

    var id = UUID()
    var text = ""
    var tint = Tint.yellow
    var size = Size.medium
    var frame = CGRect(x: 0, y: 0, width: 260, height: 220)
    /// On the screen, and not only in the list.
    var isOpen = true
    var staysOnTop = true
    var isLocked = false
    var encryptedText: Data?
    var edited = Date()

    init(text: String = "", tint: Tint = .yellow, frame: CGRect) {
        self.text = text
        self.tint = tint
        self.frame = frame
    }

    /// A file from a newer Navaja can have colors or sizes this one does not know.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        text = try values.decode(String.self, forKey: .text)
        tint = (try? values.decode(Tint.self, forKey: .tint)) ?? .yellow
        size = (try? values.decode(Size.self, forKey: .size)) ?? .medium
        frame = (try? values.decode(CGRect.self, forKey: .frame)) ?? CGRect(x: 0, y: 0, width: 260, height: 220)
        isOpen = (try? values.decode(Bool.self, forKey: .isOpen)) ?? true
        staysOnTop = (try? values.decode(Bool.self, forKey: .staysOnTop)) ?? true
        isLocked = (try? values.decode(Bool.self, forKey: .isLocked)) ?? false
        encryptedText = try? values.decodeIfPresent(Data.self, forKey: .encryptedText)
        edited = (try? values.decode(Date.self, forKey: .edited)) ?? .distantPast
    }

    var isEmpty: Bool {
        if isLocked { return (encryptedText?.isEmpty ?? true) && text.allSatisfy(\.isWhitespace) }
        return text.allSatisfy(\.isWhitespace)
    }

    /// The first line with something in it.
    var title: String {
        if isLocked { return "Locked Note" }
        let line = text.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.count > 80 ? line.prefix(80) + "…" : line
    }

    /// Fully on a screen again after a monitor is gone. Screens are without the menu bar and Dock.
    static func fit(_ frame: CGRect, into screens: [CGRect]) -> CGRect {
        guard let first = screens.first else { return frame }
        func shared(_ screen: CGRect) -> CGFloat { let part = screen.intersection(frame); return part.isNull ? 0 : part.width * part.height }
        let best = screens.max { shared($0) < shared($1) } ?? first, screen = shared(best) > 0 ? best : first
        // Half off the edge on purpose stays so, if enough is left to grab.
        if shared(screen) >= frame.width * frame.height * 0.4 { return frame }
        let size = CGSize(width: min(frame.width, screen.width), height: min(frame.height, screen.height))
        return CGRect(x: min(max(frame.minX, screen.minX), screen.maxX - size.width), y: min(max(frame.minY, screen.minY), screen.maxY - size.height),
                      width: size.width, height: size.height)
    }

    /// A free place for a new one: top right, and a step down and left for each one already there.
    static func place(on screen: CGRect, others: [CGRect], size: CGSize = CGSize(width: 260, height: 220)) -> CGRect {
        var frame = CGRect(x: screen.maxX - size.width - 24, y: screen.maxY - size.height - 24, width: size.width, height: size.height)
        for _ in 0..<20 where others.contains(where: { abs($0.minX - frame.minX) < 12 && abs($0.maxY - frame.maxY) < 12 }) {
            frame.origin.x -= 28
            frame.origin.y -= 28
        }
        return screen.contains(frame) ? frame : CGRect(origin: CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2), size: size)
    }
}
