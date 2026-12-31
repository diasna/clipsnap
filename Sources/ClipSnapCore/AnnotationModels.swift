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

    public var cgColor: CGColor {
        CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            components: [CGFloat(red), CGFloat(green), CGFloat(blue), CGFloat(alpha)]
        ) ?? CGColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
}

/// Rectangular box annotation in image-pixel coordinates (top-left origin).
public struct BoxAnnotation: Identifiable, Equatable, Hashable, Codable, Sendable {
    public var id: UUID
    public var rect: CGRect
    public var strokeColor: AnnotationColor
    public var lineWidth: Double
    public var cornerRadius: Double
    public var fillOpacity: Double

    public init(
        id: UUID = UUID(),
        rect: CGRect,
        strokeColor: AnnotationColor = .red,
        lineWidth: Double = 4.0,
        cornerRadius: Double = 0.0,
        fillOpacity: Double = 0.0
    ) {
        self.id = id
        self.rect = rect.standardized
        self.strokeColor = strokeColor
        self.lineWidth = max(1.0, lineWidth)
        self.cornerRadius = max(0.0, cornerRadius)
        self.fillOpacity = min(max(0.0, fillOpacity), 0.6)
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
    case select = "Select"

    public var id: String { rawValue }
}
