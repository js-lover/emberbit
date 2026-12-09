#!/bin/bash
# Copies Sparkle.framework (from the SwiftPM binary artifact) into an app bundle and signs it
# inside-out, as Sparkle's docs describe for non-sandboxed apps. Run BEFORE signing the app itself.
#
#   scripts/embed-sparkle.sh <App.app> <signing identity or -> [extra codesign flags…]
#   e.g. scripts/embed-sparkle.sh dist/Emberbit.app "Developer ID Application: …" --options runtime --timestamp
set -euo pipefail
cd "$(dirname "$0")/.."

APP="$1"; IDENTITY="$2"; shift 2
SRC=$(find .build/artifacts -type d -path "*Sparkle.xcframework/macos-*/Sparkle.framework" -maxdepth 6 2>/dev/null | head -1)
if [[ -z "$SRC" ]]; then
  echo "Sparkle.framework not found under .build/artifacts — run 'swift package resolve' first." >&2
  exit 1
fi

mkdir -p "$APP/Contents/Frameworks"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework"
ditto "$SRC" "$APP/Contents/Frameworks/Sparkle.framework"   # ditto keeps the Versions/ symlinks intact
# Headers are only needed at build time.
FW="$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$FW/Versions/B/Headers" "$FW/Versions/B/PrivateHeaders" "$FW/Versions/B/Modules" "$FW/Headers" "$FW/PrivateHeaders" "$FW/Modules"

sign() { codesign --force --sign "$IDENTITY" "$@" >/dev/null; }
V="$FW/Versions/B"
sign "$@" "$V/XPCServices/Installer.xpc"
sign "$@" --preserve-metadata=entitlements "$V/XPCServices/Downloader.xpc"
sign "$@" "$V/Autoupdate"
sign "$@" "$V/Updater.app"
sign "$@" "$FW"
echo "Embedded and signed Sparkle.framework"
