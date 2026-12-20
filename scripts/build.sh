#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="ScreenOff"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
BUILD_DIR="$ROOT_DIR/build"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

INSTALL_APP=false
LAUNCH_APP=false
PACKAGE_DIST=false
UNIVERSAL=true

for arg in "$@"; do
    case "$arg" in
        --install) INSTALL_APP=true ;;
        --launch) LAUNCH_APP=true ;;
        --package) PACKAGE_DIST=true ;;
        --native) UNIVERSAL=false ;;
        --universal) UNIVERSAL=true ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

SDK_PATH="$(xcrun --show-sdk-path)"

if $UNIVERSAL; then
    echo "==> Compiling $APP_NAME v$VERSION (Universal arm64 + x86_64)..."
    swiftc -O \
        -target arm64-apple-macos13.0 \
        -sdk "$SDK_PATH" \
        -framework AppKit \
        -framework ServiceManagement \
        "$ROOT_DIR/Sources/main.swift" \
        -o "$BUILD_DIR/${APP_NAME}_arm64"
    swiftc -O \
        -target x86_64-apple-macos13.0 \
        -sdk "$SDK_PATH" \
        -framework AppKit \
        -framework ServiceManagement \
        "$ROOT_DIR/Sources/main.swift" \
        -o "$BUILD_DIR/${APP_NAME}_x86_64"
    lipo -create \
        "$BUILD_DIR/${APP_NAME}_arm64" \
        "$BUILD_DIR/${APP_NAME}_x86_64" \
        -output "$MACOS_DIR/$APP_NAME"
    rm -f "$BUILD_DIR/${APP_NAME}_arm64" "$BUILD_DIR/${APP_NAME}_x86_64"
    ARCH_TAG="universal"
else
    echo "==> Compiling $APP_NAME v$VERSION (native $(uname -m))..."
    swiftc -O \
        -sdk "$SDK_PATH" \
        -framework AppKit \
        -framework ServiceManagement \
        "$ROOT_DIR/Sources/main.swift" \
        -o "$MACOS_DIR/$APP_NAME"
    ARCH_TAG="$(uname -m)"
fi

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(String, CGFloat)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, size) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let bounds = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let cardRect = bounds.insetBy(dx: inset, dy: inset)
    let radius = size * 0.22
    let path = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.22, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1.0)
    )!
    gradient.draw(in: path, angle: -90)

    NSColor(calibratedWhite: 1.0, alpha: 0.12).setStroke()
    path.lineWidth = max(1.0, size * 0.012)
    path.stroke()

    let symbolConfig = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(calibratedWhite: 0.95, alpha: 1.0)]))
    if let symbol = NSImage(systemSymbolName: "display", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig)
    {
        let symSize = symbol.size
        let drawRect = NSRect(
            x: (size - symSize.width) / 2.0,
            y: (size - symSize.height) / 2.0,
            width: symSize.width,
            height: symSize.height
        )
        symbol.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> Ad-hoc code signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Built: $APP_BUNDLE"
lipo -info "$MACOS_DIR/$APP_NAME"

if $PACKAGE_DIST; then
    echo "==> Packaging release artifacts into $DIST_DIR..."
    rm -rf "$DIST_DIR"
    mkdir -p "$DIST_DIR"

    ZIP_NAME="${APP_NAME}-v${VERSION}-macOS-${ARCH_TAG}.zip"
    DMG_NAME="${APP_NAME}-v${VERSION}-macOS-${ARCH_TAG}.dmg"
    STAGE_DIR="$BUILD_DIR/dmg-stage"
    rm -rf "$STAGE_DIR"
    mkdir -p "$STAGE_DIR"
    ditto "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
    ln -s /Applications "$STAGE_DIR/Applications"

    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$DIST_DIR/$ZIP_NAME"
    hdiutil create \
        -volname "$APP_NAME v$VERSION" \
        -srcfolder "$STAGE_DIR" \
        -ov -format UDZO \
        "$DIST_DIR/$DMG_NAME" >/dev/null
    rm -rf "$STAGE_DIR"

    (cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt)
    echo "==> Packaged:"
    ls -lh "$DIST_DIR"
fi

if $INSTALL_APP; then
    echo "==> Installing to /Applications/$APP_NAME.app..."
    pkill -x "$APP_NAME" 2>/dev/null || true
    rm -rf "/Applications/$APP_NAME.app"
    ditto "$APP_BUNDLE" "/Applications/$APP_NAME.app"
    codesign --force --deep --sign - "/Applications/$APP_NAME.app"
    echo "==> Installed: /Applications/$APP_NAME.app"
fi

if $LAUNCH_APP; then
    if $INSTALL_APP; then
        open "/Applications/$APP_NAME.app"
    else
        open "$APP_BUNDLE"
    fi
    echo "==> Launched $APP_NAME."
fi
