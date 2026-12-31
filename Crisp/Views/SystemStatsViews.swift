import SwiftUI

/// The latest readings and a short history, filled only while a view that shows them is open.
@MainActor
final class SystemStatsModel: ObservableObject {
    @Published private(set) var sample: SystemSample?
    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var ports: [PortInfo] = []
    /// The charger and cable details are open.
    @Published var showsPorts = false {
        didSet { if showsPorts { Task { await readPorts() } } }
    }
    @Published private(set) var gpu: [Double] = []
    @Published private(set) var memory: [Double] = []
    @Published private(set) var network: [Double] = []

    func run() async {
        _ = await SystemSampler.shared.sample()  // rates need two readings
        try? await Task.sleep(nanoseconds: 400_000_000)
        while !Task.isCancelled {
            let now = await SystemSampler.shared.sample()
            battery = await Task.detached { PowerReader.battery() }.value
            sample = now
            gpu = (gpu + [now.gpu ?? 0]).suffix(40)
            memory = (memory + [Double(now.memoryUsed) / Double(max(1, now.memoryTotal))]).suffix(40)
            network = (network + [now.bytesIn + now.bytesOut]).suffix(40)
            if showsPorts { await readPorts() }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func readPorts() async {
        ports = await Task.detached { PowerReader.ports() }.value.filter(\.isConnected)
    }

    static func bytes(_ count: some BinaryInteger) -> String { Int64(count).formatted(.byteCount(style: .memory, spellsOutZero: false)) }
    static func fileBytes(_ count: some BinaryInteger) -> String { Int64(count).formatted(.byteCount(style: .file, spellsOutZero: false)) }
    /// Whole gigabytes, for disks.
    static func gigabytes(_ count: Int64) -> String { "\(Int((Double(count) / 1e9).rounded())) GB" }
    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    static func degrees(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

/// The readings as tiles, in the panel and on the System page.
struct SystemTiles: View {
    @ObservedObject var model: SystemStatsModel
    var columns = 2
    /// Kept free while the first readings load, so buttons below do not jump away from the pointer.
    var room: CGFloat = 120

    var body: some View {
        if let sample = model.sample {
            VStack(spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                    StatTile(symbol: "cpu", title: "Processor", tint: .green, badge: sample.temperature.map(SystemStatsModel.degrees),
                             value: SystemStatsModel.percent(sample.cpu),
                             detail: Text("Load \(sample.load.formatted(.number.precision(.fractionLength(1)))) on \(sample.cores.count) cores")) {
                        CoreBars(values: sample.cores)
                    }
                    if let gpu = sample.gpu {
                        StatTile(symbol: "cube.transparent", title: "Graphics", tint: .orange, value: SystemStatsModel.percent(gpu),
                                 detail: gpu > 0.8 ? Text("Busy") : gpu > 0.3 ? Text("Working") : Text("Quiet")) {
                            Sparkline(values: model.gpu, ceiling: 1)
                        }
                    }
                    StatTile(symbol: "memorychip", title: "Memory", tint: .yellow,
                             badge: sample.memoryPressure.map { String(localized: "Pressure \(SystemStatsModel.percent($0))") },
                             value: SystemStatsModel.percent(Double(sample.memoryUsed) / Double(max(1, sample.memoryTotal))),
                             detail: Text("\(SystemStatsModel.bytes(sample.memoryUsed)) of \(SystemStatsModel.bytes(sample.memoryTotal))")) {
                        Sparkline(values: model.memory, ceiling: 1)
                    }
                    let used = 1 - Double(sample.diskFree) / Double(max(1, sample.diskTotal))
                    StatTile(symbol: "internaldrive", title: "Disk", tint: .blue, badge: SystemStatsModel.gigabytes(sample.diskTotal),
                             value: SystemStatsModel.percent(used), detail: Text("\(SystemStatsModel.gigabytes(sample.diskFree)) free")) {
                        Bar(value: used)
                    }
                    StatTile(symbol: "network", title: "Network", tint: .cyan,
                             value: SystemStatsModel.fileBytes(Int64(sample.bytesIn + sample.bytesOut)) + "/s",
                             detail: Text(verbatim: "↓ \(SystemStatsModel.fileBytes(Int64(sample.bytesIn)))  ↑ \(SystemStatsModel.fileBytes(Int64(sample.bytesOut)))")) {
                        Sparkline(values: model.network, ceiling: max(100_000, model.network.max() ?? 0))
                    }
                    if let fastest = sample.fans.max() {
                        StatTile(symbol: "fan", title: sample.fans.count > 1 ? "Fans" : "Fan", tint: .mint,
                                 value: fastest == 0 ? String(localized: "Off") : "\(fastest.formatted()) rpm",
                                 detail: Text("Run by macOS")) {
                            Bar(value: Double(fastest) / 6000)
                        }
                    }
                }
                if let battery = model.battery { BatteryTile(battery: battery, model: model) }
                if !sample.top.isEmpty { ProcessTile(processes: sample.top) }
            }
            .monospacedDigit()
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: room)
        }
    }
}

private struct TileBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct StatTile<Graph: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    let tint: Color
    var badge: String?
    let value: String
    let detail: Text
    @ViewBuilder let graph: Graph

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {  // a narrow tile leaves the badge out
                header(badge)
                header(nil)
            }
            .font(.caption)
            .lineLimit(1)
            Text(verbatim: value).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            graph.foregroundStyle(tint).frame(height: 18).accessibilityHidden(true)
            detail.font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .modifier(TileBackground())
        .accessibilityElement(children: .combine)
    }
}

private extension StatTile {
    func header(_ badge: String?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let badge { Text(verbatim: badge).foregroundStyle(.secondary) }
        }
    }
}

