import SwiftUI

/// Preferred speakers and microphone, and the output shortcut, in Settings > Tools & Modules.
struct AudioPriorityRows: View {
    @ObservedObject private var modules = ModuleStore.shared
    @ObservedObject private var service = AudioPriorityService.shared

    var body: some View {
        if modules.isEnabled("audio-priority") || service.isOn {
            CenteredToggle(title: "Preferred Speakers", detail: Text("When devices connect or leave, sound goes to the highest one here"), isOn: $service.ordersOutputs)
            if service.ordersOutputs { DeviceOrder(kind: .output) }
            CenteredToggle(title: "Preferred Microphone", detail: Text("Keeps your internal microphone when Bluetooth headphones or speakers connect"), isOn: $service.ordersInputs)
            if service.ordersInputs { DeviceOrder(kind: .input) }
        }
        if modules.isEnabled("output-cycle") {
            ActionShortcutRow(label: "Switch Output Shortcut", action: .nextOutput)
            DisclosureGroup("Outputs It Steps Through") {
                ForEach(AudioPriorityService.devices(.output)) { device in
                    Toggle(isOn: Binding(get: { !service.skipped.contains(device.uid) },
                                         set: { if $0 { service.skipped.remove(device.uid) } else { service.skipped.insert(device.uid) } })) {
                        Text(verbatim: device.name)
                    }
                }
            }
        }
    }
}

/// The user's order, best first. Devices that are away keep their place.
private struct DeviceOrder: View {
    let kind: AudioPriorityService.Kind
    @ObservedObject private var service = AudioPriorityService.shared

    var body: some View {
        let list = service.list(kind), present = AudioPriorityService.devices(kind)
        ForEach(Array(list.enumerated()), id: \.element.uid) { index, device in
            let isHere = present.contains { $0.uid == device.uid }
            HStack(spacing: 10) {
                Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: device.name)
                    if !isHere { Text("Not connected").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                button("chevron.up", "Move \(device.name) up", off: index == 0) { move(device, up: true) }
                button("chevron.down", "Move \(device.name) down", off: index == list.count - 1) { move(device, up: false) }
                button("minus.circle", "Remove \(device.name)", off: false) { service.setList(list.filter { $0.uid != device.uid }, kind) }
            }
            .padding(.leading, 12)
        }
        let others = present.filter { device in !list.contains { $0.uid == device.uid } }
        if !others.isEmpty {
            Menu("Add Device") {
                ForEach(others) { device in Button { service.setList(list + [device], kind) } label: { Text(verbatim: device.name) } }
            }
            .fixedSize()
            .padding(.leading, 12)
        }
    }

    private func move(_ device: AudioPriorityCore.Device, up: Bool) {
        service.setList(AudioPriorityCore.moved(service.list(kind), uid: device.uid, up: up), kind)
    }

    private func button(_ symbol: String, _ label: LocalizedStringKey, off: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .disabled(off)
            .accessibilityLabel(Text(label))
    }
}
