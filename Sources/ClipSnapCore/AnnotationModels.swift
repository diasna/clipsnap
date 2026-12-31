import CoreGraphics
import Foundation

/// RGBA color representation in sRGB color space (0.0...1.0).
public struct AnnotationColor: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let red = AnnotationColor(red: 1.0, green: 0.231, blue: 0.188, alpha: 1.0)       // #FF3B30
    public static let orange = AnnotationColor(red: 1.0, green: 0.584, blue: 0.0, alpha: 1.0)      // #FF9500
    public static let yellow = AnnotationColor(red: 1.0, green: 0.8, blue: 0.0, alpha: 1.0)        // #FFCC00
    public static let green = AnnotationColor(red: 0.204, green: 0.78, blue: 0.349, alpha: 1.0)    // #34C759
    public static let blue = AnnotationColor(red: 0.0, green: 0.478, blue: 1.0, alpha: 1.0)        // #007AFF
    public static let purple = AnnotationColor(red: 0.686, green: 0.322, blue: 0.871, alpha: 1.0)  // #AF52DE
    public static let white = AnnotationColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
    public static let black = AnnotationColor(red: 0.11, green: 0.11, blue: 0.118, alpha: 1.0)

    public static let presets: [(name: String, color: AnnotationColor)] = [
        ("Red", .red),
        ("Orange", .orange),
        ("Yellow", .yellow),
        ("Green", .green),
        ("Blue", .blue),
        ("Purple", .purple),
        ("White", .white),
        ("Black", .black)
    ]

    /// Perceived luminance (0 = dark, 1 = light) for picking contrasting text/backdrop colors.
    public var luminance: Double {
        0.299 * red + 0.587 * green + 0.114 * blue
    }

    public var cgColor: CGColor {
        CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            components: [CGFloat(red), CGFloat(green), CGFloat(blue), CGFloat(alpha)]
        ) ?? CGColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
}

/// Rectangular box annotation in image-pixel coordinates (top-left origin), with optional attached label.
public struct BoxAnnotation: Identifiable, Equatable, Hashable, Codable, Sendable {
    public var id: UUID
    public var rect: CGRect
    public var strokeColor: AnnotationColor
    public var lineWidth: Double
    public var cornerRadius: Double
    public var fillOpacity: Double
    /// Optional callout text attached directly to this box (moves and resizes with the box).
    public var label: String

    public init(
        id: UUID = UUID(),
        rect: CGRect,
        strokeColor: AnnotationColor = .red,
        lineWidth: Double = 4.0,
        cornerRadius: Double = 0.0,
        fillOpacity: Double = 0.0,
        label: String = ""
    ) {
        self.id = id
        self.rect = rect.standardized
        self.strokeColor = strokeColor
        self.lineWidth = max(1.0, lineWidth)
        self.cornerRadius = max(0.0, cornerRadius)
        self.fillOpacity = min(max(0.0, fillOpacity), 0.6)
        self.label = label
    }

    public static func normalizedRect(from start: CGPoint, to end: CGPoint, clampedTo bounds: CGSize? = nil) -> CGRect {
        let minX = min(start.x, end.x)
        let minY = min(start.y, end.y)
        let maxX = max(start.x, end.x)
        let maxY = max(start.y, end.y)
        var rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)

        if let bounds {
            let cMinX = max(0, min(rect.minX, bounds.width))
            let cMinY = max(0, min(rect.minY, bounds.height))
            let cMaxX = max(0, min(rect.maxX, bounds.width))
            let cMaxY = max(0, min(rect.maxY, bounds.height))
            rect = CGRect(x: cMinX, y: cMinY, width: max(0, cMaxX - cMinX), height: max(0, cMaxY - cMinY))
        }
        return rect
    }

    public func hitTest(point: CGPoint, tolerance: CGFloat = 10.0) -> Bool {
        let outer = rect.insetBy(dx: -(tolerance + CGFloat(lineWidth) / 2), dy: -(tolerance + CGFloat(lineWidth) / 2))
        guard outer.contains(point) else { return false }

        if fillOpacity > 0.01 { return true }

        let innerInset = tolerance + CGFloat(lineWidth) / 2
        if rect.width <= innerInset * 2 || rect.height <= innerInset * 2 {
            return true
        }
        return !rect.insetBy(dx: innerInset, dy: innerInset).contains(point)
    }
}