private struct CoreBars: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(values.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1.5)
                        .opacity(values[index] > 0.02 ? 1 : 0.35)
                        .frame(height: max(1.5, geo.size.height * min(1, values[index])))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct Sparkline: View {
    let values: [Double]
    let ceiling: Double

    var body: some View {
        GeometryReader { geo in
            let step = geo.size.width / 39
            let points = values.enumerated().map { index, value in
                CGPoint(x: geo.size.width - CGFloat(values.count - 1 - index) * step,
                        y: 1 + (geo.size.height - 2) * (1 - min(1, value / ceiling)))
            }
            if let first = points.first, let last = points.last, points.count > 1 {
                Path { path in
                    path.move(to: CGPoint(x: first.x, y: geo.size.height))
                    points.forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                }
                .opacity(0.18)
                Path { $0.addLines(points) }.stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

private struct Bar: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.primary.opacity(0.1))
                .overlay(alignment: .leading) { Capsule().frame(width: max(6, geo.size.width * min(1, max(0, value)))) }
                .frame(height: 6)
                .frame(maxHeight: .infinity)
        }
    }
}

/// Label left, value right, as a form has it.
private struct SpreadRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline) {
            configuration.label
            Spacer(minLength: 8)
            configuration.content.foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

private struct BatteryTile: View {
    let battery: BatteryInfo
    @ObservedObject var model: SystemStatsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            overview
            Button { model.showsPorts.toggle() } label: {
                HStack {
                    Text("Charger and Cable")
                    Spacer()
                    if let watts = battery.adapterWatts, battery.isPluggedIn { Text(verbatim: "\(watts) W").foregroundStyle(.secondary) }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(model.showsPorts ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.callout)
            if model.showsPorts {
                // Where no port tells what it charges at, the battery still does.
                if battery.isPluggedIn, !model.ports.contains(where: { $0.inUse != nil }) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let name = battery.adapterName { LabeledContent("Charger") { Text(verbatim: name) } }
                        if let volts = battery.adapterVolts, let amps = battery.adapterAmps {
                            LabeledContent("Charging At") { Text(verbatim: AdvancedPowerTab.volts(volts) + ", " + AdvancedPowerTab.amps(amps)) }
                        }
                    }
                    .font(.callout)
                }
                if model.ports.isEmpty, !battery.isPluggedIn {
                    Text("Nothing is plugged in.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(model.ports) { port in
                    VStack(alignment: .leading, spacing: 6) { PortRows(port: port) }.font(.callout)
                }
            }
        }
        .labeledContentStyle(SpreadRow())
        .modifier(TileBackground())
    }

    private var overview: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: battery.isPluggedIn ? "battery.100percent.bolt" : "battery.75percent")
                        .foregroundStyle(.green).accessibilityHidden(true)
                    Text("Battery").foregroundStyle(.secondary)
                }
                .font(.caption)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "\(battery.percent)%").font(.title2.weight(.semibold))
                    AdvancedPowerTab.state(battery).font(.callout).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Group {
                    if battery.isPluggedIn, let input = battery.inputWatts {
                        Text("\(AdvancedPowerTab.watts(input)) coming in")
                    } else {
                        Text("Using \(AdvancedPowerTab.watts(abs(battery.watts)))")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let health = battery.health {
                VStack(spacing: 2) {
                    Gauge(value: health) { EmptyView() } currentValueLabel: { Text(verbatim: "\(Int((health * 100).rounded()))") }
                        .gaugeStyle(.accessoryCircularCapacity).tint(.green).scaleEffect(0.72).frame(width: 42, height: 42)
                    Text("Health").font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct ProcessTile: View {
    let processes: [SystemSample.Process]

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 5) {
            GridRow {
                Text("Busiest Apps and Processes").gridColumnAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Text("CPU")
                Text("Memory")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(processes) { process in
                GridRow {
                    Text(verbatim: process.name).lineLimit(1).truncationMode(.middle)
                    Text(verbatim: SystemStatsModel.percent(process.cpu)).foregroundStyle(process.cpu > 0.5 ? .orange : .primary)
                    Text(verbatim: SystemStatsModel.bytes(process.memory)).foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
        .modifier(TileBackground())
    }
}

/// Settings > System.
struct AdvancedSystemTab: View {
    @StateObject private var model = SystemStatsModel()
    @ObservedObject private var modules = ModuleStore.shared

    var body: some View {
        VStack(spacing: 0) {
            readings
            let hasSpeedTest = ToolSection.isOn("speed-test", modules)
            if hasSpeedTest || !ToolSection.shown(on: .system, modules).isEmpty {
                Form {
                    if hasSpeedTest {
                        Section("Internet") { SpeedTestRow().foundTool("speed-test") }
                    }
                    ToolSection(page: .system, title: "Alerts", note: "Each alert shows once at the bottom of the screen. It waits until a call, film or game is over.")
                }
                    .formStyle(.grouped)
                    .scrollDisabled(true)  // the window's scroll view scrolls
            }
        }
    }

    private var readings: some View {
        VStack(spacing: 10) {
            SystemTiles(model: model, columns: 3, room: 440)
            Text("Updates every two seconds. 100% means one processor core is fully used.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .task { await model.run() }
    }
}

/// The tiles in the menu bar panel, read only while the section is open.
struct SystemPanelBlock: View {
    @ObservedObject var state: PanelSectionState
    @StateObject private var model = SystemStatsModel()
    let openPower: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            SystemTiles(model: model)
            Button(action: openPower) {
                Label("Charger, Cables and USB…", systemImage: "cable.connector").frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .font(.callout)
            .modifier(TileBackground())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .task(id: state.showSystem) { if state.showSystem { await model.run() } }
    }
}
