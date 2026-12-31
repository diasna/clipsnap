import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum AnnotationRenderer {
    /// Renders annotations onto the full-resolution base CGImage.
    public static func render(baseImage: CGImage, annotations: [BoxAnnotation]) -> CGImage? {
        if annotations.isEmpty {
            return baseImage
        }

        return autoreleasepool {
            let width = baseImage.width
            let height = baseImage.height
            guard width > 0, height > 0 else { return nil }

            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

            guard let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return nil
            }

            context.interpolationQuality = .high
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)

            context.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            // Flip vertically to top-left origin so BoxAnnotation rects align with SwiftUI canvas.
            context.saveGState()
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1.0, y: -1.0)

            for box in annotations {
                draw(box: box, in: context)
            }

            context.restoreGState()
            return context.makeImage()
        }
    }

    private static func draw(box: BoxAnnotation, in context: CGContext) {
        let rect = box.rect.standardized
        guard rect.width >= 0.5 || rect.height >= 0.5 else { return }

        let clampedRadius = min(CGFloat(box.cornerRadius), rect.width / 2.0, rect.height / 2.0)
        let path: CGPath
        if clampedRadius > 0.5 {
            path = CGPath(roundedRect: rect, cornerWidth: clampedRadius, cornerHeight: clampedRadius, transform: nil)
        } else {
            path = CGPath(rect: rect, transform: nil)
        }

        if box.fillOpacity > 0.001 {
            let fillColor = AnnotationColor(
                red: box.strokeColor.red,
                green: box.strokeColor.green,
                blue: box.strokeColor.blue,
                alpha: box.fillOpacity
            )
            context.saveGState()
            context.addPath(path)
            context.setFillColor(fillColor.cgColor)
            context.fillPath()
            context.restoreGState()
        }

        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(box.strokeColor.cgColor)
        context.setLineWidth(CGFloat(box.lineWidth))
        context.setLineJoin(clampedRadius > 0.5 ? .round : .miter)
        context.setLineCap(.round)
        context.strokePath()
        context.restoreGState()
    }

    public static func pngData(from image: CGImage) -> Data? {
        autoreleasepool {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data as CFMutableData,
                UTType.png.identifier as CFString,
                1,
                nil
            ) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return data as Data
        }
    }

    public static func jpegData(from image: CGImage, compressionQuality: Double = 0.92) -> Data? {
        autoreleasepool {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data as CFMutableData,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            ) else { return nil }
            let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: compressionQuality]
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return data as Data
        }
    }

    /// Loads and eagerly materializes a standalone sRGB CGImage from a file URL.
    public static func loadCGImage(from url: URL) -> CGImage? {
        autoreleasepool {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return loadCGImage(from: data)
        }
    }

    /// Loads and eagerly materializes a standalone sRGB CGImage from raw image Data.
    public static func loadCGImage(from data: Data) -> CGImage? {
        autoreleasepool {
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
                return nil
            }
            let imageOptions: [CFString: Any] = [
                kCGImageSourceShouldCache: true,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let decoded = CGImageSourceCreateImageAtIndex(source, 0, imageOptions as CFDictionary) else {
                return nil
            }
            return materializeBitmap(decoded) ?? decoded
        }
    }

    /// Decodes only a lightweight thumbnail without allocating a full-resolution bitmap.
    public static func loadThumbnail(from data: Data, maxPixelSize: Int = 180) -> CGImage? {
        autoreleasepool {
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
                return nil
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(32, maxPixelSize),
                kCGImageSourceShouldCache: true,
                kCGImageSourceShouldCacheImmediately: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
        }
    }

    private static func materializeBitmap(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
