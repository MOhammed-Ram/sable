#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-release}"
APP_NAME="Sable"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

# Read marketing version from VERSION file and auto-increment build number from git commit count
APP_VERSION="1.0.0"
if [[ -f "$ROOT_DIR/VERSION" ]]; then
    APP_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
fi
BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 1)"

echo "Building $APP_NAME v$APP_VERSION (build $BUILD_NUMBER, $CONFIG)..."
swift build --disable-sandbox -c "$CONFIG"

BIN_PATH="$(swift build --disable-sandbox -c "$CONFIG" --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate a crisp native macOS app icon (.icns) directly via CoreGraphics
ICON_GEN_SWIFT="$BUILD_DIR/generate_icon.swift"
cat > "$ICON_GEN_SWIFT" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments[1]
let colorSpace = CGColorSpaceCreateDeviceRGB()

func renderPNG(px: Int) -> Data {
    let s = CGFloat(px)
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { exit(1) }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.21
    let rounded = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(rounded)
    ctx.clip()

    let colors = [
        CGColor(red: 0.16, green: 0.20, blue: 0.25, alpha: 1.0),
        CGColor(red: 0.11, green: 0.14, blue: 0.18, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    }
    ctx.restoreGState()

    ctx.addPath(rounded)
    ctx.setStrokeColor(red: 0.37, green: 0.71, blue: 0.71, alpha: 0.45)
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()

    func drawRibbon(yFrac: CGFloat, tilt: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat) {
        let bx = s * 0.26
        let bw = s * 0.48
        let bh = s * 0.125
        let by = s * yFrac
        ctx.beginPath()
        ctx.move(to: CGPoint(x: bx, y: by))
        ctx.addLine(to: CGPoint(x: bx + bw, y: by + s * tilt))
        ctx.addLine(to: CGPoint(x: bx + bw, y: by + bh + s * tilt))
        ctx.addLine(to: CGPoint(x: bx, y: by + bh))
        ctx.closePath()
        ctx.setFillColor(red: r, green: g, blue: b, alpha: 1.0)
        ctx.fillPath()
    }

    drawRibbon(yFrac: 0.62, tilt: 0.08, r: 0.98, g: 0.68, b: 0.35)
    drawRibbon(yFrac: 0.44, tilt: -0.08, r: 0.37, g: 0.71, b: 0.71)
    drawRibbon(yFrac: 0.24, tilt: 0.08, r: 0.60, g: 0.78, b: 0.58)

    let data = NSMutableData()
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}

// Assemble standard macOS ICNS container (ic07=128, ic08=256, ic09=512, ic10=1024)
let chunks: [(String, Int)] = [("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024)]
var body = Data()
for (fourCC, size) in chunks {
    let png = renderPNG(px: size)
    body.append(fourCC.data(using: .ascii)!)
    var len = UInt32(png.count + 8).bigEndian
    body.append(Data(bytes: &len, count: 4))
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
var totalLen = UInt32(body.count + 8).bigEndian
icns.append(Data(bytes: &totalLen, count: 4))
icns.append(body)
try icns.write(to: URL(fileURLWithPath: outPath))
SWIFT

swift "$ICON_GEN_SWIFT" "$RESOURCES_DIR/AppIcon.icns"
rm -f "$ICON_GEN_SWIFT"

cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.sable.editor</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Plain Text &amp; Source Code</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.plain-text</string>
                <string>public.utf8-plain-text</string>
                <string>public.text</string>
                <string>public.source-code</string>
                <string>public.json</string>
                <string>public.yaml</string>
                <string>public.xml</string>
                <string>public.html</string>
                <string>public.css</string>
                <string>public.shell-script</string>
                <string>public.python-script</string>
                <string>public.swift-source</string>
                <string>public.c-source</string>
                <string>public.c-header</string>
                <string>public.c-plus-plus-source</string>
                <string>com.netscape.javascript-source</string>
                <string>net.daringfireball.markdown</string>
                <string>public.log</string>
                <string>public.data</string>
                <string>org.openxmlformats.wordprocessingml.document</string>
                <string>com.microsoft.word.doc</string>
                <string>org.openxmlformats.spreadsheetml.sheet</string>
                <string>com.microsoft.excel.xls</string>
                <string>com.adobe.pdf</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

# Sign Sable.app with Developer ID Application (or Apple Development) if installed in Keychain,
# otherwise fall back to ad-hoc signing (-). You can also override via SIGN_IDENTITY="...".
SIGN_ID="${SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Developer ID Application" | sed -E 's/.*"([^"]+)".*/\1/' || true)"
fi
if [[ -z "$SIGN_ID" ]]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"([^"]+)".*/\1/' || true)"
fi

if [[ -n "$SIGN_ID" ]]; then
    echo "Signing $APP_NAME with: $SIGN_ID"
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP_BUNDLE"
else
    echo "No Apple Developer signing identity found in Keychain; using ad-hoc signature."
    codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
fi

echo "Built native macOS app bundle at: $APP_BUNDLE"
