import SwiftUI

/// Compact offline bulk file renamer with live before/after preview and collision detection.
struct BulkRenamerView: View {
    @ObservedObject private var service = BulkRenamerService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let rows = service.previewRows
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bulk File Renamer")
                        .font(.title3.weight(.semibold))
                    Text("Find/replace, prefix, suffix, and numbering with live preview.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Button("Select Files…") { service.chooseFiles() }
                if !service.selectedURLs.isEmpty {
                    Button("Clear") { service.clear() }
                }
                Spacer()
                Toggle("Case sensitive", isOn: $service.caseSensitive)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Find").font(.caption).foregroundStyle(.secondary)
                    TextField("Text to find", text: $service.findText).textFieldStyle(.roundedBorder)
                    Text("Replace").font(.caption).foregroundStyle(.secondary)
                    TextField("Replacement", text: $service.replaceText).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Prefix").font(.caption).foregroundStyle(.secondary)
                    TextField("Add before name", text: $service.prefixText).textFieldStyle(.roundedBorder)
                    Text("Suffix").font(.caption).foregroundStyle(.secondary)
                    TextField("Add after name", text: $service.suffixText).textFieldStyle(.roundedBorder)
                }
            }

            HStack(spacing: 12) {
                Toggle("Append sequence numbers (_001, _002…)", isOn: $service.addSequenceNumbers)
                    .font(.caption)
                if service.addSequenceNumbers {
                    Stepper("Start: \(service.sequenceStart)", value: $service.sequenceStart, in: 0...9999)
                        .font(.caption.monospacedDigit())
                }
                Spacer()
            }

            if rows.isEmpty {
                ContentUnavailableView(
                    "No files selected",
                    systemImage: "doc.on.doc",
                    description: Text("Select two or more files to preview your batch rename.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(rows) { row in
                    HStack(spacing: 8) {
                        Text(verbatim: row.originalName)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(verbatim: row.newName)
                            .fontWeight(row.originalName != row.newName ? .medium : .regular)
                            .foregroundStyle(row.hasCollision ? .red : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if row.hasCollision {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .help("Name collision — adjust rules before renaming")
                        }
                    }
                    .font(.caption)
                }
                .listStyle(.inset)
            }

            HStack {
                if let status = service.statusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Rename \(rows.filter { $0.originalName != $0.newName }.count) Files") {
                    service.applyRename()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!service.canApply)
            }
        }
        .padding(18)
        .frame(width: 650, height: 500)
    }
}
