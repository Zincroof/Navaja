import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Resizes and converts images in batches. Always writes new files and never changes the originals.
@MainActor
final class ImageConverterService: ObservableObject {
    static let shared = ImageConverterService()
    private init() {}

    enum Format: String, CaseIterable, Identifiable, Sendable {
        case jpeg = "JPEG", png = "PNG", heic = "HEIC"
        var id: String { rawValue }
        var type: UTType { switch self { case .jpeg: .jpeg; case .png: .png; case .heic: .heic } }
        var ext: String { switch self { case .jpeg: "jpg"; case .png: "png"; case .heic: "heic" } }
    }

    struct Options: Sendable {
        var format: Format = .jpeg
        var longestEdge: Int?
        var quality = 0.85
        var removesDetails = true
    }

    @Published private(set) var files: [URL] = []
    @Published var options = Options()
    @Published private(set) var isWorking = false
    @Published private(set) var status: String?
    @Published private(set) var written: [URL] = []

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        files = panel.urls
        written = []
        status = nil
    }

    func convert() {
        guard !files.isEmpty, !isWorking else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = String(localized: "Choose where to save the new images.")
        panel.prompt = String(localized: "Save Here")
        panel.directoryURL = files.first?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        isWorking = true
        status = String(localized: "Converting…")
        let files = files, options = options
        Task {
            let done = await Task.detached(priority: .userInitiated) {
                files.compactMap { file in autoreleasepool { Self.convert(file, to: folder, options: options) } }
            }.value
            isWorking = false
            written = done
            let failed = files.count - done.count
            status = (done.count == 1 ? String(localized: "Saved 1 image.") : String(localized: "Saved \(done.count) images."))
                + (failed > 0 ? " " + String(localized: "\(failed) could not be read or saved.") : "")
        }
    }

    func reveal() { NSWorkspace.shared.activateFileViewerSelecting(written) }

    /// Returns the new file, or nil if the image could not be read or written.
    nonisolated static func convert(_ file: URL, to folder: URL, options: Options) -> URL? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = details[kCGImagePropertyPixelWidth] as? Int,
              let height = details[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,  // turns the picture upright
                  kCGImageSourceThumbnailMaxPixelSize: QuickToolsCore.longestEdge(width: width, height: height, limit: options.longestEdge)
              ] as CFDictionary) else { return nil }

        let fm = FileManager.default
        let part = folder.appendingPathComponent(".navaja-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: part) }
        guard let output = CGImageDestinationCreateWithURL(part as CFURL, options.format.type.identifier as CFString, 1, nil) else { return nil }
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: options.quality]
        if !options.removesDetails {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary] {
                properties[key] = details[key]
            }
        }
        CGImageDestinationAddImage(output, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(output) else { return nil }
        let name = QuickToolsCore.freeName(base: file.deletingPathExtension().lastPathComponent, ext: options.format.ext) {
            fm.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
        let target = folder.appendingPathComponent(name)
        return (try? fm.moveItem(at: part, to: target)) == nil ? nil : target
    }
}
