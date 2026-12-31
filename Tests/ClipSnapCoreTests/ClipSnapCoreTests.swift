import CoreGraphics
import Foundation
import Testing
@testable import ClipSnapCore

@Test("Default box annotation uses vivid red color")
func defaultBoxUsesRedColor() {
    let box = BoxAnnotation(rect: CGRect(x: 10, y: 20, width: 100, height: 50))
    #expect(box.strokeColor == .red)
    #expect(box.strokeColor.red > 0.9)
    #expect(box.strokeColor.green < 0.3)
    #expect(box.strokeColor.blue < 0.3)
}

@Test("Normalized rect handles reversed drag direction and image clamping")
func normalizedRectHandlesReversedDragAndClamping() {
    let rect = BoxAnnotation.normalizedRect(
        from: CGPoint(x: 150, y: 120),
        to: CGPoint(x: -20, y: 40),
        clampedTo: CGSize(width: 100, height: 100)
    )
    #expect(rect == CGRect(x: 0, y: 40, width: 100, height: 60))
}

@Test("Hit test distinguishes box border vs hollow interior")
func hitTestBorderVsInterior() {
    let outlineBox = BoxAnnotation(
        rect: CGRect(x: 50, y: 50, width: 200, height: 200),
        strokeColor: .red,
        lineWidth: 4,
        fillOpacity: 0.0
    )

    #expect(outlineBox.hitTest(point: CGPoint(x: 150, y: 50), tolerance: 8))
    #expect(!outlineBox.hitTest(point: CGPoint(x: 150, y: 150), tolerance: 8))
    #expect(!outlineBox.hitTest(point: CGPoint(x: 5, y: 5), tolerance: 8))

    let filledBox = BoxAnnotation(
        rect: CGRect(x: 50, y: 50, width: 200, height: 200),
        strokeColor: .red,
        lineWidth: 4,
        fillOpacity: 0.15
    )
    #expect(filledBox.hitTest(point: CGPoint(x: 150, y: 150), tolerance: 8))
}

@Test("Resize handles enforce minimum dimensions and image bounds")
func resizeHandleEnforcesMinimumSizeAndBounds() {
    let original = CGRect(x: 40, y: 40, width: 100, height: 80)
    let resized = ResizeHandle.bottomRight.resizedRect(
        from: original,
        to: CGPoint(x: 200, y: 180),
        minSize: 10,
        bounds: CGSize(width: 160, height: 150)
    )
    #expect(resized == CGRect(x: 40, y: 40, width: 120, height: 110))

    let collapsed = ResizeHandle.topLeft.resizedRect(
        from: original,
        to: CGPoint(x: 200, y: 200),
        minSize: 12
    )
    #expect(abs(collapsed.width - 12) < 0.001)
    #expect(abs(collapsed.height - 12) < 0.001)
}

@Test("Annotation history supports multi-step undo and redo")
func annotationHistoryUndoRedo() throws {
    var history = AnnotationHistory()
    let box1 = BoxAnnotation(rect: CGRect(x: 10, y: 10, width: 50, height: 50))
    let box2 = BoxAnnotation(rect: CGRect(x: 70, y: 70, width: 60, height: 40))

    var current: [BoxAnnotation] = []
    history.recordSnapshot(current)
    current.append(box1)

    history.recordSnapshot(current)
    current.append(box2)

    let undo1 = history.undo(current: current)
    current = try #require(undo1)
    #expect(current == [box1])

    let undo2 = history.undo(current: current)
    current = try #require(undo2)
    #expect(current.isEmpty)

    let redo1 = history.redo(current: current)
    current = try #require(redo1)
    #expect(current == [box1])

    let redo2 = history.redo(current: current)
    current = try #require(redo2)
    #expect(current == [box1, box2])
}

