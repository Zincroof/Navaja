import AVKit
import SwiftUI
import UniformTypeIdentifiers

struct ScreenRecordingView: View {
    @ObservedObject private var service = ScreenRecordingService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Screen Recording", detail: "Record your screen, trim the video and save it as a GIF. Everything stays on this Mac.")
            if let clip = service.clip { ClipView(url: clip).id(clip) } else { RecordingOptionsView() }
        }
        .padding(18)
        .frame(width: 640, height: 560)
    }
}

private struct RecordingOptionsView: View {
    @ObservedObject private var service = ScreenRecordingService.shared

    var body: some View {
        Form {
            Section {
                Picker("Record", selection: $service.options.source) {
                    Text("Part of the Screen").tag(RecordingOptions.Source.area)
                    Text("Window").tag(RecordingOptions.Source.window)
                    Text("Display").tag(RecordingOptions.Source.display)
                }
                .pickerStyle(.segmented)
                Picker("Frames per second", selection: $service.options.framesPerSecond) {
                    Text(verbatim: "30").tag(30)
                    Text(verbatim: "60").tag(60)
                }
                Toggle("Count down from 3", isOn: $service.options.countsDown)
            }
            Section {
                Toggle("Sound from your Mac", isOn: $service.options.hasSound)
                if #available(macOS 15.0, *) { Toggle("Microphone", isOn: $service.options.hasMicrophone) }
            } footer: {
                if service.options.hasSound && service.options.hasMicrophone { footer("The video gets two sound tracks. Some websites only play the first one, the sound from your Mac.") }
            }
            Section {
                Toggle("Show the pointer", isOn: $service.options.showsPointer)
                Toggle("Ring around each click", isOn: $service.options.showsClicks).disabled(service.options.source == .window)
                Toggle("Show the keys you press", isOn: $service.options.showsKeys).disabled(service.options.source == .window)
            } footer: {
                footer(service.options.source == .window ? "Click rings and keys need a display or a part of the screen." : "Showing keys needs Accessibility. Keys you type into password fields are not shown.")
            }
        }
        .formStyle(.grouped)
        ActionShortcutRow(label: "Shortcut to Start and Stop", action: .recordScreen).padding(.horizontal, 6)
        HStack {
            if let message = service.message { Text(verbatim: message).font(.caption).foregroundStyle(.orange).lineLimit(2) }
            Spacer()
            Button("Open Video…") { open() }.disabled(service.state != .idle)
            if service.isRecording {
                Button("Stop") { service.stop() }.buttonStyle(.borderedProminent).tint(.red)
            } else {
                Button("Record") { service.begin() }.buttonStyle(.borderedProminent).disabled(service.state != .idle)
            }
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View { Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        if panel.runModal() == .OK { service.clip = panel.url }
    }
}

/// Holds the player, whose own trimming bar is used.
@MainActor
private final class ClipPlayer: ObservableObject {
    let player: AVPlayer
    weak var view: AVPlayerView?
    @Published var range: CMTimeRange?
    @Published var seconds = 0.0
    @Published var pixels = CGSize.zero
    @Published var isReadable = true

    init(_ url: URL) { player = AVPlayer(url: url) }

    var shownSeconds: Double { range?.duration.seconds ?? seconds }

    func load() async {
        guard let asset = player.currentItem?.asset else { return }
        do {
            seconds = try await asset.load(.duration).seconds
            if let track = try await asset.loadTracks(withMediaType: .video).first {
                let (size, turn) = try await track.load(.naturalSize, .preferredTransform), turned = size.applying(turn)
                pixels = CGSize(width: abs(turned.width), height: abs(turned.height))
            } else { isReadable = false }
        } catch { isReadable = false }
    }

    func trim() {
        guard let view, view.canBeginTrimming else { return }
        view.beginTrimming { [weak self] _ in Task { @MainActor in self?.readRange() } }
    }

    private func readRange() {
        guard let item = player.currentItem, seconds > 0 else { return }
        let start = item.reversePlaybackEndTime.isNumeric ? max(item.reversePlaybackEndTime.seconds, 0) : 0
        let end = item.forwardPlaybackEndTime.isNumeric ? min(item.forwardPlaybackEndTime.seconds, seconds) : seconds
        let isWhole = start < 0.02 && end > seconds - 0.02
        range = isWhole || end <= start ? nil : CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600))
    }
}

