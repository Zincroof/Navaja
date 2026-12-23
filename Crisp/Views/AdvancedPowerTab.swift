import SwiftUI

/// Settings > Power & Cables: the battery, what each port is doing, and USB devices.
/// Read every two seconds, and only while the page is open.
struct AdvancedPowerTab: View {
    @State private var battery: BatteryInfo?
    @State private var ports: [PortInfo] = []
    @State private var devices: [USBDeviceInfo] = []

    var body: some View {
        Form {
            if let battery { batterySection(battery) }
            ForEach(ports) { port in
                Section { PortRows(port: port) }
            }
            if !devices.isEmpty {
                Section("USB Devices") {
                    ForEach(devices) { device in
                        CenteredRow(title: LocalizedStringKey(stringLiteral: device.name), detail: Text(verbatim: device.maker ?? "")) {
                            if let speed = device.speed { Text(verbatim: Self.speed(speed)).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            KeepAwakeSection()
            ToolSection(page: .power)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .task {
            while !Task.isCancelled {
                let now = await Task.detached { (PowerReader.battery(), PowerReader.ports(), PowerReader.usbDevices()) }.value
                battery = now.0
                if ports != now.1 { ports = now.1 }
                if devices != now.2 { devices = now.2 }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    @ViewBuilder private func batterySection(_ battery: BatteryInfo) -> some View {
        Section("Battery") {
            CenteredRow(title: "Charge", detail: Self.state(battery)) {
                Text(verbatim: "\(battery.percent)%").monospacedDigit()
            }
            if battery.isPluggedIn {
                if battery.adapterName != nil || battery.adapterWatts != nil {
                    LabeledContent("Charger") {
                        Text(verbatim: [battery.adapterName, battery.adapterWatts.map { "\($0) W" }].compactMap { $0 }.joined(separator: ", "))
                    }
                }
                if let volts = battery.adapterVolts, let amps = battery.adapterAmps {
                    LabeledContent("Charging At") { Text(verbatim: Self.volts(volts) + ", " + Self.amps(amps)) }
                }
                if let input = battery.inputWatts { LabeledContent("Power Coming In") { Text(verbatim: Self.watts(input)) } }
            }
            LabeledContent(battery.watts >= 0 ? "Into the Battery" : "Out of the Battery") { Text(verbatim: Self.watts(abs(battery.watts))) }
            if let system = battery.systemWatts { LabeledContent("Used by the Mac") { Text(verbatim: Self.watts(system)) } }
            LabeledContent("Battery Voltage") { Text(verbatim: Self.volts(battery.volts)) }
            if let health = battery.health {
                CenteredRow(title: "Health", detail: Text("How much charge it can hold, compared with new")) {
                    Text(health, format: .percent.precision(.fractionLength(0)))
                }
            }
            LabeledContent("Cycles") { Text(verbatim: "\(battery.cycles)") }
            if let celsius = battery.celsius {
                LabeledContent("Temperature") { Text(Measurement(value: celsius, unit: UnitTemperature.celsius), format: .measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0)))) }
            }
        }
        .monospacedDigit()
    }

    static func state(_ battery: BatteryInfo) -> Text {
        let time = battery.minutesLeft.map { Duration.seconds($0 * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) }
        if battery.isCharging { return time.map { Text("Charging, \($0) until full") } ?? Text("Charging") }
        if battery.isPluggedIn { return Text("Plugged in, not charging") }
        return time.map { Text("On battery, \($0) left") } ?? Text("On battery")
    }

    static func watts(_ value: Double) -> String { String(format: "%.1f W", value) }
    static func volts(_ value: Double) -> String { String(format: "%.1f V", value) }
    static func amps(_ value: Double) -> String { String(format: "%.1f A", value) }
    static func speed(_ bits: UInt64) -> String {
        let mega = Double(bits) / 1_000_000
        return mega >= 1000 ? String(format: "%g Gb/s", mega / 1000) : String(format: "%g Mb/s", mega)
    }
}

struct PortRows: View {
    let port: PortInfo

    var body: some View {
        CenteredRow(title: LocalizedStringKey(stringLiteral: port.name), detail: Text(summary)) {
            Circle().fill(port.isConnected ? Color.green : Color.secondary.opacity(0.35)).frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
        if let use = port.inUse {
            LabeledContent("Charging At") {
                Text(verbatim: AdvancedPowerTab.volts(Double(use.millivolts) / 1000) + ", up to \(use.watts) W").monospacedDigit()
            }
        }
        if !port.offered.isEmpty {
            LabeledContent("Charger Offers") {
                Text(verbatim: port.offered.map { String(format: "%g V", Double($0.millivolts) / 1000) + " \($0.watts) W" }
                    .joined(separator: "  ")).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        if let cable = port.cable {
            CenteredRow(title: "Cable", detail: Text(Self.speed(cable.speed))) {
                Text(verbatim: "\(cable.watts) W").monospacedDigit()
            }
        } else if !port.offered.isEmpty, port.name != "MagSafe" {
            CenteredRow(title: "Cable", detail: Text("This cable doesn't report its limit. Usually 60 W.")) { EmptyView() }
        }
        if let limit = port.limitedByCable {
            Label("This cable carries \(limit.cable) W. The charger can give \(limit.charger) W.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private var summary: LocalizedStringKey {
        guard port.isConnected else { return "Nothing connected" }
        let active = port.transports
        if active.contains("CIO") { return "Connected with Thunderbolt or USB4" }
        if active.contains("DisplayPort") { return "Connected to a display" }
        if active.contains("USB3") { return "Connected with USB 3" }
        if port.inUse != nil { return "Charging" }
        if active.contains("USB2") { return "Connected with USB 2" }
        return "Connected"
    }

    private static func speed(_ speed: CableInfo.Speed) -> LocalizedStringKey {
        switch speed {
        case .usb2: "Made for charging: USB 2, 480 Mb/s"
        case .gen1: "USB 3, 5 Gb/s"
        case .gen2: "USB 3, 10 Gb/s"
        case .usb4: "USB4 or Thunderbolt, up to 40 Gb/s"
        case .usb4v2: "USB4 or Thunderbolt 5, up to 80 Gb/s"
        }
    }
}

private struct KeepAwakeSection: View {
    @ObservedObject private var settings = SettingsService.shared

    var body: some View {
        if !KeepAwakeService.isDisabledByPolicy {
            Section("Keep Awake") {
                CenteredToggle(title: "Show in Menu Bar",
                               detail: Text("Click the cup to turn Keep Awake on or off, right-click it for a time limit"),
                               isOn: $settings.showKeepAwakeInMenuBar)
                CenteredToggle(title: "Keep Displays On",
                               detail: Text("If off, the Mac stays awake but the displays can sleep"),
                               isOn: $settings.keepAwakeDisplaysOn)
                if LidHold.isSupported {
                    CenteredToggle(title: "Work with the Lid Closed",
                                   detail: Text("Turns off Keep Awake if the closed Mac gets hot or the battery reaches 20%"),
                                   isOn: Binding(get: { settings.keepAwakeLidClosed }, set: { settings.keepAwakeLidClosed = $0 && BoostNotice.lid.accept() }))
                }
                CenteredToggle(title: "Stop on Battery Power",
                               detail: Text("Turns off Keep Awake when you unplug"),
                               isOn: $settings.keepAwakeOnlyOnPower)
                CenteredRow(title: "Stop Below Battery",
                            detail: Text("Turns off Keep Awake at this battery level")) {
                    Picker("Stop Below Battery", selection: $settings.keepAwakeBatteryFloor) {
                        Text("Off").tag(0)
                        ForEach([10, 15, 20, 30, 50], id: \.self) { Text(verbatim: "\($0)%").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .disabled(settings.keepAwakeOnlyOnPower)
            }
        }
    }
}
