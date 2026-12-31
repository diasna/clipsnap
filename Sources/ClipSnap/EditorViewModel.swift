import AppKit
import ClipSnapCore
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

extension AnnotationColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    init(nsColor: NSColor) {
        let converted = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.init(
            red: Double(converted.redComponent),
            green: Double(converted.greenComponent),
            blue: Double(converted.blueComponent),
            alpha: Double(converted.alphaComponent)
        )
    }
}

enum CanvasDragMode {
    case idle
    case drawing(startImagePoint: CGPoint, currentImagePoint: CGPoint)
    case movingBox(boxID: UUID, originalRect: CGRect, startImagePoint: CGPoint)
    case resizingBox(boxID: UUID, handle: ResizeHandle, originalRect: CGRect)
    case movingText(textID: UUID, originalOrigin: CGPoint, startImagePoint: CGPoint)
}

@MainActor
final class CanvasInteractionState: ObservableObject {
    @Published var dragMode: CanvasDragMode = .idle
    var isHoveringCanvas: Bool = false
    var lastTapTime: Date = .distantPast
    var lastTappedID: UUID?
}

enum ToolbarPopover: Equatable {
    case shapes
    case thickness
    case borderColor
    case fill
    case textStyle
}

@MainActor
final class EditorViewModel: ObservableObject {
    @Published private(set) var baseImage: CGImage?
    @Published var annotations: [BoxAnnotation] = []
    @Published var textAnnotations: [TextAnnotation] = []
    @Published var selectedAnnotationID: UUID?
    @Published var selectedTextID: UUID?

    // Inline text editing on the canvas
    @Published var editingTextID: UUID?
    @Published var editingTextDraft: String = ""
    @Published var inlineTextFocusRequestID: UUID = UUID()
    @Published var boxLabelFocusRequestID: UUID = UUID()

    // Active Preview-style toolbar popover (at most one open at a time)
    @Published var activePopover: ToolbarPopover?

    // Styling defaults — vivid Red Box & matching crisp Text
    @Published var strokeColor: AnnotationColor = .red
    @Published var lineWidth: Double = 4.0
    @Published var roundedCorners: Bool = false
    @Published var tintFill: Bool = false
    @Published var textFontSize: Double = 24.0
    @Published var textHasBackground: Bool = true

    // Viewport state
    @Published var fitToWindow: Bool = true
    @Published var zoomScale: CGFloat = 1.0
    @Published var customColor: Color = AnnotationColor.red.swiftUIColor
    @Published var toastMessage: String?
    @Published var errorMessage: String?

    var sliderStartSnapshot: AnnotationSnapshot?
    private var editingOriginalText: String?
    private var editingWasNewText: Bool = false
    private var boxLabelStartSnapshot: AnnotationSnapshot?

    private var history = AnnotationHistory(maxDepth: 50)
    private var toastTask: Task<Void, Never>?
    private let onCommitCopy: (Data, Int, Int) -> Bool
    private let onRequestCloseAfterCopy: () -> Void

    init(
        image: CGImage,
        onCommitCopy: @escaping (Data, Int, Int) -> Bool,
        onRequestCloseAfterCopy: @escaping () -> Void
    ) {
        self.baseImage = image
        self.onCommitCopy = onCommitCopy
        self.onRequestCloseAfterCopy = onRequestCloseAfterCopy
    }

    var hasImage: Bool { baseImage != nil }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    var hasSelection: Bool { selectedAnnotationID != nil || selectedTextID != nil }
    var totalAnnotationCount: Int { annotations.count + textAnnotations.count }

    var currentSnapshot: AnnotationSnapshot {
        AnnotationSnapshot(boxes: annotations, texts: textAnnotations)
    }

    var imagePixelSize: CGSize {
        guard let baseImage else { return .zero }
        return CGSize(width: baseImage.width, height: baseImage.height)
    }

    var currentCornerRadius: Double { roundedCorners ? 10.0 : 0.0 }
    var currentFillOpacity: Double { tintFill ? 0.14 : 0.0 }

    var selectedAnnotation: BoxAnnotation? {
        guard let id = selectedAnnotationID else { return nil }
        return annotations.first(where: { $0.id == id })
    }

    var selectedTextAnnotation: TextAnnotation? {
        guard let id = selectedTextID else { return nil }
        return textAnnotations.first(where: { $0.id == id })
    }

    var isFillActiveForCurrentSelection: Bool {
        if selectedTextID != nil {
            return textHasBackground
        }
        return tintFill
    }

    func togglePopover(_ popover: ToolbarPopover) {
        if activePopover == popover {
            activePopover = nil
        } else {
            activePopover = popover
        }
    }

