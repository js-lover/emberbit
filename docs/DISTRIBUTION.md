# Distribution: signing, notarization, updates and releases

Emberbit ships as a signed, notarized, universal DMG on GitHub Releases. The same DMG is used by the Sparkle appcast (served from GitHub Pages) and by the Homebrew cask in the `js-lover/homebrew-tap` repo.

After a one-time setup, a release is a single command:

```bash
scripts/publish.sh 1.0.1
```

## How the pieces fit

| Piece | Where |
|---|---|
| Build, sign, notarize, DMG | `scripts/release.sh` → `dist/Emberbit-<version>.dmg` |
| One-command release | `scripts/publish.sh <version>` |
| GitHub release with the DMG | `github.com/js-lover/emberbit/releases/tag/v<version>` |
| Sparkle appcast | `docs/appcast.xml` on `main`, served by GitHub Pages at `https://js-lover.github.io/emberbit/appcast.xml` |
| Homebrew cask (source of truth) | `packaging/homebrew/emberbit.rb` in this repo |
| Homebrew tap | `github.com/js-lover/homebrew-tap`, file `Casks/emberbit.rb` → `brew install --cask js-lover/tap/emberbit` |

## One-time setup

### 1. Apple Developer ID certificate

You need a paid [Apple Developer Program](https://developer.apple.com/programs/) membership. An "Apple Development" certificate only covers development and won't work for distribution.

1. Open Xcode, then go to Settings → Accounts, select your Apple ID, and click **Manage Certificates…**.
2. Click **+** and choose **Developer ID Application**.
3. Check that the certificate is installed:
   ```bash
   security find-identity -v -p codesigning
   # → "Developer ID Application: Your Name (TEAMID)"
   ```

### 2. Notarization credentials

1. Create an app-specific password at <https://account.apple.com> → Sign-In and Security → App-Specific Passwords.
2. Store a notarytool profile named `emberbit`. The password is kept in your Keychain.
   ```bash
   xcrun notarytool store-credentials emberbit \
     --apple-id <your-apple-id-email> --team-id <TEAMID> --password <app-specific-password>
   ```

### 3. Sparkle signing keys

Sparkle verifies every update with an EdDSA signature.

1. Generate a key pair. Run `swift package resolve` first if `.build/artifacts` doesn't exist yet.
   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```
   This stores the private key in your login Keychain and prints the public key.
2. **Back up the private key** somewhere safe, outside the repo:
   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x emberbit-sparkle-private.key
   ```
   If you lose it, existing users can never receive another update. Never commit it: `.gitignore` already excludes `*.pem` and `ed25519*`. On a new Mac, import the key with `generate_keys -f <file>`.
3. Fill in `Resources/Info.plist`:
   ```xml
   <key>SUFeedURL</key>
   <string>https://js-lover.github.io/emberbit/appcast.xml</string>
   <key>SUPublicEDKey</key>
   <string><!-- public key printed by generate_keys --></string>
   ```
   While either value is empty, Sparkle stays fully inert: no updater, no menu item, no network.

### 4. GitHub Pages for the appcast

In the `js-lover/emberbit` repo, go to Settings → Pages:

- **Source:** Deploy from a branch
- **Branch:** `main`, folder `/docs`

`docs/appcast.xml` is then served at `https://js-lover.github.io/emberbit/appcast.xml`. The appcast's download links point to the DMGs on GitHub Releases, so no binaries are committed to the repo.

### 5. GitHub CLI and Homebrew tap

- Install and log in to the GitHub CLI: `brew install gh && gh auth login`.
- Create the tap repo `github.com/js-lover/homebrew-tap` with a `Casks/` folder, and clone it locally, for example to `~/src/homebrew-tap`.
- Users then install with `brew install --cask js-lover/tap/emberbit`.

## Releasing

1. Add a `## [x.y.z] - YYYY-MM-DD` section to `CHANGELOG.md`. Keep each bullet on one line, because the section becomes the GitHub release notes and the Sparkle update notes.
2. Commit everything. `publish.sh` requires a clean tree on `main`.
3. Run:
   ```bash
   TAP_DIR=~/src/homebrew-tap scripts/publish.sh 1.0.1
   ```
   Use `DRY_RUN=1 scripts/publish.sh 1.0.1` to build, notarize and update the files without tagging, pushing or uploading anything.

What `publish.sh` does:

1. **Preflight:** clean git tree on `main`, tag doesn't exist yet, Developer ID certificate present, notarytool profile present, `SUPublicEDKey` set, `gh` logged in, and a CHANGELOG section for the version.
2. Sets `CFBundleShortVersionString` and a timestamp `CFBundleVersion` in `Info.plist`.
3. Runs `swift test`.
4. Runs `scripts/release.sh` to produce a universal build, sign it with hardened runtime, create the DMG, notarize it and staple the ticket. It then checks the staple.
5. Updates `docs/appcast.xml` with Sparkle's `generate_appcast`. Download URLs point to the GitHub release, and the CHANGELOG section is embedded as release notes.
6. Writes the new version and the DMG's SHA-256 into `packaging/homebrew/emberbit.rb`.
7. Commits `Info.plist`, `appcast.xml` and the cask, tags `v<version>`, and pushes.
8. Creates the GitHub release with the DMG attached.
9. If `TAP_DIR` is set, copies the cask to `$TAP_DIR/Casks/emberbit.rb`, then commits and pushes the tap.

Once GitHub Pages redeploys (usually within a minute or two), running apps pick up the update through Sparkle.

## release.sh on its own

`scripts/release.sh` can also be run directly, for example to test a DMG locally:

```bash
VERSION=1.1.0 scripts/release.sh
```

| Your setup | Result |
|---|---|
| No Developer ID certificate | Ad-hoc signed DMG. It works on your Mac, but other Macs show "developer cannot be verified" (right-click → Open gets past it). |
| Developer ID, but no notary profile | Signed but not notarized. Other Macs still show the warning. |
| Both | Signed, notarized and stapled. It opens on any Mac without a warning. |

Environment variables:

- `DEVELOPER_ID="Developer ID Application: Name (TEAMID)"` picks a certificate when you have more than one. By default it is auto-detected.
- `NOTARY_PROFILE` sets the notarytool profile name (default `emberbit`).
- `VERSION` overrides the version string.
- `APPCAST_DIR` copies the DMG into a folder and runs `generate_appcast` there. `publish.sh` handles the appcast for you, so you only need this for a manual flow.

Steps: universal build (arm64 + x86_64) → app bundle with Sparkle.framework embedded → signing with hardened runtime (`Resources/Emberbit.entitlements`) → DMG → DMG signature → `notarytool submit --wait` → `stapler staple` → `spctl` check.

## Notes

- AppleScript automation (tab focus and quick reply in Terminal, iTerm2 and Ghostty) needs the `com.apple.security.automation.apple-events` entitlement under hardened runtime. Without it, those features fail silently.
- The bundle ID is `io.github.js-lover.emberbit`. Settings from the pre-release `dev.local.clawdnotch` are migrated on first launch, but "Launch at login" and the macOS permissions must be granted again.
- The app isn't sandboxed, because it has to edit the Claude Code settings file and run a local server. That's why it's distributed as a DMG and not through the Mac App Store.
- Before announcing a release, test the install on a clean Mac or a fresh user account to confirm that Gatekeeper shows no warning.
