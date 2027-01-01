#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

if [[ -d "$REPO_ROOT/AirControl.xcodeproj" ]]; then
  XCODEPROJ="$REPO_ROOT/AirControl.xcodeproj"
elif [[ -d "$REPO_ROOT/AirControl/AirControl.xcodeproj" ]]; then
  XCODEPROJ="$REPO_ROOT/AirControl/AirControl.xcodeproj"
else
  echo "Error: Could not find AirControl.xcodeproj under $REPO_ROOT"
  exit 1
fi

SCHEME="AirControl"
APP_NAME="AirControl"
VERSION="${1:-1.0.0}"
DIST_DIR="$REPO_ROOT/dist"
BUILD_DIR="$DIST_DIR/build"
STAGING_DIR="$DIST_DIR/dmg_staging"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}-Universal.dmg"

echo "============================================================"
echo " Building ${APP_NAME} v${VERSION} (Universal: arm64 + x86_64)"
echo "============================================================"

rm -rf "$BUILD_DIR" "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$DIST_DIR" "$STAGING_DIR"

echo "1/4 Compiling Universal Release binary..."
xcodebuild \
  -project "$XCODEPROJ" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  clean build

APP_PATH="$BUILD_DIR/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: Release .app not found at $APP_PATH"
  exit 1
fi

echo "2/4 Applying clean ad-hoc signature..."
xattr -cr "$APP_PATH"
codesign --force --deep --sign - "$APP_PATH"

echo "3/4 Verifying Universal Binary architectures..."
lipo -info "$APP_PATH/Contents/MacOS/${APP_NAME}"

echo "4/4 Packaging ${DMG_PATH}..."
cp -R "$APP_PATH" "$STAGING_DIR/"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGING_DIR"

echo ""
echo "============================================================"
echo " Release Ready!"
echo " App: $APP_PATH"
echo " DMG: $DMG_PATH"
echo "============================================================"
