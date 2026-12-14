import AppKit
import Foundation
import SwiftUI

/// Hook installers for other coding agents, with the same safety rules as `HookInstaller`:
/// our entries are recognised by the `/emberbit/` URL in their command, user entries are never
/// touched, key order / number text is preserved (OJSON), and the original file is backed up
/// (`<file>.emberbit.bak`) before our first write.
///
/// - Codex CLI: `~/.codex/hooks.json` (Claude-compatible schema, timeouts in seconds). Codex asks the
///   user to review/trust new hooks with `/hooks` before they run. PermissionRequest is blocking and
///   accepts Claude's `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{…}}}`.
/// - Gemini CLI: `~/.gemini/settings.json` → `"hooks"` (timeouts in milliseconds). Display only:
///   Gemini has no permission-request hook, BeforeTool can only block or rewrite.
/// - Antigravity (Desktop / IDE / CLI): `~/.gemini/config/hooks.json` → top-level `"emberbit"`
///   named hook (timeouts in seconds, camelCase protojson payloads, `{}` stdout). Observer-only:
///   `PreToolUse` is omitted because Antigravity requires an explicit allow/deny/ask decision
///   (empty `{}` denies tool calls) and has no passive passthrough mode. Approvals stay in Antigravity.
struct AgentHookInstaller {
    enum Schema {
        /// `{"hooks": {"Event": [{"matcher": ..., "hooks": [...]}]}}` (Codex, Gemini).
        case wrappedHooks
        /// `{"emberbit": {"FlatEvent": [{...}], "ToolEvent": [{"matcher": "*", "hooks": [{...}]}]}}` (Antigravity).
        case namedHook
    }

    let agent: AgentKind
    let displayName: String
    let schema: Schema
    let envOverride: String
    let defaultRelativePath: String
    let events: [String]
    let toolEvents: Set<String>
    /// Tool-event matcher (regex).
    let toolMatcher: String
    let timeoutUnit: Int // multiplier from seconds
    let blockingPermission: Bool
    let extraFields: [(String, OJSON)]