private struct PlayerView: NSViewRepresentable {
    let model: ClipPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = model.player
        view.controlsStyle = .inline
        model.view = view
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player?.pause() }
}

private struct ClipView: View {
    enum Kind { case video, gif }

    let url: URL
    @StateObject private var model: ClipPlayer
    @StateObject private var exporter = ClipExporter()
    @State private var kind = Kind.video
    @State private var size = ClipExporter.Size.same
    @State private var width = 640
    @State private var speed = 10.0
    @State private var message: String?
    @State private var asksToDelete = false

    init(url: URL) {
        self.url = url
        _model = StateObject(wrappedValue: ClipPlayer(url))
    }

    var body: some View {
        PlayerView(model: model).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).frame(maxHeight: .infinity)
        HStack {
            Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Text(verbatim: facts).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            Spacer()
            Button("Trim…") { model.trim() }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        HStack {
            Picker("Save as", selection: $kind) {
                Text("Video").tag(Kind.video)
                Text("GIF").tag(Kind.gif)
            }
            .pickerStyle(.segmented).fixedSize()
            if kind == .video {
                Picker("Size", selection: $size) {
                    Text("Same Quality").tag(ClipExporter.Size.same)
                    Text(verbatim: "1080p").tag(ClipExporter.Size.large)
                    Text(verbatim: "720p").tag(ClipExporter.Size.medium)
                    Text(verbatim: "540p").tag(ClipExporter.Size.small)
                }
                .labelsHidden().fixedSize()
            } else {
                Picker("Width", selection: $width) { ForEach([320, 480, 640, 960], id: \.self) { Text("\($0) pixels wide").tag($0) } }.labelsHidden().fixedSize()
                Picker("Frames per second", selection: $speed) { ForEach([5.0, 10, 15, 20], id: \.self) { Text("\(Int($0)) frames a second").tag($0) } }.labelsHidden().fixedSize()
            }
            Spacer()
            if let progress = exporter.progress { ProgressView(value: progress).frame(width: 90) }
            Button("Save As…") { save() }.buttonStyle(.borderedProminent).disabled(exporter.progress != nil || !model.isReadable)
        }
        HStack {
            Button("New Recording") { ScreenRecordingService.shared.clip = nil }.disabled(exporter.progress != nil)
            Button("Move to Trash") { asksToDelete = true }.disabled(exporter.progress != nil)
            Spacer()
            if let message = model.isReadable ? message : String(localized: "This file has no video that can be read.") {
                Text(verbatim: message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .task { await model.load() }
        .confirmationDialog("Move \(url.lastPathComponent) to the Trash?", isPresented: $asksToDelete) {
            Button("Move to Trash", role: .destructive) {
                model.player.pause()
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    ScreenRecordingService.shared.clip = nil
                } catch { message = error.localizedDescription }
            }
        }
    }

    private var facts: String {
        var parts = [NowPlaying.clock(model.shownSeconds)]
        if model.pixels != .zero { parts.append("\(Int(model.pixels.width)) × \(Int(model.pixels.height))") }
        if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { parts.append(Int64(bytes).formatted(.byteCount(style: .file, spellsOutZero: false))) }
        return parts.joined(separator: ", ")
    }

    private func save() {
        let panel = NSSavePanel(), name = url.deletingPathExtension().lastPathComponent
        panel.allowedContentTypes = [kind == .video ? .mpeg4Movie : .gif]
        panel.nameFieldStringValue = kind == .video ? String(localized: "\(name) copy") : name
        guard panel.runModal() == .OK, let target = panel.url else { return }
        guard target.standardizedFileURL != url.standardizedFileURL else {
            message = String(localized: "Choose another name, so the original stays.")
            return
        }
        message = nil
        Task {
            do {
                switch kind {
                case .video: try await exporter.video(url, range: model.range, size: size, to: target)
                case .gif: try await exporter.gif(url, range: model.range, width: width, framesPerSecond: speed, to: target)
                }
                let bytes = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                message = String(localized: "Saved \(target.lastPathComponent) (\(Int64(bytes).formatted(.byteCount(style: .file, spellsOutZero: false)))).")
            } catch { message = error.localizedDescription }
        }
    }
}
