import SwiftUI

/// The built-in keyboard's light. Not rendered on a Mac without one.
struct KeyboardLightBlock: View {
    @ObservedObject private var service = KeyboardLightService.shared

    private var caption: LocalizedStringKey? {
        switch service.stops[service.index] {
        case .off: return "Off"
        case .night, .fade: return "Below minimum"
        case .regular: return nil
        }
    }

    var body: some View {
        if service.isAvailable {
            VStack(alignment: .leading, spacing: 0) {
                SectionDivider()
                HStack(alignment: .firstTextBaseline) {
                    Text("Keyboard Light").fontWeight(.semibold)
                    Spacer()
                    if let caption {
                        Text(caption).font(.caption).foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                HStack(spacing: 8) {
                    BrightnessStepButton(systemName: "light.min") { service.step(up: false) }
                    Slider(value: Binding(get: { service.fraction }, set: { service.select(fraction: $0) }), in: 0...1)
                        .overlay { SliderMarks(positions: service.nativeMarks, inset: 10) }
                        .help(service.nativeMarks.isEmpty ? "" : "The mark shows the lowest level macOS offers")
                        .controlSize(SystemLook.isMacOS27OrLater ? .regular : .small)
                        .accessibilityLabel("Keyboard Light")
                        .accessibilityValue("\(Int((service.fraction * 100).rounded()))%")
                    BrightnessStepButton(systemName: "light.max") { service.step(up: true) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }
        }
    }
}

/// Advanced Settings > Keyboard: what goes below the minimum, and what that costs.
struct ExtraDimSettingsSection: View {
    @ObservedObject private var settings = SettingsService.shared
    @ObservedObject private var keyboard = KeyboardLightService.shared

    var body: some View {
        Section("Extra Dim") {
            CenteredToggle(title: "Screens",
                           detail: Text("Brightness Down keeps dimming past a display's minimum"),
                           isOn: $settings.extraDimEnabled)
            if keyboard.isAvailable {
                CenteredToggle(title: "Keyboard light",
                               detail: Text("Adds eight levels below the lowest macOS step"),
                               isOn: $settings.keyboardExtraDim)
                if settings.keyboardExtraDim {
                    CenteredToggle(title: "Darkest keyboard levels",
                                   detail: Text("Three more levels, held by fading. They may pulse, and use a little power while on."),
                                   isOn: $settings.keyboardDeepestLevels)
                }
            }
        }
    }
}
