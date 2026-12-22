import SwiftUI

/// Which of the small tools' windows is open, shared with the command palette.
@MainActor
final class QuickToolsWindow: ObservableObject {
    static let shared = QuickToolsWindow()

    enum Tool: String { case fileUsage = "file-usage", imageConverter = "image-converter", securityCheck = "security-check", hardwareLog = "hardware-log", displayAdvice = "display-advice" }
    @Published var open: Tool?

    func isOpen(_ tool: Tool) -> Binding<Bool> {
        Binding(get: { self.open == tool }, set: { if !$0, self.open == tool { self.open = nil } })
    }
}

/// The small tools' rows in Settings > Tools & Modules.
struct QuickToolRows: View {
    @ObservedObject private var modules = ModuleStore.shared
    @ObservedObject private var window = QuickToolsWindow.shared
    @ObservedObject private var extractor = TextExtractorService.shared
    @ObservedObject private var output = OutputSwitchService.shared
    @ObservedObject private var power = PowerAlertsService.shared
    @ObservedObject private var rings = ClickRingsService.shared
    @ObservedObject private var battery = BatteryEstimateService.shared
    @ObservedObject private var hardware = HardwareLogService.shared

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
                Button("Open…") { window.open = .fileUsage }
            }
            .sheet(isPresented: window.isOpen(.fileUsage)) { FileUsageView() }
        }
        if modules.isEnabled("image-converter") {
            CenteredRow(title: "Image Converter", detail: Text("Resize, convert and remove location details from images")) {
                Button("Open…") { window.open = .imageConverter }
            }
            .sheet(isPresented: window.isOpen(.imageConverter)) { ImageConverterView() }
        }
        WatchToolRows(modules: modules, window: window, rings: rings, battery: battery, hardware: hardware)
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

/// Kept apart from the rows above so the compiler can handle each half.
private struct WatchToolRows: View {
    @ObservedObject var modules: ModuleStore
    @ObservedObject var window: QuickToolsWindow
    @ObservedObject var rings: ClickRingsService
    @ObservedObject var battery: BatteryEstimateService
    @ObservedObject var hardware: HardwareLogService

    var body: some View {
        if modules.isEnabled("click-rings") || rings.isEnabled {
            CenteredToggle(title: "Click Rings", detail: Text("Draws a ring around each click, for demos and recordings"), isOn: $rings.isEnabled)
            ActionShortcutRow(label: "Click Rings Shortcut", action: .toggleClickRings)
        }
        if modules.isEnabled("battery-estimate") {
            CenteredRow(title: "Battery Estimate", detail: estimate) {
                Button(battery.isMeasuring ? "Measuring…" : "Measure") { battery.measure() }.disabled(battery.isMeasuring)
            }
        }
        if modules.isEnabled("security-check") {
            CenteredRow(title: "Security Check", detail: Text("What starts by itself, what can watch your keyboard, and camera use")) {
                Button("Check…") { window.open = .securityCheck }
            }
            .sheet(isPresented: window.isOpen(.securityCheck)) { SecurityCheckView() }
        }
        if modules.isEnabled("display-advice") {
            CenteredRow(title: "Display Advice", detail: Text("Why a display is slower or less sharp than it could be")) {
                Button("Check…") { window.open = .displayAdvice }
            }
            .sheet(isPresented: window.isOpen(.displayAdvice)) { DisplayAdviceView() }
        }
        if modules.isEnabled("hardware-log") || hardware.isEnabled {
            CenteredRow(title: "Hardware Log", detail: Text("Notes display, sleep and charger changes on this Mac only")) {
                HStack {
                    Button("Show…") { window.open = .hardwareLog }
                    Toggle("Hardware Log", isOn: $hardware.isEnabled).labelsHidden()
                }
            }
            .sheet(isPresented: window.isOpen(.hardwareLog)) { HardwareLogView() }
        }
    }

    private var estimate: Text {
        guard let result = battery.estimate else { return Text("Measures for a few seconds what uses the most power") }
        var parts: [String] = []
        if let minutes = result.minutes {
            parts.append(String(localized: "\(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) left at this rate"))
        } else {
            parts.append(String(localized: "Plugged in"))
        }
        if let watts = result.watts { parts.append(String(format: "%.1f W", watts)) }
        let first = parts.joined(separator: ", ")
        guard !result.users.isEmpty else { return Text(verbatim: first) }
        return Text("\(first). Using the most: \(result.users.map(\.name).joined(separator: ", "))")
    }
}

