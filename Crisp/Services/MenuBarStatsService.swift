import AppKit
import IOKit.ps

enum MenuBarStat: String, CaseIterable, Codable {
    case processor, graphics, memory, temperature, fan, disk, download, upload, charging, battery

    var needsBattery: Bool { self == .charging || self == .battery }

    /// Short enough for two lines in the menu bar.
    var label: String {
        switch self {
        case .processor: "CPU"
        case .memory: "MEM"
        case .temperature: "TMP"
        case .graphics: "GPU"
        case .fan: "FAN"
        case .disk: "SSD"
        case .download: "↓"
        case .upload: "↑"
        case .charging: "PWR"
        case .battery: "BAT"
        }
    }

    /// The widest usual value, so the icon does not shift as the numbers change.
    var widest: String {
        switch self {
        case .processor, .memory, .graphics, .disk: "100%"
        case .temperature: "100°"
        case .fan: "6000"
        case .download, .upload: "99.9 MB"
        case .battery: "99.9 W"
        case .charging: "140 W"
        }
    }
}

/// Numbers beside the menu bar icon, whichever the user picked. With none picked nothing
/// runs; with only charging watts, nothing runs on battery.
@MainActor
final class MenuBarStatsService: ObservableObject {
    static let shared = MenuBarStatsService()

    @Published private(set) var shown: Set<MenuBarStat> = Set(
        (UserDefaults.standard.stringArray(forKey: "crisp.menuBarStats") ?? []).compactMap(MenuBarStat.init))

    let hasBattery = Registry.first("AppleSmartBattery") != nil

    private weak var item: NSStatusItem?
    private var icon: NSImage?
    private var iconLength: CGFloat = NSStatusItem.variableLength
    private var sampler: SystemSampler?
    private var timer: Timer?
    private var powerSource: CFRunLoopSource?
    private var lastText: [String] = []

    private init() {}

    func start(_ item: NSStatusItem) {
        self.item = item
        icon = item.button?.image
        iconLength = item.length
        update()
    }

    func set(_ stat: MenuBarStat, shown on: Bool) {
        if on { shown.insert(stat) } else { shown.remove(stat) }
        UserDefaults.standard.set(shown.map(\.rawValue), forKey: "crisp.menuBarStats")
        update()
    }

    private var isPluggedIn: Bool {
        IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() as String? == kIOPSACPowerValue
    }

    private func update() {
        if shown.contains(.charging), powerSource == nil {
            powerSource = IOPSNotificationCreateRunLoopSource({ _ in
                MainActor.assumeIsolated { MenuBarStatsService.shared.updateTimer() }
            }, nil)?.takeRetainedValue()
            if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        } else if !shown.contains(.charging), let source = powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = nil
        }
        updateTimer()
    }

    private func updateTimer() {
        let needed = !shown.subtracting([.charging]).isEmpty || (shown.contains(.charging) && isPluggedIn)
        if needed {
            if sampler == nil { sampler = SystemSampler() }
            if timer == nil {
                let timer = Timer(timeInterval: 3, repeats: true) { _ in
                    MainActor.assumeIsolated { MenuBarStatsService.shared.read() }
                }
                timer.tolerance = 1
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
            read()
        } else {
            timer?.invalidate()
            timer = nil
            sampler = nil
            draw([])
        }
    }

    private func read() {
        guard let sampler else { return }
        let shown = shown
        let charging = shown.contains(.charging) && isPluggedIn
        readGeneration &+= 1
        let generation = readGeneration
        Task {
            let sample = await sampler.quick(shown)
            let battery = charging || shown.contains(.battery) ? await Task.detached { PowerReader.battery() }.value : nil
            guard self.timer != nil, self.readGeneration == generation else { return }
            self.draw(MenuBarStat.allCases.filter(shown.contains).compactMap { stat in
                switch stat {
                case .processor: (stat, SystemStatsModel.percent(sample.cpu))
                case .memory: (stat, SystemStatsModel.percent(Double(sample.memoryUsed) / Double(max(1, sample.memoryTotal))))
                case .temperature: sample.temperature.map { (stat, "\(Int($0.rounded()))°") }
                case .graphics: sample.gpu.map { (stat, SystemStatsModel.percent($0)) }
                case .fan: sample.fans.max().map { (stat, "\($0)") }
                case .disk: (stat, SystemStatsModel.percent(1 - Double(sample.diskFree) / Double(max(1, sample.diskTotal))))
                case .download: (stat, SystemStatsModel.fileBytes(Int64(sample.bytesIn)))
                case .upload: (stat, SystemStatsModel.fileBytes(Int64(sample.bytesOut)))
                case .charging: charging ? battery?.inputWatts.map { (stat, "\(Int($0.rounded())) W") } : nil
                case .battery: battery.map { (stat, AdvancedPowerTab.watts(abs($0.watts))) }
                }
            })
        }
    }

    private var readGeneration: UInt64 = 0
    private func draw(_ stats: [(MenuBarStat, String)]) {
        let text = stats.map { $0.0.label + $0.1 }
        guard text != lastText, let item, let icon else { return }
        lastText = text
        item.length = stats.isEmpty ? iconLength : NSStatusItem.variableLength
        item.button?.image = stats.isEmpty ? icon : MenuBarStatsImage.make(icon: icon, stats: stats)
        DispatchQueue.main.async { [weak item] in StatusItemHighlight.makeRoom(for: item?.button) }
    }
}

/// The icon with the numbers to its right, two lines high, as a template the menu bar tints.
@MainActor
enum MenuBarStatsImage {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
    private static let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
    static func make(icon: NSImage, stats: [(stat: MenuBarStat, value: String)]) -> NSImage {
        func width(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: attributes).width) }
        let columns = stride(from: 0, to: stats.count, by: 2).map { Array(stats[$0..<min($0 + 2, stats.count)]) }
        let sizes = columns.map { column in
            (label: column.map { width($0.stat.label) }.max() ?? 0,
             value: column.map { max(width($0.value), width($0.stat.widest)) }.max() ?? 0)
        }
        let height = max(icon.size.height, 21)
        let total = icon.size.width + sizes.reduce(0) { $0 + 7 + $1.label + 4 + $1.value }
        let image = NSImage(size: NSSize(width: total, height: height), flipped: false) { _ in
            icon.draw(in: NSRect(x: 0, y: (height - icon.size.height) / 2, width: icon.size.width, height: icon.size.height))
            var x = icon.size.width + 7
            for (column, size) in zip(columns, sizes) {
                for (row, entry) in column.enumerated() {
                    let y = column.count == 1 ? (height - 11) / 2 : row == 0 ? height / 2 - 0.5 : height / 2 - 10.5
                    (entry.stat.label as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attributes)
                    let value = width(entry.value)
                    (entry.value as NSString).draw(at: NSPoint(x: x + size.label + 4 + size.value - value, y: y), withAttributes: attributes)
                }
                x += size.label + 4 + size.value + 7
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Navaja, " + stats.map { "\($0.stat.label) \($0.value)" }.joined(separator: ", ")
        return image
    }
}
