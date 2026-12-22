import Foundation

/// The list behind Clipboard History: what stays, what goes and in which order. Kept apart from
/// the clipboard itself so it can be tested.
struct ClipboardHistoryCore {
    enum Content: Equatable, Sendable {
        case text(String)
        /// PNG data and its size in pixels.
        case picture(Data, width: Int, height: Int)
        /// Only where the files are, not what is in them.
        case files([URL])
    }

    struct Entry: Identifiable, Equatable, Sendable {
        let id: UUID
        let content: Content
        var copiedAt: Date
        var isPinned = false

        var pictureBytes: Int { if case .picture(let data, _, _) = content { data.count } else { 0 } }

        func matches(_ query: String) -> Bool {
            switch content {
            case .text(let text): text.localizedCaseInsensitiveContains(query)
            case .picture: String(localized: "Picture").localizedCaseInsensitiveContains(query)
            case .files(let files): files.contains { $0.lastPathComponent.localizedCaseInsensitiveContains(query) }
            }
        }
    }

    static let maxEntries = 50, maxTextBytes = 64 * 1024, maxPictureBytes = 32 << 20

    var maxPicturesBytes = 96 << 20
    /// Newest first.
    private(set) var entries: [Entry] = []

    /// Pinned ones first, each part newest first.
    var ordered: [Entry] { entries.filter(\.isPinned) + entries.filter { !$0.isPinned } }

    /// Something copied again moves to the top and keeps its pin.
    mutating func add(_ content: Content, at date: Date = Date()) {
        if let index = entries.firstIndex(where: { $0.content == content }) {
            var entry = entries.remove(at: index)
            entry.copiedAt = date
            entries.insert(entry, at: 0)
        } else {
            entries.insert(Entry(id: UUID(), content: content, copiedAt: date), at: 0)
        }
        trim()
    }

    mutating func togglePin(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned.toggle()
        trim()
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    mutating func clear(keepingPinned: Bool) { entries.removeAll { !keepingPinned || !$0.isPinned } }

    /// True if something was old enough to go. Pinned ones stay.
    mutating func removeOld(minutes: Int, now: Date = Date()) -> Bool {
        guard minutes > 0 else { return false }
        let count = entries.count, limit = now.addingTimeInterval(-Double(minutes) * 60)
        entries.removeAll { !$0.isPinned && $0.copiedAt <= limit }
        return entries.count != count
    }

    /// Oldest first, never a pinned one. The newest stays even if pinned pictures fill the space.
    private mutating func trim() {
        while entries.count(where: { !$0.isPinned }) > Self.maxEntries, let last = entries.lastIndex(where: { !$0.isPinned }) {
            entries.remove(at: last)
        }
        var bytes = entries.reduce(0) { $0 + $1.pictureBytes }
        while bytes > maxPicturesBytes, let last = entries.lastIndex(where: { !$0.isPinned && $0.pictureBytes > 0 }), last > 0 {
            bytes -= entries.remove(at: last).pictureBytes
        }
    }

    /// What to keep of a copy. Copied files also carry their names as text, and a picture from
    /// a web page its address; a cell or a paragraph also carries a picture of itself.
    enum Kind { case text, picture, files }
    static func kind(hasFiles: Bool, text: String?, hasPicture: Bool) -> Kind? {
        if hasFiles { return .files }
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if hasPicture, text.isEmpty || isAddress(text) { return .picture }
        return text.isEmpty ? nil : .text
    }

    private static func isAddress(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let scheme = URL(string: text)?.scheme?.lowercased() else { return false }
        return ["http", "https", "data", "blob"].contains(scheme)
    }
}
