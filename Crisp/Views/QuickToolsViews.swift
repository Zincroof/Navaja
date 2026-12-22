import SwiftUI

/// Which of the small tools' windows is open, shared with the command palette.
@MainActor
final class QuickToolsWindow: ObservableObject {
    static let shared = QuickToolsWindow()
    @Published var showsFileUsage = false
    @Published var showsImageConverter = false
}

/// The small tools' rows in Settings > Tools & Modules.
struct QuickToolRows: View {
    @ObservedObject private var modules = ModuleStore.shared
    @ObservedObject private var window = QuickToolsWindow.shared
    @ObservedObject private var extractor = TextExtractorService.shared
    @ObservedObject private var output = OutputSwitchService.shared
    @ObservedObject private var power = PowerAlertsService.shared

    var body: some View {
        if modules.isEnabled("output-switch") || output.isOn {
            CenteredToggle(title: "Limit Volume When Output Changes", detail: Text("Lowers the volume if new speakers or headphones start louder than this"), isOn: $output.limits)
            if output.limits {
                LabeledContent("Highest Volume") {
                    HStack {
                        Slider(value: $output.limit, in: 10...90, step: 5).labelsHidden().frame(width: 140)
                        Text(verbatim: "\(Int(output.limit))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            CenteredToggle(title: "Fade In on a New Output", detail: Text("Sound rises over a second instead of starting at full volume"), isOn: $output.fades)
        }
        if modules.isEnabled("power-alerts") || power.isOn {
            CenteredToggle(title: "Low Battery Alerts", detail: Text("Says once when a wireless keyboard, mouse or trackpad drops to 15%"), isOn: $power.watchesBatteries)
            CenteredToggle(title: "Slow Charger Alerts", detail: Text("Says when a charger or cable gives much less power than you usually get"), isOn: $power.watchesCharger)
        }
        if modules.isEnabled("plain-paste") {
            CenteredRow(title: "Paste as Plain Text", detail: Text("Pastes without fonts, colors or links. The clipboard keeps the original.")) {
                Button("Strip Clipboard") { PlainPasteService.shared.stripClipboard() }
            }
            ActionShortcutRow(label: "Plain Paste Shortcut", action: .pastePlainText)
        }
        if modules.isEnabled("text-extractor") {
            CenteredRow(title: "Text Extractor", detail: Text("Drag over anything on screen to copy its text. Also reads QR codes.")) {
                Button("Extract") { extractor.extract() }.disabled(extractor.isBusy)
            }
            ActionShortcutRow(label: "Text Extractor Shortcut", action: .extractText)
        }
        if modules.isEnabled("pointer-tools") {
            CenteredRow(title: "Find My Mouse", detail: Text("A spotlight shows where the pointer is")) {
                Button("Show") { PointerToolsService.shared.findPointer() }
            }
            ActionShortcutRow(label: "Find My Mouse Shortcut", action: .findPointer)
            ActionShortcutRow(label: "Pointer to Active Window", action: .pointerToWindow)
            ActionShortcutRow(label: "Pointer to Next Display", action: .pointerToNextDisplay)
        }
        if modules.isEnabled("file-usage") {
            CenteredRow(title: "What's Using This?", detail: Text("See which app keeps a file, folder or drive busy")) {
                Button("Open…") { window.showsFileUsage = true }
            }
            .sheet(isPresented: $window.showsFileUsage) { FileUsageView() }
        }
        if modules.isEnabled("image-converter") {
            CenteredRow(title: "Image Converter", detail: Text("Resize, convert and remove location details from images")) {
                Button("Open…") { window.showsImageConverter = true }
            }
            .sheet(isPresented: $window.showsImageConverter) { ImageConverterView() }
        }
    }
}

private struct SheetHeader: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }
}

struct FileUsageView: View {
    @ObservedObject private var service = FileUsageService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "What's Using This?", detail: "Find the app that keeps a file busy or a drive from ejecting.")
            HStack {
                Button("Choose File, Folder or Drive…") { service.choose() }
                if service.isChecking { ProgressView().controlSize(.small) }
                Spacer()
                if let target = service.target, !service.isChecking {
                    Button("Check Again") { service.check(target) }
                }
            }
            if let target = service.target {
                Text(verbatim: target.path).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            List(service.users) { user in
                HStack(spacing: 10) {
                    let app = service.app(for: user)
                    if let icon = app?.icon {
                        Image(nsImage: icon).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                    } else {
                        Image(systemName: "gearshape").frame(width: 24, height: 24).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: app?.localizedName ?? user.command)
                        Text(verbatim: user.paths.first ?? "").font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if user.paths.count > 1 {
                        Text("\(user.paths.count) files").font(.caption).foregroundStyle(.secondary)
                    }
                    if app != nil { Button("Quit") { service.quit(user) } }
                }
            }
            .overlay {
                if service.users.isEmpty, !service.isChecking {
                    Text(service.status ?? "Choose something to check.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(40)
                }
            }
            if !service.users.isEmpty {
                Text(service.status ?? "Quit asks the app to close normally, so it can still offer to save your work.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 560, height: 420)
    }
}

struct ImageConverterView: View {
    @ObservedObject private var service = ImageConverterService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Image Converter", detail: "Saves new copies. Your originals stay as they are.")
            HStack {
                Button("Choose Images…") { service.choose() }
                Text(service.files.isEmpty ? "No images chosen" : "\(service.files.count) chosen").foregroundStyle(.secondary)
            }
            .disabled(service.isWorking)
            Form {
                Picker("Format", selection: $service.options.format) {
                    ForEach(ImageConverterService.Format.allCases) { Text(verbatim: $0.rawValue).tag($0) }
                }
                Picker("Longest Side", selection: $service.options.longestEdge) {
                    Text("Original").tag(Int?.none)
                    ForEach([3840, 2560, 1920, 1280, 800], id: \.self) { Text(verbatim: "\($0) px").tag(Int?.some($0)) }
                }
                if service.options.format != .png {
                    LabeledContent("Quality") {
                        HStack {
                            Slider(value: $service.options.quality, in: 0.3...1).frame(width: 180)
                            Text(service.options.quality, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                    }
                }
                Toggle("Remove Location and Camera Details", isOn: $service.options.removesDetails)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .padding(.horizontal, -18)
            Text("Smaller images are never enlarged. Animated images keep only their first frame.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                if service.isWorking { ProgressView().controlSize(.small) }
                if let status = service.status { Text(status).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if !service.written.isEmpty { Button("Show in Finder") { service.reveal() } }
                Button("Convert…") { service.convert() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(service.files.isEmpty || service.isWorking)
            }
        }
        .padding(18)
        .frame(width: 480)
    }
}
