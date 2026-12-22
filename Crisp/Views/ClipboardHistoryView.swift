import SwiftUI
import UniformTypeIdentifiers

/// What was copied: click to copy it again, pin to keep it.
struct ClipboardHistoryView: View {
    @ObservedObject private var clipboard = ClipboardHistoryService.shared
    @State private var query = ""
    let close: () -> Void

    var body: some View {
        let shown = query.isEmpty ? clipboard.entries : clipboard.entries.filter { $0.matches(query) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Clipboard History").font(.headline)
                Spacer()
                Button("Clear") { clipboard.clear() }
                    .controlSize(.small)
                    .disabled(!clipboard.hasUnpinned)
                    .help("Pinned items stay")
            }
            TextField("Search text and file names", text: $query)
                .textFieldStyle(.roundedBorder)
            if shown.isEmpty {
                Text(clipboard.entries.isEmpty ? "Nothing copied yet." : "No matches.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(shown) { entry in
                            ClipboardRow(entry: entry, close: close)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
            Text("Never saved to disk. Everything, pins included, is gone when Navaja quits.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 360)
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardHistoryCore.Entry
    let close: () -> Void
    @State private var isHovered = false
    private var clipboard: ClipboardHistoryService { .shared }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if clipboard.copy(entry) {
                    close()
                } else {
                    QuickToast.show(String(localized: "File moved or deleted"), symbol: "questionmark.folder")
                }
            } label: {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy again")
            Button { clipboard.togglePin(entry) } label: {
                Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                    .foregroundStyle(entry.isPinned ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entry.isPinned ? "Unpin" : "Pin")
            .accessibilityLabel(entry.isPinned ? "Unpin" : "Pin")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(isHovered ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 8))
        .onHover { isHovered = $0 }
        .contextMenu {
            Button(entry.isPinned ? "Unpin" : "Pin") { clipboard.togglePin(entry) }
            Button("Delete") { clipboard.remove(entry) }
        }
    }

    @ViewBuilder private var content: some View {
        switch entry.content {
        case .text(let text):
            Text(verbatim: text).font(.caption).lineLimit(2)
        case .picture(_, let width, let height):
            HStack(spacing: 8) {
                if let thumbnail = clipboard.thumbnail(for: entry) {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .frame(width: 80, height: 50)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Picture").font(.caption)
                    Text(verbatim: "\(width) × \(height)").font(.caption2).foregroundStyle(.secondary)
                }
            }
        case .files(let files):
            HStack(spacing: 8) {
                Image(nsImage: Self.icon(files[0])).resizable().frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: files[0].lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
                    if files.count > 1 {
                        Text("and \(files.count - 1) more").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// By kind: the file itself is not touched, so macOS never asks about its folder.
    private static func icon(_ file: URL) -> NSImage {
        if file.hasDirectoryPath, file.pathExtension.isEmpty { return NSWorkspace.shared.icon(for: .folder) }
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: file.pathExtension) ?? .data)
    }
}