    static let codex = AgentHookInstaller(
        agent: .codex, displayName: "Codex CLI", schema: .wrappedHooks,
        envOverride: "EMBERBIT_CODEX_HOOKS_PATH", defaultRelativePath: ".codex/hooks.json",
        events: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                 "PreCompact", "SubagentStop", "Stop"],
        toolEvents: ["PreToolUse", "PostToolUse", "PermissionRequest"], toolMatcher: "*",
        timeoutUnit: 1, blockingPermission: true, extraFields: [])

    static let gemini = AgentHookInstaller(
        agent: .gemini, displayName: "Gemini CLI", schema: .wrappedHooks,
        envOverride: "EMBERBIT_GEMINI_SETTINGS_PATH", defaultRelativePath: ".gemini/settings.json",
        events: ["SessionStart", "SessionEnd", "BeforeAgent", "AfterAgent", "BeforeTool", "AfterTool",
                 "Notification", "PreCompress"],
        toolEvents: ["BeforeTool", "AfterTool"], toolMatcher: ".*",
        timeoutUnit: 1000, blockingPermission: false, extraFields: [("name", .string("emberbit"))])

    static let antigravity = AgentHookInstaller(
        agent: .antigravity, displayName: "Antigravity", schema: .namedHook,
        envOverride: "EMBERBIT_ANTIGRAVITY_HOOKS_PATH", defaultRelativePath: ".gemini/config/hooks.json",
        events: ["SessionStart", "PreInvocation", "PostToolUse", "Stop"],
        toolEvents: ["PostToolUse"], toolMatcher: "*",
        timeoutUnit: 1, blockingPermission: false, extraFields: [])

    static let all = [codex, gemini, antigravity]

    var fileURL: URL {
        if let p = ProcessInfo.processInfo.environment[envOverride], !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(defaultRelativePath)
    }

    var backupURL: URL { URL(fileURLWithPath: fileURL.path + ".emberbit.bak") }

    /// The agent's config folder (or desktop app for Antigravity) exists — a decent "installed" signal.
    var cliDetected: Bool {
        let fm = FileManager.default
        var dir: ObjCBool = false
        if fm.fileExists(atPath: fileURL.deletingLastPathComponent().path, isDirectory: &dir), dir.boolValue {
            return true
        }
        if agent == .antigravity, ProcessInfo.processInfo.environment[envOverride]?.isEmpty ?? true {
            return fm.fileExists(atPath: "/Applications/Antigravity.app")
                || fm.fileExists(atPath: "/Applications/Antigravity IDE.app")
        }
        return false
    }

    private var header: String {
        if schema == .namedHook {
            return "-H \"X-Emberbit-Agent: \(agent.rawValue)\" -H \"X-Emberbit-Term: ${__CFBundleIdentifier:-${TERM_PROGRAM:-com.google.antigravity}}\" -H \"X-Emberbit-TTY: $(ps -o tty= -p $PPID 2>/dev/null)\" -H \"X-Emberbit-Env: tmux=$TMUX_PANE;tmuxsock=${TMUX%%,*};kitty=$KITTY_WINDOW_ID;kittysock=$KITTY_LISTEN_ON;wez=$WEZTERM_PANE;wezsock=$WEZTERM_UNIX_SOCKET\""
        }
        return "-H \"X-Emberbit-Agent: \(agent.rawValue)\" \(HookInstaller.termHeader)"
    }

    var eventCommand: String {
        let base = "curl -s -m 2 --connect-timeout 1 -H 'Expect:' \(header) --data-binary @- http://\(HookInstaller.marker)event >/dev/null 2>&1 || true"
        return schema == .namedHook ? "\(base); printf '{}'" : base
    }
    var permissionCommand: String {
        "curl -s -m 590 -H 'Expect:' \(header) --data-binary @- http://\(HookInstaller.marker)permission 2>/dev/null || true"
    }

    func isInstalled() -> Bool {
        guard let s = try? String(contentsOf: fileURL, encoding: .utf8) else { return false }
        return s.contains("/emberbit/") || HookInstaller.hasLegacy(s)
    }

    /// Installed before the rename to Emberbit: re-install to move to the new URL / headers.
    func isLegacy() -> Bool {
        guard let s = try? String(contentsOf: fileURL, encoding: .utf8) else { return false }
        return HookInstaller.hasLegacy(s)
    }

    /// Installed hooks are missing newer events/headers or contain an unwanted Antigravity PreToolUse entry.
    func isOutdated() -> Bool {
        guard let s = try? String(contentsOf: fileURL, encoding: .utf8) else { return false }
        if HookInstaller.hasLegacy(s) { return true }
        guard s.contains("/emberbit/") else { return false }
        switch agent {
        case .antigravity:
            return s.contains("\"PreToolUse\"") || !s.contains("X-Emberbit-TTY")
        case .codex:
            return !s.contains("/emberbit/permission") || !s.contains("X-Emberbit-TTY")
        case .gemini:
            return !s.contains("Notification") || !s.contains("X-Emberbit-TTY")
        case .claude:
            return false
        }
    }

    private func load() throws -> OJSON {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .object([]) }
        let data = try Data(contentsOf: fileURL)
        if data.allSatisfy({ [0x20, 0x0A, 0x0D, 0x09].contains($0) }) { return .object([]) }
        let obj = try OJSON.parse(data)
        guard case .object = obj else {
            throw NSError(domain: "Emberbit", code: 1, userInfo: [NSLocalizedDescriptionKey: L("\(fileURL.lastPathComponent) bir JSON nesnesi değil", "\(fileURL.lastPathComponent) is not a JSON object")])
        }
        return obj
    }

    private func save(_ obj: OJSON) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Keep the user's original: only back up before our first write.
        if fm.fileExists(atPath: fileURL.path), !fm.fileExists(atPath: backupURL.path) {
            try fm.copyItem(at: fileURL, to: backupURL)
        }
        try Data((obj.serialized() + "\n").utf8).write(to: fileURL, options: .atomic)
    }

    func install() throws {
        let root = try load()
        if schema == .namedHook {
            var spec: [(String, OJSON)] = []
            for e in events {
                let handler: OJSON = .object([
                    ("type", .string("command")),
                    ("command", .string(eventCommand)),
                    ("timeout", .number(String(5 * timeoutUnit))),
                ])
                if toolEvents.contains(e) {
                    spec.append((e, .array([.object([("matcher", .string(toolMatcher)), ("hooks", .array([handler]))])])))
                } else {
                    spec.append((e, .array([handler])))
                }
            }
            try save(root.setting("emberbit", .object(spec)))
            return
        }
        var hooks = HookInstaller.stripped(root["hooks"] ?? .object([]))
        func add(_ event: String, _ command: String, seconds: Int) {
            var group: [(String, OJSON)] = []
            if toolEvents.contains(event) { group.append(("matcher", .string(toolMatcher))) }
            var hook: [(String, OJSON)] = extraFields
            hook += [("type", .string("command")), ("command", .string(command)),
                     ("timeout", .number(String(seconds * timeoutUnit)))]
            group.append(("hooks", .array([.object(hook)])))
            hooks = hooks.setting(event, .array((hooks[event]?.arrayValue ?? []) + [.object(group)]))
        }
        for e in events {
            // Codex caps SessionEnd hooks at 3 s.
            add(e, eventCommand, seconds: (agent == .codex && e == "SessionEnd") ? 3 : 5)
        }
        if blockingPermission { add("PermissionRequest", permissionCommand, seconds: 600) }
        try save(root.setting("hooks", hooks))
    }

    func uninstall() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let root = try load()
        if schema == .namedHook {
            try save(root.setting("emberbit", nil))
            return
        }
        let hooks = HookInstaller.stripped(root["hooks"] ?? .object([]))
        if case .object(let kv) = hooks, kv.isEmpty {
            try save(root.setting("hooks", nil))
        } else {
            try save(root.setting("hooks", hooks))
        }
    }
}

