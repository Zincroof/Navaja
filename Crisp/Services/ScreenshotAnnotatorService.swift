import AppKit
import Foundation
import UniformTypeIdentifiers

/// On-demand Shottr-style screenshot capture & annotator service.
/// Zero background polling, zero stored history, temp capture deleted immediately after load.
@MainActor
final class ScreenshotAnnotatorService: ObservableObject {
    static let shared = ScreenshotAnnotatorService()

    @Published private(set) var sourceImage: NSImage?
    @Published private(set) var sourceCGImage: CGImage?
    @Published var annotations: [ScreenshotAnnotatorCore.Annotation] = []
    @Published var selectedTool: ScreenshotAnnotatorCore.Tool = .arrow
    @Published var selectedColor: ScreenshotAnnotatorCore.RGBAColor = .red
    @Published var lineWidth: Double = 3.5
    @Published private(set) var isCapturing = false
    @Published private(set) var statusMessage: String?

    private static let backdropKey = "navaja.screenshotBackdrop"
    @Published var backdrop: Backdrop { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(backdrop), forKey: Self.backdropKey) } }

    private init() {
        backdrop = UserDefaults.standard.data(forKey: Self.backdropKey).flatMap { try? JSONDecoder().decode(Backdrop.self, from: $0) }?.checked ?? Backdrop()
    }

    /// A scrolling screenshot.
    func use(_ picture: CGImage) { applyLoadedImage(picture, message: String(localized: "Scrolling screenshot taken.")) }

    /// Small enough to draw while you mark it up.
    private static func preview(_ picture: CGImage) -> CGImage {
        let scale = min(1, 1500 / Double(picture.width), 16_000 / Double(picture.height)), width = Int(Double(picture.width) * scale), height = Int(Double(picture.height) * scale)
        guard scale < 1, picture.height > 8000, width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return picture }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? picture
    }

    var hasImage: Bool { sourceCGImage != nil }

    var pixelSizeDescription: String? {
        guard let cg = sourceCGImage else { return nil }
        return "\(cg.width) × \(cg.height) px"
    }

    func captureRegion() {
        capture(arguments: ["-i", "-x"])
    }

    func captureFullScreen() {
        capture(arguments: ["-x"])
    }

    func loadFromClipboard() {
        let pasteboard = NSPasteboard.general
        guard let image = NSImage(pasteboard: pasteboard),
              let cg = Self.cgImage(from: image) else {
            statusMessage = String(localized: "No image found on the clipboard.")
            return
        }
        applyLoadedImage(cg, message: String(localized: "Opened the image from the clipboard."))
    }

    func openImageFile() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Open Image to Annotate")
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url),
              let cg = Self.cgImage(from: image) else {
            statusMessage = String(localized: "Could not open \(url.lastPathComponent).")
            return
        }
        applyLoadedImage(cg, message: String(localized: "Opened \(url.lastPathComponent)."))
    }

    func addAnnotation(_ annotation: ScreenshotAnnotatorCore.Annotation) {
        annotations.append(annotation)
    }

    func undo() {
        guard !annotations.isEmpty else { return }
        annotations.removeLast()
    }

    func clearAnnotations() {
        annotations.removeAll()
    }

    func copyRenderedImage() {
        guard let png = renderedPNGData(),
              let image = NSImage(data: png) else {
            statusMessage = String(localized: "Nothing to copy.")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        statusMessage = String(localized: "Copied.")
    }

    func saveRenderedImage() {
        guard let png = renderedPNGData() else {
            statusMessage = String(localized: "Nothing to save.")
            return
        }
        let panel = NSSavePanel()
        panel.title = String(localized: "Save Annotated Screenshot")
        panel.nameFieldStringValue = ScreenshotAnnotatorCore.exportFilename()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            statusMessage = String(localized: "Saved \(url.lastPathComponent).")
        } catch {
            statusMessage = String(localized: "Save failed: \(error.localizedDescription)")
        }
    }

    func shareRenderedImage() {
        let shareService = ScreenshotShareService.shared
        guard shareService.config.isEnabled else {
            ToolWindow.shared.open("screenshot-share")
            statusMessage = String(localized: "Enable Screenshot Share Links first.")
            return
        }
        guard let png = renderedPNGData() else {
            statusMessage = String(localized: "Nothing to share.")
            return
        }
        let filename = ScreenshotAnnotatorCore.exportFilename()
        statusMessage = String(localized: "Uploading share link…")
        Task { [weak self] in
            let url = await shareService.upload(pngData: png, filename: filename)
            guard let self else { return }
            if let url {
                self.statusMessage = shareService.config.copyLinkAutomatically
                    ? String(localized: "Share link copied: \(url)")
                    : String(localized: "Uploaded: \(url)")
            } else if let msg = shareService.statusMessage {
                self.statusMessage = msg
            }
        }
    }

    private func capture(arguments: [String]) {
        guard !isCapturing else { return }
        isCapturing = true
        statusMessage = String(localized: "Waiting for capture…")
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("navaja-capture-\(UUID().uuidString).png")

        Task.detached(priority: .userInitiated) {
            defer { try? FileManager.default.removeItem(at: tempURL) }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments + [tempURL.path]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                await MainActor.run {
                    self.isCapturing = false
                    self.statusMessage = String(localized: "Could not take a screenshot.")
                }
                return
            }

            guard process.terminationStatus == 0,
                  let data = try? Data(contentsOf: tempURL),
                  let image = NSImage(data: data),
                  let cg = Self.cgImage(from: image) else {
                await MainActor.run {
                    self.isCapturing = false
                    self.statusMessage = String(localized: "Capture cancelled.")
                }
                return
            }

            await MainActor.run {
                self.isCapturing = false
                self.applyLoadedImage(cg, message: String(localized: "Screenshot: \(String(cg.width)) × \(String(cg.height)) pixels."))
            }
        }
    }

    private func applyLoadedImage(_ cg: CGImage, message: String) {
        sourceCGImage = cg
        sourceImage = NSImage(cgImage: Self.preview(cg), size: NSSize(width: cg.width, height: cg.height))
        annotations.removeAll()
        statusMessage = message
    }

    private func renderedPNGData() -> Data? {
        guard let cg = sourceCGImage,
              let marked = ScreenshotAnnotatorCore.render(image: cg, annotations: annotations), let rendered = backdrop.draw(marked) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: rendered)
        return rep.representation(using: .png, properties: [:])
    }

    nonisolated private static func cgImage(from image: NSImage) -> CGImage? {
        var proposed = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
    }
}
