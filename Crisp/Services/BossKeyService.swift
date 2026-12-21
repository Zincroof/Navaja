import AppKit
import CoreAudio
import SwiftUI

/// Instant "Boss Key" overlay: mutes audio/mic and displays a realistic, 100% offline
/// corporate spreadsheet ("Q4_Financial_Forecast_v3.xlsx") across the screen.
/// Press Esc or click Close (×) to dismiss immediately. Zero network, zero files created.
@MainActor
final class BossKeyService: ObservableObject {
    static let shared = BossKeyService()

    @Published private(set) var isActive = false

    private var windows: [NSWindow] = []
    private var keyMonitor: Any?
    private var savedOutputMute: (device: AudioObjectID, wasMuted: Bool)?
    private var savedMicWasMuted: Bool?

    private init() {}

    func toggle() {
        if isActive { dismiss() } else { activate() }
    }

    func activate() {
        guard !isActive else { return }
        isActive = true

        // Silence audio & mic immediately for safety.
        if let output = HAL.defaultOutput {
            let wasMuted = SystemVolume.isMuted(output)
            savedOutputMute = (output, wasMuted)
            if !wasMuted {
                SystemVolume.set(SystemVolume.level(of: output), muted: true, on: output)
            }
        }
        MicMuteService.shared.refresh()
        savedMicWasMuted = MicMuteService.shared.isMuted
        if savedMicWasMuted == false {
            MicMuteService.shared.setMuted(true)
        }

        let mainID = NSScreen.main?.displayID
        for screen in NSScreen.screens {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.backgroundColor = .white
            window.isReleasedWhenClosed = false
            window.isOpaque = true

            let isPrimary = screen.displayID == mainID || NSScreen.screens.count == 1
            if isPrimary {
                window.contentView = NSHostingView(rootView: BossSpreadsheetView { [weak self] in
                    self?.dismiss()
                })
            } else {
                window.contentView = NSHostingView(rootView: BossSecondaryNotesView())
            }
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                Task { @MainActor in self?.dismiss() }
                return nil
            }
            return event
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        guard isActive else { return }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()

        if let saved = savedOutputMute, !saved.wasMuted {
            SystemVolume.set(SystemVolume.level(of: saved.device), muted: false, on: saved.device)
        }
        savedOutputMute = nil

        if savedMicWasMuted == false {
            MicMuteService.shared.setMuted(false)
        }
        savedMicWasMuted = nil

        isActive = false
    }
}

private struct BossSpreadsheetView: View {
    let onDismiss: () -> Void
    @State private var selectedSheet = "Q4 Forecast"
    private let sheets = ["Q4 Forecast", "OpEx Budget", "Headcount", "Variance Notes"]

