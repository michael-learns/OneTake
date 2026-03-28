#!/bin/bash
set -euo pipefail

# Build a macOS DMG installer for OneTake
# Usage: ./scripts/build-installer.sh

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
DIST_DIR="$PROJECT_ROOT/dist"
APP_NAME="OneTake"
DMG_NAME="OneTake-Installer"
STAGING_DIR="$BUILD_DIR/dmg-staging"
DERIVED_DATA="$BUILD_DIR/DerivedData"

echo "==> Cleaning previous build artifacts..."
rm -rf "$STAGING_DIR" "$DERIVED_DATA"
mkdir -p "$DIST_DIR" "$STAGING_DIR"

echo "==> Generating Xcode project..."
cd "$PROJECT_ROOT"
xcodegen generate

echo "==> Building $APP_NAME (Release)..."
xcodebuild build \
  -scheme "$APP_NAME" \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  -quiet

# Locate the built .app bundle
APP_PATH="$DERIVED_DATA/Build/Products/Release/$APP_NAME.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: $APP_PATH not found"
  exit 1
fi

echo "==> Preparing DMG staging..."
cp -R "$APP_PATH" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

# Get version from the built app's Info.plist, fall back to "1.0"
VERSION=$(defaults read "$APP_PATH/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "1.0")
DMG_FINAL="$DIST_DIR/${DMG_NAME}-${VERSION}.dmg"

# Remove existing DMG with the same name
rm -f "$DMG_FINAL"

echo "==> Creating DMG..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_FINAL"

echo "==> Cleaning up staging..."
rm -rf "$STAGING_DIR"

echo ""
echo "Installer created: $DMG_FINAL"
echo "Size: $(du -h "$DMG_FINAL" | cut -f1)"
