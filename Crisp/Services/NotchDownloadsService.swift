import AppKit

/// Downloads that browsers and other apps report to macOS, as the Dock shows them.
/// macOS tells when one starts, so nothing here watches the folder.
@MainActor
final class NotchDownloadsService: ObservableObject {
    static let shared = NotchDownloadsService()

    struct Download: Identifiable {
        let id = UUID()
        let progress: Progress
        let url: URL
        var name: String { DownloadName.final(url).lastPathComponent }
    }

    @Published private(set) var active: [Download] = []
    /// Finished since Navaja opened, newest first.
    @Published private(set) var done: [URL] = []

    private var subscriber: Any?

    private init() {}

    func run(_ on: Bool) {
        guard on != (subscriber != nil) else { return }
        guard on else {
            subscriber.map(Progress.removeSubscriber)
            (subscriber, active, done) = (nil, [], [])
            return
        }
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        // Both blocks are called on the main thread.
        subscriber = Progress.addSubscriber(forFileURL: folder) { progress in
            let id = MainActor.assumeIsolated { NotchDownloadsService.shared.began(progress) }
            return { MainActor.assumeIsolated { NotchDownloadsService.shared.ended(id) } }
        }
    }

    /// All of them together, from 0 to 1. nil while no size is known.
    var fraction: Double? {
        let known = active.map(\.progress).filter { !$0.isIndeterminate }.map(\.fractionCompleted)
        return known.isEmpty ? nil : min(max(known.reduce(0, +) / Double(known.count), 0), 1)
    }

    private func began(_ progress: Progress) -> UUID? {
        // Not for what Finder copies into the folder.
        // From another app only this list is filled in at first, not the properties of the same name.
        let kind = (progress.userInfo[.fileOperationKindKey] as? String).map(Progress.FileOperationKind.init(rawValue:))
            ?? progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind
        guard let url = progress.userInfo[.fileURLKey] as? URL, url.isFileURL, [nil, .downloading, .receiving].contains(kind) else { return nil }
        let new = Download(progress: progress, url: url)
        active.append(new)
        return new.id
    }

    private func ended(_ id: UUID?) {
        guard let index = active.firstIndex(where: { $0.id == id }) else { return }
        let old = active.remove(at: index)
        guard !old.progress.isCancelled else { return }
        Task {
            // The browser gives the file its name now.
            try? await Task.sleep(for: .seconds(1))
            let file = DownloadName.final(old.url)
            guard subscriber != nil, FileManager.default.fileExists(atPath: file.path) else { return }
            done = [file] + done.filter { $0 != file }.prefix(4)
        }
    }
}
