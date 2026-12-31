import AppKit
import SwiftUI

/// Settings and recent link history for Screenshot Share Links.
struct ScreenshotShareView: View {
    @ObservedObject private var service = ScreenshotShareService.shared
    @State private var tokenInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(
                title: "Screenshot Share Links",
                detail: "Uploads only when you press Share Link in the screenshot editor. Nothing is uploaded automatically."
            )

            Form {
                Section("Upload Target") {
                    Toggle("Enable Share Link button", isOn: $service.config.isEnabled)
                    Picker("Service", selection: $service.config.provider) {
                        ForEach(ScreenshotShareProvider.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Link Expiry", selection: $service.config.expiry) {
                        ForEach(ScreenshotShareExpiry.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Copy link to clipboard automatically", isOn: $service.config.copyLinkAutomatically)
                }

                if service.config.provider == .customHTTPS {
                    Section("Custom HTTPS Endpoint (Your Own Storage / Worker)") {
                        TextField("Upload address", text: $service.config.customEndpointURL, prompt: Text(verbatim: "https://uploads.example.com/upload"))
                        if !service.config.customEndpointURL.isEmpty, ScreenshotShareCore.validateEndpointURL(service.config.customEndpointURL) == nil {
                            Text("The address has to start with https://").font(.caption).foregroundStyle(.orange)
                        }
                        TextField("Multipart file field (default: file)", text: $service.config.customFormField)
                        TextField("JSON URL key path (default: url)", text: $service.config.customResponseKeyPath)
                        HStack {
                            SecureField(service.hasBearerToken ? "Bearer token saved in Keychain" : "Optional Bearer token", text: $tokenInput)
                            Button("Save") {
                                service.saveBearerToken(tokenInput)
                                tokenInput = ""
                            }
                            if service.hasBearerToken {
                                Button("Clear", role: .destructive) {
                                    service.saveBearerToken("")
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("Recent Shared Links (\(service.history.count))")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !service.history.isEmpty {
                    Button("Clear History") { service.clearHistory() }
                        .controlSize(.small)
                }
            }

            if service.history.isEmpty {
                Text("No screenshots shared yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(service.history) { item in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: item.url)
                                        .font(.caption.monospaced())
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(item.filename)
                                        if item.isExpired() {
                                            Text("Expired").foregroundStyle(.orange)
                                        } else if let exp = item.expiresAt {
                                            Text("Expires \(exp, style: .relative)")
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Copy") {
                                    let pb = NSPasteboard.general
                                    pb.clearContents()
                                    pb.setString(item.url, forType: .string)
                                }
                                .controlSize(.small)
                                Button {
                                    // Older history may hold a plain http link.
                                    if ScreenshotShareCore.isValidShareURL(item.url), let url = URL(string: item.url) { NSWorkspace.shared.open(url) }
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                }
                                .accessibilityLabel("Open")
                                .buttonStyle(.borderless)
                                Button {
                                    service.removeRecord(item.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("Remove")
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxHeight: 150)
            }

            if let msg = service.statusMessage {
                Text(verbatim: msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 540, height: 560)
        .onAppear { service.loadTokenState() }
    }
}
