import AppKit
@preconcurrency import AVFoundation
import os.log

/// Shows the camera in a small window, to check yourself before a call. The camera is on only
/// while the window can be seen; nothing is recorded, stored or sent.
@MainActor
final class CameraMirrorService: ObservableObject {
    static let shared = CameraMirrorService()

    @Published private(set) var isOpen = false
    private var window: CameraMirrorWindow?
    private var flowShieldAlpha: CGFloat = 1.0
    private var isAsking = false
    private var observer: NSObjectProtocol?

    private enum Keys {
        static let camera = "navaja.cameraMirror.camera"
        static let unflipped = "navaja.cameraMirror.unflipped"
    }

    private init() {}

    /// Like a mirror unless turned off; others see you the other way round.
    var isFlipped: Bool {
        get { !UserDefaults.standard.bool(forKey: Keys.unflipped) }
        set {
            UserDefaults.standard.set(!newValue, forKey: Keys.unflipped)
            window?.setFlipped(newValue)
        }
    }

    func toggle() {
        if let window { return window.close() }
        guard !isAsking else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: open()
        case .notDetermined:
            isAsking = true
            Task {
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                isAsking = false
                if allowed { open() }
            }
        default:
            QuickToast.show(String(localized: "Allow Navaja to use the camera in System Settings"), symbol: "video.slash")
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(url) }
        }
    }

    // MARK: - Cameras

    private static var devices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified).devices
    }

    private static func camera(_ device: AVCaptureDevice) -> CameraMirrorCore.Camera {
        .init(id: device.uniqueID, name: device.localizedName, isBuiltIn: device.deviceType == .builtInWideAngleCamera,
              isPhone: device.isContinuityCamera, isCovered: device.isSuspended)
    }

    private static func current() -> AVCaptureDevice? {
        let devices = devices
        let picked = CameraMirrorCore.pick(devices.map(camera), chosen: UserDefaults.standard.string(forKey: Keys.camera))
        return devices.first { $0.uniqueID == picked?.id }
    }

    private func open() {
        guard window == nil else { return }
        guard let device = Self.current() else {
            QuickToast.show(String(localized: "No camera found"), symbol: "video.slash")
            return
        }
        let new = CameraMirrorWindow(isFlipped: isFlipped) { [weak self] in self?.closed() }
        new.makeMenu = { [weak self] in self?.menu() ?? NSMenu() }
        new.alphaValue = flowShieldAlpha
        window = new
        isOpen = true
        observer = NotificationCenter.default.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.object as? AVCaptureDevice)?.uniqueID
            MainActor.assumeIsolated { self?.disconnected(id) }
        }
        new.show(device)
        new.place()
        new.orderFrontRegardless()
        new.refresh()
    }

    private func closed() {
        window = nil
        isOpen = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    private func disconnected(_ id: String?) {
        guard let window, id == window.cameraID else { return }
        if let next = Self.current(), next.uniqueID != id { window.show(next) } else { window.close() }
    }

    // MARK: - Menu

    private func menu() -> NSMenu {
        let menu = NSMenu()
        let devices = Self.devices.filter { !$0.isSuspended }
        for device in devices where devices.count > 1 {
            let item = ClosureItem(device.localizedName) { [weak self] in
                UserDefaults.standard.set(device.uniqueID, forKey: Keys.camera)
                self?.window?.show(device)
            }
            item.state = device.uniqueID == window?.cameraID ? .on : .off
            menu.addItem(item)
        }
        if devices.count > 1 { menu.addItem(.separator()) }
        let flip = ClosureItem(String(localized: "Flip Like a Mirror")) { [weak self] in self?.isFlipped.toggle() }
        flip.state = isFlipped ? .on : .off
        menu.addItem(flip)
        menu.addItem(ClosureItem(String(localized: "Close")) { [weak self] in self?.window?.close() })
        return menu
    }

    func setFlowShieldAlpha(_ alpha: CGFloat) {
        guard alpha != flowShieldAlpha else { return }
        flowShieldAlpha = alpha
        guard let window else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = alpha < 0.99 ? 0.18 : 0.3
            window.animator().alphaValue = alpha
        }
    }
}

private final class ClosureItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}

/// The camera itself. Starting and stopping it takes a moment, so both happen on its own queue.
private final class CameraFeed: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "crisp.camera")

    /// `done` tells whether the camera could be used.
    func use(_ device: AVCaptureDevice, done: @escaping @MainActor @Sendable (Bool) -> Void) {
        queue.async { [self] in
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            var works = false
            if let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                session.addInput(input)
                session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
                works = true
            }
            session.commitConfiguration()
            let result = works
            Task { @MainActor in done(result) }
        }
    }

    func run(_ on: Bool) {
        queue.async { [self] in
            guard on != session.isRunning else { return }
            if on { session.startRunning() } else { session.stopRunning() }
        }
    }

    /// Lets go of the camera, so its light goes out.
    func end() {
        queue.async { [self] in
            session.stopRunning()
            session.inputs.forEach(session.removeInput)
        }
    }
}

private final class CameraMirrorWindow: NSPanel, NSWindowDelegate {
    private let feed = CameraFeed()
    private let preview: AVCaptureVideoPreviewLayer
    private let onClose: () -> Void
    private var isFlipped: Bool
    private(set) var cameraID: String?
    var makeMenu: () -> NSMenu = { NSMenu() }

    init(isFlipped: Bool, onClose: @escaping () -> Void) {
        self.isFlipped = isFlipped
        self.onClose = onClose
        preview = AVCaptureVideoPreviewLayer(session: feed.session)
        super.init(contentRect: CGRect(x: 0, y: 0, width: 400, height: 225),
                   styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = String(localized: "Camera Mirror")
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .black
        delegate = self
        preview.videoGravity = .resizeAspectFill
        let view = MirrorView()
        view.layer = preview
        view.wantsLayer = true
        view.setAccessibilityLabel(title)
        view.toolTip = String(localized: "Right-click for options")
        contentView = view
    }

    /// Near the top of the screen with the pointer, where the camera usually is.
    func place() {
        let pointer = NSEvent.mouseLocation
        guard let area = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main)?.visibleFrame else { return }
        setFrameOrigin(CGPoint(x: area.midX - frame.width / 2, y: area.maxY - frame.height - 12))
    }

    func show(_ device: AVCaptureDevice) {
        cameraID = device.uniqueID
        let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let shape = CameraMirrorCore.shape(width: size.width, height: size.height)
        contentAspectRatio = shape
        contentMinSize = CGSize(width: 200, height: 200 * shape.height / shape.width)
        var new = frame
        new.size.height = new.width * shape.height / shape.width
        new.origin.y = frame.maxY - new.height
        setFrame(new, display: true)
        feed.use(device) { [weak self] works in
            guard let self else { return }
            guard works else {
                QuickToast.show(String(localized: "This camera cannot be used right now"), symbol: "video.slash")
                return close()
            }
            setFlipped(isFlipped)
        }
    }

    func setFlipped(_ flipped: Bool) {
        isFlipped = flipped
        guard let connection = preview.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = flipped
    }

    func refresh() { feed.run(isVisible && occlusionState.contains(.visible)) }

    func windowDidChangeOcclusionState(_ notification: Notification) { refresh() }

    func windowWillClose(_ notification: Notification) {
        feed.end()
        onClose()
    }

    override func cancelOperation(_ sender: Any?) { close() }
    override func rightMouseDown(with event: NSEvent) {
        guard let contentView else { return }
        NSMenu.popUpContextMenu(makeMenu(), with: event, for: contentView)
    }
}

private final class MirrorView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}
