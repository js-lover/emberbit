#!/bin/bash
# Builds a universal Emberbit.app and packages it as a DMG.
#
# With a "Developer ID Application" certificate in the keychain and a notarytool profile,
# the DMG is signed (hardened runtime), notarized and stapled, ready to share.
# Without them it falls back to an ad-hoc signed DMG that only runs on this Mac without warnings.
#
# Environment:
#   DEVELOPER_ID     Signing identity, e.g. "Developer ID Application: Ad Soyad (TEAMID)". Auto-detected if unset.
#   NOTARY_PROFILE   Keychain profile created with `xcrun notarytool store-credentials`. Default: emberbit
#   VERSION          Overrides CFBundleShortVersionString (e.g. 1.1.0)
#   APPCAST_DIR      Optional. If set, the DMG is copied there and Sparkle's generate_appcast updates
#                    appcast.xml in that folder (signs with the EdDSA key from your login Keychain).
#
# Sparkle auto-updates (off until Resources/Info.plist has SUFeedURL + SUPublicEDKey):
#   1. One time: .build/artifacts/sparkle/Sparkle/bin/generate_keys
#      -> stores the private key in your Keychain and prints the public key; put it in SUPublicEDKey.
#      (Back it up: generate_keys -x private.key. Losing it means users can't update anymore.)
#   2. Host appcast.xml + DMGs somewhere (e.g. GitHub Pages) and set SUFeedURL to the appcast URL.
#   3. APPCAST_DIR=/path/to/site scripts/release.sh  -> upload the folder.
set -euo pipefail
cd "$(dirname "$0")/.."

NOTARY_PROFILE="${NOTARY_PROFILE:-emberbit}"
OUT="dist"
APP="$OUT/Emberbit.app"
ENT="Resources/Emberbit.entitlements"

step() { printf "\n\033[1;33m▸ %s\033[0m\n" "$*"; }

step "Universal build (arm64 + x86_64)"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Emberbit"
lipo -info "$BIN"

step "App bundle"
rm -rf "$OUT" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Emberbit"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" "$APP/Contents/Info.plist"
fi
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="$OUT/Emberbit-$VER.dmg"

if [[ -z "${DEVELOPER_ID:-}" ]]; then
  DEVELOPER_ID=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
fi

if [[ -n "$DEVELOPER_ID" ]]; then
  MODE=release
  step "Signing with Developer ID (hardened runtime)"
  scripts/embed-sparkle.sh "$APP" "$DEVELOPER_ID" --options runtime --timestamp
  codesign --force --options runtime --timestamp --entitlements "$ENT" --sign "$DEVELOPER_ID" "$APP"
else
  MODE=local
  step "No Developer ID certificate found — ad-hoc signing (local use only)"
  scripts/embed-sparkle.sh "$APP" -
  codesign --force --entitlements "$ENT" --sign - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

step "DMG"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Emberbit" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [[ "$MODE" == release ]]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    step "Notarizing (this can take a few minutes)"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl -a -t open --context context:primary-signature -v "$DMG" || true
    echo "✅ Notarized: $DMG"
  else
    echo "⚠️  Signed but NOT notarized: notarytool profile '$NOTARY_PROFILE' not found."
    echo "   Create it once:  xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <email> --team-id <TEAMID>"
    echo "   Then re-run this script.  Output: $DMG"
  fi
else
  echo "ℹ️  Local build: $DMG"
  echo "   Other Macs will show a Gatekeeper warning. See docs/DISTRIBUTION.md for Developer ID + notarization."
fi

if [[ -n "${APPCAST_DIR:-}" ]]; then
  step "Sparkle appcast"
  GEN=$(find .build/artifacts -type f -path "*Sparkle/bin/generate_appcast" | head -1)
  if [[ -z "$GEN" ]]; then
    echo "generate_appcast not found under .build/artifacts (run 'swift package resolve')." >&2
    exit 1
  fi
  mkdir -p "$APPCAST_DIR"
  cp "$DMG" "$APPCAST_DIR/"
  "$GEN" "$APPCAST_DIR"
  echo "Appcast updated: $APPCAST_DIR/appcast.xml"
fi
