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
    case moving(boxID: UUID, originalRect: CGRect, startImagePoint: CGPoint)
    case resizing(boxID: UUID, handle: ResizeHandle, originalRect: CGRect)
}

@MainActor
final class CanvasInteractionState: ObservableObject {
    @Published var dragMode: CanvasDragMode = .idle
    var isHoveringCanvas: Bool = false
}

@MainActor
final class EditorViewModel: ObservableObject {
    @Published private(set) var baseImage: CGImage?
    @Published var annotations: [BoxAnnotation] = []
    @Published var selectedAnnotationID: UUID?

    // Tool settings — defaults to vivid Red Box ready to draw immediately.
    @Published var activeTool: EditorTool = .box
    @Published var strokeColor: AnnotationColor = .red
    @Published var lineWidth: Double = 4.0
    @Published var roundedCorners: Bool = false
    @Published var tintFill: Bool = false

    // Viewport state
    @Published var fitToWindow: Bool = true
    @Published var zoomScale: CGFloat = 1.0
    @Published var customColor: Color = AnnotationColor.red.swiftUIColor
    @Published var toastMessage: String?
    @Published var errorMessage: String?

    var sliderStartAnnotations: [BoxAnnotation]?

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

    func releaseImageMemory() {
        baseImage = nil
        annotations = []
        selectedAnnotationID = nil
        history.clear()
        toastTask?.cancel()
        toastTask = nil
    }

    // MARK: - Annotation Mutations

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
        history.recordSnapshot(annotations)
        annotations.append(box)
        selectedAnnotationID = box.id
    }

    func recordUndoCheckpoint() {
        history.recordSnapshot(annotations)
    }

    func updateBoxRect(id: UUID, rect: CGRect) {
        guard let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[idx].rect = rect.standardized
    }

    func selectBox(id: UUID?) {
        selectedAnnotationID = id
        if let box = selectedAnnotation {
            strokeColor = box.strokeColor
            lineWidth = box.lineWidth
            roundedCorners = box.cornerRadius > 0.5
            tintFill = box.fillOpacity > 0.01
        }
    }

    func applyColor(_ color: AnnotationColor) {
        strokeColor = color
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }),
           annotations[idx].strokeColor != color {
            history.recordSnapshot(annotations)
            annotations[idx].strokeColor = color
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

    func commitLineWidthChange(previousAnnotations: [BoxAnnotation]) {
        if previousAnnotations != annotations {
            history.recordSnapshot(previousAnnotations)
        }
    }

    func toggleRoundedCorners() {
        roundedCorners.toggle()
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(annotations)
            annotations[idx].cornerRadius = currentCornerRadius
        }
    }

    func toggleTintFill() {
        tintFill.toggle()
        if let id = selectedAnnotationID,
           let idx = annotations.firstIndex(where: { $0.id == id }) {
            history.recordSnapshot(annotations)
            annotations[idx].fillOpacity = currentFillOpacity
        }
    }

    func deleteSelectedBox() {
        guard let id = selectedAnnotationID,
              let idx = annotations.firstIndex(where: { $0.id == id }) else { return }
        history.recordSnapshot(annotations)
        annotations.remove(at: idx)
        selectedAnnotationID = nil
    }

    func clearAllAnnotations() {
        guard !annotations.isEmpty else { return }
        history.recordSnapshot(annotations)
        annotations.removeAll()
        selectedAnnotationID = nil
        showToast("Cleared all boxes")
    }

    func undo() {
        guard let previous = history.undo(current: annotations) else { return }
        annotations = previous
        if let sel = selectedAnnotationID, !annotations.contains(where: { $0.id == sel }) {
            selectedAnnotationID = nil
        }
    }

    func redo() {
        guard let next = history.redo(current: annotations) else { return }
        annotations = next
        if let sel = selectedAnnotationID, !annotations.contains(where: { $0.id == sel }) {
            selectedAnnotationID = nil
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
        let copied = autoreleasepool { () -> Bool in
            guard let baseImage,
                  let rendered = AnnotationRenderer.render(baseImage: baseImage, annotations: annotations),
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
                      let rendered = AnnotationRenderer.render(baseImage: baseImage, annotations: annotations) else {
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
