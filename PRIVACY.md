# Privacy & Security

Emberbit runs entirely on your Mac. It has no account, no analytics, no telemetry, and no crash reporting.

## What it reads

| Data | Why | Where it goes |
|---|---|---|
| Claude Code hook events (session id, folder, tool name and input, prompt text) | To show progress in the notch | Stays on your Mac (`127.0.0.1:47811`, local only) |
| Claude Code transcript files (`~/.claude/projects/…/*.jsonl`) | Last reply, context gauge, token stats | Stays on your Mac |
| Terminal tab contents (Terminal, iTerm2, tmux, kitty, WezTerm) | Detect that a turn ended; send your replies | Stays on your Mac |
| Positions of menu-bar items in the front app (Accessibility, optional) | Fit the island next to the menu bar | Stays on your Mac |
| Claude Code login token from the Keychain (`Claude Code-credentials`), **only if you turn on "Plan limits"** | Read your 5-hour / 7-day usage | Sent only to `api.anthropic.com`; never stored or logged |

## Network requests

Emberbit makes no network requests by default. Each of these happens only if you enable it:

- **Plan limits** (off by default): `GET https://api.anthropic.com/api/oauth/usage`. This endpoint is **unofficial and undocumented** and may change or stop working.
- **Phone notifications** (off by default): sent to the ntfy server you set (default `https://ntfy.sh`). Anyone who knows your topic name can read those messages. Use "Don't send command details" to send only the project and tool name.
- **Automatic updates**: Sparkle checks the appcast URL in `Info.plist`. It is disabled while that URL is empty.

## What it writes

- `~/.claude/settings.json`: Emberbit's hook entries, after you approve. It backs the file up first to `settings.json.emberbit.bak`, and only touches entries that contain `/emberbit/`.
- `~/.codex/hooks.json` and `~/.gemini/settings.json`: only if you install those hooks from Settings. Backups end in `.emberbit.bak`.
- `~/Library/Application Support/Emberbit/stats.json`: local daily statistics.
- `~/Library/Caches/Emberbit/images`: images you paste into a reply.

## Local hook server

The server listens on `127.0.0.1` only, never on your network. Requests that carry a browser `Origin` header are rejected, so a web page cannot talk to it. Debug routes are off unless `EMBERBIT_DEBUG=1` is set.

## Auto-approve ("YOLO list")

Auto-approve is off by default. When it is on, matching tool calls are approved **without asking you**. Only add tools you fully trust.

`Bash(...)` rules never match commands that contain chaining or redirection: `;`, `&&`, `||`, `|`, backticks, `$(`, `>`, `<`, or a newline. Only the bare `Bash` rule approves everything, which is dangerous. Questions (`AskUserQuestion`) and plan approval are never auto-approved.

## Permissions macOS may ask for

- **Automation** (Terminal, iTerm2, Ghostty): to focus the right tab and type your reply.
- **Accessibility** (optional): to measure menu-bar items.
- **Notifications**: for "done" and "waiting" alerts.

## Reporting a security issue

Please open a private security advisory on GitHub (`Security` → `Report a vulnerability`) rather than a public issue.

---

Emberbit is an independent open-source project. It is not affiliated with or endorsed by Anthropic, OpenAI or Google. Claude is a trademark of Anthropic PBC.