@Test("Renderer draws red box at accurate top-left pixel coordinates and encodes PNG")
func renderDrawsRedBoxAtExpectedTopLeftCoordinates() throws {
    let width = 200
    let height = 200
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    let baseCtx = try #require(CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ))
    baseCtx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    baseCtx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let baseImage = try #require(baseCtx.makeImage())

    let redBox = BoxAnnotation(rect: CGRect(x: 20, y: 20, width: 100, height: 60), strokeColor: .red, lineWidth: 6)
    let rendered = try #require(AnnotationRenderer.render(baseImage: baseImage, annotations: [redBox]))
    let cfData = try #require(rendered.dataProvider?.data)
    let bytes = try #require(CFDataGetBytePtr(cfData))

    func pixel(x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let offset = y * rendered.bytesPerRow + x * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2])
    }

    let topBorder = pixel(x: 70, y: 20)
    #expect(topBorder.0 > 230 && topBorder.1 < 80 && topBorder.2 < 80)

    let interior = pixel(x: 70, y: 50)
    #expect(interior == (255, 255, 255))

    let bottom = pixel(x: 70, y: 180)
    #expect(bottom == (255, 255, 255))
}

@Test("Thumbnail loader downscales large images cleanly")
func thumbnailLoaderDownscalesLargeImages() throws {
    let width = 800
    let height = 400
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    let ctx = try #require(CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ))
    ctx.setFillColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let largeImage = try #require(ctx.makeImage())
    let pngData = try #require(AnnotationRenderer.pngData(from: largeImage))

    let thumb = try #require(AnnotationRenderer.loadThumbnail(from: pngData, maxPixelSize: 160))
    #expect(max(thumb.width, thumb.height) <= 160)
    #expect(thumb.width > thumb.height)
}

@Test("Clipboard screenshot filter accepts macOS screenshots and rejects file/text copies")
func clipboardScreenshotFilterLogic() {
    #expect(ClipboardScreenshotFilter.isSystemScreenshotPasteboard(typeIdentifiers: ["public.png", "public.tiff"]))
    #expect(ClipboardScreenshotFilter.isSystemScreenshotPasteboard(typeIdentifiers: ["public.png"]))
    #expect(!ClipboardScreenshotFilter.isSystemScreenshotPasteboard(typeIdentifiers: ["public.file-url", "public.tiff"]))
    #expect(!ClipboardScreenshotFilter.isSystemScreenshotPasteboard(typeIdentifiers: ["public.utf8-plain-text"]))
    #expect(!ClipboardScreenshotFilter.isSystemScreenshotPasteboard(typeIdentifiers: ["public.html", "public.png"]))
}

@Test("3-day retention expires old unpinned history items while keeping pinned items")
func historyThreeDayRetention() {
    let now = Date(timeIntervalSince1970: 1_700_500_000)
    let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)
    let fourDaysAgo = now.addingTimeInterval(-4 * 86_400)

    #expect(!ClipboardRetentionPolicy.isHistoryItemExpired(createdAt: twoDaysAgo, isPinned: false, now: now))
    #expect(ClipboardRetentionPolicy.isHistoryItemExpired(createdAt: fourDaysAgo, isPinned: false, now: now))
    #expect(!ClipboardRetentionPolicy.isHistoryItemExpired(createdAt: fourDaysAgo, isPinned: true, now: now))
}

@Test("Active pasteboard expiration clears unchanged clipboard after 3 days")
func activePasteboardThreeDayExpiry() {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    var policy = ClipboardRetentionPolicy(maxAge: ClipboardRetentionPolicy.threeDays)

    let r1 = policy.evaluateActivePasteboard(changeCount: 10, hasContent: true, now: start)
    #expect(!r1.shouldClear && r1.stateChanged)

    let r2 = policy.evaluateActivePasteboard(changeCount: 10, hasContent: true, now: start.addingTimeInterval(ClipboardRetentionPolicy.threeDays - 60))
    #expect(!r2.shouldClear)

    let r3 = policy.evaluateActivePasteboard(changeCount: 10, hasContent: true, now: start.addingTimeInterval(ClipboardRetentionPolicy.threeDays))
    #expect(r3.shouldClear)

    policy.markCleared(changeCount: 11)
    let r4 = policy.evaluateActivePasteboard(changeCount: 11, hasContent: false, now: start.addingTimeInterval(500_000))
    #expect(!r4.shouldClear)
}
