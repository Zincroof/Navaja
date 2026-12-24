import AppKit
import Vision

/// Copies the text in a part of the screen you drag over. Recognition runs on this Mac.
@MainActor
final class TextExtractorService: ObservableObject {
    static let shared = TextExtractorService()
    private init() {}

    @Published private(set) var isBusy = false

    func extract() {
        guard !isBusy else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            QuickToast.show("Allow Screen Recording for Navaja, then try again", symbol: "hand.raised")
            return
        }
        isBusy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { Self.captureAndRead() }.value
            isBusy = false
            guard let result else { return }  // Escape was pressed
            guard !result.isEmpty else {
                QuickToast.show(String(localized: "No text found"), symbol: "text.viewfinder")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result, forType: .string)
            QuickToast.show(String(localized: "Text copied"), symbol: "text.viewfinder")
        }
    }

    nonisolated private static func captureAndRead() -> String? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("navaja-text-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", file.path]
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return read(imageAt: file)
    }

    /// The text in an image or, when it has none, what its QR codes and barcodes say.
    nonisolated static func read(imageAt url: URL) -> String {
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = true
        text.automaticallyDetectsLanguage = true
        let codes = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(url: url).perform([text, codes])
        let lines = (text.results ?? []).compactMap { found in
            found.topCandidates(1).first.map { QuickToolsCore.TextLine(text: $0.string, box: found.boundingBox) }
        }
        if !lines.isEmpty { return QuickToolsCore.readingOrder(lines) }
        return (codes.results ?? []).compactMap(\.payloadStringValue).joined(separator: "\n")
    }
}
