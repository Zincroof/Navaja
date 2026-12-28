import AppKit
import SwiftUI

/// Floating Notes: small notes over the other windows. One file on this Mac, and no windows at all while off.
@MainActor
final class FloatingNotesService: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = FloatingNotesService()
    private enum Keys { static let on = "navaja.floatingNotes.enabled", oneDesktop = "navaja.floatingNotes.oneDesktop" }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            if isEnabled != oldValue { update() }
        }
    }
    /// Off: a note is on every desktop.
    @Published var staysOnOneDesktop = UserDefaults.standard.bool(forKey: Keys.oneDesktop) {
        didSet {
            UserDefaults.standard.set(staysOnOneDesktop, forKey: Keys.oneDesktop)
            panels.values.forEach(setSpaces)
        }
    }
    @Published private(set) var notes: [FloatingNote] = []
    @Published private(set) var message: String?

    private let file: URL
    private var panels: [UUID: NotePanel] = [:]
    private var flowShieldAlpha: CGFloat = 1.0
    private var pending: Task<Void, Never>?
    /// The file is there but can't be read. Never write over it.
    private var isUnreadable = false

    init(file: URL = URL.applicationSupportDirectory.appendingPathComponent("Navaja/notes.json")) {
        self.file = file
        super.init()
        load()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: Keys.on) { shared.update() }
    }

    private func update() {
        if isEnabled { notes.filter(\.isOpen).forEach { show($0) } } else {
            save()
            closePanels()
        }
    }

    private func closePanels() {
        panels.values.forEach { $0.delegate = nil; $0.orderOut(nil) }
        panels = [:]
    }

    // MARK: Notes

    func new() {
        guard isEnabled else { return }
        let pointer = NSEvent.mouseLocation, screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let note = FloatingNote(tint: notes.last?.tint ?? .yellow, frame: FloatingNote.place(on: area, others: panels.values.map(\.frame)))
        notes.append(note)
        show(note, isTyping: true)
    }

    /// For the shortcut: hides all, or brings them back.
    func toggleAll() {
        guard isEnabled else { return }
        if panels.values.contains(where: \.isVisible) {
            save()
            panels.values.forEach { $0.orderOut(nil) }
        } else if notes.contains(where: \.isOpen) {
            notes.filter(\.isOpen).forEach { show($0) }
        } else if let last = notes.max(by: { $0.edited < $1.edited }) {
            open(last.id)
        } else {
            new()
        }
    }

    func open(_ id: UUID) {
        guard isEnabled, let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isOpen = true
        show(notes[index], isTyping: true)
        saveSoon()
    }

    /// Off the screen, and still in the list. An empty one goes away.
    func close(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        panels.removeValue(forKey: id)?.orderOut(nil)
        if notes[index].isEmpty { notes.remove(at: index) } else { notes[index].isOpen = false }
        saveSoon()
    }

    func delete(_ id: UUID) {
        panels.removeValue(forKey: id)?.orderOut(nil)
        notes.removeAll { $0.id == id }
        saveSoon()
    }

    func change(_ id: UUID, _ edit: (inout FloatingNote) -> Void) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let before = notes[index].text
        edit(&notes[index])
        if notes[index].text != before { notes[index].edited = Date() }
        panels[id]?.level = notes[index].staysOnTop ? .floating : .normal
        saveSoon()
    }

    // MARK: Windows

    private func show(_ note: FloatingNote, isTyping: Bool = false) {
        let panel = panels[note.id] ?? NotePanel(note.id, service: self)
        if panels[note.id] == nil {
            panels[note.id] = panel
            panel.setFrame(FloatingNote.fit(note.frame, into: NSScreen.screens.map(\.visibleFrame)), display: false)
            panel.level = note.staysOnTop ? .floating : .normal
            setSpaces(panel)
            panel.delegate = self
            panel.alphaValue = flowShieldAlpha
        }
        panel.orderFrontRegardless()
        if isTyping { panel.makeKey() }
    }

    private func setSpaces(_ panel: NotePanel) { panel.collectionBehavior = staysOnOneDesktop ? [.managed] : [.canJoinAllSpaces, .fullScreenAuxiliary] }

    func windowDidMove(_ notification: Notification) { keepFrame(notification) }
    func windowDidResize(_ notification: Notification) { keepFrame(notification) }

    private func keepFrame(_ notification: Notification) {
        guard let panel = notification.object as? NotePanel, let index = notes.firstIndex(where: { $0.id == panel.note }), notes[index].frame != panel.frame else { return }
        notes[index].frame = panel.frame
        saveSoon()
    }

    // MARK: The file

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return isUnreadable = FileManager.default.fileExists(atPath: file.path) }
        if let list = try? JSONDecoder().decode([FloatingNote].self, from: data) { notes = list } else {
            // Kept beside the new one, so nothing is lost.
            let copy = file.deletingPathExtension().appendingPathExtension("damaged.json")
            try? FileManager.default.removeItem(at: copy)
            isUnreadable = (try? FileManager.default.moveItem(at: file, to: copy)) == nil
            message = String(localized: "The notes file was damaged. A copy is in \(copy.path).")
        }
    }

    private func saveSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { save() }
        }
    }

    func save() {
        pending?.cancel()
        pending = nil
        guard !isUnreadable, !notes.isEmpty || FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(notes.filter { !$0.isEmpty }).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            message = String(localized: "Your notes could not be saved: \(error.localizedDescription)")
        }
    }

    func setFlowShieldAlpha(_ alpha: CGFloat) {
        guard alpha != flowShieldAlpha else { return }
        flowShieldAlpha = alpha
        guard !panels.isEmpty else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = alpha < 0.99 ? 0.18 : 0.3
            for panel in panels.values {
                panel.animator().alphaValue = alpha
            }
        }
    }
}

/// A window that takes typing without bringing Navaja forward.
final class NotePanel: NSPanel {
    let note: UUID

    init(_ note: UUID, service: FloatingNotesService) {
        self.note = note
        super.init(contentRect: NSRect(x: 0, y: 0, width: 260, height: 220), styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        minSize = NSSize(width: 160, height: 110)
        contentView = NSHostingView(rootView: FloatingNoteWindow(id: note, service: service).ignoresSafeArea())
    }

    override var canBecomeKey: Bool { true }

    /// Navaja has no menu bar of its own, so the usual keys are answered here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: Selector? = switch (event.charactersIgnoringModifiers?.lowercased(), keys) {
        case ("x", .command): #selector(NSText.cut(_:))
        case ("c", .command): #selector(NSText.copy(_:))
        case ("v", .command): #selector(NSText.paste(_:))
        case ("a", .command): #selector(NSText.selectAll(_:))
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
        if let action { return NSApp.sendAction(action, to: nil, from: self) }
        if keys == .command, event.charactersIgnoringModifiers == "w" {
            FloatingNotesService.shared.close(note)
            return true
        }
        if keys == .command, event.charactersIgnoringModifiers == "n" {
            FloatingNotesService.shared.new()
            return true
        }
        return false
    }
}
