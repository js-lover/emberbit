#!/bin/bash
# One-command release: build + sign + notarize, Sparkle appcast, GitHub release, Homebrew cask.
#
#   scripts/publish.sh 1.0.1            # full release
#   DRY_RUN=1 scripts/publish.sh 1.0.1  # build, notarize and update files, but don't tag / push / upload
#
# Requires: Developer ID cert + notarytool profile (see docs/DISTRIBUTION.md), Sparkle EdDSA key in the
# login Keychain (generate_keys), `gh` logged in, a clean git tree on main.
# Optional: TAP_DIR=/path/to/homebrew-tap checkout -> Casks/emberbit.rb is updated, committed and pushed there.
set -euo pipefail
cd "$(dirname "$0")/.."

VER="${1:?usage: scripts/publish.sh <version, e.g. 1.0.1>}"
[[ "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must look like 1.2.3" >&2; exit 1; }
REPO="js-lover/emberbit"
TAG="v$VER"
DMG="dist/Emberbit-$VER.dmg"
DRY="${DRY_RUN:-0}"

step() { printf "\n\033[1;36m▸ %s\033[0m\n" "$*"; }
die() { echo "✗ $*" >&2; exit 1; }

step "Preflight"
[[ -z "$(git status --porcelain)" ]] || die "git tree not clean — commit first"
[[ "$(git branch --show-current)" == main ]] || die "not on main"
git rev-parse "$TAG" >/dev/null 2>&1 && die "tag $TAG already exists"
security find-identity -v -p codesigning | grep -q "Developer ID Application" || die "no Developer ID Application certificate"
xcrun notarytool history --keychain-profile "${NOTARY_PROFILE:-emberbit}" >/dev/null 2>&1 || die "notarytool profile '${NOTARY_PROFILE:-emberbit}' missing"
[[ -n "$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' Resources/Info.plist 2>/dev/null)" ]] || die "SUPublicEDKey empty in Info.plist (run generate_keys)"
[[ "$DRY" == 1 ]] || gh auth status >/dev/null 2>&1 || die "gh not logged in"
grep -q "## \[$VER\]" CHANGELOG.md || die "CHANGELOG.md has no '## [$VER]' section"

step "Version $VER"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" Resources/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M)" Resources/Info.plist
sed -i '' "s/^## \[$VER\] - Unreleased/## [$VER] - $(date +%F)/" CHANGELOG.md

step "Tests"
swift test 2>&1 | tail -3

step "Build, sign, notarize"
VERSION="$VER" scripts/release.sh
[[ -f "$DMG" ]] || die "$DMG not produced"
xcrun stapler validate "$DMG" >/dev/null || die "DMG is not notarized/stapled"

step "Sparkle appcast (docs/appcast.xml)"
GEN=$(find .build/artifacts -type f -path "*Sparkle/bin/generate_appcast" | head -1)
[[ -n "$GEN" ]] || die "generate_appcast not found (swift package resolve)"
WORK=$(mktemp -d)
cp "$DMG" "$WORK/"
[[ -f docs/appcast.xml ]] && cp docs/appcast.xml "$WORK/appcast.xml"
# Release notes shown in the update dialog: this version's CHANGELOG section.
awk -v v="$VER" '$0 ~ "^## \\[" v "\\]" {on=1; next} /^## \[/ {on=0} on' CHANGELOG.md > "$WORK/notes.md"
# Same basename as the DMG = Sparkle picks it up as release notes (simple Markdown -> HTML).
awk 'BEGIN{print "<ul>"} /^### /{sub(/^### /,""); print "</ul><h4>" $0 "</h4><ul>"; next}
     /^[-*] /{sub(/^[-*] /,""); print "<li>" $0 "</li>"} END{print "</ul>"}' "$WORK/notes.md" > "$WORK/Emberbit-$VER.html"
"$GEN" --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
       --embed-release-notes --maximum-versions 10 --link "https://github.com/$REPO" "$WORK"
cp "$WORK/appcast.xml" docs/appcast.xml
NOTES="$WORK/notes.md"

step "Homebrew cask"
SHA=$(shasum -a 256 "$DMG" | awk '{print $1}')
sed -i '' -E "s/^  version \".*\"/  version \"$VER\"/; s/^  sha256 \".*\"/  sha256 \"$SHA\"/" packaging/homebrew/emberbit.rb

if [[ "$DRY" == 1 ]]; then
  echo "DRY_RUN: files updated (Info.plist, docs/appcast.xml, packaging/homebrew/emberbit.rb); nothing tagged or uploaded."
  exit 0
fi

step "Commit, tag, push"
git add Resources/Info.plist CHANGELOG.md docs/appcast.xml packaging/homebrew/emberbit.rb
git commit -m "Release $VER"
git tag -a "$TAG" -m "Emberbit $VER"
git push origin main "$TAG"

step "GitHub release"
gh release create "$TAG" "$DMG" --repo "$REPO" --title "Emberbit $VER" --notes-file "$NOTES"

if [[ -n "${TAP_DIR:-}" ]]; then
  step "Homebrew tap ($TAP_DIR)"
  mkdir -p "$TAP_DIR/Casks"
  cp packaging/homebrew/emberbit.rb "$TAP_DIR/Casks/emberbit.rb"
  git -C "$TAP_DIR" add Casks/emberbit.rb
  git -C "$TAP_DIR" commit -m "emberbit $VER"
  git -C "$TAP_DIR" push
fi

rm -rf "$WORK"
echo "✅ Emberbit $VER released: https://github.com/$REPO/releases/tag/$TAG"
