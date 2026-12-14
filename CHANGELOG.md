# Changelog

All notable changes to Emberbit are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

<!-- scripts/publish.sh uses the "## [x.y.z]" section as GitHub release notes and Sparkle update notes. Keep each bullet on one line. -->

## [1.0.1] - Unreleased

### Permissions and agents
- Show waiting permission status in the notch even when a permission is deferred to the host terminal or IDE (fixes invisible approvals for Codex CLI and IDE-hosted Claude Code sessions).
- Make Gemini CLI ToolPermission notification matching case-insensitive and include the requesting tool name in the status line.
- Add terminal TTY and environment headers to Antigravity hooks so `agy` CLI sessions support tab focus and smart suppress.
- Auto-upgrade outdated Codex, Gemini, and Antigravity hooks on startup.

## [1.0.0] - 2026-12-11

First public release.

### Island
- Compact island in the notch (or the menu-bar centre on Macs without a notch) with Emberbit, an animated pixel-art ember spirit, plan progress or elapsed time, a flickering pixel-ember spinner with changing forge-themed verbs (English or Turkish), and colored multi-agent status dots when multiple sessions run at once.
- Expanded island on hover or ⌥⌘C: project, current activity, duration, step count, context-window gauge, plan (TodoWrite / TaskCreate), recent steps, and focus mode that hides secondary cards while a permission or question waits.
- Unified finished summary card that stays visible until your next prompt or dismiss, expands to full Markdown and short chat history, and includes a one-click copy button.
- Mini Emberbits for running subagents; no title flicker during subagent bursts.
- Detects tasks interrupted with Esc and can interrupt running terminal turns directly from the notch; automatically prunes closed Terminal/iTerm tabs and old demos.
- Multi-display support: notched screen, follow the mouse, or active screen; keeps clear of menus and status icons.

### Approvals and replies
- Permission cards with Allow / Always allow / Deny / Terminal and a red/green diff preview for Edit, MultiEdit and Write.
- AskUserQuestion options answered directly from the notch.
- Smart routing: asks in the terminal when you are looking at that session's tab, and hands a waiting card over to the terminal when you switch to it.
- Quick reply from the notch to the right terminal tab, including queued messages while Claude works.
- Image attachments by paste, drag and drop or the paperclip button, passed to Claude as file paths.
- New chat composer that starts Claude, Codex or Gemini CLI in a new Terminal or iTerm2 window in the chosen project folder.
- Horizontally scrollable session tabs with hover close (`×`), clear idle tabs, ⌥⌘] / ⌥⌘[ switching, and dynamic Open app button (⌥⌘T) for Terminal, iTerm, Ghostty, Antigravity and more.

### Terminals and agents
- Tab focus, quick reply and front-tab detection for Terminal.app, iTerm2, tmux, kitty, WezTerm and Ghostty 1.3+; Warp and other apps are brought to the front.
- Codex CLI hooks (status and approvals from the notch), Gemini CLI hooks (status), and Antigravity hooks (status and steps), installed from Settings with backups.

### Settings and quiet
- Settings window: permissions, appearance, sounds, notification mode, launch at login, hook install and removal.
- macOS notification fallback when the island isn't visible, or always.
- Smart suppress when the session's tab is already in front, quick mute / 1-hour snooze (DND) and quick menu in the island top bar, silence while the screen is locked, and quiet hours.
- Rebindable global shortcuts with a recorder and conflict warning.
- Lower CPU use: animations and cursor polling pause while the screen is locked or asleep.
- English and Turkish UI with a System / English / Türkçe picker.

### Remote and information
- Opt-in plan limits: 5-hour and 7-day usage with reset times (unofficial endpoint, token read from the Keychain on demand and never stored).
- Opt-in phone push via ntfy (ntfy.sh or self-hosted) for permissions, questions and finished tasks, by default only while you are away.
- Stats window: daily tasks, working time, approvals and denials, top tools and projects.
- Token usage for today and the last 7 days with an estimated cost at API list prices.
- Incremental transcript reading and hook curl timeouts so hooks never slow Claude Code down.

### Auto-approve
- Opt-in auto-approve list with Claude Code style rules and presets (read-only tools, git read, listing).
- Bash rules never match chained or redirected commands; questions and plan approval are never auto-approved.

### Distribution and security
- Loopback-only hook server that rejects browser-originated requests; debug routes only with EMBERBIT_DEBUG=1.
- Order-preserving edits to ~/.claude/settings.json with a backup; hooks refresh themselves after updates.
- Sparkle 2 automatic updates (EdDSA signed), inert until configured.
- Universal, signed and notarized DMG; Homebrew cask.
- Automatic migration from the pre-release name Clawd Notch.
- Privacy and security documentation, MIT license.

[1.0.1]: https://github.com/js-lover/emberbit/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/js-lover/emberbit/releases/tag/v1.0.0
