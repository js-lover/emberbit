#!/bin/bash
# Builds Emberbit.app into ./build and (optionally) copies it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Emberbit"
APP="build/Emberbit.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Emberbit"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Prefer a stable certificate (Apple Development / Developer ID): macOS ties privacy grants
# (Accessibility, Automation) to the signature, so ad-hoc builds lose them on every rebuild.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
[[ -z "$IDENTITY" ]] && IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)
if [[ -n "$IDENTITY" ]]; then
  scripts/embed-sparkle.sh "$APP" "$IDENTITY"
  codesign --force --entitlements Resources/Emberbit.entitlements --sign "$IDENTITY" "$APP" >/dev/null
  echo "Signed with: ${IDENTITY%% (*}"
else
  scripts/embed-sparkle.sh "$APP" -
  codesign --force --entitlements Resources/Emberbit.entitlements --sign - "$APP" >/dev/null
  echo "Signed ad-hoc (privacy permissions reset on each rebuild)"
fi
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Emberbit 2>/dev/null || true
  rm -rf /Applications/Emberbit.app
  cp -R "$APP" /Applications/
  open /Applications/Emberbit.app
  echo "Installed to /Applications and launched"
fi
