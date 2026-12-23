import SwiftUI

struct SnippetsView: View {
    @ObservedObject private var store = CommandPaletteStore.shared
    @State private var chosen: UUID?
    @State private var isDeleting = false

    init(chosen: UUID? = nil) { _chosen = State(initialValue: chosen) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Text Snippets", detail: "Type the short code in any app and it becomes the text.")
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 8) {
                    ScrollView {
                        VStack(spacing: 2) { ForEach(store.snippets) { row($0) } }
                    }
                    HStack {
                        Button { add() } label: { Label("New Snippet", systemImage: "plus") }
                        Spacer()
                    }
                }
                .frame(width: 180)
                Divider()
                if let index = store.snippets.firstIndex(where: { $0.id == chosen }) {
                    editor(index)
                } else {
                    VStack(spacing: 6) {
                        Text(store.snippets.isEmpty ? "No snippets yet" : "Choose a snippet").font(.headline)
                        Text("For example, ;addr for your address.").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Text("Saved only on this Mac. They are also in the Command Palette.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 600, height: 460)
        .onAppear { if chosen == nil { chosen = store.snippets.first?.id } }
        .confirmationDialog("Delete this snippet?", isPresented: $isDeleting) {
            Button("Delete", role: .destructive) { if let chosen { store.removeSnippet(id: chosen) } }
        }
    }

    private func add() {
        let new = CommandPaletteEngine.Snippet(trigger: "", title: String(localized: "New Snippet"), body: "")
        store.snippets.insert(new, at: 0)
        chosen = new.id
    }

    private func row(_ one: CommandPaletteEngine.Snippet) -> some View {
        Button { chosen = one.id } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: one.title).lineLimit(1)
                Text(verbatim: one.trigger.isEmpty ? "–" : one.trigger).font(.caption).foregroundStyle(chosen == one.id ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(chosen == one.id ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(chosen == one.id ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func editor(_ index: Int) -> some View {
        let one = store.snippets[index]
        func text(_ path: WritableKeyPath<CommandPaletteEngine.Snippet, String>) -> Binding<String> {
            Binding(get: { store.snippets.first { $0.id == one.id }?[keyPath: path] ?? "" }, set: { new in
                if let now = store.snippets.firstIndex(where: { $0.id == one.id }) { store.snippets[now][keyPath: path] = new }
            })
        }
        return VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Name")
                    TextField("Name", text: text(\.title)).labelsHidden().textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Short Code")
                    TextField("Short Code", text: Binding(get: { one.trigger }, set: { text(\.trigger).wrappedValue = $0.filter { !$0.isWhitespace } }), prompt: Text(verbatim: ";addr"))
                        .labelsHidden().textFieldStyle(.roundedBorder)
                }
            }
            note(index)
            TextEditor(text: text(\.body))
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator) }
                .accessibilityLabel("Text")
            HStack {
                Menu("Insert") {
                    Button("Date") { text(\.body).wrappedValue += "{date}" }
                    Button("Time") { text(\.body).wrappedValue += "{time}" }
                    Button("Clipboard") { text(\.body).wrappedValue += "{clipboard}" }
                    Button("Cursor Position") { text(\.body).wrappedValue += "{cursor}" }
                }
                .fixedSize()
                Spacer()
                Button("Delete…") { isDeleting = true }
            }
        }
    }

    @ViewBuilder private func note(_ index: Int) -> some View {
        let codes = store.snippets.map(\.trigger), code = codes[index]
        switch SnippetExpander.problem(with: index, codes: codes) {
        case .same: Text("Another snippet has this code too.").font(.caption).foregroundStyle(.orange)
        case .hidden(let other): Text("\(other) comes first, so this one never works.").font(.caption).foregroundStyle(.orange)
        case nil:
            if SnippetExpander.isWord(code) {
                Text("Works after a space or a punctuation mark. Start it with ; to use it right away.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Settings > Keyboard.
struct SnippetsRow: View {
    @ObservedObject private var service = SnippetService.shared
    @ObservedObject private var store = CommandPaletteStore.shared

    var body: some View {
        CenteredToggle(title: "Text Snippets", detail: Text("Type a short code in any app and it becomes your saved text"), isOn: $service.isEnabled)
        if service.isEnabled {
            AccessNote(isNeeded: !AXIsProcessTrusted())
            LabeledContent {
                Button("Edit…") { ToolWindow.shared.open("text-snippets") }
            } label: {
                Text(store.snippets.count == 1 ? "1 Snippet" : "\(store.snippets.count) Snippets")
                Text("Never works in password fields. What you type is not saved.")
            }
            .padding(.leading, 16)
            AppList(title: "Skip These Apps", apps: $service.skippedApps).padding(.leading, 16)
        }
    }
}
