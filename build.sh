#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Matte"
APP_BUNDLE="${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"
WORK_DIR="$(mktemp -d)"
MASTER_PNG="${WORK_DIR}/master_1024.png"
ICONSET_DIR="${WORK_DIR}/AppIcon.iconset"

trap 'rm -rf "${WORK_DIR}"' EXIT

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${ICONSET_DIR}"

echo "Generating app icon..."
swift - "${MASTER_PNG}" <<'SWIFT'
import AppKit

let outPath = CommandLine.arguments[1]
let px = 1024

func makeGrainOverlay(size: Int) -> CGImage {
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    var state: UInt64 = 0x2027_F11A_6A1A_1100
    for i in 0..<(size * size) {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        let v = Double(z >> 11) / 9007199254740992.0
        let alpha = UInt8(min(255.0, max(0.0, abs(v - 0.5) * 2.0 * 78.0)))
        let shade: UInt8 = v >= 0.5 ? 255 : 0
        let af = Double(alpha) / 255.0
        let idx = i * 4
        pixels[idx] = UInt8(Double(shade) * af)
        pixels[idx + 1] = UInt8(Double(shade) * af)
        pixels[idx + 2] = UInt8(Double(shade) * af)
        pixels[idx + 3] = alpha
    }
    let cs = CGColorSpaceCreateDeviceRGB()
    return pixels.withUnsafeMutableBytes { buf in
        CGContext(
            data: buf.baseAddress,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!.makeImage()!
    }
}

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: px,
    pixelsHigh: px,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext
let s = CGFloat(px)
let rect = CGRect(x: s * 0.08, y: s * 0.08, width: s * 0.84, height: s * 0.84)
let radius = s * 0.22
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

cg.addPath(path)
cg.clip()

let cs = CGColorSpaceCreateDeviceRGB()
let bg = CGGradient(
    colorsSpace: cs,
    colors: [
        NSColor(calibratedRed: 0.16, green: 0.15, blue: 0.14, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.09, alpha: 1.0).cgColor
    ] as CFArray,
    locations: [0, 1]
)!
cg.drawLinearGradient(bg, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

let grain = makeGrainOverlay(size: px)
cg.draw(grain, in: rect)

let ringSize = s * 0.44
let ringRect = CGRect(x: (s - ringSize) / 2, y: (s - ringSize) / 2, width: ringSize, height: ringSize)
cg.setStrokeColor(NSColor(calibratedRed: 0.96, green: 0.93, blue: 0.87, alpha: 0.92).cgColor)
cg.setLineWidth(s * 0.045)
cg.setLineDash(phase: 0, lengths: [s * 0.025, s * 0.055])
cg.setLineCap(.round)
cg.strokeEllipse(in: ringRect)

let dotSize = s * 0.14
let dotRect = CGRect(x: (s - dotSize) / 2, y: (s - dotSize) / 2, width: dotSize, height: dotSize)
cg.setFillColor(NSColor(calibratedRed: 0.96, green: 0.93, blue: 0.87, alpha: 0.95).cgColor)
cg.fillEllipse(in: dotRect)

NSGraphicsContext.restoreGraphicsState()
let data = rep.representation(using: .png, properties: [:])!
try data.write(to: URL(fileURLWithPath: outPath))
SWIFT

python3 - "${MASTER_PNG}" "${RESOURCES_DIR}/AppIcon.icns" <<'PY'
import sys
from PIL import Image
img = Image.open(sys.argv[1]).convert("RGBA")
img.save(sys.argv[2], format="ICNS", sizes=[(16,16),(32,32),(64,64),(128,128),(256,256),(512,512),(1024,1024)])
PY

echo "Compiling ${APP_NAME}..."
swiftc \
  -O \
  -framework AppKit \
  -framework Carbon \
  -framework ServiceManagement \
  Sources/Matte.swift \
  -o "${MACOS_DIR}/${APP_NAME}"

cat > "${CONTENTS}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Matte</string>
    <key>CFBundleIdentifier</key>
    <string>local.sarveshrasal.matte</string>
    <key>CFBundleName</key>
    <string>Matte</string>
    <key>CFBundleDisplayName</key>
    <string>Matte</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "Ad-hoc signing ${APP_BUNDLE}..."
codesign --force --sign - "${APP_BUNDLE}"

echo "Built ${PWD}/${APP_BUNDLE}"
