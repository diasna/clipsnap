import Foundation

/// Value-type undo/redo stack for box and text annotation snapshots.
public struct AnnotationHistory: Sendable {
    private var undoStack: [AnnotationSnapshot] = []
    private var redoStack: [AnnotationSnapshot] = []
    public let maxDepth: Int

    public init(maxDepth: Int = 50) {
        self.maxDepth = max(1, maxDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func recordSnapshot(_ current: AnnotationSnapshot) {
        if undoStack.last == current { return }
        undoStack.append(current)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    public mutating func recordSnapshot(_ boxes: [BoxAnnotation]) {
        recordSnapshot(AnnotationSnapshot(boxes: boxes, texts: []))
    }

    public mutating func undo(current: AnnotationSnapshot) -> AnnotationSnapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    public mutating func undo(current boxes: [BoxAnnotation]) -> [BoxAnnotation]? {
        undo(current: AnnotationSnapshot(boxes: boxes, texts: []))?.boxes
    }

    public mutating func redo(current: AnnotationSnapshot) -> AnnotationSnapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    public mutating func redo(current boxes: [BoxAnnotation]) -> [BoxAnnotation]? {
        redo(current: AnnotationSnapshot(boxes: boxes, texts: []))?.boxes
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
