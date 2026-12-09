# Security Policy

## Reporting a vulnerability

Please **do not** report security problems in public issues.

Report them privately through GitHub: open the repository's **Security** tab, then choose **Report a vulnerability** ([private security advisory](https://github.com/js-lover/emberbit/security/advisories/new)).

Please include:

- what the issue is and its impact
- steps to reproduce
- the Emberbit and macOS versions

You should get a reply within a few days. Once a fix is released, the advisory is published with credit to you, unless you'd rather stay anonymous.

## Supported versions

Only the latest release gets security fixes. Sparkle updates deliver them automatically.

## Scope

These areas are especially in scope:

- **Local hook server** (`127.0.0.1:47811`): any way for another process, a web page or a remote host to inject events, approve or deny permissions, answer questions, or read session data. The server is meant to accept only local, non-browser requests (requests carrying an `Origin` header are rejected), and its debug routes need `EMBERBIT_DEBUG=1`.
- **Auto-approve:** any way to get a tool call approved that the user's rules shouldn't match. Examples: bypassing the `Bash(...)` chaining and redirection checks, path-glob escapes, domain-matching tricks, or auto-approving `AskUserQuestion` / `ExitPlanMode`.
- **Keychain:** handling of the Claude Code login token used by the opt-in plan-limits feature. It must be read only when the feature is on, sent only to `api.anthropic.com`, and never stored or logged.
- **Config file edits:** corruption or unintended changes to `~/.claude/settings.json`, `~/.codex/hooks.json` or `~/.gemini/settings.json`.
- **Terminal automation:** a quick reply or other text reaching the wrong tab or pane, or being executed in an unexpected way.
- **Update channel:** problems with Sparkle signature checks or the appcast.

These are out of scope:

- risks that come from the user deliberately adding broad auto-approve rules (for example a bare `Bash` rule, which approves every command, as the settings note explains).
- ntfy topic secrecy when the user shares their topic name.
- issues in Claude Code, Codex CLI, Gemini CLI or terminal apps themselves. Please report those upstream.

See [PRIVACY.md](PRIVACY.md) for what Emberbit reads, writes and sends.
