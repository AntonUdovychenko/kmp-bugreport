import SwiftUI
internal import BugReportCore

private let imageInset: CGFloat = 16
private let cropTouchRadius: CGFloat = 24
private let cropMinSize: CGFloat = 48

/// A full-screen editor for marking up an image: freehand pen strokes to circle a problem, and a crop
/// to cut away what does not matter (or what is private). Every step can be undone.
///
/// [onDone] receives a new image with the crop applied and the strokes baked in, or [image] itself
/// when nothing changed; [onCancel] discards everything. Usable on its own, outside a bug report.
/// The rules — undo stack, crop framing, what a drag does — are the shared Kotlin
/// `MarkupEditorState`, the same one the Compose editor drives.
public struct ImageMarkupEditor: View {
    private let image: PlatformImage
    private let penColor: Color
    private let penWidth: CGFloat
    private let onDone: (PlatformImage) -> Void
    private let onCancel: () -> Void
    @StateObject private var model: MarkupModel

    public init(
        image: PlatformImage,
        penColor: Color = BugReportConfig.defaultPenColor,
        penWidth: CGFloat = 4,
        onDone: @escaping (PlatformImage) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.image = image
        self.penColor = penColor
        self.penWidth = penWidth
        self.onDone = onDone
        self.onCancel = onCancel
        _model = StateObject(wrappedValue: MarkupModel(image: image))
    }

    public var body: some View {
        EditorContent(model: model, penColor: penColor, penWidth: penWidth, onDone: onDone, onCancel: onCancel)
            .environment(\.bugReportTexts, .current)
    }
}

@MainActor
final class MarkupModel: ObservableObject {
    let image: PlatformImage
    let bitmap: CGImage?
    let state: MarkupEditorState
    private var observer: StateObserver?
    private var croppedFor: MarkupRect?
    private var cropped: CGImage?

    init(image: PlatformImage) {
        self.image = image
        bitmap = image.bitmap
        state = MarkupEditorState(imageWidth: Int32(bitmap?.width ?? 1), imageHeight: Int32(bitmap?.height ?? 1))
        observer = StateObserver { [weak self] in self?.objectWillChange.send() }
    }

    deinit { observer?.close() }

    /// The visible part of the image, re-cut only when a crop changes it.
    func visibleBitmap(_ visible: MarkupRect) -> CGImage? {
        if croppedFor != visible {
            croppedFor = visible
            cropped = bitmap?.cropping(to: visible.cgRect)
        }
        return cropped
    }

    /// The image with [ops] baked in, or the original when there is nothing to apply.
    func render(_ ops: [MarkupOp]) -> PlatformImage {
        guard let bitmap else { return image }
        let width = CGFloat(bitmap.width), height = CGFloat(bitmap.height)
        let visible = MarkupGeometryKt.visibleRect(ops, width: Float(width), height: Float(height)).snappedTo(width: Float(width), height: Float(height))
        let strokes = ops.compactMap { $0 as? MarkupOpStroke }.filter { !$0.points.isEmpty }
        if strokes.isEmpty && Int(visible.width) == bitmap.width && Int(visible.height) == bitmap.height { return image }

        let outWidth = max(1, Int(visible.width)), outHeight = max(1, Int(visible.height))
        guard let context = CGContext.bitmap(width: outWidth, height: outHeight) else { return image }
        // Core Graphics is y-up; draw the whole image so that the visible part fills the context.
        context.draw(bitmap, in: CGRect(x: -CGFloat(visible.left), y: CGFloat(visible.bottom) - height, width: width, height: height))
        // Then strokes in image pixels, top-down.
        context.translateBy(x: 0, y: CGFloat(outHeight))
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: -CGFloat(visible.left), y: -CGFloat(visible.top))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            let color = CGColor.argb(stroke.colorArgb)
            let points = stroke.points.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
            let lineWidth = CGFloat(stroke.width)
            if points.count == 1 {
                context.setFillColor(color)
                context.fillEllipse(in: CGRect(x: points[0].x - lineWidth / 2, y: points[0].y - lineWidth / 2, width: lineWidth, height: lineWidth))
            } else {
                context.setStrokeColor(color)
                context.setLineWidth(lineWidth)
                context.addLines(between: points)
                context.strokePath()
            }
        }
        guard let output = context.makeImage() else { return image }
        return PlatformImage.fromBitmap(output)
    }
}

