import AppKit
import ScreenCaptureKit

/// Shows a part of the screen in the notch. Takes a small picture now and then, only while that page
/// is open or while you wait for a change. Nothing is saved.
@MainActor
final class NotchWatchService: ObservableObject {
    static let shared = NotchWatchService()

    private enum Source { case window(CGWindowID, CGRect), display(CGDirectDisplayID, CGRect) }

    @Published private(set) var picture: CGImage?
    @Published private(set) var isWatching = false
    @Published private(set) var message: String?
    @Published var alert = AreaWatch.Alert.off {
        didSet {
            guard alert != oldValue else { return }
            watch = AreaWatch(alert)
            look()
        }
    }
    /// The page can be seen.
    var isShown = false { didSet { if isShown != oldValue { look() } } }

    private var source: Source?
    private var filter: SCContentFilter?
    private var watch = AreaWatch(.off)
    private var chooser: RecordingChooser?
    private var work: Task<Void, Never>?

    private init() {}

    func choose() {
        guard chooser == nil else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            message = String(localized: "Allow Screen Recording for Navaja in System Settings, then try again.")
            return
        }
        let chooser = RecordingChooser(.area, hint: String(localized: "Drag over the part to watch. Press Esc to cancel.")) { target in
            let service = NotchWatchService.shared
            service.chooser = nil
            if case .area(let display, let area) = target { service.start(display, area) }
        }
        self.chooser = chooser
        chooser.show()
    }

    func stop() {
        work?.cancel()
        chooser?.close()
        (work, chooser, source, filter, picture, message) = (nil, nil, nil, nil, nil, nil)
        alert = .off
        isWatching = false
    }

    private func start(_ display: CGDirectDisplayID, _ area: CGRect) {
        stop()
        guard let screen = NSScreen.screens.first(where: { $0.recordingID == display }) else { return }
        let onScreen = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height)
        // Inside one window, it follows that window, also when it moves or is covered.
        if let window = RecordingChooser.windows().first(where: { $0.frame.intersects(onScreen) }), window.frame.insetBy(dx: -2, dy: -2).contains(onScreen) {
            source = .window(window.id, CGRect(x: onScreen.minX - window.frame.minX, y: window.frame.maxY - onScreen.maxY, width: area.width, height: area.height))
        } else {
            source = .display(display, area)
        }
        isWatching = true
        NotchService.shared.page = .watch
        look()
        QuickToast.show(String(localized: "Rest the pointer on the notch to see it"), symbol: "eye")
    }

    /// Twice a second while it can be seen, and every two seconds while waiting for a change.
    private func look() {
        work?.cancel()
        guard source != nil, isShown || alert != .off else { return }
        work = Task {
            var failures = 0
            while !Task.isCancelled {
                do {
                    let picture = try await take()
                    guard !Task.isCancelled else { return }
                    failures = 0
                    if isShown { self.picture = picture }
                    if alert != .off, watch.look(Self.cells(picture), at: Date()) {
                        tell()
                        if !isShown { return }
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    failures += 1
                    filter = nil
                    if failures >= 5 {
                        let waited = alert != .off
                        stop()
                        message = String(localized: "Navaja can't see that part any more. Its window may be closed.")
                        if waited { QuickToast.show(String(localized: "The part you were watching is gone"), symbol: "eye.slash", seconds: 5) }
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(isShown ? 500 : 2000))
            }
        }
    }

    private func tell() {
        let text = alert == .changes ? String(localized: "The part you are watching has changed") : String(localized: "The part you are watching has stopped changing")
        alert = .off
        NSSound(named: "Glass")?.play()
        QuickToast.show(text, symbol: "eye", seconds: 5)
    }

    private func take() async throws -> CGImage {
        guard let source else { throw CancellationError() }
        let area: CGRect
        switch source { case .window(_, let rect), .display(_, let rect): area = rect }
        if filter == nil {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            switch source {
            case .window(let id, _): filter = content.windows.first { $0.windowID == id }.map(SCContentFilter.init(desktopIndependentWindow:))
            case .display(let id, _): filter = content.displays.first { $0.displayID == id }.map { SCContentFilter(display: $0, excludingWindows: []) }
            }
        }
        guard let filter else { throw RecordingWriter.Problem.nothing }
        let setup = SCStreamConfiguration(), scale = min(2, 900 / max(area.width, 1), 600 / max(area.height, 1))
        setup.sourceRect = area
        setup.width = max(2, Int(area.width * scale))
        setup.height = max(2, Int(area.height * scale))
        setup.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: setup)
    }

    static func cells(_ picture: CGImage) -> [UInt8] {
        let side = AreaWatch.side
        var cells = [UInt8](repeating: 0, count: side * side)
        cells.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return cells
    }
}
