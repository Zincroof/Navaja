import AppKit

/// Instant privacy tint overlay across all connected displays for cafés, flights, and trains.
/// Click-through (`ignoresMouseEvents = true`), works on every display (including HDMI without DDC),
/// and destroys its windows immediately when turned off (zero cost, zero permissions).
@MainActor
final class PrivacyDimService: ObservableObject {
    static let shared = PrivacyDimService()

    private static let strengthKey = "navaja.privacyDim.strength"

    @Published var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            update()
        }
    }

    /// 0.35...0.85 opacity of the black privacy veil.
    @Published var strength: Double = {
        let saved = UserDefaults.standard.object(forKey: strengthKey) as? Double ?? 0.65
        return min(max(saved, 0.35), 0.85)
    }() {
        didSet {
            let clamped = min(max(strength, 0.35), 0.85)
            if strength != clamped { strength = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Self.strengthKey)
            if isEnabled { applyOverlays() }
        }
    }

    private var overlays: [CGDirectDisplayID: NSWindow] = [:]
    private var screenToken: NSObjectProtocol?

    private init() {}

    func toggle() {
        isEnabled.toggle()
    }

    private func update() {
        if isEnabled {
            if screenToken == nil {
                screenToken = NotificationCenter.default.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.applyOverlays()
                    }
                }
            }
            applyOverlays()
        } else {
            if let token = screenToken {
                NotificationCenter.default.removeObserver(token)
                screenToken = nil
            }
            for window in overlays.values {
                window.orderOut(nil)
            }
            overlays.removeAll()
        }
    }

    private func applyOverlays() {
        guard isEnabled else { return }
        var live: Set<CGDirectDisplayID> = []
        for screen in NSScreen.screens {
            let id = screen.displayID
            live.insert(id)
            let window = overlays[id] ?? Self.makeOverlay(frame: screen.frame)
            overlays[id] = window
            if window.frame != screen.frame {
                window.setFrame(screen.frame, display: true)
            }
            window.alphaValue = strength
            window.orderFrontRegardless()
        }
        let staleIDs = overlays.keys.filter { !live.contains($0) }
        for id in staleIDs {
            overlays[id]?.orderOut(nil)
            overlays.removeValue(forKey: id)
        }
    }

    private static func makeOverlay(frame: NSRect) -> NSWindow {
        let window = NSWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .black
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        return window
    }
}
