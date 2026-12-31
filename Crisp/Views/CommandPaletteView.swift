import AppKit
import Combine
import SwiftUI

/// Persistent local-only store for Command Palette snippets and floating scratchpad note.
@MainActor
final class CommandPaletteStore: ObservableObject {
    static let shared = CommandPaletteStore()

    private let snippetsKey = "navaja.palette.snippets"
    private let noteKey = "navaja.palette.scratchpad"

    @Published var snippets: [CommandPaletteEngine.Snippet] {
        didSet { saveSnippets() }
    }

    @Published var scratchpad: String {
        didSet { UserDefaults.standard.set(scratchpad, forKey: noteKey) }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: snippetsKey),
           let decoded = try? JSONDecoder().decode([CommandPaletteEngine.Snippet].self, from: data) {
            self.snippets = decoded
        } else {
            self.snippets = []
        }
        self.scratchpad = UserDefaults.standard.string(forKey: noteKey) ?? ""
    }

    func addSnippet(trigger: String, title: String, body: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanBody.isEmpty else { return }
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        snippets.insert(.init(trigger: cleanTrigger, title: cleanTitle, body: cleanBody), at: 0)
    }

    func removeSnippet(id: UUID) {
        snippets.removeAll { $0.id == id }
    }

    private func saveSnippets() {
        if let data = try? JSONEncoder().encode(snippets) {
            UserDefaults.standard.set(data, forKey: snippetsKey)
        }
    }
}

/// Offline Command Palette sheet (Raycast-style core, zero AI/cloud).
struct CommandPaletteView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case search = "Command"
        case snippets = "Snippets"
        case note = "Scratchpad"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = CommandPaletteStore.shared
    var onSelectTool: ((String) -> Void)?

    @State private var mode: Mode = .search
    @State private var query: String = ""
    @State private var feedback: String?
    @State private var newTrigger: String = ""
    @State private var newTitle: String = ""
    @State private var newBody: String = ""

    private var results: [CommandPaletteEngine.SearchResult] {
        CommandPaletteEngine.search(query: query, snippets: store.snippets)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Command Palette")
                    .font(.headline)
                Spacer()
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item == .search ? "Command" : item == .snippets ? "Snippets" : "Scratchpad").tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }

            switch mode {
            case .search:
                searchContent
            case .snippets:
                snippetsContent
            case .note:
                scratchpadContent
            }

            if let feedback {
                Text(feedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        // Always the same size, so nothing moves while typing.
        .frame(width: 520, height: 460, alignment: .top)
    }

    private var searchContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Type a tool, math, 5 miles in km, saved text or emoji…", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    if let first = results.first {
                        activate(first)
                    }
                }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(results) { result in
                        Button {
                            activate(result)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: result.symbol)
                                    .frame(width: 20)
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(result.title)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(result.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .overlay {
                if results.isEmpty { Text("No results").foregroundStyle(.secondary) }
            }
        }
    }

    private var snippetsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Trigger (;sig)", text: $newTrigger)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField("Title", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
            }
            TextEditor(text: $newBody)
                .font(.system(.body, design: .monospaced))
                .frame(height: 68)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.25))
                )
            HStack {
                Text("Saved only on this Mac.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add Snippet") {
                    store.addSnippet(trigger: newTrigger, title: newTitle, body: newBody)
                    newTrigger = ""
                    newTitle = ""
                    newBody = ""
                    feedback = String(localized: "Snippet saved locally.")
                }
                .controlSize(.small)
                .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty ||
                          newBody.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Divider()

            if store.snippets.isEmpty {
                Text("No snippets yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(store.snippets) { snippet in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snippet.trigger.isEmpty ? snippet.title : "\(snippet.title)  (\(snippet.trigger))")
                                        .font(.caption.weight(.semibold))
                                    Text(snippet.body)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("Copy") { copy(SnippetService.fill(snippet.body).text, label: String(localized: "Copied snippet “\(snippet.title)”.")) }
                                    .controlSize(.mini)
                                Button("Delete") { store.removeSnippet(id: snippet.id) }
                                    .controlSize(.mini)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private var scratchpadContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $store.scratchpad)
                .font(.system(.body, design: .monospaced))
                .frame(maxHeight: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.25))
                )
            HStack {
                Text("Saved only on this Mac.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy All") { copy(store.scratchpad, label: String(localized: "Copied scratchpad.")) }
                    .controlSize(.small)
                    .disabled(store.scratchpad.isEmpty)
                Button("Clear") { store.scratchpad = "" }
                    .controlSize(.small)
                    .disabled(store.scratchpad.isEmpty)
            }
        }
    }

    private func activate(_ result: CommandPaletteEngine.SearchResult) {
        switch result.kind {
        case .calculation(let formatted, _):
            copy(formatted, label: String(localized: "Copied \(formatted)."))
        case .snippet(let snippet):
            copy(SnippetService.fill(snippet.body).text, label: String(localized: "Copied snippet “\(snippet.title)”."))
        case .emoji(let entry):
            copy(entry.symbol, label: String(localized: "Copied \(entry.symbol)."))
        case .openURL(let url):
            NSWorkspace.shared.open(url)
            dismiss()
        case .tool(let id):
            dismiss()
            onSelectTool?(id)
        }
    }

    private func copy(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        feedback = label
    }
}
