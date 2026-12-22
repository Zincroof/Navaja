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
            CenteredToggle(title: "Limit Volume When Output Changes", detail: Text("Lowers the volume if new speakers or headphones are louder than this"), isOn: $output.limits)
            if output.limits {
                LabeledContent("Highest Volume") {
                    HStack {
                        Slider(value: $output.limit, in: 10...90, step: 5).labelsHidden().frame(width: 140)
                        Text(verbatim: "\(Int(output.limit))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            CenteredToggle(title: "Fade In on a New Output", detail: Text("Sound gets louder over one second"), isOn: $output.fades)
        }
        if modules.isEnabled("power-alerts") || power.isOn {
            CenteredToggle(title: "Low Battery Alerts", detail: Text("Tells you when a wireless keyboard, mouse or trackpad is at 15%"), isOn: $power.watchesBatteries)
            CenteredToggle(title: "Slow Charger Alerts", detail: Text("Tells you when a charger or cable is slower than usual"), isOn: $power.watchesCharger)
        }
        if modules.isEnabled("plain-paste") {
            CenteredRow(title: "Paste as Plain Text", detail: Text("Pastes text without fonts, colors or links")) {
                Button("Remove Formatting") { PlainPasteService.shared.stripClipboard() }
            }
            ActionShortcutRow(label: "Plain Text Shortcut", action: .pastePlainText)
        }
        if modules.isEnabled("text-extractor") {
            CenteredRow(title: "Text Extractor", detail: Text("Drag over anything on screen to copy its text or read a QR code")) {
                Button("Extract") { extractor.extract() }.disabled(extractor.isBusy)
            }
            ActionShortcutRow(label: "Text Extractor Shortcut", action: .extractText)
        }
        if modules.isEnabled("pointer-tools") {
            CenteredRow(title: "Find My Mouse", detail: Text("Shows where the pointer is")) {
                Button("Show") { PointerToolsService.shared.findPointer() }
            }
            ActionShortcutRow(label: "Find My Mouse Shortcut", action: .findPointer)
            ActionShortcutRow(label: "Pointer to Active Window", action: .pointerToWindow)
            ActionShortcutRow(label: "Pointer to Next Display", action: .pointerToNextDisplay)
        }
        if modules.isEnabled("file-usage") {
            CenteredRow(title: "What's Using This?", detail: Text("See which app is using a file, folder or drive")) {
                Button("Open…") { window.open = .fileUsage }
            }
            .sheet(isPresented: window.isOpen(.fileUsage)) { FileUsageView() }
        }
        if modules.isEnabled("image-converter") {
            CenteredRow(title: "Image Converter", detail: Text("Resize or convert images and remove their location")) {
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
            SheetHeader(title: "What's Using This?", detail: "Find the app that is using a file or drive.")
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
                Text(service.status ?? "Quit closes the app normally. It can still ask to save.")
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
            SheetHeader(title: "Image Converter", detail: "Saves new copies. Your originals don't change.")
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
            Text("Small images are not made bigger. Animated images keep only the first frame.")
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
    @ObservedObject private var mirror = CameraMirrorService.shared

    var body: some View {
        if modules.isEnabled("click-rings") || rings.isEnabled {
            CenteredToggle(title: "Click Rings", detail: Text("Draws a ring around each click, for demos and recordings"), isOn: $rings.isEnabled)
            ActionShortcutRow(label: "Click Rings Shortcut", action: .toggleClickRings)
        }
        if modules.isEnabled("camera-mirror") || mirror.isOpen {
            CenteredRow(title: "Camera Mirror", detail: Text("See yourself before a call. The camera is on only while the window is visible.")) {
                Button(mirror.isOpen ? "Close" : "Open") { mirror.toggle() }
            }
            ActionShortcutRow(label: "Camera Mirror Shortcut", action: .toggleCameraMirror)
        }
        if modules.isEnabled("battery-estimate") {
            CenteredRow(title: "Battery Estimate", detail: estimate) {
                Button(battery.isMeasuring ? "Measuring…" : "Measure") { battery.measure() }.disabled(battery.isMeasuring)
            }
        }
        if modules.isEnabled("security-check") {
            CenteredRow(title: "Security Check", detail: Text("See what starts by itself, what can watch your keyboard, and if the camera is on")) {
                Button("Check…") { window.open = .securityCheck }
            }
            .sheet(isPresented: window.isOpen(.securityCheck)) { SecurityCheckView() }
        }
        if modules.isEnabled("display-advice") {
            CenteredRow(title: "Display Advice", detail: Text("Find out why a display is slow or blurry")) {
                Button("Check…") { window.open = .displayAdvice }
            }
            .sheet(isPresented: window.isOpen(.displayAdvice)) { DisplayAdviceView() }
        }
        if modules.isEnabled("hardware-log") || hardware.isEnabled {
            CenteredRow(title: "Hardware Log", detail: Text("Keeps a log of display, sleep and charger changes")) {
                HStack {
                    Button("Show…") { window.open = .hardwareLog }
                    Toggle("Hardware Log", isOn: $hardware.isEnabled).labelsHidden()
                }
            }
            .sheet(isPresented: window.isOpen(.hardwareLog)) { HardwareLogView() }
        }
    }

    private var estimate: Text {
        guard let result = battery.estimate else { return Text("See what uses the most power") }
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
            SheetHeader(title: "Security Check", detail: "This only shows a list. Being on it doesn't mean something is wrong.")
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
                Text("Keyboard and shortcut apps are normal here. Check scripts and unsigned items you don't know.")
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
            SheetHeader(title: "Hardware Log", detail: "Saved only on this Mac. Keeps the last 500 changes.")
            List(service.entries) { entry in
                HStack {
                    Text(verbatim: entry.text)
                    Spacer()
                    Text(entry.date, format: .dateTime.month().day().hour().minute().second()).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .overlay {
                if service.entries.isEmpty {
                    Text(service.isEnabled ? "No changes yet." : "Turn on the log to start.")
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
            SheetHeader(title: "Display Advice", detail: "Checks if a display could be faster or sharper.")
            List {
                ForEach(service.advice) { item in
                    Section {
                        if item.notes.isEmpty {
                            Label("Already at its best for this size", systemImage: "checkmark.circle").foregroundStyle(.secondary)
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
                        Text("USB 3 devices can disturb Bluetooth sound. If it stutters, move the hub or drive away from the Mac.")
                    }
                }
            }
            .disabled(service.isApplying)
            HStack {
                if service.failed { Text("The display can't do that.").font(.caption).foregroundStyle(.orange) }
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
            action("A sharper version of this size is available.", button: "Use HiDPI", mode, item)
        case .fasterAtOtherSize(let mode):
            Text("\(hertz(mode)) works at \(mode.width) × \(mode.height), but not at this size. The cable, port or adapter is often the limit.")
        case .scaled(let from, let to):
            Text("Text may look a bit soft at this size. The picture is made \(from) pixels wide and resized to \(to).")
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
