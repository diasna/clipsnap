import Foundation

/// Value-type undo/redo stack for box annotation snapshots.
public struct AnnotationHistory: Sendable {
    private var undoStack: [[BoxAnnotation]] = []
    private var redoStack: [[BoxAnnotation]] = []
    public let maxDepth: Int

    public init(maxDepth: Int = 50) {
        self.maxDepth = max(1, maxDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func recordSnapshot(_ current: [BoxAnnotation]) {
        if undoStack.last == current { return }
        undoStack.append(current)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    public mutating func undo(current: [BoxAnnotation]) -> [BoxAnnotation]? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    public mutating func redo(current: [BoxAnnotation]) -> [BoxAnnotation]? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}
