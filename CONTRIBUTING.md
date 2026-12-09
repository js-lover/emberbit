# Contributing to Emberbit

Thanks for your interest! Bug reports, ideas and pull requests are all welcome.

## Before you start

- For anything bigger than a small fix, please open an issue first so we can agree on the approach.
- Security problems: please don't open a public issue. See [SECURITY.md](SECURITY.md).
- By contributing you agree that your work is released under the [MIT License](LICENSE) and that you'll follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Build and test

Requirements: macOS 14+, Xcode or a Swift 5.10+ toolchain.

```bash
swift build                                          # debug build
swift test                                           # all tests must pass
$(swift build --show-bin-path)/Emberbit                # run it
$(swift build --show-bin-path)/Emberbit --snapshot /tmp/snaps   # render every island state to PNG
scripts/build.sh --install                           # build Emberbit.app and install it to /Applications
```

Useful while developing:

- `EMBERBIT_DEBUG=1` turns on `GET /emberbit/state` and `POST /emberbit/debug-resolve/<allow|deny|answer>`.
- `EMBERBIT_SETTINGS_PATH=/tmp/settings.json` and `EMBERBIT_STATS_PATH=/tmp/stats.json` keep your real Claude settings and stats untouched.
- Use **Show demo** (⌘D in the menu-bar menu) to exercise the island without a real Claude Code session.

## Code style

- **SwiftUI + AppKit.** Views live in SwiftUI. Windows, panels, the status item and system integration use AppKit. Match the style of the file you're editing.
- **No new dependencies** unless discussed first. Sparkle is the only third-party package.
- **Bilingual UI.** Every user-visible string is written in place as `L("Türkçe", "English")`. There are no `.lproj` tables. If you don't speak Turkish, write your best attempt or put the English text in both slots and say so in the PR. A maintainer will fix it.
- **No network calls without opt-in.** Emberbit makes no network requests by default. Any new request must be off by default, controlled by a clear setting, and documented in [PRIVACY.md](PRIVACY.md).
- **Keep the hook server local.** It binds to `127.0.0.1` only and rejects requests with an `Origin` header. Don't loosen that.
- **Be careful with user files.** Edits to `~/.claude/settings.json` (and the Codex/Gemini configs) must preserve key order, keep the user's own entries, and back the file up first.
- Keep comments short and explain *why*, not *what*.

## Tests

- New features and bug fixes need tests in `Tests/EmberbitTests`. Pure logic (parsing, rules, matching, installers) should be unit tested. The hook server has integration tests.
- UI changes: run `--snapshot` and attach before/after images to the PR.
- Never let a test touch real user files. Use the `EMBERBIT_*_PATH` overrides or temporary directories.

## Pull requests

1. Fork and create a branch from `main`.
2. Keep each PR focused on one change.
3. Make sure `swift build` and `swift test` pass. CI runs both.
4. Add a line under an `## [Unreleased]` section in [CHANGELOG.md](CHANGELOG.md) for user-facing changes.
5. Fill in the pull request template.
