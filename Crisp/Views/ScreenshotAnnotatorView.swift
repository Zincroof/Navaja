import SwiftUI

struct ScreenshotAnnotatorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var annotator = ScreenshotAnnotatorService.shared
    @ObservedObject private var shareService = ScreenshotShareService.shared
    @State private var draftAnnotation: ScreenshotAnnotatorCore.Annotation?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            captureToolbar
            Divider()
            if annotator.hasImage {
                annotationToolbar
                Divider()
                canvasArea
            } else {
                emptyState
            }
            Divider()
            footer
        }
        .frame(width: 760, height: 580)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Screenshot & Annotate")
                    .font(.headline)
                Text("Take a screenshot, draw on it, cover private details and add a background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(14)
    }

    private var captureToolbar: some View {
        HStack(spacing: 8) {
            Button("Capture Region", systemImage: "viewfinder") {
                annotator.captureRegion()
            }
            .disabled(annotator.isCapturing)
            Button("Full Screen", systemImage: "rectangle.dashed") {
                annotator.captureFullScreen()
            }
            .disabled(annotator.isCapturing)
            Button("Scrolling", systemImage: "arrow.up.and.down.text.horizontal") {
                ScrollingCaptureService.shared.begin()
            }
            .help("Take one long screenshot of a page while you scroll it")
            .disabled(annotator.isCapturing)
            Button("From Clipboard", systemImage: "doc.on.clipboard") {
                annotator.loadFromClipboard()
            }
            Button("Open…", systemImage: "folder") {
                annotator.openImageFile()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var annotationToolbar: some View {
        HStack(spacing: 10) {
            ForEach(ScreenshotAnnotatorCore.Tool.allCases) { tool in
                Button {
                    annotator.selectedTool = tool
                } label: {
                    Image(systemName: tool.symbol)
                        .frame(width: 24, height: 22)
                }
                .help(tool.title).accessibilityLabel(tool.title)
                .buttonStyle(.bordered)
                .tint(annotator.selectedTool == tool ? .accentColor : .secondary)
            }
            Divider().frame(height: 18)
            ForEach(ScreenshotAnnotatorCore.RGBAColor.palette, id: \.self) { color in
                Circle()
                    .fill(Color(cgColor: color.cgColor))
                    .frame(width: 16, height: 16)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary, lineWidth: annotator.selectedColor == color ? 2 : 0.5)
                    )
                    .onTapGesture {
                        annotator.selectedColor = color
                    }
            }
            Spacer()
            backdropMenu
            Button("Undo", systemImage: "arrow.uturn.backward") {
                annotator.undo()
            }
            .labelStyle(.iconOnly)
            .help("Undo")
            .disabled(annotator.annotations.isEmpty)
            Button("Clear") {
                annotator.clearAnnotations()
            }
            .fixedSize()
            .disabled(annotator.annotations.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "viewfinder.rectangular")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Take a screenshot, paste one or open an image.")
                .foregroundStyle(.secondary)
            Text("Nothing is saved until you save it.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var canvasArea: some View {
        GeometryReader { geo in
            if let nsImage = annotator.sourceImage {
                let isLong = nsImage.size.height > nsImage.size.width * 2.5
                // A long picture is as wide as fits, and scrolls.
                let room = isLong ? CGSize(width: min(geo.size.width - 20, 520), height: .greatestFiniteMagnitude) : geo.size
                let margin = annotator.backdrop.margin(nsImage.size)
                let whole = fittedFrame(for: CGSize(width: nsImage.size.width + 2 * margin, height: nsImage.size.height + 2 * margin), inside: room)
                let scale = whole.width / (nsImage.size.width + 2 * margin)
                let frame = CGSize(width: nsImage.size.width * scale, height: nsImage.size.height * scale)
                if isLong {
                    ScrollView { page(nsImage, frame: frame, margin: margin * scale).frame(maxWidth: .infinity) }.background(Color.black.opacity(0.06))
                } else {
                    page(nsImage, frame: frame, margin: margin * scale).frame(width: geo.size.width, height: geo.size.height).background(Color.black.opacity(0.06))
                }
            }
        }
        .padding(12)
    }

    private func page(_ nsImage: NSImage, frame: CGSize, margin: Double) -> some View {
        let backdrop = annotator.backdrop, radius = backdrop.radius(frame), colors = backdrop.style.colors.map { Color(red: $0[0], green: $0[1], blue: $0[2]) }
        return ZStack {
            if !colors.isEmpty {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                if backdrop.hasShadow {
                    RoundedRectangle(cornerRadius: radius).fill(.black).frame(width: frame.width, height: frame.height).shadow(color: .black.opacity(0.35), radius: margin * 0.2, y: margin * 0.12)
                }
            }
            ZStack {
                Image(nsImage: nsImage)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                Canvas { context, size in
                    let items = annotator.annotations + (draftAnnotation.map { [$0] } ?? [])
                    for item in items {
                        drawPreview(item, in: &context, size: size)
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let start = normalize(value.startLocation, in: frame)
                            let current = normalize(value.location, in: frame)
                            if draftAnnotation == nil {
                                draftAnnotation = ScreenshotAnnotatorCore.Annotation(
                                    tool: annotator.selectedTool,
                                    color: annotator.selectedColor,
                                    lineWidth: annotator.lineWidth,
                                    start: start,
                                    end: current,
                                    points: [start]
                                )
                            } else {
                                draftAnnotation?.end = current
                                if annotator.selectedTool == .pen {
                                    draftAnnotation?.points.append(current)
                                }
                            }
                        }
                        .onEnded { _ in
                            if let finished = draftAnnotation {
                                annotator.addAnnotation(finished)
                                draftAnnotation = nil
                            }
                        }
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
        }
        .frame(width: frame.width + 2 * margin, height: frame.height + 2 * margin)
    }

    private var backdropMenu: some View {
        Menu {
            Picker("Background", selection: $annotator.backdrop.style) {
                Text("No Background").tag(Backdrop.Style.none)
                Text("Blue").tag(Backdrop.Style.ocean)
                Text("Sunset").tag(Backdrop.Style.sunset)
                Text("Mint").tag(Backdrop.Style.mint)
                Text("Purple").tag(Backdrop.Style.grape)
                Text("Gray").tag(Backdrop.Style.gray)
                Text("White").tag(Backdrop.Style.white)
                Text("Black").tag(Backdrop.Style.black)
            }
            .pickerStyle(.inline)
            if annotator.backdrop.style != .none {
                Picker("Space Around It", selection: $annotator.backdrop.padding) {
                    Text("Small").tag(0.05)
                    Text("Medium").tag(0.1)
                    Text("Large").tag(0.16)
                }
                Toggle("Round Corners", isOn: $annotator.backdrop.isRounded)
                Toggle("Shadow", isOn: $annotator.backdrop.hasShadow)
            }
        } label: { Label("Background", systemImage: "photo.artframe") }
        .fixedSize()
        .help("Put the screenshot on a colored background when you save or copy it")
    }

    private var footer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let size = annotator.pixelSizeDescription { Text(size).monospacedDigit() }
                if let status = annotator.statusMessage { Text(status).lineLimit(1) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer()
            Button(shareService.isUploading ? "Uploading…" : "Share Link") {
                annotator.shareRenderedImage()
            }
            .disabled(!annotator.hasImage || shareService.isUploading)
            .help("Upload this screenshot and copy an expiring share link")
            Button("Save PNG…") {
                annotator.saveRenderedImage()
            }
            .disabled(!annotator.hasImage)
            Button("Copy Image") {
                annotator.copyRenderedImage()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!annotator.hasImage)
        }
        .padding(14)
    }

    private func fittedFrame(for imageSize: NSSize, inside bounds: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let ratio = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: imageSize.width * ratio, height: imageSize.height * ratio)
    }

    private func normalize(_ point: CGPoint, in size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return .zero }
        return ScreenshotAnnotatorCore.clampUnit(CGPoint(x: point.x / size.width, y: point.y / size.height))
    }

    private func drawPreview(_ item: ScreenshotAnnotatorCore.Annotation, in context: inout GraphicsContext, size: CGSize) {
        let p1 = CGPoint(x: item.start.x * size.width, y: item.start.y * size.height)
        let p2 = CGPoint(x: item.end.x * size.width, y: item.end.y * size.height)
        let normRect = ScreenshotAnnotatorCore.normalizedRect(from: item.start, to: item.end)
        let rect = CGRect(
            x: normRect.origin.x * size.width,
            y: normRect.origin.y * size.height,
            width: normRect.size.width * size.width,
            height: normRect.size.height * size.height
        )
        let strokeColor = Color(cgColor: item.color.cgColor)
        let scale = ScreenshotAnnotatorCore.strokeScale(width: size.width, height: size.height)
        let lineW = max(CGFloat(item.lineWidth) * scale, 1.5)

        switch item.tool {
        case .rectangle:
            context.stroke(Path(rect), with: .color(strokeColor), lineWidth: lineW)
        case .ellipse:
            context.stroke(Path(ellipseIn: rect), with: .color(strokeColor), lineWidth: lineW)
        case .highlight:
            context.fill(Path(rect), with: .color(strokeColor.opacity(0.32)))
        case .redact:
            context.fill(Path(rect), with: .color(Color(cgColor: ScreenshotAnnotatorCore.RGBAColor.black.cgColor)))
        case .arrow:
            var shaft = Path()
            shaft.move(to: p1)
            shaft.addLine(to: p2)
            context.stroke(shaft, with: .color(strokeColor), lineWidth: lineW)
            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let length = hypot(dx, dy)
            guard length > 2 else { break }
            let angle = atan2(dy, dx)
            let head = min(max(lineW * 4.5, 14), max(length * 0.45, 14))
            let spread: CGFloat = .pi / 6.5
            var headPath = Path()
            headPath.move(to: p2)
            headPath.addLine(to: CGPoint(x: p2.x - head * cos(angle - spread), y: p2.y - head * sin(angle - spread)))
            headPath.addLine(to: CGPoint(x: p2.x - head * cos(angle + spread), y: p2.y - head * sin(angle + spread)))
            headPath.closeSubpath()
            context.fill(headPath, with: .color(strokeColor))
        case .pen:
            guard let first = item.points.first else { break }
            var path = Path()
            path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
            for pt in item.points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
            }
            context.stroke(path, with: .color(strokeColor), lineWidth: lineW)
        }
    }
}
