#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ClipSnap"
BUILD_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

echo "==> Building $APP_NAME (size-optimized release)..."
swift build -c release --disable-sandbox \
  -Xswiftc -Osize \
  -Xswiftc -whole-module-optimization \
  -Xlinker -dead_strip

BINARY_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/$APP_NAME"
if [[ ! -f "$BINARY_PATH" ]]; then
    echo "Error: compiled binary not found at $BINARY_PATH" >&2
    exit 1
fi

echo "==> Assembling compact $APP_NAME.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "==> Stripping non-essential symbols..."
strip -x "$MACOS_DIR/$APP_NAME"

echo "==> Generating compact AppIcon.icns..."
swift - "$RESOURCES_DIR/AppIcon.icns" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let icnsPath = CommandLine.arguments[1]
let entries: [(String, Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Blue gradient rounded app background (ClipSnap identity)
    let inset = s * 0.08
    let bgRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.16, green: 0.50, blue: 0.96, alpha: 1.0),
            CGColor(red: 0.09, green: 0.27, blue: 0.72, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: s / 2, y: s), end: CGPoint(x: s / 2, y: 0), options: [])
    ctx.restoreGState()

    // White clipboard board
    let boardRect = CGRect(x: s * 0.24, y: s * 0.20, width: s * 0.52, height: s * 0.56)
    let boardPath = CGPath(roundedRect: boardRect, cornerWidth: s * 0.06, cornerHeight: s * 0.06, transform: nil)
    ctx.saveGState()
    ctx.addPath(boardPath)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.fillPath()
    ctx.restoreGState()

    // Clipboard clip top tab
    let clipRect = CGRect(x: s * 0.37, y: s * 0.71, width: s * 0.26, height: s * 0.10)
    let clipPath = CGPath(roundedRect: clipRect, cornerWidth: s * 0.04, cornerHeight: s * 0.04, transform: nil)
    ctx.saveGState()
    ctx.addPath(clipPath)
    ctx.setFillColor(CGColor(red: 0.86, green: 0.92, blue: 1.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Red annotation box accent on the clipboard (SnapBox identity merged!)
    let redBoxRect = CGRect(x: s * 0.33, y: s * 0.31, width: s * 0.34, height: s * 0.26)
    let redBoxPath = CGPath(roundedRect: redBoxRect, cornerWidth: s * 0.025, cornerHeight: s * 0.025, transform: nil)
    ctx.saveGState()
    ctx.addPath(redBoxPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 0.231, blue: 0.188, alpha: 0.14))
    ctx.fillPath()
    ctx.addPath(redBoxPath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.231, blue: 0.188, alpha: 1.0))
    ctx.setLineWidth(max(1.5, s * 0.045))
    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { return nil }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return data as Data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var body = Data()
for (osType, size) in entries {
    if let png = renderIcon(size: size) {
        body.append(contentsOf: osType.utf8)
        appendUInt32BE(UInt32(png.count + 8), to: &body)
        body.append(png)
    }
}

var icns = Data("icns".utf8)
appendUInt32BE(UInt32(body.count + 8), to: &icns)
icns.append(body)
try icns.write(to: URL(fileURLWithPath: icnsPath))
SWIFT

echo "==> Ad-hoc code signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Done! Compact app bundle sizes:"
du -sh "$APP_BUNDLE" "$MACOS_DIR/$APP_NAME" "$RESOURCES_DIR/AppIcon.icns"
