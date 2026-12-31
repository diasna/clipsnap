#!/usr/bin/env bash
set -euo pipefail

REPO="diasna/clipsnap"
VERSION="${1:-v1.1.0}"
ASSET="ClipSnap-${VERSION}-macos-arm64.zip"
URL="https://github.com/${REPO}/releases/download/${VERSION}/${ASSET}"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "==> Downloading ClipSnap ${VERSION}..."
curl -fL "$URL" -o "$TMP_DIR/$ASSET"

echo "==> Extracting ClipSnap.app..."
ditto -x -k "$TMP_DIR/$ASSET" "$TMP_DIR"

echo "==> Installing to /Applications/ClipSnap.app..."
pkill -x ClipSnap 2>/dev/null || true
rm -rf /Applications/ClipSnap.app
ditto "$TMP_DIR/ClipSnap.app" /Applications/ClipSnap.app
xattr -dr com.apple.quarantine /Applications/ClipSnap.app 2>/dev/null || true

echo "==> Launching ClipSnap..."
open -a /Applications/ClipSnap.app
echo "Done! ClipSnap is now running in your menu bar (press Ctrl+Shift+V for history or Cmd+Ctrl+Shift+4 to capture)."
