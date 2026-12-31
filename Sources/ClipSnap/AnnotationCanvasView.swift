import AppKit
import ClipSnapCore
import SwiftUI

struct AnnotationCanvasView: View {
    @ObservedObject var viewModel: EditorViewModel
    @StateObject private var interaction = CanvasInteractionState()
    @FocusState private var isInlineTextFocused: Bool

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
            // 1. Base screenshot
            Image(decorative: baseImage, scale: 1.0, orientation: .up)
                .resizable()
                .interpolation(.high)
                .frame(width: canvasSize.width, height: canvasSize.height)
                .allowsHitTesting(false)

            // 2. Vector boxes + live drag preview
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

            // 3. Attached box label badges (matches CoreGraphics export 1:1)
            ForEach(viewModel.annotations) { box in
                let trimmed = box.label.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    boxLabelBadge(for: box, text: trimmed, scale: scale, imageSize: imageSize)
                        .allowsHitTesting(false)
                }
            }

            // 4. Standalone text annotations
            ForEach(viewModel.textAnnotations) { item in
                if viewModel.editingTextID != item.id {
                    standaloneTextBadge(
                        for: item,
                        scale: scale,
                        isSelected: viewModel.selectedTextID == item.id
                    )
                    .allowsHitTesting(false)
                }
            }

            // 5. Box selection outline & 8 resize handles
            if let selected = viewModel.selectedAnnotation {
                selectionOverlay(for: selected, scale: scale)
                    .allowsHitTesting(false)
            }

            // 6. Live pixel size badge while drawing a box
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

            // 7. Inline editable TextField right on the canvas when editing a standalone text annotation
            if let editingID = viewModel.editingTextID,
               let editingItem = viewModel.textAnnotations.first(where: { $0.id == editingID }) {
                inlineTextEditor(for: editingItem, scale: scale, canvasSize: canvasSize)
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
        .onChange(of: viewModel.inlineTextFocusRequestID) { _, _ in
            DispatchQueue.main.async {
                isInlineTextFocused = true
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
            case .text:   NSCursor.iBeam.set()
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
    private func boxLabelBadge(
        for box: BoxAnnotation,
        text: String,
        scale: CGFloat,
        imageSize: CGSize
    ) -> some View {
        let labelFontSize = max(14.0, min(24.0, 12.0 + box.lineWidth * 1.4))
        let badgeSize = AnnotationRenderer.measureText(text, fontSize: labelFontSize, hasBackground: true)
        let halfStroke = CGFloat(box.lineWidth) / 2.0
        let preferredY = box.rect.minY - halfStroke - badgeSize.height - 2
        let badgeY = preferredY >= 2 ? preferredY : min(box.rect.minY + halfStroke + 2, max(0, imageSize.height - badgeSize.height))
        let badgeX = min(max(0, box.rect.minX - halfStroke), max(0, imageSize.width - badgeSize.width))

        let viewFontSize = max(9.0, CGFloat(labelFontSize) * scale)
        let padX = max(4, CGFloat(labelFontSize) * 0.42 * scale)
        let padY = max(2, CGFloat(labelFontSize) * 0.22 * scale)
        let fgColor: Color = box.strokeColor.luminance > 0.62 ? .black : .white

        Text(verbatim: text)
            .font(.system(size: viewFontSize, weight: .bold))
            .foregroundColor(fgColor)
            .padding(.horizontal, padX)
            .padding(.vertical, padY)
            .background(
                RoundedRectangle(cornerRadius: max(3, 6 * scale), style: .continuous)
                    .fill(box.strokeColor.swiftUIColor)
            )
            .offset(x: badgeX * scale, y: badgeY * scale)
    }

    @ViewBuilder
    private func standaloneTextBadge(
        for item: TextAnnotation,
        scale: CGFloat,
        isSelected: Bool
    ) -> some View {
        let viewFontSize = max(10.0, CGFloat(item.fontSize) * scale)
        let padX = item.hasBackground ? max(5, CGFloat(item.fontSize) * 0.42 * scale) : max(3, 4 * scale)
        let padY = item.hasBackground ? max(2.5, CGFloat(item.fontSize) * 0.22 * scale) : max(2, 2 * scale)

        let bgColor: Color? = item.hasBackground
            ? (item.color.luminance > 0.65
                ? Color(.sRGB, red: 0.08, green: 0.08, blue: 0.1, opacity: 0.86)
                : item.color.swiftUIColor)
            : nil
        let fgColor: Color = item.hasBackground
            ? (item.color.luminance > 0.65
                ? item.color.swiftUIColor
                : (item.color.luminance > 0.58 ? .black : .white))
            : item.color.swiftUIColor

        Text(verbatim: item.text)
            .font(.system(size: viewFontSize, weight: .bold))
            .foregroundColor(fgColor)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, padX)
            .padding(.vertical, padY)
            .background(
                Group {
                    if let bgColor {
                        RoundedRectangle(cornerRadius: max(3, min(8, CGFloat(item.fontSize) * 0.3) * scale), style: .continuous)
                            .fill(bgColor)
                    }
                }
            )
            .overlay(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .padding(-3)
                    }
                }
            )
            .offset(x: item.origin.x * scale, y: item.origin.y * scale)
    }

    @ViewBuilder
    private func inlineTextEditor(
        for item: TextAnnotation,
        scale: CGFloat,
        canvasSize: CGSize
    ) -> some View {
        let viewFontSize = max(12.0, min(32.0, CGFloat(item.fontSize) * scale))
        let x = min(max(4, item.origin.x * scale), max(4, canvasSize.width - 190))
        let y = min(max(4, item.origin.y * scale), max(4, canvasSize.height - 36))

        let bgColor: Color = item.hasBackground
            ? (item.color.luminance > 0.65
                ? Color(.sRGB, red: 0.08, green: 0.08, blue: 0.1, opacity: 0.92)
                : item.color.swiftUIColor)
            : Color.black.opacity(0.72)
        let fgColor: Color = item.hasBackground
            ? (item.color.luminance > 0.65
                ? item.color.swiftUIColor
                : (item.color.luminance > 0.58 ? .black : .white))
            : item.color.swiftUIColor

        TextField("Type text…", text: $viewModel.editingTextDraft)
            .textFieldStyle(.plain)
            .font(.system(size: viewFontSize, weight: .bold))
            .foregroundColor(fgColor)
            .focused($isInlineTextFocused)
            .onSubmit {
                viewModel.commitInlineTextEditing()
            }
            .frame(minWidth: 140, idealWidth: 200, maxWidth: 380)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(bgColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.white.opacity(0.85), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 2)
            .offset(x: x, y: y)
            .onAppear {
                DispatchQueue.main.async {
                    isInlineTextFocused = true
                }
            }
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

        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(0.75)))
            .position(x: x, y: y)
    }

    // MARK: - Hit Testing & Gestures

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

    private func hitText(imagePoint: CGPoint, scale: CGFloat) -> TextAnnotation? {
        let tolerance = max(6.0, 8.0 / scale)
        for item in viewModel.textAnnotations.reversed() {
            let measured = AnnotationRenderer.measureText(
                item.text,
                fontSize: item.fontSize,
                hasBackground: item.hasBackground
            )
            let rect = CGRect(origin: item.origin, size: measured).insetBy(dx: -tolerance, dy: -tolerance)
            if rect.contains(imagePoint) {
                return item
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

        // If currently editing inline text, clicking elsewhere commits on gesture end.
        if viewModel.editingTextID != nil {
            return
        }

        if case .idle = interaction.dragMode {
            if viewModel.activeTool == .text {
                // Text tool handles placement/editing on tap end (or dragging existing text).
                if let hitTextItem = hitText(imagePoint: startImagePt, scale: scale) {
                    viewModel.selectText(id: hitTextItem.id)
                    viewModel.recordUndoCheckpoint()
                    interaction.dragMode = .movingText(
                        textID: hitTextItem.id,
                        originalOrigin: hitTextItem.origin,
                        startImagePoint: startImagePt
                    )
                }
                return
            }

            if let (boxID, handle, originalRect) = hitResizeHandle(viewPoint: startViewPt, scale: scale) {
                viewModel.recordUndoCheckpoint()
                interaction.dragMode = .resizingBox(boxID: boxID, handle: handle, originalRect: originalRect)
            } else if viewModel.activeTool == .select {
                if let hitTextItem = hitText(imagePoint: startImagePt, scale: scale) {
                    viewModel.selectText(id: hitTextItem.id)
                    viewModel.recordUndoCheckpoint()
                    interaction.dragMode = .movingText(
                        textID: hitTextItem.id,
                        originalOrigin: hitTextItem.origin,
                        startImagePoint: startImagePt
                    )
                } else if let hit = hitBox(imagePoint: startImagePt, scale: scale) {
                    viewModel.selectBox(id: hit.id)
                    viewModel.recordUndoCheckpoint()
                    interaction.dragMode = .movingBox(boxID: hit.id, originalRect: hit.rect, startImagePoint: startImagePt)
                } else {
                    viewModel.deselectAll()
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
        case .movingBox(let boxID, let originalRect, let originPt):
            let dx = currentImagePt.x - originPt.x
            let dy = currentImagePt.y - originPt.y
            let clampedX = min(max(0, originalRect.origin.x + dx), max(0, imageSize.width - originalRect.width))
            let clampedY = min(max(0, originalRect.origin.y + dy), max(0, imageSize.height - originalRect.height))
            viewModel.updateBoxRect(
                id: boxID,
                rect: CGRect(x: clampedX, y: clampedY, width: originalRect.width, height: originalRect.height)
            )
        case .resizingBox(let boxID, let handle, let originalRect):
            let resized = handle.resizedRect(from: originalRect, to: currentImagePt, minSize: 8.0, bounds: imageSize)
            viewModel.updateBoxRect(id: boxID, rect: resized)
        case .movingText(let textID, let originalOrigin, let originPt):
            let dx = currentImagePt.x - originPt.x
            let dy = currentImagePt.y - originPt.y
            let clampedX = min(max(0, originalOrigin.x + dx), max(0, imageSize.width - 24))
            let clampedY = min(max(0, originalOrigin.y + dy), max(0, imageSize.height - 20))
            viewModel.updateTextOrigin(id: textID, origin: CGPoint(x: clampedX, y: clampedY))
        }
    }

    private func handleDragEnded(value: DragGesture.Value, scale: CGFloat, imageSize: CGSize) {
        let modeAtEnd = interaction.dragMode
        interaction.dragMode = .idle

        let startPt = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
        let endPt = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
        let dragDistance = hypot(value.location.x - value.startLocation.x, value.location.y - value.startLocation.y)

        if viewModel.editingTextID != nil {
            viewModel.commitInlineTextEditing()
            return
        }

        // Text tool: click anywhere (standalone or on top of a box) to create or edit text.
        if viewModel.activeTool == .text {
            if dragDistance < 5 {
                if let existing = hitText(imagePoint: startPt, scale: scale) {
                    viewModel.beginEditingExistingText(id: existing.id)
                } else {
                    viewModel.beginNewText(at: startPt)
                }
            }
            return
        }

        // Check double-click in Select or Box mode for quick editing of text or box label.
        if dragDistance < 5 {
            let now = Date()
            if let hitTextItem = hitText(imagePoint: startPt, scale: scale) {
                let isDoubleTap = interaction.lastTappedID == hitTextItem.id && now.timeIntervalSince(interaction.lastTapTime) < 0.35
                interaction.lastTappedID = hitTextItem.id
                interaction.lastTapTime = now
                if isDoubleTap {
                    viewModel.beginEditingExistingText(id: hitTextItem.id)
                } else {
                    viewModel.selectText(id: hitTextItem.id)
                }
                return
            }

            if let hitBoxItem = hitBox(imagePoint: startPt, scale: scale) {
                let isDoubleTap = interaction.lastTappedID == hitBoxItem.id && now.timeIntervalSince(interaction.lastTapTime) < 0.35
                interaction.lastTappedID = hitBoxItem.id
                interaction.lastTapTime = now
                if isDoubleTap {
                    viewModel.beginEditingBoxLabel(id: hitBoxItem.id)
                } else {
                    viewModel.selectBox(id: hitBoxItem.id)
                }
                return
            }

            interaction.lastTappedID = nil
            viewModel.deselectAll()
            return
        }

        if case .drawing(let drawStart, _) = modeAtEnd {
            let rect = BoxAnnotation.normalizedRect(from: drawStart, to: endPt, clampedTo: imageSize)
            if rect.width >= 4.0 && rect.height >= 4.0 {
                viewModel.addBox(viewModel.makeNewBox(rect: rect))
            }
        }
    }
}
