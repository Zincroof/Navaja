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

    private init() {}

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
            statusMessage = "No image found on the clipboard."
            return
        }
        applyLoadedImage(cg, message: "Loaded image from clipboard.")
    }

    func openImageFile() {
        let panel = NSOpenPanel()
        panel.title = "Open Image to Annotate"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url),
              let cg = Self.cgImage(from: image) else {
            statusMessage = "Could not load \(url.lastPathComponent)."
            return
        }
        applyLoadedImage(cg, message: "Opened \(url.lastPathComponent).")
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
            statusMessage = "Nothing to copy."
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        statusMessage = "Copied annotated screenshot to clipboard."
    }

    func saveRenderedImage() {
        guard let png = renderedPNGData() else {
            statusMessage = "Nothing to save."
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save Annotated Screenshot"
        panel.nameFieldStringValue = ScreenshotAnnotatorCore.exportFilename()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            statusMessage = "Saved \(url.lastPathComponent)."
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private func capture(arguments: [String]) {
        guard !isCapturing else { return }
        isCapturing = true
        statusMessage = "Waiting for capture…"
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
                    self.statusMessage = "Could not start screencapture."
                }
                return
            }

            guard process.terminationStatus == 0,
                  let data = try? Data(contentsOf: tempURL),
                  let image = NSImage(data: data),
                  let cg = Self.cgImage(from: image) else {
                await MainActor.run {
                    self.isCapturing = false
                    self.statusMessage = "Capture cancelled."
                }
                return
            }

            await MainActor.run {
                self.isCapturing = false
                self.applyLoadedImage(cg, message: "Captured \(cg.width) × \(cg.height) px.")
            }
        }
    }

    private func applyLoadedImage(_ cg: CGImage, message: String) {
        sourceCGImage = cg
        sourceImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        annotations.removeAll()
        statusMessage = message
    }

    private func renderedPNGData() -> Data? {
        guard let cg = sourceCGImage,
              let rendered = ScreenshotAnnotatorCore.render(image: cg, annotations: annotations) else {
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
