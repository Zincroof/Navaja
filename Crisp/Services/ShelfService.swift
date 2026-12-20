import AppKit
import QuickLookThumbnailing

/// Files set aside at the notch. They stay where they are; the shelf only remembers them.
@MainActor
final class ShelfService: ObservableObject {
    static let shared = ShelfService()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let url: URL
    }

    static let most = 30
    private static let key = "crisp.notch.shelf"

    @Published private(set) var items: [Item] = []
    @Published private(set) var pictures: [URL: NSImage] = [:]
    private var isLoaded = false

    private init() {}

    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        items = (UserDefaults.standard.array(forKey: Self.key) as? [Data] ?? []).compactMap { data in
            var isStale = false
            return (try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale)).map(Item.init)
        }
        items.forEach { picture($0.url) }
    }

    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        load()
        let new = urls.filter { url in url.isFileURL && !items.contains { $0.url == url } }
        guard !new.isEmpty else { return !urls.isEmpty }
        items = Array((items + new.map(Item.init)).suffix(Self.most))
        new.forEach(picture)
        save()
        return true
    }

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        pictures[item.url] = nil
        save()
    }

    func clear() {
        (items, pictures) = ([], [:])
        save()
    }

    func airDrop() {
        let urls = items.map(\.url).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            NSSound.beep()
            return
        }
        service.perform(withItems: urls)
    }

    private func save() {
        UserDefaults.standard.set(items.compactMap { try? $0.url.bookmarkData() }, forKey: Self.key)
    }

    private func picture(_ url: URL) {
        pictures[url] = NSWorkspace.shared.icon(forFile: url.path)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 44, height: 44), scale: 2, representationTypes: .thumbnail)
        Task { [weak self] in
            guard let image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage,
                  let self, self.items.contains(where: { $0.url == url }) else { return }
            self.pictures[url] = image
        }
    }
}
