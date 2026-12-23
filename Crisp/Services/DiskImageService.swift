import AppKit
import Security
import SwiftUI

/// Install from Disk Images: when you open a .dmg with one app in it, offers to copy the app to Applications,
/// eject the image and move it to the Trash. macOS still checks the app when it first opens.
@MainActor
final class DiskImageService: ObservableObject {
    static let shared = DiskImageService()
    private enum Keys { static let on = "navaja.diskImages.enabled", keeps = "navaja.diskImages.keepsImage" }

    struct Offer: Equatable {
        let disk: URL
        let image: URL
        let app: URL
        let target: URL
        let name: String
        let version: String
        let bundleID: String?
        let maker: DiskImage.Maker
        /// The one in Applications now.
        var oldVersion: String?
        var isOtherMaker = false
        var isOtherApp = false
    }

    enum State: Equatable { case asking, working(String), done, failed(String) }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            update()
        }
    }
    @Published var keepsImage = UserDefaults.standard.bool(forKey: Keys.keeps) {
        didSet { UserDefaults.standard.set(keepsImage, forKey: Keys.keeps) }
    }
    @Published private(set) var offer: Offer?
    @Published private(set) var state = State.asking
    /// Said by macOS after a full look at the app. Nil while it looks.
    @Published private(set) var isAccepted: Bool?

    private var tokens: [NSObjectProtocol] = []
    private var panel: NSPanel?

    private init() {}

    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: Keys.on) { shared.update() }
    }

    private func update() {
        let center = NSWorkspace.shared.notificationCenter
        if isEnabled, tokens.isEmpty {
            tokens = [
                center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
                    guard let disk = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                    MainActor.assumeIsolated { self?.opened(disk) }
                },
                center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
                    let disk = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
                    MainActor.assumeIsolated { if let self, self.state == .asking, self.offer?.disk == disk { self.close() } }
                }
            ]
        } else if !isEnabled {
            tokens.forEach(center.removeObserver)
            tokens = []
            if state == .asking { close() }
        }
    }

    private func opened(_ disk: URL) {
        guard disk.path.hasPrefix("/Volumes/"), (try? disk.resourceValues(forKeys: [.volumeIsBrowsableKey]).volumeIsBrowsable) == true else { return }
        if case .working = state { return }
        Task {
            let found = await Task.detached { Self.look(at: disk, applications: URL(fileURLWithPath: "/Applications")) }.value
            guard let found, DiskImage.isPersonal(found.image.path), isEnabled else { return }
            show(found)
        }
    }

    // MARK: Looking

    nonisolated static func look(at disk: URL, applications: URL) -> Offer? {
        let files = FileManager.default
        guard let info = run("/usr/bin/hdiutil", ["info", "-plist"])?.output, let image = DiskImage.file(ofDisk: disk.path, in: info),
              let name = DiskImage.app(in: (try? files.contentsOfDirectory(atPath: disk.path)) ?? []) else { return nil }
        let app = disk.appendingPathComponent(name), target = applications.appendingPathComponent(name)
        guard (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true, let new = facts(app) else { return nil }
        var offer = Offer(disk: disk, image: URL(fileURLWithPath: image), app: app, target: target, name: (name as NSString).deletingPathExtension,
                          version: new.version, bundleID: new.id, maker: maker(app))
        if files.fileExists(atPath: target.path) {
            let old = facts(target)
            offer.oldVersion = old?.version ?? ""
            offer.isOtherApp = old?.id != new.id
            offer.isOtherMaker = DiskImage.isOtherMaker(new: offer.maker, old: maker(target))
        }
        return offer
    }

    private nonisolated static func facts(_ app: URL) -> (id: String?, version: String)? {
        guard let data = FileManager.default.contents(atPath: app.path + "/Contents/Info.plist"),
              let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return nil }
        return (info["CFBundleIdentifier"] as? String, info["CFBundleShortVersionString"] as? String ?? info["CFBundleVersion"] as? String ?? "")
    }

    nonisolated static func maker(_ app: URL) -> DiskImage.Maker {
        var code: SecStaticCode?, info: CFDictionary?, trusted: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("anchor apple generic" as CFString, [], &trusted) == errSecSuccess,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), trusted) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let facts = info as? [String: Any], let first = (facts[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first,
              let name = SecCertificateCopySubjectSummary(first) as String? else { return .unknown }
        let team = facts[kSecCodeInfoTeamIdentifier as String] as? String
        let short = name.replacingOccurrences(of: "Developer ID Application: ", with: "")
        return .known(name: team.map { short.replacingOccurrences(of: " (\($0))", with: "") } ?? short, team: team)
    }

    /// Asks macOS the same as when an app first opens. Reads the whole app, so it can take some seconds.
    nonisolated static func accepts(_ app: URL) -> Bool { run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path])?.status == 0 }

    @discardableResult
    private nonisolated static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: Data)? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    // MARK: Installing

    enum Problem: Error { case notAllowed, failed(String) }

    /// Copies beside the old one first, so that a failure leaves the old one as it was. The old one goes to the Trash.
    nonisolated static func copy(_ offer: Offer) throws(Problem) {
        let files = FileManager.default, folder = offer.target.deletingLastPathComponent()
        let stage = folder.appendingPathComponent(".navaja-install-\(UUID().uuidString)")
        defer { try? files.removeItem(at: stage) }
        do {
            try files.createDirectory(at: stage, withIntermediateDirectories: false)
            let new = stage.appendingPathComponent(offer.target.lastPathComponent)
            try files.copyItem(at: offer.app, to: new)
            keepQuarantine(from: offer.image, on: new)
            var trashed: NSURL?
            if files.fileExists(atPath: offer.target.path) { try files.trashItem(at: offer.target, resultingItemURL: &trashed) }
            do {
                try files.moveItem(at: new, to: offer.target)
            } catch {
                if let old = trashed as URL? { try? files.moveItem(at: old, to: offer.target) }
                throw error
            }
        } catch {
            let code = (error as NSError).code
            if [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(code) { throw .notAllowed }
            throw .failed(error.localizedDescription)
        }
    }

    /// The mark of a download, which makes macOS check the app when it first opens.
    private nonisolated static func keepQuarantine(from image: URL, on app: URL) {
        let mark = "com.apple.quarantine"
        guard getxattr(app.path, mark, nil, 0, 0, 0) <= 0 else { return }
        let size = getxattr(image.path, mark, nil, 0, 0, 0)
        guard size > 0 else { return }
        var value = [UInt8](repeating: 0, count: size)
        guard getxattr(image.path, mark, &value, size, 0, 0) == size else { return }
        setxattr(app.path, mark, value, size, 0, 0)
    }

    func install() {
        guard let offer, state != .done else { return }
        if case .working = state { return }
        let trashes = !keepsImage
        state = .working(String(localized: "Installing…"))
        Task {
            if let id = offer.bundleID, offer.oldVersion != nil {
                let open = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.bundleURL?.path == offer.target.path }
                if !open.isEmpty {
                    state = .working(String(localized: "Waiting for \(offer.name) to quit…"))
                    open.forEach { $0.terminate() }
                    for _ in 0..<60 where open.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .seconds(0.5)) }
                    guard open.allSatisfy(\.isTerminated) else { return state = .failed(String(localized: "\(offer.name) is still open. Quit it, then try again.")) }
                    state = .working(String(localized: "Installing…"))
                }
            }
            let result = await Task.detached { () -> Result<Void, Problem> in
                do throws(Problem) { return .success(try Self.copy(offer)) } catch { return .failure(error) }
            }.value
            switch result {
            case .success:
                state = .done
                do {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: offer.disk)
                    if trashes { try FileManager.default.trashItem(at: offer.image, resultingItemURL: nil) }
                } catch {
                    QuickToast.show(String(localized: "\(offer.name) is installed, but the disk image is still in use"), symbol: "externaldrive", seconds: 4)
                }
            case .failure(.notAllowed):
                state = .failed(String(localized: "macOS did not allow it. Turn on Navaja in System Settings > Privacy & Security > App Management, or drag the app to Applications yourself."))
            case .failure(.failed(let reason)):
                state = .failed(reason)
            }
        }
    }

    func openApp() {
        if let offer { NSWorkspace.shared.open(offer.target) }
        close()
    }

    // MARK: The window

    private func show(_ new: Offer) {
        close()
        offer = new
        state = .asking
        isAccepted = nil
        let view = NSHostingController(rootView: DiskImageView())
        view.sizingOptions = .preferredContentSize
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: view.view.fittingSize), styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentViewController = view
        window.center()
        window.orderFrontRegardless()
        panel = window
        Task {
            let accepted = await Task.detached { Self.accepts(new.app) }.value
            if offer == new { isAccepted = accepted }
        }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        offer = nil
        state = .asking
    }
}
