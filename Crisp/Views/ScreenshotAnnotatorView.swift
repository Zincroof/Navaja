import SwiftUI

struct ScreenshotAnnotatorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var annotator = ScreenshotAnnotatorService.shared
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
                Text("Quick Screenshot & Annotate")
                    .font(.headline)
                Text("Capture, draw arrows/highlights, solidly redact sensitive text, and copy or save offline.")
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
            Button("From Clipboard", systemImage: "doc.on.clipboard") {
                annotator.loadFromClipboard()
            }
            Button("Open…", systemImage: "folder") {
                annotator.openImageFile()
            }
            Spacer()
            if let status = annotator.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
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
                .help(tool.title)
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
            Button("Undo", systemImage: "arrow.uturn.backward") {
                annotator.undo()
            }
            .disabled(annotator.annotations.isEmpty)
            Button("Clear") {
                annotator.clearAnnotations()
            }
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
            Text("Capture a region, paste a screenshot, or open an image to annotate.")
                .foregroundStyle(.secondary)
            Text("All rendering happens locally in memory. Zero cloud uploads, zero saved history.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var canvasArea: some View {
        GeometryReader { geo in
            if let nsImage = annotator.sourceImage {
                let frame = fittedFrame(for: nsImage.size, inside: geo.size)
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
                .frame(width: geo.size.width, height: geo.size.height)
                .background(Color.black.opacity(0.06))
            }
        }
        .padding(12)
    }

    private var footer: some View {
        HStack {
            Text(annotator.pixelSizeDescription ?? "Ready")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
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