    /// Inserts a ready-to-move red box in the center of the screenshot (Preview-style action).
    func insertCenteredBox(rounded: Bool? = nil) {
        if let rounded {
            roundedCorners = rounded
        }
        activePopover = nil
        let size = imagePixelSize
        guard size.width > 0, size.height > 0 else { return }
        let boxW = min(max(120, size.width * 0.28), size.width * 0.7)
        let boxH = min(max(80, size.height * 0.22), size.height * 0.7)
        let offset = CGFloat(annotations.count % 5) * 18.0
        let originX = min(max(12, (size.width - boxW) / 2 + offset), max(12, size.width - boxW - 12))
        let originY = min(max(12, (size.height - boxH) / 2 + offset), max(12, size.height - boxH - 12))
        let rect = CGRect(x: originX, y: originY, width: boxW, height: boxH)
        addBox(makeNewBox(rect: rect))
    }

    /// Inserts an inline-editable text box — placed right on top of the selected box if one is selected,
    /// or centered on the screenshot if standalone.
    func insertNewTextSmart() {
        activePopover = nil
        let size = imagePixelSize
        guard size.width > 0, size.height > 0 else { return }

        if let box = selectedAnnotation {
            let point = CGPoint(
                x: box.rect.minX + 10,
                y: box.rect.minY + 10
            )
            beginNewText(at: point)
        } else {
            let offset = CGFloat(textAnnotations.count % 5) * 24.0
            let point = CGPoint(
                x: max(20, size.width * 0.42 + offset),
                y: max(20, size.height * 0.45 + offset)
            )
            beginNewText(at: point)
        }
    }

    func releaseImageMemory() {
        baseImage = nil
        annotations = []
        textAnnotations = []
        selectedAnnotationID = nil
        selectedTextID = nil
        editingTextID = nil
        editingTextDraft = ""
        history.clear()
        toastTask?.cancel()
        toastTask = nil
    }

    // MARK: - Box Mutations

    func makeNewBox(rect: CGRect) -> BoxAnnotation {
        BoxAnnotation(
            rect: rect,
            strokeColor: strokeColor,
            lineWidth: lineWidth,
            cornerRadius: currentCornerRadius,
            fillOpacity: currentFillOpacity
        )
    }

    func addBox(_ box: BoxAnnotation) {
        commitInlineTextEditing()
        history.recordSnapshot(currentSnapshot)
        annotations.append(box)
        selectedTextID = nil
        selectedAnnotationID = box.id
    }

    func recordUndoCheckpoint() {
        history.recordSnapshot(currentSnapshot)
    }

