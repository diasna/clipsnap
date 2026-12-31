import AppKit
import ClipSnapCore
import SwiftUI

struct AnnotationCanvasView: View {
    @ObservedObject var viewModel: EditorViewModel
    @StateObject private var interaction = CanvasInteractionState()

    private let handleVisualSize: CGFloat = 10
    private let handleHitRadius: CGFloat = 11

    var body: some View {
        GeometryReader { viewportGeo in
            if let baseImage = viewModel.baseImage, viewModel.imagePixelSize.width > 0 {
                let imageSize = viewModel.imagePixelSize
                let scale = effectiveScale(for: imageSize, in: viewportGeo.size)
                let canvasWidth = max(1, imageSize.width * scale)
                let canvasHeight = max(1, imageSize.height * scale)

                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    ZStack {
                        canvasSurface(
                            baseImage: baseImage,
                            imageSize: imageSize,
                            scale: scale,
                            canvasSize: CGSize(width: canvasWidth, height: canvasHeight)
                        )
                    }
                    .frame(
                        minWidth: max(viewportGeo.size.width, canvasWidth + 64),
                        minHeight: max(viewportGeo.size.height, canvasHeight + 64)
                    )
                }
                .background(Color(nsColor: .underPageBackgroundColor))
                .onChange(of: viewModel.fitToWindow) { _, isFit in
                    if isFit {
                        viewModel.zoomScale = scale
                    }
                }
                .onChange(of: viewportGeo.size) { _, newSize in
                    if viewModel.fitToWindow {
                        viewModel.zoomScale = computeFitScale(for: imageSize, in: newSize)
                    }
                }
            }
        }
    }

    private func computeFitScale(for imageSize: CGSize, in viewportSize: CGSize) -> CGFloat {
        let padding: CGFloat = 64
        let availW = max(120, viewportSize.width - padding)
        let availH = max(120, viewportSize.height - padding)
        let rawScale = min(availW / imageSize.width, availH / imageSize.height)
        return min(max(rawScale, 0.1), 1.5)
    }

    private func effectiveScale(for imageSize: CGSize, in viewportSize: CGSize) -> CGFloat {
        viewModel.fitToWindow ? computeFitScale(for: imageSize, in: viewportSize) : viewModel.zoomScale
    }

    @ViewBuilder
    private func canvasSurface(
        baseImage: CGImage,
        imageSize: CGSize,
        scale: CGFloat,
        canvasSize: CGSize
    ) -> some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: baseImage, scale: 1.0, orientation: .up)
                .resizable()
                .interpolation(.high)
                .frame(width: canvasSize.width, height: canvasSize.height)
                .allowsHitTesting(false)

            Canvas { context, _ in
                for box in viewModel.annotations {
                    drawBox(box, scale: scale, in: &context)
                }

                if case .drawing(let startPt, let currentPt) = interaction.dragMode {
                    let previewRect = BoxAnnotation.normalizedRect(
                        from: startPt,
                        to: currentPt,
                        clampedTo: imageSize
                    )
                    if previewRect.width >= 1 || previewRect.height >= 1 {
                        let previewBox = viewModel.makeNewBox(rect: previewRect)
                        drawBox(previewBox, scale: scale, in: &context)
                    }
                }
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
            .allowsHitTesting(false)

            if let selected = viewModel.selectedAnnotation {
                selectionOverlay(for: selected, scale: scale)
                    .allowsHitTesting(false)
            }

            if case .drawing(let startPt, let currentPt) = interaction.dragMode {
                let previewRect = BoxAnnotation.normalizedRect(
                    from: startPt,
                    to: currentPt,
                    clampedTo: imageSize
                )
                if previewRect.width >= 4 && previewRect.height >= 4 {
                    dimensionBadge(for: previewRect, scale: scale, canvasSize: canvasSize)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .background(Color.black.opacity(0.05))
        .overlay(
            Rectangle()
                .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.24), radius: 12, x: 0, y: 5)
        .contentShape(Rectangle())
        .onHover { hovering in
            interaction.isHoveringCanvas = hovering
            updateCursor(hovering: hovering)
        }
        .onChange(of: viewModel.activeTool) { _, _ in
            if interaction.isHoveringCanvas {
                updateCursor(hovering: true)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    handleDragChanged(value: value, scale: scale, imageSize: imageSize)
                }
                .onEnded { value in
                    handleDragEnded(value: value, scale: scale, imageSize: imageSize)
                }
        )
    }

    private func updateCursor(hovering: Bool) {
        if hovering {
            switch viewModel.activeTool {
            case .box:    NSCursor.crosshair.set()
            case .select: NSCursor.arrow.set()
            }
        } else {
            NSCursor.arrow.set()
        }
    }

    private func drawBox(_ box: BoxAnnotation, scale: CGFloat, in context: inout GraphicsContext) {
        let viewRect = CGRect(
            x: box.rect.minX * scale,
            y: box.rect.minY * scale,
            width: box.rect.width * scale,
            height: box.rect.height * scale
        )

        let radius = min(CGFloat(box.cornerRadius) * scale, viewRect.width / 2, viewRect.height / 2)
        let path = radius > 0.5 ? Path(roundedRect: viewRect, cornerRadius: radius) : Path(viewRect)

        if box.fillOpacity > 0.001 {
            let fill = Color(
                .sRGB,
                red: box.strokeColor.red,
                green: box.strokeColor.green,
                blue: box.strokeColor.blue,
                opacity: box.fillOpacity
            )
            context.fill(path, with: .color(fill))
        }

        let strokeWidth = max(1.0, CGFloat(box.lineWidth) * scale)
        let style = StrokeStyle(
            lineWidth: strokeWidth,
            lineCap: .round,
            lineJoin: radius > 0.5 ? .round : .miter
        )
        context.stroke(path, with: .color(box.strokeColor.swiftUIColor), style: style)
    }

    @ViewBuilder
    private func selectionOverlay(for box: BoxAnnotation, scale: CGFloat) -> some View {
        let viewRect = CGRect(
            x: box.rect.minX * scale,
            y: box.rect.minY * scale,
            width: box.rect.width * scale,
            height: box.rect.height * scale
        )

        ZStack(alignment: .topLeading) {
            Rectangle()
                .stroke(Color.accentColor.opacity(0.9), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .frame(width: max(1, viewRect.width), height: max(1, viewRect.height))
                .position(x: viewRect.midX, y: viewRect.midY)

            ForEach(ResizeHandle.allCases, id: \.self) { handle in
                let pt = handle.position(in: viewRect)
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(Color.accentColor, lineWidth: 1.6))
                    .shadow(color: .black.opacity(0.25), radius: 1.5, x: 0, y: 1)
                    .frame(width: handleVisualSize, height: handleVisualSize)
                    .position(x: pt.x, y: pt.y)
            }
        }
    }

    @ViewBuilder
    private func dimensionBadge(for imageRect: CGRect, scale: CGFloat, canvasSize: CGSize) -> some View {
        let text = "\(Int(imageRect.width.rounded())) × \(Int(imageRect.height.rounded())) px"
        let x = min(max(44, imageRect.midX * scale), max(44, canvasSize.width - 44))
        let y = max(16, imageRect.minY * scale - 16)

        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .position(x: x, y: y)
    }

    // MARK: - Gesture Handling

    private func hitResizeHandle(viewPoint: CGPoint, scale: CGFloat) -> (UUID, ResizeHandle, CGRect)? {
        guard let selected = viewModel.selectedAnnotation else { return nil }
        let viewRect = CGRect(
            x: selected.rect.minX * scale,
            y: selected.rect.minY * scale,
            width: selected.rect.width * scale,
            height: selected.rect.height * scale
        )

        for handle in ResizeHandle.allCases {
            let hp = handle.position(in: viewRect)
            if hypot(viewPoint.x - hp.x, viewPoint.y - hp.y) <= handleHitRadius {
                return (selected.id, handle, selected.rect)
            }
        }
        return nil
    }

    private func hitBox(imagePoint: CGPoint, scale: CGFloat) -> BoxAnnotation? {
        let tolerance = max(8.0, 10.0 / scale)
        for box in viewModel.annotations.reversed() {
            if box.hitTest(point: imagePoint, tolerance: tolerance) {
                return box
            }
        }
        return nil
    }

    private func handleDragChanged(value: DragGesture.Value, scale: CGFloat, imageSize: CGSize) {
        let startViewPt = value.startLocation
        let currentViewPt = value.location
        let startImagePt = CGPoint(x: startViewPt.x / scale, y: startViewPt.y / scale)
        let currentImagePt = CGPoint(x: currentViewPt.x / scale, y: currentViewPt.y / scale)

        if case .idle = interaction.dragMode {
            if let (boxID, handle, originalRect) = hitResizeHandle(viewPoint: startViewPt, scale: scale) {
                viewModel.recordUndoCheckpoint()
                interaction.dragMode = .resizing(boxID: boxID, handle: handle, originalRect: originalRect)
            } else if viewModel.activeTool == .select {
                if let hit = hitBox(imagePoint: startImagePt, scale: scale) {
                    viewModel.selectBox(id: hit.id)
                    viewModel.recordUndoCheckpoint()
                    interaction.dragMode = .moving(boxID: hit.id, originalRect: hit.rect, startImagePoint: startImagePt)
                } else {
                    viewModel.selectBox(id: nil)
                }
            } else {
                interaction.dragMode = .drawing(startImagePoint: startImagePt, currentImagePoint: currentImagePt)
            }
        }

        switch interaction.dragMode {
        case .idle:
            break
        case .drawing(let startPt, _):
            interaction.dragMode = .drawing(startImagePoint: startPt, currentImagePoint: currentImagePt)
        case .moving(let boxID, let originalRect, let originPt):
            let dx = currentImagePt.x - originPt.x
            let dy = currentImagePt.y - originPt.y
            let clampedX = min(max(0, originalRect.origin.x + dx), max(0, imageSize.width - originalRect.width))
            let clampedY = min(max(0, originalRect.origin.y + dy), max(0, imageSize.height - originalRect.height))
            viewModel.updateBoxRect(
                id: boxID,
                rect: CGRect(x: clampedX, y: clampedY, width: originalRect.width, height: originalRect.height)
            )
        case .resizing(let boxID, let handle, let originalRect):
            let resized = handle.resizedRect(from: originalRect, to: currentImagePt, minSize: 8.0, bounds: imageSize)
            viewModel.updateBoxRect(id: boxID, rect: resized)
        }
    }

    private func handleDragEnded(value: DragGesture.Value, scale: CGFloat, imageSize: CGSize) {
        defer { interaction.dragMode = .idle }

        if case .drawing(let startPt, _) = interaction.dragMode {
            let endPt = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
            let rect = BoxAnnotation.normalizedRect(from: startPt, to: endPt, clampedTo: imageSize)

            if rect.width >= 4.0 && rect.height >= 4.0 {
                viewModel.addBox(viewModel.makeNewBox(rect: rect))
            } else if let hit = hitBox(imagePoint: startPt, scale: scale) {
                viewModel.selectBox(id: hit.id)
            } else {
                viewModel.selectBox(id: nil)
            }
        }
    }
}
