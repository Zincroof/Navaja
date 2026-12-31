import SwiftUI

extension FloatingNote.Tint {
    var color: Color {
        switch self {
        case .yellow: .yellow
        case .orange: .orange
        case .pink: .pink
        case .purple: .purple
        case .blue: .blue
        case .green: .green
        case .gray: .gray
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .yellow: "Yellow"
        case .orange: "Orange"
        case .pink: "Pink"
        case .purple: "Purple"
        case .blue: "Blue"
        case .green: "Green"
        case .gray: "Gray"
        }
    }
}

/// The note in its window.
struct FloatingNoteWindow: View {
    let id: UUID
    @ObservedObject var service: FloatingNotesService

    var body: some View {
        if let note = service.notes.first(where: { $0.id == id }) {
            FloatingNoteCard(
                note: note,
                isUnlocked: service.isUnlocked(id),
                displayedText: service.displayedText(for: note),
                isUnsaved: service.unsaved.contains(id),
                change: { service.change(id, $0) },
                updateLockedText: { service.updateUnlockedText(id, text: $0) },
                lockNote: { service.lockNote(id) },
                unlockNote: { Task { await service.unlockNote(id) } },
                relockNote: { service.relockNote(id) },
                removeLock: { Task { await service.removeLock(id) } },
                close: { service.close(id) },
                delete: { service.delete(id) },
                new: service.new
            )
        }
    }
}

struct FloatingNoteCard: View {
    let note: FloatingNote
    let isUnlocked: Bool
    let displayedText: String
    let isUnsaved: Bool
    let change: ((inout FloatingNote) -> Void) -> Void
    let updateLockedText: (String) -> Void
    let lockNote: () -> Void
    let unlockNote: () -> Void
    let relockNote: () -> Void
    let removeLock: () -> Void
    let close: () -> Void
    let delete: () -> Void
    let new: () -> Void
    @State private var isDeleting = false
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: close) { Image(systemName: "xmark") }.help("Close. The note stays in your list.").accessibilityLabel("Close")
                Spacer()
                if note.isLocked {
                    Button {
                        if isUnlocked { relockNote() } else { unlockNote() }
                    } label: {
                        Image(systemName: isUnlocked ? "lock.open.fill" : "lock.fill")
                    }
                    .help(isUnlocked ? "Lock Note" : "Unlock Note with Touch ID")
                    .accessibilityLabel(isUnlocked ? "Lock Note" : "Unlock Note")
                }
                Button { change { $0.staysOnTop.toggle() } } label: { Image(systemName: note.staysOnTop ? "pin.fill" : "pin") }
                    .help(note.staysOnTop ? "Stays on top of other windows" : "Goes behind other windows").accessibilityLabel("Stay on Top")
                Button(action: new) { Image(systemName: "plus") }.help("New Note").accessibilityLabel("New Note")
                Menu {
                    Picker("Color", selection: Binding(get: { note.tint }, set: { new in change { $0.tint = new } })) {
                        ForEach(FloatingNote.Tint.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    Picker("Text Size", selection: Binding(get: { note.size }, set: { new in change { $0.size = new } })) {
                        Text("Small").tag(FloatingNote.Size.small)
                        Text("Medium").tag(FloatingNote.Size.medium)
                        Text("Large").tag(FloatingNote.Size.large)
                        Text("Extra Large").tag(FloatingNote.Size.huge)
                    }
                    Divider()
                    if note.isLocked {
                        if isUnlocked {
                            Button("Lock Now", action: relockNote)
                        } else {
                            Button("Unlock with Touch ID", action: unlockNote)
                        }
                        Button("Remove Lock", action: removeLock)
                    } else {
                        Button("Lock with Touch ID", action: lockNote)
                    }
                    Divider()
                    Button("Copy Note") {
                        if note.isLocked {
                            guard isUnlocked else { return }
                            LocalVaultService.shared.copySecret(displayedText, label: "Locked note")
                        } else {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(note.text, forType: .string)
                        }
                    }
                    .disabled(note.isLocked && !isUnlocked)
                    Button("Delete Note…", role: .destructive) { if note.isEmpty { delete() } else { isDeleting = true } }
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            }
            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 12).frame(height: 28)
            .background(note.tint.color.opacity(0.18))

            if note.isLocked && !isUnlocked {
                VStack(spacing: 10) {
                    Image(systemName: "lock.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Locked Note")
                        .font(.subheadline.weight(.medium))
                    Button("Unlock with Touch ID", action: unlockNote)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TextEditor(text: Binding(
                    get: { displayedText },
                    set: { newValue in
                        if note.isLocked {
                            updateLockedText(newValue)
                        } else {
                            change { $0.text = newValue }
                        }
                    }
                ))
                .font(.system(size: note.size.rawValue)).scrollContentBackground(.hidden).focused($isTyping)
                .padding(.horizontal, 8).padding(.vertical, 8)
                if isUnsaved {
                    Text("Not saved: the Keychain can't be read.")
                        .font(.caption).foregroundStyle(.orange).padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
        }
        .background(note.tint.color.opacity(0.22))
        .background(.regularMaterial)
        .onAppear { if !note.isLocked && note.isEmpty { isTyping = true } }
        .alert("Delete this note?", isPresented: $isDeleting) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: { Text("This can't be undone.") }
    }
}

/// All notes, also the closed ones.
struct FloatingNotesView: View {
    @ObservedObject private var service = FloatingNotesService.shared
    @State private var search = ""
    @State private var deleting: FloatingNote?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Floating Notes", detail: "All your notes, open and closed. Saved only on this Mac.")
            HStack {
                TextField("Search", text: $search).textFieldStyle(.roundedBorder)
                Button("New Note") { service.new() }.disabled(!service.isEnabled)
            }
            FloatingNoteRows(notes: shown, isOn: service.isEnabled, open: { service.open($0.id) }, delete: { deleting = $0 })
            if let message = service.message { Text(verbatim: message).foregroundStyle(.orange).textSelection(.enabled) }
        }
        .padding(18)
        .frame(width: 480, height: 460)
        .confirmationDialog("Delete this note?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { note in
            Button("Delete", role: .destructive) { service.delete(note.id) }
        } message: { Text(verbatim: $0.title) }
    }

    private var shown: [FloatingNote] {
        service.notes.filter { !$0.isEmpty && (search.isEmpty || (!$0.isLocked && $0.text.localizedStandardContains(search))) }.sorted { $0.edited > $1.edited }
    }
}

