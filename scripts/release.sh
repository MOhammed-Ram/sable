#!/usr/bin/env bash
# Build, test, sign, package (.dmg + .zip + SHA256SUMS.txt), and optionally publish a GitHub Release.
# Usage:
#   ./scripts/release.sh 1.1.0          # Build & package locally in build/release-assets/
#   ./scripts/release.sh 1.1.0 --publish # Also tag v1.1.0 and publish GitHub Release via gh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")}"
PUBLISH="${2:-}"

echo "$VERSION" > "$ROOT_DIR/VERSION"
echo "==> Running unit tests for Sable v$VERSION..."
swift test --disable-sandbox

echo "==> Building release Sable.app..."
"$ROOT_DIR/scripts/build-app.sh" release

ASSETS_DIR="$ROOT_DIR/build/release-assets"
STAGE_DIR="$ROOT_DIR/build/dmg-stage"
ZIP_NAME="Sable-v${VERSION}-macOS-arm64.zip"
DMG_NAME="Sable-v${VERSION}-macOS-arm64.dmg"

rm -rf "$ASSETS_DIR" "$STAGE_DIR"
mkdir -p "$ASSETS_DIR" "$STAGE_DIR"

echo "==> Creating $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/build/Sable.app" "$ASSETS_DIR/$ZIP_NAME"

echo "==> Creating $DMG_NAME..."
cp -R "$ROOT_DIR/build/Sable.app" "$STAGE_DIR/Sable.app"
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create -volname "Sable" -srcfolder "$STAGE_DIR" -ov -format UDZO "$ASSETS_DIR/$DMG_NAME" >/dev/null
rm -rf "$STAGE_DIR"

echo "==> Computing SHA256SUMS.txt..."
(cd "$ASSETS_DIR" && shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt)
cat "$ASSETS_DIR/SHA256SUMS.txt"

if [[ "$PUBLISH" == "--publish" ]]; then
    echo "==> Publishing GitHub Release v$VERSION..."
    gh release create "v${VERSION}" \
        "$ASSETS_DIR/$DMG_NAME" \
        "$ASSETS_DIR/$ZIP_NAME" \
        "$ASSETS_DIR/SHA256SUMS.txt" \
        --title "Sable v${VERSION} (macOS Apple Silicon)" \
        --generate-notes \
        --latest
fi

echo "Done! Release artifacts ready in $ASSETS_DIR"
