import Foundation

/// Adds / removes Emberbit hook entries in ~/.claude/settings.json.
/// Entries are identified by the marker URL so user hooks are never touched,
/// and the file is edited with an order-preserving JSON model.
enum HookInstaller {
    static let marker = "127.0.0.1:\(HookServer.port)/emberbit/"
    /// URL path used before the rename to Emberbit; such entries are ours too and get replaced.
    /// URL paths used by earlier names (Clawd Notch, Perchy); such entries are ours too and get replaced.
    static let legacyPaths = ["/clawd-notch/", "/perchy/"]
    static func hasLegacy(_ s: String) -> Bool { legacyPaths.contains { s.contains($0) } }

    static var settingsURL: URL {
        if let p = ProcessInfo.processInfo.environment["EMBERBIT_SETTINGS_PATH"], !p.isEmpty { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    static let eventHooks = [
        "SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
        "Notification", "Stop", "SubagentStop", "PreCompact",
    ]
    static let toolEvents: Set<String> = ["PreToolUse", "PostToolUse", "PermissionRequest"]

    // `__CFBundleIdentifier` is set for processes started from a GUI app (Terminal, iTerm, VS Code…),
    // TERM_PROGRAM is the fallback. X-Emberbit-TTY: tty of the Claude process ($PPID of the hook shell).
    // X-Emberbit-Env: tmux pane + socket ($TMUX's first comma field), kitty window + remote-control socket,
    // WezTerm pane + socket — lets TerminalBackends target the exact pane (see TerminalBackends.swift).
    static let termHeader = "-H \"X-Emberbit-Term: ${__CFBundleIdentifier:-$TERM_PROGRAM}\" -H \"X-Emberbit-TTY: $(ps -o tty= -p $PPID 2>/dev/null)\""
        + " -H \"X-Emberbit-Env: tmux=$TMUX_PANE;tmuxsock=${TMUX%%,*};kitty=$KITTY_WINDOW_ID;kittysock=$KITTY_LISTEN_ON;wez=$WEZTERM_PANE;wezsock=$WEZTERM_UNIX_SOCKET\""

    static var eventCommand: String {
        "curl -s -m 2 --connect-timeout 1 -H 'Expect:' \(termHeader) --data-binary @- http://\(marker)event >/dev/null 2>&1 || true"
    }
    static var permissionCommand: String {
        "curl -s -m 590 -H 'Expect:' \(termHeader) --data-binary @- http://\(marker)permission 2>/dev/null || true"
    }

    /// Blocking PreToolUse hook for AskUserQuestion so the notch can fill in the answers.
    static var questionCommand: String {
        "curl -s -m 590 -H 'Expect:' \(termHeader) --data-binary @- http://\(marker)question 2>/dev/null || true"
    }

    static func isInstalled() -> Bool {
        guard let data = try? Data(contentsOf: settingsURL), let s = String(data: data, encoding: .utf8) else { return false }
        return s.contains("/emberbit/") || hasLegacy(s)
    }

    static func isOutdated() -> Bool {
        guard let data = try? Data(contentsOf: settingsURL), let s = String(data: data, encoding: .utf8) else { return false }
        if hasLegacy(s) { return true }
        return s.contains("/emberbit/") && (!s.contains("X-Emberbit-TTY") || !s.contains("X-Emberbit-Env") || !s.contains("/emberbit/question") || !s.contains("--connect-timeout"))
    }

    private static func load() throws -> OJSON {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return .object([]) }
        let data = try Data(contentsOf: settingsURL)
        if data.allSatisfy({ [0x20, 0x0A, 0x0D, 0x09].contains($0) }) { return .object([]) }
        let obj = try OJSON.parse(data)
        guard case .object = obj else {
            throw NSError(domain: "Emberbit", code: 1, userInfo: [NSLocalizedDescriptionKey: L("settings.json bir JSON nesnesi değil", "settings.json is not a JSON object")])
        }
        return obj
    }

    private static func save(_ obj: OJSON) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: settingsURL.path) {
            let backup = settingsURL.deletingLastPathComponent().appendingPathComponent("settings.json.emberbit.bak")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: settingsURL, to: backup)
        }
        try Data((obj.serialized() + "\n").utf8).write(to: settingsURL, options: .atomic)
    }

    private static func isOurs(_ hook: OJSON) -> Bool {
        guard let c = hook["command"]?.stringValue else { return false }
        return c.contains("/emberbit/") || hasLegacy(c)
    }

    /// Removes our entries from the hooks object, keeping everything else (and its order) intact.
    static func stripped(_ hooks: OJSON) -> OJSON {
        guard case .object(let events) = hooks else { return hooks }
        var out: [(String, OJSON)] = []
        for (event, value) in events {
            guard case .array(let groups) = value else { out.append((event, value)); continue }
            let kept: [OJSON] = groups.compactMap { group in
                guard let inner = group["hooks"]?.arrayValue else { return group }
                let filtered = inner.filter { !isOurs($0) }
                if filtered.isEmpty { return nil }
                return group.setting("hooks", .array(filtered))
            }
            if !kept.isEmpty { out.append((event, .array(kept))) }
        }
        return .object(out)
    }

    static func install() throws {
        let settings = try load()
        var hooks = stripped(settings["hooks"] ?? .object([]))
        func add(_ event: String, _ command: String, timeout: Int, matcher: String = "*") {
            var group: [(String, OJSON)] = []
            if toolEvents.contains(event) { group.append(("matcher", .string(matcher))) }
            group.append(("hooks", .array([.object([
                ("type", .string("command")),
                ("command", .string(command)),
                ("timeout", .number(String(timeout))),
            ])])))
            var list = hooks[event]?.arrayValue ?? []
            list.append(.object(group))
            hooks = hooks.setting(event, .array(list))
        }
        for e in eventHooks { add(e, eventCommand, timeout: 5) }
        add("PermissionRequest", permissionCommand, timeout: 600)
        add("PreToolUse", questionCommand, timeout: 600, matcher: "AskUserQuestion")
        try save(settings.setting("hooks", hooks))
    }

    static func uninstall() throws {
        let settings = try load()
        let hooks = stripped(settings["hooks"] ?? .object([]))
        if case .object(let kv) = hooks, kv.isEmpty {
            try save(settings.setting("hooks", nil))
        } else {
            try save(settings.setting("hooks", hooks))
        }
    }
}
