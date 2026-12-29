import AppKit
import OSLog
import SwiftUI

/// Advanced Settings > About: what Navaja is, its version, a debug report for bug reports,
/// update check, and support links.
struct AdvancedAboutTab: View {
    @EnvironmentObject var displayManager: DisplayManager
    @State private var copying = false
    @State private var copied = false
    @State private var updateStatus: String?
    @State private var latestReleaseURL: URL?
    @State private var checkingUpdates = false
    @State private var wasAsked = false
    @State private var showingCrypto = false
    @State private var copiedCoin: String?

    private static let repo = "https://github.com/Zincroof/Navaja"
    private static let websiteURL = URL(string: "https://navaja.ca")!
    private static let supportURL = URL(string: "https://buymeacoffee.com/zincroof")!
    private static let cryptoWallets: [(symbol: String, address: String)] = [
        ("BTC", "bc1q6wtv7efs5j9p5gu693slp5xm5nn43dc44vjq6l"),
        ("ETH", "0x352C5B5d9ac6fd1EAfFc8d795b0A0C7dD50299e6"),
        ("SOL", "6Em2Fxx36s8xn58TrCyakvmar6HzgnNpeAcGY5JC3qpo"),
        ("BNB", "0x352C5B5d9ac6fd1EAfFc8d795b0A0C7dD50299e6"),
        ("TRON", "TW24DFNYZsaWzKMJ8Fzxf119ENz1wXRd6z"),
        ("ARB", "0x352C5B5d9ac6fd1EAfFc8d795b0A0C7dD50299e6"),
        ("DOGE", "DP7YSU4cn9DNQZf7rit3aoDFTQe16L4VDz"),
        ("APTOS", "0x9b634e2f1f4ac53331ae295a9483a4454b66f5cb7f4eef47a68bf6d3653f06b4")
    ]
    private static let latestReleaseAPI = URL(string: "https://api.github.com/repos/Zincroof/Navaja/releases/latest")!

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 84, height: 84)
                .accessibilityHidden(true)

            Text(verbatim: "Navaja")
                .font(.title.bold())
                .padding(.top, 10)

            Text("Version \(AppInfo.version)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text("All-in-one Mac tools for displays, sound, windows, privacy, and more. Only activate what you need—what you don't use doesn't run.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
                .padding(.top, 12)

            HStack(spacing: 10) {
                Button {
                    checkForUpdates()
                } label: {
                    Label(checkingUpdates ? "Checking…" : "Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(checkingUpdates)

                Button {
                    copyDebugInfo()
                } label: {
                    Label(copied ? "Copied" : copying ? "Copying…" : "Copy Debug Info", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .disabled(copying)
                .help("For bug reports: copies app and macOS versions, displays, and the last 30 minutes of logs.")
            }
            .buttonStyle(.bordered)
            .padding(.top, 18)

            if let updateStatus {
                HStack(spacing: 6) {
                    Text(verbatim: updateStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let latestReleaseURL {
                        Link("Download", destination: latestReleaseURL)
                            .handCursor()
                            .font(.caption)
                    }
                }
                .padding(.top, 8)
            }

            HStack(spacing: 10) {
                Button {
                    NSWorkspace.shared.open(Self.supportURL)
                } label: {
                    Label("Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
                }

                Button {
                    showingCrypto.toggle()
                } label: {
                    Label("Crypto", systemImage: "bitcoinsign.circle")
                }
                .popover(isPresented: $showingCrypto) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Support Navaja with Crypto")
                            .font(.headline)
                        ForEach(Self.cryptoWallets, id: \.symbol) { wallet in
                            HStack(spacing: 8) {
                                Text(verbatim: wallet.symbol)
                                    .font(.caption.monospaced().bold())
                                    .frame(width: 46, alignment: .leading)
                                Text(verbatim: wallet.address)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                                Button(copiedCoin == wallet.symbol ? "Copied" : "Copy") {
                                    copyWallet(wallet.symbol, wallet.address)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(14)
                    .frame(width: 380)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 10)

            Text("Navaja works offline by default. The few features that go online ask you first.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 16)
                .onAppear { wasAsked = OnlineNotice.hasAccepted }

            if wasAsked {
                Button("Ask Me Again Before Going Online") {
                    OnlineNotice.askAgain()
                    wasAsked = false
                }
                .controlSize(.small)
                .padding(.top, 6)
            }

            Divider()
                .frame(maxWidth: 360)
                .padding(.top, 20)

            HStack(spacing: 6) {
                Text(verbatim: "© 2026 Zincroof")
                Text(verbatim: "·")
                Link("navaja.ca", destination: Self.websiteURL).handCursor()
                Text(verbatim: "·")
                Link("GitHub", destination: URL(string: Self.repo)!).handCursor()
                Text(verbatim: "·")
                Link("License", destination: URL(string: Self.repo + "/blob/main/LICENSE")!).handCursor()
                Text(verbatim: "·")
                Link("Acknowledgments", destination: URL(string: Self.repo + "/blob/main/ACKNOWLEDGMENTS.md")!).handCursor()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .tint(.secondary)
            .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 30)
        .padding(.vertical, 26)
    }

    private func copyDebugInfo() {
        copying = true
        let displays = displayManager.displays.map(DebugInfo.display)
        Task {
            // Reading the log takes about 2 s (measured), so it runs off the main thread.
            let log = await Task.detached { DebugInfo.recentLog() }.value
            let text = DebugReport.text(crisp: AppInfo.version,
                                        macOS: ProcessInfo.processInfo.operatingSystemVersionString,
                                        mac: DebugInfo.macModel(), displays: displays,
                                        log: log.lines, allRuns: log.allRuns)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copying = false
            copied = true
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    private func copyWallet(_ symbol: String, _ address: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(address, forType: .string)
        copiedCoin = symbol
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedCoin == symbol { copiedCoin = nil }
        }
    }

    /// Runs only when clicked, so Navaja stays offline unless the user asks.
    private func checkForUpdates() {
        guard OnlineNotice.navajaUpdate.accept() else { return }
        wasAsked = OnlineNotice.hasAccepted
        checkingUpdates = true
        updateStatus = nil
        latestReleaseURL = nil
        Task {
            defer { checkingUpdates = false }
            var request = URLRequest(url: Self.latestReleaseAPI, timeoutInterval: 10)
            request.setValue("Navaja/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                updateStatus = String(localized: "Could not check for updates.")
                return
            }
            let latest = ReleaseVersion.number(fromTag: tag)
            if ReleaseVersion.isNewer(tag: tag, than: AppInfo.version) {
                updateStatus = String(localized: "Version \(latest) is available.")
                if let urlString = json["html_url"] as? String, let url = URL(string: urlString), url.scheme == "https" {
                    latestReleaseURL = url
                }
            } else {
                updateStatus = String(localized: "You're up to date (\(AppInfo.version)).")
            }
        }
    }
}

/// Gathers the facts for `DebugReport`.
private enum DebugInfo {
    @MainActor
    static func display(_ display: DisplayInfo) -> DebugReport.Display {
        let mode = display.currentDisplayMode.map {
            "\($0.width) × \($0.height)\($0.isHiDPI ? " HiDPI" : ""), \($0.refreshRateString)"
        }
        return DebugReport.Display(name: display.name, isBuiltin: display.isBuiltin, isMain: display.isMain,
                                   vendor: display.vendorNumber, model: display.modelNumber, mode: mode)
    }

    /// The model identifier and chip, as the bug template asks: "Mac16,1, Apple M4 Pro".
    static func macModel() -> String {
        [sysctl("hw.model"), sysctl("machdep.cpu.brand_string")].compactMap { $0 }.joined(separator: ", ")
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(bytes: buffer.prefix { $0 != 0 }, encoding: .utf8)
    }

    /// Crisp's log lines from the last 30 minutes, the window the bug template's
    /// `log show --last 30m` uses, and the same lines: every run in that window (so a
    /// freeze or crash that ended in a relaunch is in it), info lines from this run only
    /// (macOS never saves info lines). The full store needs an admin user; anyone else
    /// gets this run alone, and `allRuns` says which.
    static func recentLog() -> (lines: [String], allRuns: Bool) {
        let local = try? OSLogStore.local()
        guard let store = local ?? (try? OSLogStore(scope: .currentProcessIdentifier)),
              let entries = try? store.getEntries(
                at: store.position(date: Date().addingTimeInterval(-30 * 60)),
                matching: NSPredicate(format: "subsystem == %@", "com.crisp.app")) else { return ([], false) }
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let lines = entries.compactMap { $0 as? OSLogEntryLog }.map {
            "\(format.string(from: $0.date)) [\($0.processIdentifier)] \($0.category): \($0.composedMessage)"
        }
        return (lines, local != nil)
    }
}

private extension View {
    /// The pointing hand over a link, as the panel's link rows show it.
    func handCursor() -> some View {
        onHover { hovering in
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}
