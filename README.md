# Emberbit

<img src="Resources/AppIcon-1024.png" width="128" alt="Emberbit app icon">

**A pixel-art ember spirit that lives in your MacBook's notch and shows what Claude Code is doing, so you can approve, answer and reply without switching windows.**

Türkçe: [README.tr.md](README.tr.md)

![Emberbit in the notch](docs/images/hero.png)

Emberbit is a native macOS app (SwiftUI + AppKit). It sits in the notch like a Dynamic Island. On Macs without a notch it sits at the top centre of the menu bar. It follows your Claude Code sessions live through Claude Code hooks. Everything runs locally, with no account and no telemetry.

## Demo

https://github.com/user-attachments/assets/4e1df807-9921-4e30-a779-c91396b772ae

## Features

### Live progress
- **Compact island:** an animated Emberbit on the left, with plan progress (`2/5`) or elapsed time. On the right, a flickering pixel ember with changing forge-themed verbs (*Kindling…, Tempering…*), plus colored micro-dots when multiple agents run concurrently. Short labels appear for "needs approval", "waiting" and "done".
- **Expanded island** (hover, or ⌥⌘C): project, current activity, elapsed time, step count, context-window gauge, the plan (TodoWrite / TaskCreate), recent steps, and a focus mode that keeps permission and question cards front and centre.
- **When a task finishes:** an expandable summary card with Markdown rendering, short chat history, and one-click copy.
- **Subagents:** mini Emberbits appear under the mascot while Task/Agent subagents run.
- Detects tasks interrupted with Esc, lets you interrupt running terminal turns directly from the notch, and automatically prunes closed Terminal/iTerm tabs.

### Approve and answer from the notch
- **Permission cards:** Allow / Always allow / Deny / Terminal. Edits show a red/green **diff preview** (Edit, MultiEdit, Write).
- **Questions** (`AskUserQuestion`): the options are clickable in the notch, and your answer goes straight back to Claude.
- **Smart routing:** if you're already looking at that session's terminal tab, Claude asks there as usual. Switch to the tab later and a waiting card moves to the terminal.
- **Shortcuts:** ⌥⌘↩ allow, ⌥⌘⌫ deny.

### Replies and new chats
- **Quick reply:** type in the notch while Claude waits for you (or queue a message while it works). The text is typed into the right terminal tab and sent.
- **Images:** paste with ⌘V, drag and drop, or click 📎. Images are saved as PNGs in a local cache and added to the message as file paths, which Claude reads.
- **New chat:** pick a prompt, a project folder, and any installed CLI agent (Claude, Codex, Gemini); it starts in a new Terminal or iTerm2 window, using whichever of the two you last used.