/// Settings → "Diğer ajanlar".
struct AgentSettingsSection: View {
    @State private var refresh = 0
    @State private var error: String?

    var body: some View {
        Section(L("Diğer ajanlar", "Other agents")) {
            ForEach(AgentHookInstaller.all, id: \.agent) { inst in
                let installed = inst.isInstalled()
                let detected = inst.cliDetected
                LabeledContent {
                    HStack {
                        Text(installed ? L("Kurulu", "Installed") : (detected ? L("Kurulu değil", "Not installed") : L("Bulunamadı", "Not found")))
                            .foregroundStyle(installed ? .green : .secondary)
                        Button(installed ? L("Kaldır", "Uninstall") : L("Kur", "Install")) {
                            do { if installed { try inst.uninstall() } else { try inst.install() }; error = nil }
                            catch { self.error = error.localizedDescription }
                            refresh += 1
                        }
                        .disabled(!installed && !detected)
                    }
                } label: {
                    Text(inst.displayName)
                    Text("~/" + inst.defaultRelativePath).font(.caption).foregroundStyle(.secondary)
                }
            }
            .id(refresh)
            Text(L("Codex: kurduktan sonra Codex'te /hooks ile hook'ları onayla; izinler çentikten verilebilir. Gemini: durum ve izin bildirimleri görünür. Antigravity: durum ve adımlar görünür, onaylar kendi uygulamasında kalır.", "Codex: after installing, approve the hooks in Codex with /hooks; permissions can then be granted from the notch. Gemini: status and permission notifications show in the notch. Antigravity: status and steps show in the notch; approvals stay in Antigravity."))
                .font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
        }
    }
}