    func updateBoxRect(id: UUID, rect: CGRect) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[idx].rect = rect.standardized
    }

    func beginEditingBoxLabel(id: UUID) {
        selectBox(id: id)
        boxLabelStartSnapshot = currentSnapshot
        activePopover = .textStyle
        boxLabelFocusRequestID = UUID()
    }

    func updateSelectedBoxLabel(_ newLabel: String) {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        if boxLabelStartSnapshot == nil {
            boxLabelStartSnapshot = currentSnapshot
        }
        annotations[idx].label = newLabel
    }

    func commitBoxLabelEdit() {
        if let start = boxLabelStartSnapshot, start != currentSnapshot {
            history.recordSnapshot(start)
        }
        boxLabelStartSnapshot = nil
    }

    func selectBox(id: UUID?) {
        commitInlineTextEditing()
        commitBoxLabelEdit()
        selectedTextID = nil
        selectedAnnotationID = id
        if let box = selectedAnnotation {
            strokeColor = box.strokeColor
            lineWidth = box.lineWidth
            roundedCorners = box.cornerRadius > 0.5
            tintFill = box.fillOpacity > 0.01
        }
    }

    // MARK: - Text Mutations

    func beginNewText(at imagePoint: CGPoint) {
        commitInlineTextEditing()
        commitBoxLabelEdit()

        let bounds = imagePixelSize
        let clampedOrigin = CGPoint(
            x: max(4, min(imagePoint.x, max(4, bounds.width - 80))),
            y: max(4, min(imagePoint.y, max(4, bounds.height - 32)))
        )

        let newText = TextAnnotation(
            origin: clampedOrigin,
            text: "",
            color: strokeColor,
            fontSize: textFontSize,
            hasBackground: textHasBackground
        )
        textAnnotations.append(newText)
        selectedAnnotationID = nil
        selectedTextID = newText.id
        editingTextID = newText.id
        editingTextDraft = ""
        editingOriginalText = nil
        editingWasNewText = true
        inlineTextFocusRequestID = UUID()
    }

    func beginEditingExistingText(id: UUID) {
        if editingTextID == id { return }
        commitInlineTextEditing()
        commitBoxLabelEdit()

        guard let existing = textAnnotations.first(where: { $0.id == id }) else { return }
        selectText(id: id)
        editingTextID = id
        editingTextDraft = existing.text
        editingOriginalText = existing.text
        editingWasNewText = false
        inlineTextFocusRequestID = UUID()
    }

    func commitInlineTextEditing() {
        guard let id = editingTextID else { return }
        let trimmed = editingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        editingTextID = nil

        guard let idx = textAnnotations.firstIndex(where: { $0.id == id }) else {
            editingOriginalText = nil
            editingWasNewText = false
            return
        }

        if trimmed.isEmpty {
            if !editingWasNewText {
                var previous = textAnnotations
                previous[idx].text = editingOriginalText ?? ""
                history.recordSnapshot(AnnotationSnapshot(boxes: annotations, texts: previous))
            }
            textAnnotations.remove(at: idx)
            if selectedTextID == id {
                selectedTextID = nil
            }
        } else {
            if editingWasNewText {
                var previous = textAnnotations
                previous.remove(at: idx)
                history.recordSnapshot(AnnotationSnapshot(boxes: annotations, texts: previous))
            } else if let original = editingOriginalText, original != editingTextDraft {
                var previous = textAnnotations
                previous[idx].text = original
                history.recordSnapshot(AnnotationSnapshot(boxes: annotations, texts: previous))
            }
            textAnnotations[idx].text = editingTextDraft
            selectedTextID = id
        }

        editingOriginalText = nil
        editingWasNewText = false
    }

    func cancelInlineTextEditing() {
        guard let id = editingTextID else { return }
        editingTextID = nil
        if let idx = textAnnotations.firstIndex(where: { $0.id == id }) {
            if editingWasNewText {
                textAnnotations.remove(at: idx)
                if selectedTextID == id { selectedTextID = nil }
            } else if let original = editingOriginalText {
                textAnnotations[idx].text = original
            }
        }
        editingOriginalText = nil
        editingWasNewText = false
    }

    func selectText(id: UUID?) {
        if editingTextID != nil && editingTextID != id {
            commitInlineTextEditing()
        }
        commitBoxLabelEdit()
        selectedAnnotationID = nil
        selectedTextID = id
        if let item = selectedTextAnnotation {
            strokeColor = item.color
            textFontSize = item.fontSize
            textHasBackground = item.hasBackground
        }
    }

    func updateTextOrigin(id: UUID, origin: CGPoint) {
        guard let idx = textAnnotations.firstIndex(where: { $0.id == id }) else { return }
        textAnnotations[idx].origin = origin
    }

    func deselectAll() {
        commitInlineTextEditing()
        commitBoxLabelEdit()
        selectedAnnotationID = nil
        selectedTextID = nil
    }

    // MARK: - Shared Style Controls

    func applyColor(_ color: AnnotationColor) {
        strokeColor = color
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }),
           annotations[idx].strokeColor != color {
            history.recordSnapshot(currentSnapshot)
            annotations[idx].strokeColor = color
        } else if let id = selectedTextID,
                  let idx = textAnnotations.firstIndex(where: { $0.id == id }),
                  textAnnotations[idx].color != color {
            history.recordSnapshot(currentSnapshot)
            textAnnotations[idx].color = color
        }
    }

    func applyLineWidth(_ width: Double) {
        let clamped = min(max(1.0, width), 24.0)
        lineWidth = clamped
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }),
           abs(annotations[idx].lineWidth - clamped) > 0.01 {
            annotations[idx].lineWidth = clamped
        }
    }

    func applyTextFontSize(_ size: Double) {
        let clamped = min(max(12.0, size), 72.0)
        textFontSize = clamped
        if let id = selectedTextID,
           let idx = textAnnotations.firstIndex(where: { $0.id == id }),
           abs(textAnnotations[idx].fontSize - clamped) > 0.01 {
            textAnnotations[idx].fontSize = clamped
        }
    }

    func commitSliderChange(previousSnapshot: AnnotationSnapshot) {
        if previousSnapshot != currentSnapshot {
            history.recordSnapshot(previousSnapshot)
        }
    }

    func setRoundedCorners(_ enabled: Bool) {
        roundedCorners = enabled
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(currentSnapshot)
            annotations[idx].cornerRadius = currentCornerRadius
        }
    }

    func setTintFill(_ enabled: Bool) {
        tintFill = enabled
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(currentSnapshot)
            annotations[idx].fillOpacity = currentFillOpacity
        }
    }

    func setTextBackground(_ enabled: Bool) {
        textHasBackground = enabled
        if let id = selectedTextID,
           let idx = textAnnotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(currentSnapshot)
            textAnnotations[idx].hasBackground = textHasBackground
        }
    }

    func toggleRoundedCorners() {
        setRoundedCorners(!roundedCorners)
    }

    func toggleTintFill() {
        setTintFill(!tintFill)
    }

    func toggleTextBackground() {
        setTextBackground(!textHasBackground)
    }

    func deleteSelected() {
        commitInlineTextEditing()
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(currentSnapshot)
            annotations.remove(at: idx)
            selectedAnnotationID = nil
        } else if let id = selectedTextID,
                  let idx = textAnnotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(currentSnapshot)
            textAnnotations.remove(at: idx)
            selectedTextID = nil
        }
    }

    func clearAllAnnotations() {
        commitInlineTextEditing()
        commitBoxLabelEdit()
        guard totalAnnotationCount > 0 else { return }
        history.recordSnapshot(currentSnapshot)
        annotations.removeAll()
        textAnnotations.removeAll()
        selectedAnnotationID = nil
        selectedTextID = nil
        showToast("Cleared all annotations")
    }

    func undo() {
        commitInlineTextEditing()
        commitBoxLabelEdit()
        guard let previous = history.undo(current: currentSnapshot) else { return }
        annotations = previous.boxes
        textAnnotations = previous.texts
        if let sel = selectedAnnotationID, !annotations.contains(where: { $0.id == sel }) {
            selectedAnnotationID = nil
        }
        if let selT = selectedTextID, !textAnnotations.contains(where: { $0.id == selT }) {
            selectedTextID = nil
        }
    }

    func redo() {
        commitInlineTextEditing()
        commitBoxLabelEdit()
        guard let next = history.redo(current: currentSnapshot) else { return }
        annotations = next.boxes
        textAnnotations = next.texts
        if let sel = selectedAnnotationID, !annotations.contains(where: { $0.id == sel }) {
            selectedAnnotationID = nil
        }
        if let selT = selectedTextID, !textAnnotations.contains(where: { $0.id == selT }) {
            selectedTextID = nil
        }
    }

    // MARK: - Zoom

    func zoomIn() {
        fitToWindow = false
        zoomScale = min(zoomScale * 1.25, 4.0)
    }

    func zoomOut() {
        fitToWindow = false
        zoomScale = max(zoomScale / 1.25, 0.15)
    }

    func zoomActualSize() {
        fitToWindow = false
        zoomScale = 1.0
    }

    func zoomFit() {
        fitToWindow = true
    }

    // MARK: - Export

    func copyToClipboardAndClose() {
        commitInlineTextEditing()
        commitBoxLabelEdit()

        let copied = autoreleasepool { () -> Bool in
            guard let baseImage,
                  let rendered = AnnotationRenderer.render(
                      baseImage: baseImage,
                      annotations: annotations,
                      texts: textAnnotations
                  ),
                  let pngData = AnnotationRenderer.pngData(from: rendered) else {
                return false
            }
            return onCommitCopy(pngData, rendered.width, rendered.height)
        }

        if copied {
            releaseImageMemory()
            onRequestCloseAfterCopy()
        } else {
            showToast("Nothing to copy")
        }
    }

    func saveImagePanel() {
        commitInlineTextEditing()
        commitBoxLabelEdit()
        guard baseImage != nil else { return }

        let panel = NSSavePanel()
        panel.title = "Save Annotated Screenshot"
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        panel.nameFieldStringValue = "ClipSnap-\(formatter.string(from: Date())).png"

        if panel.runModal() == .OK, let url = panel.url {
            var saveError: String?
            autoreleasepool {
                guard let baseImage,
                      let rendered = AnnotationRenderer.render(
                          baseImage: baseImage,
                          annotations: annotations,
                          texts: textAnnotations
                      ) else {
                    saveError = "Failed to render annotated image."
                    return
                }

                let ext = url.pathExtension.lowercased()
                let outputData = (ext == "jpg" || ext == "jpeg")
                    ? AnnotationRenderer.jpegData(from: rendered)
                    : AnnotationRenderer.pngData(from: rendered)

                guard let data = outputData else {
                    saveError = "Failed to encode image."
                    return
                }

                do {
                    try data.write(to: url, options: .atomic)
                } catch {
                    saveError = "Could not save file: \(error.localizedDescription)"
                }
            }

            if let saveError {
                errorMessage = saveError
            } else {
                showToast("Saved \(url.lastPathComponent)")
            }
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.toastMessage = nil
            }
        }
    }
}