### Multiple sessions
- Horizontally scrollable session tabs with agent color dots, hover close (`×`), and a quick menu (`…`) for clearing idle tabs, opening Stats/Settings, or muting alerts for 1 hour. Switch with ⌥⌘] / ⌥⌘[.
- **Open app** (⌥⌘T) brings that exact terminal tab, pane, or desktop app (Antigravity, VS Code, Cursor…) to the front.

### Supported terminals

| Terminal | Focus tab | Reply from notch | Notes |
|---|---|---|---|
| Terminal.app | ✓ | ✓ | AppleScript |
| iTerm2 | ✓ | ✓ | AppleScript |
| tmux | ✓ | ✓ | Through the `tmux` CLI, in any terminal |
| kitty | ✓ | ✓ | Needs `allow_remote_control yes` and `listen_on unix:/tmp/kitty` in `kitty.conf` |
| WezTerm | ✓ | ✓ | Through the `wezterm cli` |
| Ghostty | ✓ | ✓ | Ghostty 1.3+ AppleScript. It can't read the screen. |
| Warp | app only | — | Only the app is brought to the front. Inside tmux, tmux is used. |

Other hosts (Claude Desktop, VS Code, …) are brought to the front as an app.

### Other agents
- **Codex CLI**, **Gemini CLI** and **Antigravity** (Desktop / IDE / CLI): install or remove their hooks from Settings → Other agents (`~/.codex/hooks.json`, `~/.gemini/settings.json`, `~/.gemini/config/hooks.json`, with a `.emberbit.bak` backup made before the first write).
- For Codex, approve the hooks once inside Codex with `/hooks`. After that, permissions can be granted from the notch.
- Gemini and Antigravity show status only; approvals stay in their own app.

### Plan limits (opt-in)
- Shows 5-hour and 7-day usage percentages in the island's top bar. Hover to see the reset time.
- Off by default. When you turn it on, Emberbit reads Claude Code's login from the Keychain with `/usr/bin/security` and sends it only to `api.anthropic.com/api/oauth/usage`. The token is never stored.
- **This endpoint is unofficial and undocumented and may stop working at any time.**

### Phone push via ntfy
- Permission requests, questions and finished tasks can be pushed to your phone through [ntfy](https://ntfy.sh), either ntfy.sh or your own server.
- An unguessable topic (`emberbit-…`) is generated for you. Subscribe to it in the ntfy app, and keep it secret: anyone who knows the topic can read the messages.
- By default Emberbit only pushes while you're away: when the screen is locked or asleep, or after 1/3/5/10 minutes with no keyboard or mouse input.
- "Don't send command details" sends only the project and tool name. "Send test" checks the connection.

### Auto-approve list ("YOLO list")
- Rules look like Claude Code permission rules: `Read`, `Bash(git status*)`, `Edit(src/**)`, `WebFetch(domain:example.com)`.
- Presets: Read-only tools, git read, Listing.
- **Safety rules:**
  - `Bash(...)` rules never match a command that contains `;`, `&&`, `||`, `|`, backticks, `$(`, `>`, `<` or a newline.
  - Questions and plan approvals are never auto-approved.
  - Each auto-approved call is shown in the session row.

### Quiet when you want it
- **Smart suppress:** no sound or notification when that session's tab is already in front.
- No sounds while the screen is locked. **Quiet hours** turn off sounds and notifications, and the island keeps working.
- macOS notifications as a fallback when the island isn't visible (screen locked or another display), or always.
- **Rebindable shortcuts** (Settings → Shortcuts): click, then press a new combination (it must include ⌘, ⌥ or ⌃). Esc cancels. You get a warning if another app already uses the combination.
- Low CPU use: animations and cursor polling stop while the screen is locked or asleep, and the idle mascot runs at half frame rate.
- The island keeps clear of menus and status icons.

### Stats and estimated token cost
- Stats window (⌘I): tasks per day, working time, approvals and denials, most-used tools, and projects.
- Token usage for today and the last 7 days, with an **estimated** cost at API list prices. Subscription plans aren't billed per token, so treat it as a rough guide.
- All of this data stays on your Mac.

### Language and updates
- English and Turkish UI: pick System / English / Türkçe at the top of Settings, or run `defaults write io.github.js-lover.emberbit appLanguage en`.
- Automatic updates through **Sparkle 2**, signed with EdDSA. They are fully inert while `SUFeedURL` / `SUPublicEDKey` in `Info.plist` are empty.

## Install

Emberbit needs **macOS 14 (Sonoma) or later**.

**Homebrew**
```bash
brew install --cask js-lover/tap/emberbit
```

**DMG:** download `Emberbit-<version>.dmg` from [GitHub Releases](https://github.com/js-lover/emberbit/releases), open it and drag Emberbit to Applications. Release builds are universal (Apple Silicon and Intel), signed and notarized.

**Build from source** (needs Xcode / Swift 5.10+):
```bash
git clone https://github.com/js-lover/emberbit.git
cd emberbit
scripts/build.sh --install     # builds Emberbit.app, copies it to /Applications and launches it
```
`build.sh` builds for Apple Silicon. Use `scripts/release.sh` for a universal DMG (see [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md)).

## First run

1. Emberbit asks before it adds its hooks to `~/.claude/settings.json`. Your existing settings and their key order are kept, and the file is backed up first to `~/.claude/settings.json.emberbit.bak`. Emberbit only touches entries that contain `/emberbit/`.
2. Claude Code sessions you start **after** the hooks are installed show up in the notch. When Emberbit updates, it refreshes its own hooks automatically.
3. macOS asks for these permissions when they're first needed:
   - **Automation** (Terminal, iTerm2, Ghostty): to focus the right tab and type your replies. Asked on your first quick reply or tab jump.
   - **Notifications**: for "done" and "waiting" alerts.
   - **Accessibility** (optional): to measure menu-bar items so the island doesn't cover them.

Try **Show demo** (⌘D in the menu-bar menu) to see the island without a real session.

From the command line: `Emberbit --install-hooks`, `Emberbit --uninstall-hooks`.

## Keyboard shortcuts

These shortcuts are global, and you can change them in Settings → Shortcuts.

| Shortcut | Action |
|---|---|
| ⌥⌘C | Open / close (peek) the island |
| ⌥⌘↩ | Allow the pending permission |
| ⌥⌘⌫ | Deny the pending permission |
| ⌥⌘T | Go to the session's terminal tab |
| ⌥⌘] | Next session |
| ⌥⌘[ | Previous session |

In the app: ⌘, opens Settings and ⌘I opens Stats.

## Configuration highlights

Open Settings with ⌘, from the menu-bar icon. Highlights:

- **Permissions:** approve from the notch, ask in the terminal when it's in front, and move a waiting card to the terminal when you switch to that tab.
- **Appearance:** screen (notched display / follow mouse / active display), keep clear of menus and icons, open on hover while idle, spinner verb language.
- **Sound and notifications:** attention and done sounds, macOS notification mode, smart suppress, silence while locked, quiet hours.
- **Plan limits**, **phone notifications (ntfy)**, **auto-approve**, **other agents**, **shortcuts**.
- **System:** language, launch at login, install or remove hooks, automatic updates.

Environment variables for development: `EMBERBIT_DEBUG=1` (debug routes), `EMBERBIT_SETTINGS_PATH`, `EMBERBIT_STATS_PATH`.

## How it works

Claude Code hooks (`SessionStart`, `SessionEnd`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `Stop`, `SubagentStop`, `PreCompact`) post the event JSON with `curl` to `127.0.0.1:47811`. Request headers carry the terminal app and TTY.

Permission and question requests stay open until you decide, and your answer goes back to Claude as the hook's output. If Emberbit isn't running, `curl` fails at once and Claude Code carries on normally.

Context usage, last replies and token counts are read incrementally from the session transcript.

## Privacy

Emberbit runs entirely on your Mac. It has no account, analytics, telemetry or crash reporting, and it makes **no network requests by default**. Plan limits, ntfy push and Sparkle updates each happen only if you enable or configure them.

The hook server listens on loopback only and rejects browser-originated requests (anything with an `Origin` header). Approvals only come from the island's buttons or your shortcuts.

See [PRIVACY.md](PRIVACY.md) for exactly what Emberbit reads, writes and sends.

## Uninstall

1. Click the menu-bar icon and choose **Uninstall hooks**. This removes only Emberbit's entries from `~/.claude/settings.json`. If you installed Codex or Gemini hooks, remove them in Settings → Other agents.
2. Quit Emberbit and delete `/Applications/Emberbit.app`. If you installed with Homebrew, run `brew uninstall --cask emberbit`.
3. Optional leftovers:
   - `~/Library/Application Support/Emberbit` (stats)
   - `~/Library/Caches/Emberbit` (pasted images)
   - backup files ending in `.emberbit.bak` next to the settings files Emberbit edited. You can restore from these if you ever need to.

## Building and testing

```bash
swift build                                              # debug build
swift test                                               # unit + integration tests
$(swift build --show-bin-path)/Emberbit                    # run the debug build
$(swift build --show-bin-path)/Emberbit --snapshot /tmp/snaps      # render every island state to PNG
$(swift build --show-bin-path)/Emberbit --icon /tmp/icon           # regenerate AppIcon.iconset / .icns / 1024 PNG
$(swift build --show-bin-path)/Emberbit --mascot-sheet /tmp/sheet  # contact sheets of every mascot mood
EMBERBIT_DEBUG=1 $(swift build --show-bin-path)/Emberbit     # enables GET /emberbit/state and POST /emberbit/debug-resolve/<allow|deny|answer>
```

Release builds, signing, notarization and publishing are covered in [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md).

## Project layout

| File (`Sources/Emberbit/`) | Role |
|---|---|
| `main.swift` | App delegate, menu-bar menu, CLI flags |
| `HookServer` | Loopback HTTP server for hook events |
| `SessionStore` | Session state, permissions, questions, transcript scanning, diffs |
| `TranscriptReader`, `SubagentTracker` | Incremental transcript parsing (replies, usage), running subagents |
| `NotchController`, `MenuBarScanner`, `SystemState` | Panel, screen choice, hover, menu-bar space, lock/sleep state |
| `IslandView`, `RecentChatView`, `ClaudeSpinner` | SwiftUI island, last-reply card, spinner verbs |
| `Mascot`, `EmberbitArt` | Code-drawn pixel Emberbit, icon and mascot-sheet generation |
| `TerminalBridge`, `TerminalBackends` | Tab focus, quick reply and front-tab detection per terminal |
| `HotKeyBindings` | Global shortcuts and the shortcut recorder |
| `HookInstaller`, `OrderedJSON` | Order-preserving `settings.json` editing |
| `AgentEvents`, `AgentInstallers` | Codex CLI / Gemini CLI events and hook installers |
| `AutoApprove` | Auto-approve rules and safety checks |
| `Push` | ntfy phone notifications |
| `UsageLimits` | Opt-in plan limit lookup |
| `ImageAttachments` | Pasted and dropped images |
| `StatsStore`, `StatsView`, `TokenUsageView`, `TokenPricing` | Stats, token usage, estimated cost |
| `Notifier`, `SettingsView` | Notifications, settings window |
| `AppUpdater` | Sparkle wrapper |
| `L10n` | In-code English/Turkish strings (`L("tr", "en")`) |
| `LegacyMigration` | One-time migration from the pre-release name "Clawd Notch" |
| `Snapshot` | `--snapshot` renderer for visual checks |

## Mascot

Emberbit is a small pixel-art ember spirit: a living flame with a solid rounded base and two square eyes, drawn entirely in code with no image files. Its moods:

| State | Animation |
|---|---|
| Idle | Flame tips flicker, the inner glow breathes, eyes glance around |
| Sleeping | Burns down to a grey coal with pulsing cracks and a wisp of smoke |
| Thinking | Sways slowly, looks up, sparks drift past |
| Working (edit / command) | Burns tall and fast, eyes narrowed, sparks shooting up |
| Reading | Eyes scan left to right, steady flame |
| Searching | Sways side to side while a scout spark circles it |
| Waiting for you | Flares hot blue and shows `!` |
| Done | Flares up with embers popping outward, `^ ^` eyes |
| Waving | A small flame tendril waves |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately as described in [SECURITY.md](SECURITY.md). Release history is in [CHANGELOG.md](CHANGELOG.md).

## Credits and disclaimer

Emberbit is an independent project, not affiliated with or endorsed by Anthropic, OpenAI or Google. Claude is a trademark of Anthropic PBC.

Auto-updates are powered by [Sparkle](https://sparkle-project.org).

## License

[MIT](LICENSE) © 2026 Barış Aydın
