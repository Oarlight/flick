#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# Stable local identity: Accessibility (TCC) binds to bundle ID + certificate,
# so rebuilds keep their permission. Falls back to ad-hoc when the cert is absent.
SIGN_IDENTITY="${QUICKPAD_SIGN_IDENTITY:-}"

echo "==> Generating Xcode project via XcodeGen..."
xcodegen generate --quiet

echo "==> Building Release app bundle..."
xcodebuild \
  -project QuickPad.xcodeproj \
  -scheme QuickPad \
  -configuration Release \
  -derivedDataPath "$ROOT_DIR/build/DerivedData" \
  CODE_SIGN_IDENTITY="-" \
  -quiet \
  build

APP_SRC="$ROOT_DIR/build/DerivedData/Build/Products/Release/Flick.app"
APP_DST="$ROOT_DIR/build/Flick.app"

if [[ -e "$APP_DST" ]]; then mv "$APP_DST" "$(mktemp -d "$ROOT_DIR/build/.previous.XXXXXX")/Flick.bundle"; fi
cp -R "$APP_SRC" "$APP_DST"

if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Signing with \"$SIGN_IDENTITY\""
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DST"
else
  echo "==> Using ad-hoc signing (Accessibility may need to be granted again after rebuilding)"
fi
codesign --verify --strict "$APP_DST"

echo "==> Done: $APP_DST"
du -sh "$APP_DST" | awk '{print "    bundle size: "$1}'