private struct EditorContent: View {
    @ObservedObject var model: MarkupModel
    let penColor: Color
    let penWidth: CGFloat
    let onDone: (PlatformImage) -> Void
    let onCancel: () -> Void
    @Environment(\.bugReportTexts) private var texts
    @State private var dragging = false
    @State private var dragTaken = false

    var body: some View {
        let state = model.state
        ZStack {
            // The black background runs under the system bars; the controls and image stay clear of them.
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    MaterialTextButton(title: texts.core.cancel, color: .white, action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    HStack(spacing: 0) {
                        EditorIconButton(systemName: "arrow.uturn.backward", label: texts.core.undo, enabled: state.canUndo) { state.undo() }
                        EditorIconButton(systemName: "arrow.counterclockwise", label: texts.core.reset, enabled: state.canReset) { state.reset() }
                    }
                    Spacer()
                    MaterialTextButton(title: texts.core.done, color: .white) {
                        onDone(model.render(state.finish()))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)

                GeometryReader { proxy in
                    let transform = state.layout(viewWidth: Float(proxy.size.width), viewHeight: Float(proxy.size.height), inset: Float(imageInset))
                    canvas(transform: transform)
                        .contentShape(Rectangle())
                        .gesture(dragGesture(transform: transform))
                }

                Text(state.mode == .draw ? texts.core.drawHint : texts.core.cropHint)
                    .font(Typography.bodySmall)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                HStack(spacing: 12) {
                    ModeButton(systemName: "scribble.variable", label: texts.core.draw, selected: state.mode == .draw) { state.selectDraw() }
                    ModeButton(systemName: "crop", label: texts.core.crop, selected: state.mode == .crop) { state.selectCrop() }
                }
                .padding(.bottom, 12)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func canvas(transform: FitTransform?) -> some View {
        let state = model.state
        let visible = state.visibleRect
        let ops = state.ops
        let current = state.currentStroke
        let mode = state.mode
        let pending = state.pendingCrop
        let bitmap = model.visibleBitmap(visible)
        let pen = penColor
        let penWidth = penWidth
        return Canvas { context, _ in
            guard let transform else { return }
            let destination = transform.destination.cgRect
            if let bitmap {
                context.draw(Image(decorative: bitmap, scale: 1), in: destination)
            }
            var clipped = context
            clipped.clip(to: Path(destination))
            for case let stroke as MarkupOpStroke in ops {
                drawStroke(stroke.points, width: CGFloat(stroke.width), color: Color(argb: stroke.colorArgb), transform: transform, in: &clipped)
            }
            if !current.isEmpty {
                drawStroke(current, width: penWidth / CGFloat(transform.scale), color: pen, transform: transform, in: &clipped)
            }
            if mode == .crop {
                drawCropOverlay(crop: transform.toScreen(rect: pending).cgRect, image: destination, in: &context)
            }
        }
    }

    /// Hand-rolled like the Compose editor: the drag starts where the finger went down (no slop),
    /// so strokes keep their first millimetres and a tap leaves a dot.
    private func dragGesture(transform: FitTransform?) -> some Gesture {
        let state = model.state
        return DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard let transform else { return }
                if !dragging {
                    dragging = true
                    dragTaken = state.startDrag(
                        x: Float(value.startLocation.x), y: Float(value.startLocation.y), transform: transform,
                        penWidth: Float(penWidth), penColorArgb: penColor.argb,
                        touchRadius: Float(cropTouchRadius), minCropSize: Float(cropMinSize)
                    )
                }
                if dragTaken, value.location != value.startLocation {
                    state.drag(x: Float(value.location.x), y: Float(value.location.y))
                }
            }
            .onEnded { _ in
                if dragTaken { state.endDrag() }
                dragging = false
                dragTaken = false
            }
    }
}

private func drawStroke(_ points: [MarkupPoint], width imageWidth: CGFloat, color: Color, transform: FitTransform, in context: inout GraphicsContext) {
    guard let first = points.first else { return }
    let width = imageWidth * CGFloat(transform.scale)
    if points.count == 1 {
        let center = transform.toScreen(point: first).cgPoint
        context.fill(Path(ellipseIn: CGRect(x: center.x - width / 2, y: center.y - width / 2, width: width, height: width)), with: .color(color))
        return
    }
    // Mapped here rather than through Kotlin per point: the transform is a scale and an offset.
    let scale = CGFloat(transform.scale)
    let source = transform.source
    let destination = transform.destination
    var path = Path()
    path.addLines(points.map { point in
        CGPoint(
            x: (CGFloat(point.x) - CGFloat(source.left)) * scale + CGFloat(destination.left),
            y: (CGFloat(point.y) - CGFloat(source.top)) * scale + CGFloat(destination.top)
        )
    })
    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
}

private func drawCropOverlay(crop: CGRect, image: CGRect, in context: inout GraphicsContext) {
    let scrim = Color.black.opacity(0.6)
    context.fill(Path(CGRect(x: image.minX, y: image.minY, width: image.width, height: crop.minY - image.minY)), with: .color(scrim))
    context.fill(Path(CGRect(x: image.minX, y: crop.maxY, width: image.width, height: image.maxY - crop.maxY)), with: .color(scrim))
    context.fill(Path(CGRect(x: image.minX, y: crop.minY, width: crop.minX - image.minX, height: crop.height)), with: .color(scrim))
    context.fill(Path(CGRect(x: crop.maxX, y: crop.minY, width: image.maxX - crop.maxX, height: crop.height)), with: .color(scrim))

    var guides = Path()
    for step in 1...2 {
        let x = crop.minX + crop.width * CGFloat(step) / 3
        let y = crop.minY + crop.height * CGFloat(step) / 3
        guides.move(to: CGPoint(x: x, y: crop.minY)); guides.addLine(to: CGPoint(x: x, y: crop.maxY))
        guides.move(to: CGPoint(x: crop.minX, y: y)); guides.addLine(to: CGPoint(x: crop.maxX, y: y))
    }
    context.stroke(guides, with: .color(.white.opacity(0.45)), lineWidth: 1)
    context.stroke(Path(crop), with: .color(.white), lineWidth: 1)

    // L-shaped corner grips and short edge bars mark what can be dragged.
    let arm = min(20, crop.width / 3, crop.height / 3)
    var grips = Path()
    let corners: [(CGPoint, CGFloat, CGFloat)] = [
        (CGPoint(x: crop.minX, y: crop.minY), 1, 1), (CGPoint(x: crop.maxX, y: crop.minY), -1, 1),
        (CGPoint(x: crop.maxX, y: crop.maxY), -1, -1), (CGPoint(x: crop.minX, y: crop.maxY), 1, -1),
    ]
    for (corner, dx, dy) in corners {
        grips.move(to: CGPoint(x: corner.x + arm * dx, y: corner.y)); grips.addLine(to: corner); grips.addLine(to: CGPoint(x: corner.x, y: corner.y + arm * dy))
    }
    let bar = arm / 2
    grips.move(to: CGPoint(x: crop.midX - bar, y: crop.minY)); grips.addLine(to: CGPoint(x: crop.midX + bar, y: crop.minY))
    grips.move(to: CGPoint(x: crop.midX - bar, y: crop.maxY)); grips.addLine(to: CGPoint(x: crop.midX + bar, y: crop.maxY))
    grips.move(to: CGPoint(x: crop.minX, y: crop.midY - bar)); grips.addLine(to: CGPoint(x: crop.minX, y: crop.midY + bar))
    grips.move(to: CGPoint(x: crop.maxX, y: crop.midY - bar)); grips.addLine(to: CGPoint(x: crop.maxX, y: crop.midY + bar))
    context.stroke(grips, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .square))
}

private struct EditorIconButton: View {
    let systemName: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        MaterialIconButton(systemName: systemName, label: label, enabled: true, color: enabled ? .white : .gray, action: action)
            .disabled(!enabled)
    }
}

private struct ModeButton: View {
    let systemName: String
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemName).font(.system(size: 20)).frame(width: 24, height: 24)
                Text(label).font(Typography.labelMedium)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(selected ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

extension MarkupRect {
    var cgRect: CGRect { CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(width), height: CGFloat(height)) }
}

extension MarkupPoint {
    var cgPoint: CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
}
