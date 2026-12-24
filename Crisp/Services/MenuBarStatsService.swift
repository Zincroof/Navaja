import AppKit
import IOKit.ps

enum MenuBarStat: String, CaseIterable, Codable {
    case processor, graphics, memory, temperature, fan, disk, download, upload, charging, battery, worldClock

    var needsBattery: Bool { self == .charging || self == .battery }
    var needsSampler: Bool { self != .worldClock && self != .charging && self != .battery }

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
        case .worldClock: MenuBarStatsService.worldClockLabel(for: UserDefaults.standard.string(forKey: MenuBarStatsService.worldClockKey) ?? MenuBarStatsService.defaultWorldClockID)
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
        case .worldClock: "23:59"
        }
    }
}

/// Numbers beside the menu bar icon, whichever the user picked. With none picked nothing
/// runs; with only charging watts, nothing runs on battery.
@MainActor
final class MenuBarStatsService: ObservableObject {
    static let shared = MenuBarStatsService()
    nonisolated static let worldClockKey = "navaja.menuBarWorldClock"
    nonisolated static let defaultWorldClockID = "Europe/London"

    nonisolated static let worldClockZones: [(id: String, code: String, name: String)] = [
        ("UTC", "UTC", "UTC"),
        ("America/Los_Angeles", "LAX", String(localized: "Los Angeles")),
        ("America/New_York", "NYC", String(localized: "New York")),
        ("Europe/London", "LDN", String(localized: "London")),
        ("Europe/Berlin", "BER", String(localized: "Berlin")),
        ("Asia/Dubai", "DXB", String(localized: "Dubai")),
        ("Asia/Singapore", "SGP", String(localized: "Singapore")),
        ("Asia/Tokyo", "TYO", String(localized: "Tokyo")),
        ("Australia/Sydney", "SYD", String(localized: "Sydney"))
    ]

    nonisolated static func worldClockLabel(for id: String) -> String {
        worldClockZones.first(where: { $0.id == id })?.code ?? "CLK"
    }

    @Published var worldClockZoneID: String = UserDefaults.standard.string(forKey: worldClockKey) ?? defaultWorldClockID {
        didSet {
            UserDefaults.standard.set(worldClockZoneID, forKey: Self.worldClockKey)
            worldClockFormatter.timeZone = TimeZone(identifier: worldClockZoneID) ?? .gmt
            if shown.contains(.worldClock) { lastText = []; read() }
        }
    }

    private let worldClockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: UserDefaults.standard.string(forKey: worldClockKey) ?? defaultWorldClockID) ?? .gmt
        return formatter
    }()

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
        let needsSampler = shown.contains(where: \.needsSampler)
        if needed {
            if needsSampler {
                if sampler == nil { sampler = SystemSampler() }
            } else {
                sampler = nil
            }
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
        let shown = shown
        let charging = shown.contains(.charging) && isPluggedIn
        let needsSampler = shown.contains(where: \.needsSampler)
        let needsBattery = charging || shown.contains(.battery)
        let activeSampler = sampler
        readGeneration &+= 1
        let generation = readGeneration
        Task {
            let sample = needsSampler ? await activeSampler?.quick(shown) : nil
            let battery = needsBattery ? await Task.detached { PowerReader.battery() }.value : nil
            guard self.timer != nil, self.readGeneration == generation else { return }
            self.draw(MenuBarStat.allCases.filter(shown.contains).compactMap { stat in
                switch stat {
                case .processor: sample.map { (stat, SystemStatsModel.percent($0.cpu)) }
                case .memory: sample.map { (stat, SystemStatsModel.percent(Double($0.memoryUsed) / Double(max(1, $0.memoryTotal)))) }
                case .temperature: sample?.temperature.map { (stat, "\(Int($0.rounded()))°") }
                case .graphics: sample?.gpu.map { (stat, SystemStatsModel.percent($0)) }
                case .fan: sample?.fans.max().map { (stat, "\($0)") }
                case .disk: sample.map { (stat, SystemStatsModel.percent(1 - Double($0.diskFree) / Double(max(1, $0.diskTotal)))) }
                case .download: sample.map { (stat, SystemStatsModel.fileBytes(Int64($0.bytesIn))) }
                case .upload: sample.map { (stat, SystemStatsModel.fileBytes(Int64($0.bytesOut))) }
                case .charging: charging ? battery?.inputWatts.map { (stat, "\(Int($0.rounded())) W") } : nil
                case .battery: battery.map { (stat, AdvancedPowerTab.watts(abs($0.watts))) }
                case .worldClock: (stat, self.worldClockFormatter.string(from: Date()))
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
