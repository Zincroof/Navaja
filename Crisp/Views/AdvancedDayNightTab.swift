import SwiftUI
import UniformTypeIdentifiers

/// Advanced Settings > Day & Night.
struct AdvancedDayNightTab: View {
    @ObservedObject private var service = DayNightService.shared
    @ObservedObject private var effects = CoreBrightnessService.shared
    @State private var search = ""

    private var scheduled: Bool { service.settings.schedule != .manual }

    var body: some View {
        Form {
            Section("Schedule") {
                Picker("Day and Night", selection: schedule) {
                    Text("Manual").tag(DayNightSettings.Schedule.manual)
                    Text("Set Times").tag(DayNightSettings.Schedule.times)
                    Text("Sunrise and Sunset").tag(DayNightSettings.Schedule.sun)
                }
                switch service.settings.schedule {
                case .manual:
                    caption("No schedule: Screen Warmth stays on until you turn it off.")
                case .times:
                    DatePicker("Day starts", selection: time(\.dayStart), displayedComponents: .hourAndMinute)
                    DatePicker("Night starts", selection: time(\.nightStart), displayedComponents: .hourAndMinute)
                case .sun:
                    place
                }
                if let next = service.phase.next {
                    Text(service.phase.isNight ? "It is night now, until \(next.formatted(date: .omitted, time: .shortened))."
                         : "It is day now, until \(next.formatted(date: .omitted, time: .shortened)).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Screen Warmth") {
                CenteredToggle(title: "Warm the Screens",
                               detail: Text("Makes every display warmer at night"),
                               isOn: $service.settings.warmthOn)
                if service.settings.warmthOn {
                    if scheduled { kelvinRow("Day", \.dayKelvin) }
                    kelvinRow("Night", \.nightKelvin)
                    if scheduled {
                        Picker("Change Over", selection: $service.settings.fadeMinutes) {
                            Text("At once").tag(0.0)
                            Text("20 minutes").tag(20.0)
                            Text("45 minutes").tag(45.0)
                            Text("90 minutes").tag(90.0)
                            Text("Gradually All Day").tag(DayNightSettings.allDay)
                        }
                        if service.settings.fadeMinutes == DayNightSettings.allDay {
                            caption("Coolest at midday, then slowly warmer until night starts.")
                        }
                    }
                    if effects.nightShiftEnabled {
                        HStack {
                            caption("Night Shift is on too, so screens get even warmer.")
                            Spacer()
                            Button("Turn Off Night Shift") { effects.setNightShift(false) }
                        }
                    }
                }
            }
            Section("Appearance") {
                CenteredToggle(title: "Light by Day, Dark by Night",
                               detail: Text("Switches between light and dark mode"),
                               isOn: $service.settings.switchesAppearance)
                if service.settings.switchesAppearance, UserDefaults.standard.bool(forKey: "AppleInterfaceStyleSwitchesAutomatically") {
                    caption("macOS already switches by itself. Choose Light or Dark in System Settings > Appearance first.")
                }
            }
            .disabled(!scheduled)
            Section("Wallpaper") {
                CenteredToggle(title: "Day and Night Wallpapers",
                               detail: Text("Turn this off to get your own picture back."),
                               isOn: $service.settings.switchesWallpaper)
                if service.settings.switchesWallpaper {
                    wallpaperRow("Day", \.dayWallpaper)
                    wallpaperRow("Night", \.nightWallpaper)
                }
            }
            .disabled(!scheduled)
            if !scheduled {
                caption("Set a schedule first.")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .frame(maxWidth: .infinity)
        .onAppear { effects.refresh() }
        .onDisappear { service.preview(nil) }
    }

    /// The sun needs a place: the time zone's own city to begin with, which asks for nothing.
    private var schedule: Binding<DayNightSettings.Schedule> {
        Binding(get: { service.settings.schedule }, set: { new in
            var settings = service.settings
            settings.schedule = new
            if new == .sun, settings.place == nil {
                settings.place = CityList.system.place(inZone: TimeZone.current.identifier)
            }
            service.settings = settings
        })
    }

    @ViewBuilder private var place: some View {
        LabeledContent("Location") { Text(verbatim: service.settings.place?.name ?? "–") }
        TextField("Change", text: $search, prompt: Text("City, or coordinates like 51.5, -0.13"))
        if let typed = GeoPlace(coordinates: search) {
            choice(typed)
        } else {
            let found = CityList.system.matches(search)
            ForEach(found, id: \.name) { choice($0) }
            if found.isEmpty, search.count > 2 {
                caption("City not found. Try a larger city nearby, or coordinates.")
            }
        }
        HStack {
            Button("Use My Location") { service.detectLocation() }.disabled(service.isLocating)
            if service.isLocating { ProgressView().controlSize(.small) }
            Spacer()
        }
        if let error = service.locationError {
            Text(verbatim: error).font(.caption).foregroundStyle(.orange)
            Button("Open System Settings") { DayNightService.openLocationSettings() }
        }
    }

    private func choice(_ place: GeoPlace) -> some View {
        Button {
            service.settings.place = place
            search = ""
        } label: {
            Label { Text(verbatim: place.name) } icon: { Image(systemName: "mappin.and.ellipse") }
        }
        .buttonStyle(.link)
    }

    private func kelvinRow(_ title: LocalizedStringKey, _ path: WritableKeyPath<DayNightSettings, Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                // Right is warmer.
                Slider(value: Binding(
                    get: { -service.settings[keyPath: path] },
                    set: { new in
                        service.settings[keyPath: path] = (-new / 50).rounded() * 50
                        service.preview(service.settings[keyPath: path])
                    }
                ), in: -DayNightSettings.kelvinRange.upperBound ... -DayNightSettings.kelvinRange.lowerBound) { editing in
                    service.preview(editing ? service.settings[keyPath: path] : nil)
                }
                .accessibilityLabel(title)
                Text(verbatim: "\(Int(service.settings[keyPath: path])) K").monospacedDigit().frame(width: 56, alignment: .trailing)
            }
        }
    }

    private func wallpaperRow(_ title: LocalizedStringKey, _ path: WritableKeyPath<DayNightSettings, String?>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(verbatim: service.settings[keyPath: path].map { ($0 as NSString).lastPathComponent } ?? "–")
                    .lineLimit(1).truncationMode(.middle)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.image]
                    panel.directoryURL = URL(fileURLWithPath: "/System/Library/Desktop Pictures")
                    if panel.runModal() == .OK { service.settings[keyPath: path] = panel.url?.path }
                }
            }
        }
    }

    private func time(_ path: WritableKeyPath<DayNightSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minutes = service.settings[keyPath: path]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                service.settings[keyPath: path] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
