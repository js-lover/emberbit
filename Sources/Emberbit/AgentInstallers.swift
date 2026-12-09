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
struct AgentHookInstaller {
    let agent: AgentKind
    let envOverride: String
    let defaultRelativePath: String
    let events: [String]
    let toolEvents: Set<String>
    /// Tool-event matcher (regex in both CLIs).
    let toolMatcher: String
    let timeoutUnit: Int // multiplier from seconds
    let blockingPermission: Bool
    let extraFields: [(String, OJSON)]

    static let codex = AgentHookInstaller(
        agent: .codex, envOverride: "EMBERBIT_CODEX_HOOKS_PATH", defaultRelativePath: ".codex/hooks.json",
        events: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                 "PreCompact", "SubagentStop", "Stop"],
        toolEvents: ["PreToolUse", "PostToolUse", "PermissionRequest"], toolMatcher: "*",
        timeoutUnit: 1, blockingPermission: true, extraFields: [])

    static let gemini = AgentHookInstaller(
        agent: .gemini, envOverride: "EMBERBIT_GEMINI_SETTINGS_PATH", defaultRelativePath: ".gemini/settings.json",
        events: ["SessionStart", "SessionEnd", "BeforeAgent", "AfterAgent", "BeforeTool", "AfterTool",
                 "Notification", "PreCompress"],
        toolEvents: ["BeforeTool", "AfterTool"], toolMatcher: ".*",
        timeoutUnit: 1000, blockingPermission: false, extraFields: [("name", .string("emberbit"))])

    static let all = [codex, gemini]

    var fileURL: URL {
        if let p = ProcessInfo.processInfo.environment[envOverride], !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(defaultRelativePath)
    }

    var backupURL: URL { URL(fileURLWithPath: fileURL.path + ".emberbit.bak") }

    /// The agent's config folder exists (~/.codex, ~/.gemini) — a decent "CLI is installed" signal.
    var cliDetected: Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: fileURL.deletingLastPathComponent().path, isDirectory: &dir) && dir.boolValue
    }

    private var header: String { "-H \"X-Emberbit-Agent: \(agent.rawValue)\" \(HookInstaller.termHeader)" }

    var eventCommand: String {
        "curl -s -m 2 --connect-timeout 1 -H 'Expect:' \(header) --data-binary @- http://\(HookInstaller.marker)event >/dev/null 2>&1 || true"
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
                        Text(installed ? L("Kurulu", "Installed") : (detected ? L("Kurulu değil", "Not installed") : L("CLI bulunamadı", "CLI not found")))
                            .foregroundStyle(installed ? .green : .secondary)
                        Button(installed ? L("Kaldır", "Uninstall") : L("Kur", "Install")) {
                            do { if installed { try inst.uninstall() } else { try inst.install() }; error = nil }
                            catch { self.error = error.localizedDescription }
                            refresh += 1
                        }
                        .disabled(!installed && !detected)
                    }
                } label: {
                    Text(inst.agent.title + " CLI")
                    Text("~/" + inst.defaultRelativePath).font(.caption).foregroundStyle(.secondary)
                }
            }
            .id(refresh)
            Text(L("Codex: kurduktan sonra Codex'te /hooks ile hook'ları onayla; izinler çentikten verilebilir. Gemini: yalnızca durum gösterilir, onaylar terminalde kalır.", "Codex: after installing, approve the hooks in Codex with /hooks; permissions can then be granted from the notch. Gemini: status only, approvals stay in the terminal."))
                .font(.caption).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
        }
    }
}