    private let columns = ["Cost Center", "Oct Actual", "Nov Actual", "Dec Forecast", "Q4 Total", "Budget", "Variance", "Status"]
    private let rows: [[String]] = [
        ["Cloud Infrastructure", "$42,810", "$44,120", "$45,500", "$132,430", "$135,000", "-$2,570", "On Track"],
        ["Enterprise Licensing", "$18,400", "$18,400", "$19,200", "$56,000", "$54,000", "+$2,000", "Review"],
        ["Customer Support", "$29,650", "$30,110", "$31,000", "$90,760", "$92,000", "-$1,240", "On Track"],
        ["Product Engineering", "$148,200", "$149,500", "$151,000", "$448,700", "$450,000", "-$1,300", "On Track"],
        ["Security & Compliance", "$14,900", "$15,200", "$15,800", "$45,900", "$46,000", "-$100", "On Track"],
        ["Regional Operations", "$22,340", "$23,010", "$22,800", "$68,150", "$67,500", "+$650", "Monitor"],
        ["QA & Release Eng.", "$31,400", "$31,850", "$32,100", "$95,350", "$96,000", "-$650", "On Track"],
        ["Travel & Offsites", "$6,820", "$4,190", "$3,500", "$14,510", "$18,000", "-$3,490", "Under"],
        ["Analytics & BI", "$11,250", "$11,400", "$11,900", "$34,550", "$34,000", "+$550", "Monitor"],
        ["Vendor Renewals", "$27,000", "$12,500", "$19,000", "$58,500", "$60,000", "-$1,500", "On Track"],
        ["Total Operating Exp.", "$352,770", "$340,280", "$351,800", "$1,044,850", "$1,052,500", "-$7,650", "Favorable"],
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Top Excel-style green ribbon header
            HStack(spacing: 16) {
                Text("Q4_Financial_Forecast_v3.xlsx — Read-Only")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("AutoSave: On")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
                Button("Esc to Close") {
                    onDismiss()
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.white.opacity(0.18))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(red: 0.13, green: 0.45, blue: 0.27))

            // Ribbon toolbar mock
            HStack(spacing: 20) {
                ForEach(["Home", "Insert", "Page Layout", "Formulas", "Data", "Review", "View"], id: \.self) { tab in
                    Text(tab)
                        .font(.system(size: 12, weight: tab == "Home" ? .semibold : .regular))
                        .foregroundStyle(tab == "Home" ? Color(red: 0.13, green: 0.45, blue: 0.27) : .primary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color(white: 0.96))

            // Formula bar
            HStack(spacing: 8) {
                Text("E14")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .frame(width: 48, alignment: .leading)
                Divider().frame(height: 16)
                Text("fx")
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .italic()
                    .foregroundStyle(.secondary)
                Text("=SUM(B14:D14)")
                    .font(.system(size: 12, design: .monospaced))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.white)
            .overlay(Rectangle().frame(height: 1).foregroundStyle(Color(white: 0.85)), alignment: .bottom)

            // Spreadsheet grid
            ScrollView {
                VStack(spacing: 0) {
                    // Column letter header
                    HStack(spacing: 0) {
                        Text("")
                            .frame(width: 38, height: 24)
                            .background(Color(white: 0.94))
                            .border(Color(white: 0.82), width: 0.5)
                        ForEach(Array(["A", "B", "C", "D", "E", "F", "G", "H"].enumerated()), id: \.offset) { idx, letter in
                            Text(letter)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: idx == 0 ? 220 : .infinity, minHeight: 24)
                                .background(Color(white: 0.94))
                                .border(Color(white: 0.82), width: 0.5)
                        }
                    }

                    // Column title row
                    HStack(spacing: 0) {
                        Text("1")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 38, height: 26)
                            .background(Color(white: 0.94))
                            .border(Color(white: 0.82), width: 0.5)
                        ForEach(Array(columns.enumerated()), id: \.offset) { idx, title in
                            Text(title)
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: idx == 0 ? 220 : .infinity, minHeight: 26, alignment: idx == 0 ? .leading : .trailing)
                                .padding(.horizontal, 8)
                                .background(Color(red: 0.92, green: 0.96, blue: 0.93))
                                .border(Color(white: 0.82), width: 0.5)
                        }
                    }

                    // Data rows
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                        let isTotal = rowIdx == rows.count - 1
                        HStack(spacing: 0) {
                            Text("\(rowIdx + 2)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .frame(width: 38, height: 28)
                                .background(Color(white: 0.94))
                                .border(Color(white: 0.82), width: 0.5)
                            ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                                Text(cell)
                                    .font(.system(size: 12, weight: isTotal ? .bold : .regular))
                                    .foregroundStyle(colIdx == 6 && cell.hasPrefix("-") ? Color(red: 0.12, green: 0.48, blue: 0.25) : .primary)
                                    .frame(maxWidth: colIdx == 0 ? 220 : .infinity, minHeight: 28, alignment: colIdx == 0 ? .leading : .trailing)
                                    .padding(.horizontal, 8)
                                    .background(isTotal ? Color(white: 0.95) : Color.white)
                                    .border(Color(white: 0.86), width: 0.5)
                            }
                        }
                    }
                }
            }
            .background(Color.white)

            Spacer(minLength: 0)

            // Bottom sheet tabs
            HStack(spacing: 2) {
                ForEach(sheets, id: \.self) { sheet in
                    Button(sheet) {
                        selectedSheet = sheet
                    }
                    .font(.system(size: 11, weight: selectedSheet == sheet ? .semibold : .regular))
                    .foregroundStyle(selectedSheet == sheet ? Color(red: 0.13, green: 0.45, blue: 0.27) : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(selectedSheet == sheet ? Color.white : Color(white: 0.93))
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("Ready  |  Sum: $1,044,850  |  100%")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 12)
            }
            .background(Color(white: 0.93))
            .overlay(Rectangle().frame(height: 1).foregroundStyle(Color(white: 0.82)), alignment: .top)
        }
        .foregroundStyle(.black)
    }
}

private struct BossSecondaryNotesView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Q4 Planning — Action Items")
                .font(.system(size: 18, weight: .semibold))
            Text("• Finalize infrastructure budget variance notes before Friday sync")
            Text("• Confirm renewal terms for enterprise seat tier")
            Text("• Update regional cost-center allocations in workbook v3")
            Text("• Share summary slide deck with Finance leadership")
            Spacer()
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(white: 0.2))
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
    }
}