/// Standalone text annotation placed anywhere on the screenshot (on top of a box or standalone).
public struct TextAnnotation: Identifiable, Equatable, Hashable, Codable, Sendable {
    public var id: UUID
    /// Top-left anchor point in image pixel coordinates.
    public var origin: CGPoint
    public var text: String
    public var color: AnnotationColor
    /// Font size in image pixels.
    public var fontSize: Double
    /// Renders a readable pill backdrop behind the text so it stays legible on any screenshot.
    public var hasBackground: Bool

    public init(
        id: UUID = UUID(),
        origin: CGPoint,
        text: String,
        color: AnnotationColor = .red,
        fontSize: Double = 24.0,
        hasBackground: Bool = true
    ) {
        self.id = id
        self.origin = origin
        self.text = text
        self.color = color
        self.fontSize = min(max(12.0, fontSize), 72.0)
        self.hasBackground = hasBackground
    }

    /// Approximate bounding rectangle in image pixel coordinates for selection & hit testing.
    public func boundingRect() -> CGRect {
        let padX: CGFloat = hasBackground ? CGFloat(fontSize) * 0.45 : 4
        let padY: CGFloat = hasBackground ? CGFloat(fontSize) * 0.24 : 3
        let lines = text.isEmpty ? [" "] : text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let maxChars = max(1, lines.map(\.count).max() ?? 1)
        let width = CGFloat(maxChars) * CGFloat(fontSize) * 0.62 + padX * 2
        let lineHeight = CGFloat(fontSize) * 1.25
        let height = CGFloat(lines.count) * lineHeight + padY * 2
        return CGRect(x: origin.x, y: origin.y, width: max(36, width), height: max(24, height))
    }

    public func hitTest(point: CGPoint, tolerance: CGFloat = 8.0) -> Bool {
        boundingRect().insetBy(dx: -tolerance, dy: -tolerance).contains(point)
    }
}

/// Combined undo/redo snapshot capturing both boxes and standalone text annotations.
public struct AnnotationSnapshot: Equatable, Sendable {
    public var boxes: [BoxAnnotation]
    public var texts: [TextAnnotation]

    public init(boxes: [BoxAnnotation] = [], texts: [TextAnnotation] = []) {
        self.boxes = boxes
        self.texts = texts
    }
}

public enum ResizeHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    public func position(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft:     return CGPoint(x: rect.minX, y: rect.minY)
        case .top:         return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight:    return CGPoint(x: rect.maxX, y: rect.minY)
        case .right:       return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom:      return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft:  return CGPoint(x: rect.minX, y: rect.maxY)
        case .left:        return CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    public func resizedRect(from original: CGRect, to point: CGPoint, minSize: CGFloat = 8.0, bounds: CGSize? = nil) -> CGRect {
        var minX = original.minX
        var maxX = original.maxX
        var minY = original.minY
        var maxY = original.maxY

        let pt: CGPoint
        if let bounds {
            pt = CGPoint(x: max(0, min(point.x, bounds.width)), y: max(0, min(point.y, bounds.height)))
        } else {
            pt = point
        }

        switch self {
        case .topLeft:
            minX = min(pt.x, maxX - minSize)
            minY = min(pt.y, maxY - minSize)
        case .top:
            minY = min(pt.y, maxY - minSize)
        case .topRight:
            maxX = max(pt.x, minX + minSize)
            minY = min(pt.y, maxY - minSize)
        case .right:
            maxX = max(pt.x, minX + minSize)
        case .bottomRight:
            maxX = max(pt.x, minX + minSize)
            maxY = max(pt.y, minY + minSize)
        case .bottom:
            maxY = max(pt.y, minY + minSize)
        case .bottomLeft:
            minX = min(pt.x, maxX - minSize)
            maxY = max(pt.y, minY + minSize)
        case .left:
            minX = min(pt.x, maxX - minSize)
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

public enum EditorTool: String, CaseIterable, Identifiable, Sendable {
    case box = "Box"
    case text = "Text"
    case select = "Select"

    public var id: String { rawValue }
}