struct FloatingNoteRows: View {
    let notes: [FloatingNote]
    let isOn: Bool
    let open: (FloatingNote) -> Void
    let delete: (FloatingNote) -> Void

    var body: some View {
        if notes.isEmpty {
            Text("No notes").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(notes) { note in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 3).fill(note.tint.color.opacity(0.6)).frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    if note.isLocked {
                                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Text(verbatim: note.title).lineLimit(1)
                                }
                                Text(note.edited, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Button(note.isOpen ? "Show" : "Open") { open(note) }.disabled(!isOn)
                            Button { delete(note) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).accessibilityLabel("Delete")
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        Divider().padding(.leading, 34)
                    }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

/// Settings > Everyday.
struct FloatingNotesRow: View {
    @ObservedObject private var service = FloatingNotesService.shared

    var body: some View {
        CenteredToggle(title: "Floating Notes", detail: Text("Keep small notes on top of your windows. Saved only on this Mac."), isOn: $service.isEnabled)
        if service.isEnabled {
            LabeledContent("Your Notes") {
                HStack {
                    Button("New Note") { service.new() }
                    Button("Show All…") { ToolWindow.shared.open("floating-notes") }
                }
            }
            .padding(.leading, 16)
            Toggle("Show on every desktop", isOn: Binding(get: { !service.staysOnOneDesktop }, set: { service.staysOnOneDesktop = !$0 })).padding(.leading, 16)
            ActionShortcutRow(label: "New Note Shortcut", action: .newNote).padding(.leading, 16)
            ActionShortcutRow(label: "Show or Hide Notes Shortcut", action: .toggleNotes).padding(.leading, 16)
        }
    }
}