struct SecurityCheckView: View {
    @ObservedObject private var service = SecurityCheckService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Security Check", detail: "Only looks and changes nothing. An item in the list is not a sign of trouble by itself.")
            if let report = service.report {
                List {
                    Section("Right Now") {
                        status("Camera", isOn: report.cameraIsOn)
                        status("Microphone", isOn: report.microphoneIsOn)
                    }
                    Section("Can Watch Your Keyboard") {
                        if report.watchers.isEmpty { Text("Nothing besides Navaja").foregroundStyle(.secondary) }
                        ForEach(report.watchers) { watcher in
                            row(watcher.name, watcher.path, watcher.signature, reveal: watcher.path)
                        }
                    }
                    Section("Starts by Itself") {
                        if report.startups.isEmpty { Text("Nothing found").foregroundStyle(.secondary) }
                        ForEach(report.startups) { startup in
                            row(startup.item.label, startup.item.script ?? startup.item.program ?? startup.file.path, startup.signature, reveal: startup.file.path)
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Text("Keyboard tools and shortcut apps are normal in the second list. Look twice at scripts and unsigned items that you don't recognize.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Check Again") { service.check() }.disabled(service.isChecking)
            }
        }
        .padding(18)
        .frame(width: 600, height: 500)
        .onAppear { service.check() }
    }

    private func status(_ name: LocalizedStringKey, isOn: Bool) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(isOn ? "In use" : "Off").foregroundStyle(isOn ? .orange : .secondary)
        }
    }

    private func row(_ name: String, _ path: String, _ signature: SecurityCheckService.Signature, reveal: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).lineLimit(1).truncationMode(.middle)
                Text(verbatim: path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Group {
                switch signature {
                case .apple: Text("Part of macOS").foregroundStyle(.secondary)
                case .developer(let who): Text(verbatim: who).foregroundStyle(.secondary)
                case .unsigned: Text("Not signed").foregroundStyle(.orange)
                case .missing: Text("Program not found").foregroundStyle(.orange)
                case .script: Text("Runs a script").foregroundStyle(.orange)
                case .empty: Text("Starts nothing").foregroundStyle(.secondary)
                }
            }
            .font(.caption).lineLimit(1).truncationMode(.middle).frame(maxWidth: 170, alignment: .trailing)
            Button("Reveal", systemImage: "magnifyingglass") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: reveal)]) }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

struct HardwareLogView: View {
    @ObservedObject private var service = HardwareLogService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Hardware Log", detail: "Stays on this Mac. Keeps the last 500 changes.")
            List(service.entries) { entry in
                HStack {
                    Text(verbatim: entry.text)
                    Spacer()
                    Text(entry.date, format: .dateTime.month().day().hour().minute().second()).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .overlay {
                if service.entries.isEmpty {
                    Text(service.isEnabled ? "Nothing yet. Changes appear here as they happen." : "Turn on the log to start noting changes.")
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Toggle("Keep a Log", isOn: $service.isEnabled)
                Spacer()
                Button("Copy") { service.copy() }.disabled(service.entries.isEmpty)
                Button("Clear") { service.clear() }.disabled(service.entries.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 560, height: 420)
    }
}

struct DisplayAdviceView: View {
    @ObservedObject private var service = DisplayAdviceService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Display Advice", detail: "Compares what each display does now with what macOS offers for it.")
            List {
                ForEach(service.advice) { item in
                    Section {
                        if item.notes.isEmpty {
                            Label("Running as well as it can at this size", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                        }
                        ForEach(Array(item.notes.enumerated()), id: \.offset) { _, note in row(note, item) }
                        if service.previous[item.id] != nil {
                            HStack {
                                Text("Changed just now").foregroundStyle(.secondary)
                                Spacer()
                                Button("Undo") { service.undo(on: item.display) }
                            }
                        }
                    } header: {
                        Text(verbatim: "\(item.display.name): \(item.mode.width) × \(item.mode.height)" + (item.mode.refresh > 0 ? ", \(hertz(item.mode))" : ""))
                    }
                }
                if service.bluetoothHint {
                    Section("Bluetooth Sound") {
                        Text("A fast USB device is connected while sound plays over Bluetooth. USB 3 can disturb Bluetooth. If the sound stutters, move the hub or drive away from the Mac or use a longer cable.")
                    }
                }
            }
            .disabled(service.isApplying)
            HStack {
                if service.failed { Text("The display did not accept that mode.").font(.caption).foregroundStyle(.orange) }
                Spacer()
                Button("Check Again") { service.check() }.disabled(service.isApplying)
            }
        }
        .padding(18)
        .frame(width: 580, height: 400)
        .onAppear { service.check() }
    }

    private func hertz(_ mode: DisplayAdviceCore.Mode) -> String { RefreshRateFormat.label(mode.refresh) }

    @ViewBuilder private func row(_ note: DisplayAdviceCore.Note, _ item: DisplayAdviceService.Advice) -> some View {
        switch note {
        case .faster(let mode):
            action("It can run at \(hertz(mode)) at this size.", button: "Use \(hertz(mode))", mode, item)
        case .sharper(let mode):
            action("A sharper version of this size is available, with smoother text.", button: "Use HiDPI", mode, item)
        case .fasterAtOtherSize(let mode):
            Text("\(hertz(mode)) is offered at \(mode.width) × \(mode.height), but not at this size. Often the cable, port or adapter cannot carry both.")
        case .scaled(let from, let to):
            Text("The picture is drawn \(from) pixels wide and scaled to \(to), so fine text can look slightly soft. A size that divides evenly looks sharpest.")
        }
    }

    private func action(_ text: LocalizedStringKey, button: LocalizedStringKey, _ mode: DisplayAdviceCore.Mode, _ item: DisplayAdviceService.Advice) -> some View {
        HStack {
            Text(text)
            Spacer()
            Button(button) { service.use(mode, on: item.display) }
        }
    }
}
