import AppKit
import ScreenCaptureKit

/// Small pictures of windows, taken only when asked and never kept. Needs Screen Recording.
@MainActor
enum WindowPictures {
    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }
    static func ask() { CGRequestScreenCaptureAccess() }

    /// Gives each picture as soon as it is ready. Minimized windows may have none.
    static func take(_ ids: [CGWindowID], size: CGSize, ready: @MainActor @escaping (CGWindowID, CGImage) -> Void) async {
        guard isAllowed, !ids.isEmpty,
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
        for id in ids {
            guard !Task.isCancelled, let window = content.windows.first(where: { $0.windowID == id }), window.frame.width > 1, window.frame.height > 1 else { continue }
            let scale = min(size.width / window.frame.width, size.height / window.frame.height) * 2
            let how = SCStreamConfiguration()
            how.width = max(1, Int(window.frame.width * scale))
            how.height = max(1, Int(window.frame.height * scale))
            how.showsCursor = false
            how.ignoreShadowsSingleWindow = true
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: how),
                  !Task.isCancelled else { continue }
            ready(id, image)
        }
    }
}
