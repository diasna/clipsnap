import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum AnnotationRenderer {
    /// Renders box annotations (including attached box labels) and standalone text annotations
    /// onto the full-resolution base CGImage.
    public static func render(
        baseImage: CGImage,
        annotations: [BoxAnnotation],
        texts: [TextAnnotation] = []
    ) -> CGImage? {
        if annotations.isEmpty && texts.isEmpty {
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
            context.setAllowsFontSmoothing(true)
            context.setShouldSmoothFonts(true)

            context.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            // Flip vertically to top-left origin so rects and text anchors align 1:1 with SwiftUI canvas.
            context.saveGState()
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1.0, y: -1.0)

            let imageBounds = CGSize(width: width, height: height)

            for box in annotations {
                draw(box: box, imageBounds: imageBounds, in: context)
            }

            for textItem in texts {
                draw(textAnnotation: textItem, in: context)
            }

            context.restoreGState()
            return context.makeImage()
        }
    }

    /// Computes exact CoreText pixel dimensions for a text annotation (used for accurate selection & rendering).
    public static func measureText(
        _ string: String,
        fontSize: Double,
        hasBackground: Bool
    ) -> CGSize {
        let font = boldSystemCTFont(size: CGFloat(fontSize))
        let lines = string.isEmpty ? [" "] : string.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let padX: CGFloat = hasBackground ? CGFloat(fontSize) * 0.42 : 4
        let padY: CGFloat = hasBackground ? CGFloat(fontSize) * 0.22 : 2
        let lineSpacing = CGFloat(fontSize) * 0.22

        var maxWidth: CGFloat = 0
        var totalHeight: CGFloat = 0

        for (index, line) in lines.enumerated() {
            let attr = NSAttributedString(string: line.isEmpty ? " " : line, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font
            ])
            let ctLine = CTLineCreateWithAttributedString(attr)
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
            maxWidth = max(maxWidth, lineWidth)
            totalHeight += ascent + descent
            if index < lines.count - 1 {
                totalHeight += lineSpacing
            }
        }

        return CGSize(
            width: ceil(maxWidth + padX * 2),
            height: ceil(totalHeight + padY * 2)
        )
    }

    private static func boldSystemCTFont(size: CGFloat) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        if let bold = CTFontCreateCopyWithSymbolicTraits(base, size, nil, .boldTrait, .boldTrait) {
            return bold
        }
        return base
    }

    private static func draw(box: BoxAnnotation, imageBounds: CGSize, in context: CGContext) {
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

        // Draw attached callout label badge on the box if non-empty.
        let trimmedLabel = box.label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLabel.isEmpty {
            let labelFontSize = max(14.0, min(24.0, 12.0 + box.lineWidth * 1.4))
            let badgeSize = measureText(trimmedLabel, fontSize: labelFontSize, hasBackground: true)
            let halfStroke = CGFloat(box.lineWidth) / 2.0
            let preferredY = rect.minY - halfStroke - badgeSize.height - 2
            // If placing above the box would clip off the top of the image, place cleanly inside the top-left of the box.
            let badgeY = preferredY >= 2 ? preferredY : min(rect.minY + halfStroke + 2, max(0, imageBounds.height - badgeSize.height))
            let badgeX = min(max(0, rect.minX - halfStroke), max(0, imageBounds.width - badgeSize.width))
            let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeSize.width, height: badgeSize.height)

            let textColor: AnnotationColor = box.strokeColor.luminance > 0.62 ? .black : .white
            drawBadgeText(
                trimmedLabel,
                in: badgeRect,
                fontSize: labelFontSize,
                textColor: textColor,
                backgroundColor: box.strokeColor,
                cornerRadius: 6,
                in: context
            )
        }
    }

    private static func draw(textAnnotation item: TextAnnotation, in context: CGContext) {
        let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let size = measureText(item.text, fontSize: item.fontSize, hasBackground: item.hasBackground)
        let rect = CGRect(origin: item.origin, size: size)

        if item.hasBackground {
            let bgColor: AnnotationColor = item.color.luminance > 0.65
                ? AnnotationColor(red: 0.08, green: 0.08, blue: 0.1, alpha: 0.86)
                : item.color
            let fgColor: AnnotationColor = item.color.luminance > 0.65
                ? item.color
                : (item.color.luminance > 0.58 ? .black : .white)

            drawBadgeText(
                item.text,
                in: rect,
                fontSize: item.fontSize,
                textColor: fgColor,
                backgroundColor: bgColor,
                cornerRadius: min(8, CGFloat(item.fontSize) * 0.3),
                in: context
            )
        } else {
            drawBadgeText(
                item.text,
                in: rect,
                fontSize: item.fontSize,
                textColor: item.color,
                backgroundColor: nil,
                cornerRadius: 0,
                in: context
            )
        }
    }

    private static func drawBadgeText(
        _ string: String,
        in rect: CGRect,
        fontSize: Double,
        textColor: AnnotationColor,
        backgroundColor: AnnotationColor?,
        cornerRadius: CGFloat,
        in context: CGContext
    ) {
        if let backgroundColor {
            let r = min(cornerRadius, rect.width / 2, rect.height / 2)
            let bgPath = r > 0.5
                ? CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
                : CGPath(rect: rect, transform: nil)
            context.saveGState()
            context.addPath(bgPath)
            context.setFillColor(backgroundColor.cgColor)
            context.fillPath()
            context.restoreGState()
        }

        let font = boldSystemCTFont(size: CGFloat(fontSize))
        let hasBg = backgroundColor != nil
        let padX: CGFloat = hasBg ? CGFloat(fontSize) * 0.42 : 4
        let padY: CGFloat = hasBg ? CGFloat(fontSize) * 0.22 : 2
        let lineSpacing = CGFloat(fontSize) * 0.22
        let lines = string.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        context.saveGState()
        // Cancel the parent context's vertical flip so CoreText glyphs render right-side up.
        context.textMatrix = CGAffineTransform(scaleX: 1.0, y: -1.0)

        var currentY = rect.minY + padY
        for line in lines {
            let attr = NSAttributedString(string: line.isEmpty ? " " : line, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: textColor.cgColor
            ])
            let ctLine = CTLineCreateWithAttributedString(attr)
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            _ = CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading)

            let baselineY = currentY + ascent
            context.textPosition = CGPoint(x: rect.minX + padX, y: baselineY)
            CTLineDraw(ctLine, context)
            currentY += ascent + descent + lineSpacing
        }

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
