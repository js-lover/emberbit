import AppKit

/// Extra terminal info captured by the hook (header X-Emberbit-Env), e.g.
/// "tmux=%3;tmuxsock=/private/tmp/tmux-501/default;kitty=1;kittysock=unix:/tmp/kitty-123;wez=0;wezsock=".
struct TermEnv: Equatable {
    var tmuxPane: String?
    var tmuxSocket: String?
    var kittyWindow: String?
    var kittySocket: String?
    var wezPane: String?
    var wezSocket: String?

    var isEmpty: Bool { self == TermEnv() }

    static func parse(_ header: String?) -> TermEnv {
        var e = TermEnv()
        guard let header else { return e }
        for part in header.split(separator: ";") {
            guard let eq = part.firstIndex(of: "=") else { continue }
            let key = part[..<eq].trimmingCharacters(in: .whitespaces)
            let value = part[part.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { continue }
            switch key {
            case "tmux": e.tmuxPane = value
            case "tmuxsock": e.tmuxSocket = value
            case "kitty": e.kittyWindow = value
            case "kittysock": e.kittySocket = value
            case "wez": e.wezPane = value
            case "wezsock": e.wezSocket = value
            default: break
            }
        }
        return e
    }

    /// `$TMUX` is "socket_path,server_pid,session_index"; the socket path is the first comma field.
    static func tmuxSocket(fromTMUX raw: String?) -> String? {
        guard let first = raw?.split(separator: ",", omittingEmptySubsequences: false).first else { return nil }
        let s = first.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }
}

/// Everything needed to address one Claude session's terminal tab / pane.
struct TerminalTarget: Equatable {
    var bundle: String?
    var tty: String?
    var env = TermEnv()
}

struct TerminalCaps: Equatable {
    var canFocusTab = false
    var canSend = false
    var canRead = false
    var canFrontTTY = false
    static let none = TerminalCaps()
    static let all = TerminalCaps(canFocusTab: true, canSend: true, canRead: true, canFrontTTY: true)
}

/// Per-terminal control backends. Terminal.app / iTerm2 go through `TerminalBridge` unchanged;
/// tmux / kitty / WezTerm use their CLIs, Ghostty (1.3+) its AppleScript dictionary.
/// Warp (and anything else) can only be activated.
enum TerminalBackends {
    static let ghostty = "com.mitchellh.ghostty"
    static let warp = "dev.warp.Warp-Stable"
    static let kitty = "net.kovidgoyal.kitty"
    static let wezterm = "com.github.wez.wezterm"

    enum Kind: Equatable { case appleScript, ghostty, tmux, kitty, wezterm, activateOnly }

    // MARK: Selection

    static func kind(for t: TerminalTarget, tmuxAvailable: Bool = tmuxPath != nil) -> Kind {
        if t.env.tmuxPane != nil, tmuxAvailable { return .tmux }
        switch t.bundle {
        case TerminalBridge.terminal?, TerminalBridge.iterm?: return t.tty != nil ? .appleScript : .activateOnly
        case ghostty?: return t.tty != nil ? .ghostty : .activateOnly
        default: break
        }
        if t.env.kittyWindow != nil, t.env.kittySocket != nil, t.bundle == nil || t.bundle == kitty { return .kitty }
        if t.env.wezPane != nil, t.bundle == nil || t.bundle == wezterm { return .wezterm }
        return .activateOnly
    }

    static func caps(for t: TerminalTarget) -> TerminalCaps {
        switch kind(for: t) {
        case .appleScript, .tmux, .kitty, .wezterm: return .all
        case .ghostty: return TerminalCaps(canFocusTab: true, canSend: true, canRead: false, canFrontTTY: true)
        case .activateOnly: return .none
        }
    }

    /// Front-tab detection that SessionStore can't do with its tty-based `frontTTY` seam (Terminal / iTerm).
    static func usesCustomFront(_ t: TerminalTarget) -> Bool {
        let k = kind(for: t)
        return k != .appleScript && k != .activateOnly
    }

    /// The app that hosts the session (kitty / WezTerm also when only their env vars are known).
    static func appBundle(for t: TerminalTarget) -> String? {
        if let b = t.bundle { return b }
        if t.env.kittyWindow != nil { return kitty }
        if t.env.wezPane != nil { return wezterm }
        return nil
    }

    // MARK: Actions

    static func focus(_ t: TerminalTarget, completion: @escaping (Bool) -> Void) {
        switch kind(for: t) {
        case .appleScript:
            TerminalBridge.focus(bundle: t.bundle!, tty: t.tty!, completion: completion)
        case .ghostty:
            runAppleScript(ghosttyScript(tty: t.tty!, action: "focus t\n activate"), completion: completion)
        case .tmux:
            focusTmux(t, completion: completion)
        case .kitty:
            cli(kittyPath, Cmd.kittyFocus(socket: t.env.kittySocket!, window: t.env.kittyWindow!)) { ok, _ in
                if ok { activateApp(kitty) }
                completion(ok)
            }
        case .wezterm:
            cli(weztermPath, Cmd.wezFocus(pane: t.env.wezPane!), env: wezEnv(t)) { ok, _ in
                if ok { activateApp(wezterm) }
                completion(ok)
            }
        case .activateOnly:
            completion(false)
        }
    }

    /// Types `text` and then Return as a separate write (see TerminalBridge.send for why).
    static func send(text: String, to t: TerminalTarget, completion: @escaping (Bool) -> Void) {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        switch kind(for: t) {
        case .appleScript:
            TerminalBridge.send(text: text, bundle: t.bundle!, tty: t.tty!, completion: completion)
        case .ghostty:
            let action = "input text \"\(esc(line))\" to t\n delay 0.35\n send key \"enter\" to t"
            runAppleScript(ghosttyScript(tty: t.tty!, action: action), completion: completion)
        case .tmux:
            sequence(tmuxPath, [Cmd.tmuxSendText(socket: t.env.tmuxSocket, pane: t.env.tmuxPane!, text: line),
                                Cmd.tmuxEnter(socket: t.env.tmuxSocket, pane: t.env.tmuxPane!)], completion: completion)
        case .kitty:
            let s = t.env.kittySocket!, w = t.env.kittyWindow!
            sequence(kittyPath, [Cmd.kittySendText(socket: s, window: w), Cmd.kittyEnter(socket: s, window: w)],
                     stdins: [line, nil], completion: completion)
        case .wezterm:
            let p = t.env.wezPane!
            sequence(weztermPath, [Cmd.wezSendText(pane: p, text: line), Cmd.wezEnter(pane: p)],
                     env: wezEnv(t), completion: completion)
        case .activateOnly:
            completion(false)
        }
    }

    /// Sends Escape to interrupt the running turn in the session's terminal pane.
    static func interrupt(_ t: TerminalTarget, completion: @escaping (Bool) -> Void) {
        switch kind(for: t) {
        case .appleScript:
            TerminalBridge.interrupt(bundle: t.bundle!, tty: t.tty!, completion: completion)
        case .ghostty:
            runAppleScript(ghosttyScript(tty: t.tty!, action: "send key \"escape\" to t"), completion: completion)
        case .tmux:
            cli(tmuxPath, Cmd.tmuxEscape(socket: t.env.tmuxSocket, pane: t.env.tmuxPane!)) { ok, _ in completion(ok) }
        case .kitty:
            cli(kittyPath, Cmd.kittyEscape(socket: t.env.kittySocket!, window: t.env.kittyWindow!)) { ok, _ in completion(ok) }
        case .wezterm:
            cli(weztermPath, Cmd.wezEscape(pane: t.env.wezPane!), env: wezEnv(t)) { ok, _ in completion(ok) }
        case .activateOnly:
            completion(false)
        }
    }

    /// Visible text of the session's pane (nil when unknown / not permitted).
    static func read(_ t: TerminalTarget, completion: @escaping (String?) -> Void) {
        let done: (Bool, String) -> Void = { ok, out in completion(ok && !out.isEmpty ? out : nil) }
        switch kind(for: t) {
        case .appleScript: TerminalBridge.readContents(bundle: t.bundle!, tty: t.tty!, completion: completion)
        case .tmux: cli(tmuxPath, Cmd.tmuxCapture(socket: t.env.tmuxSocket, pane: t.env.tmuxPane!), completion: done)
        case .kitty: cli(kittyPath, Cmd.kittyGetText(socket: t.env.kittySocket!, window: t.env.kittyWindow!), completion: done)
        case .wezterm: cli(weztermPath, Cmd.wezGetText(pane: t.env.wezPane!), env: wezEnv(t), completion: done)
        case .ghostty, .activateOnly: completion(nil)
        }
    }

    /// Whether the session's pane is the one the user is looking at in its terminal (nil = unknown).
    static func isFront(_ t: TerminalTarget, completion: @escaping (Bool?) -> Void) {
        switch kind(for: t) {
        case .appleScript:
            TerminalBridge.frontTTY(bundle: t.bundle!) { front in completion(front.map { $0 == t.tty }) }
        case .ghostty:
            ghosttyFrontTTY { front in completion(front.map { $0 == t.tty }) }
        case .tmux:
            let check: (String?) -> Void = { outerTTY in
                cli(tmuxPath, Cmd.tmuxListClients(socket: t.env.tmuxSocket)) { ok, out in
                    guard ok else { completion(nil); return }
                    let active = Cmd.tmuxActivePane(listClients: out, outerTTY: outerTTY)
                    completion(outerTTY != nil ? active == t.env.tmuxPane : active.map { $0 == t.env.tmuxPane })
                }
            }
            switch t.bundle {
            case TerminalBridge.terminal?, TerminalBridge.iterm?: TerminalBridge.frontTTY(bundle: t.bundle!, completion: check)
            case ghostty?: ghosttyFrontTTY(completion: check)
            default: check(nil)
            }
        case .kitty:
            cli(kittyPath, Cmd.kittyLs(socket: t.env.kittySocket!)) { ok, out in
                completion(ok ? Cmd.kittyIsFocused(lsJSON: out, window: t.env.kittyWindow!) : nil)
            }
        case .wezterm:
            cli(weztermPath, Cmd.wezListClients(), env: wezEnv(t)) { ok, out in
                completion(ok ? Cmd.wezIsFocused(listClientsJSON: out, pane: t.env.wezPane!) : nil)
            }
        case .activateOnly:
            completion(nil)
        }
    }

    private static func focusTmux(_ t: TerminalTarget, completion: @escaping (Bool) -> Void) {
        let sock = t.env.tmuxSocket, pane = t.env.tmuxPane!
        guard let exe = tmuxPath else { completion(false); return }
        cliQueue.async {
            let ok = runCLI(exe, Cmd.tmuxSelectWindow(socket: sock, pane: pane)).ok
                && runCLI(exe, Cmd.tmuxSelectPane(socket: sock, pane: pane)).ok
            // The outer terminal tab is the one showing a tmux client; prefer a client already on this session.
            var client = runCLI(exe, Cmd.tmuxClients(socket: sock, pane: pane)).out
                .split(separator: "\n").first.map(String.init)
            if client == nil, let any = runCLI(exe, Cmd.tmuxClients(socket: sock, pane: nil)).out
                .split(separator: "\n").first.map(String.init) {
                _ = runCLI(exe, Cmd.tmuxSwitchClient(socket: sock, client: any, pane: pane))
                client = any
            }
            DispatchQueue.main.async {
                let outerTTY = TerminalBridge.normalize(tty: client)
                switch t.bundle {
                case TerminalBridge.terminal?, TerminalBridge.iterm?, ghostty?:
                    if let outerTTY {
                        focus(TerminalTarget(bundle: t.bundle, tty: outerTTY)) { focused in
                            if !focused, let b = t.bundle { activateApp(b) }
                            completion(ok)
                        }
                        return
                    }
                    if let b = t.bundle { activateApp(b) }
                default:
                    if let b = appBundle(for: t) { activateApp(b) }
                }
                completion(ok)
            }
        }
    }

    // MARK: Ghostty (AppleScript, 1.3+; `tty` of terminal needs a recent build)

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func ghosttyScript(tty: String, action: String) -> String {
        let full = esc(tty)
        let short = esc(tty.hasPrefix("/dev/") ? String(tty.dropFirst(5)) : tty)
        return """
        tell application "Ghostty"
            repeat with t in terminals
                set tt to (tty of t) as text
                if tt is "\(full)" or tt is "\(short)" then
                    \(action)
                    return "ok"
                end if
            end repeat
        end tell
        return "missing"
        """
    }

    private static func ghosttyFrontTTY(completion: @escaping (String?) -> Void) {
        let src = "tell application \"Ghostty\" to return (tty of focused terminal of selected tab of front window) as text"
        appleScriptQueue.async {
            var err: NSDictionary?
            let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue
            DispatchQueue.main.async { completion(err == nil ? TerminalBridge.normalize(tty: out) : nil) }
        }
    }

    private static let appleScriptQueue = DispatchQueue(label: "emberbit.applescript.backends")

    private static func runAppleScript(_ source: String, completion: @escaping (Bool) -> Void) {
        appleScriptQueue.async {
            var err: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
            if let err { NSLog("Emberbit AppleScript error: \(err)") }
            let ok = err == nil && result?.stringValue == "ok"
            DispatchQueue.main.async { completion(ok) }
        }
    }

    // MARK: Binaries

    static let tmuxPath: String? = findExecutable("tmux")
    static let kittyPath: String? = appBinary(bundle: kitty, name: "kitty") ?? findExecutable("kitty")
    static let weztermPath: String? = appBinary(bundle: wezterm, name: "wezterm") ?? findExecutable("wezterm")

    static func findExecutable(_ name: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> String? {
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"]
            + (path ?? "").split(separator: ":").map(String.init)
        for d in dirs where !d.isEmpty {
            let p = (d as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    private static func appBinary(bundle: String, name: String) -> String? {
        var candidates = ["/Applications", NSHomeDirectory() + "/Applications"].map { "\($0)/\(name).app" }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { candidates.insert(url.path, at: 0) }
        for app in candidates {
            let p = app + "/Contents/MacOS/" + name
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    private static func activateApp(_ bundle: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.activate()
    }

    private static func wezEnv(_ t: TerminalTarget) -> [String: String]? {
        t.env.wezSocket.map { ["WEZTERM_UNIX_SOCKET": $0] }
    }

    // MARK: Process running (off the main thread, with a timeout)

    private static let cliQueue = DispatchQueue(label: "emberbit.cli", attributes: .concurrent)

    @discardableResult
    static func runCLI(_ exe: String, _ args: [String], stdin: String? = nil, env: [String: String]? = nil,
                       timeout: TimeInterval = 3) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        if let env { p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 } }
        let outPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        let inPipe = stdin != nil ? Pipe() : nil
        p.standardInput = inPipe ?? FileHandle.nullDevice
        do { try p.run() } catch { return (false, "") }
        if let inPipe, let stdin {
            inPipe.fileHandleForWriting.write(Data(stdin.utf8))
            try? inPipe.fileHandleForWriting.close()
        }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        let ok = p.terminationReason == .exit && p.terminationStatus == 0
        return (ok, String(decoding: data, as: UTF8.self))
    }

    private static func cli(_ exe: String?, _ args: [String], env: [String: String]? = nil,
                            completion: @escaping (Bool, String) -> Void) {
        guard let exe else { completion(false, ""); return }
        cliQueue.async {
            let r = runCLI(exe, args, env: env)
            DispatchQueue.main.async { completion(r.ok, r.out) }
        }
    }

    /// Runs commands one after another with a short pause (text, then Return as its own write).
    private static func sequence(_ exe: String?, _ cmds: [[String]], stdins: [String?] = [], env: [String: String]? = nil,
                                 completion: @escaping (Bool) -> Void) {
        guard let exe else { completion(false); return }
        cliQueue.async {
            var ok = true
            for (i, args) in cmds.enumerated() where ok {
                if i > 0 { Thread.sleep(forTimeInterval: 0.35) }
                ok = runCLI(exe, args, stdin: i < stdins.count ? stdins[i] : nil, env: env).ok
            }
            DispatchQueue.main.async { completion(ok) }
        }
    }

    // MARK: Command building (pure, unit-tested)

    enum Cmd {
        static func tmuxBase(_ socket: String?) -> [String] {
            guard let socket, !socket.isEmpty else { return [] }
            return ["-S", socket]
        }
        static func tmuxSendText(socket: String?, pane: String, text: String) -> [String] {
            tmuxBase(socket) + ["send-keys", "-t", pane, "-l", "--", text]
        }
        static func tmuxEnter(socket: String?, pane: String) -> [String] {
            tmuxBase(socket) + ["send-keys", "-t", pane, "Enter"]
        }
        static func tmuxEscape(socket: String?, pane: String) -> [String] {
            tmuxBase(socket) + ["send-keys", "-t", pane, "Escape"]
        }
        static func tmuxCapture(socket: String?, pane: String) -> [String] {
            tmuxBase(socket) + ["capture-pane", "-p", "-t", pane]
        }
        static func tmuxSelectWindow(socket: String?, pane: String) -> [String] {
            tmuxBase(socket) + ["select-window", "-t", pane]
        }
        static func tmuxSelectPane(socket: String?, pane: String) -> [String] {
            tmuxBase(socket) + ["select-pane", "-t", pane]
        }
        /// Client ttys, optionally only those attached to the pane's session.
        static func tmuxClients(socket: String?, pane: String?) -> [String] {
            tmuxBase(socket) + ["list-clients"] + (pane.map { ["-t", $0] } ?? []) + ["-F", "#{client_tty}"]
        }
        static func tmuxSwitchClient(socket: String?, client: String, pane: String) -> [String] {
            tmuxBase(socket) + ["switch-client", "-c", client, "-t", pane]
        }
        static func tmuxListClients(socket: String?) -> [String] {
            tmuxBase(socket) + ["list-clients", "-F", "#{client_tty}\t#{client_activity}\t#{pane_id}"]
        }

        /// Active pane of the client shown in the outer terminal's front tab (matched by tty),
        /// or of the most recently active client when the outer tty is unknown.
        static func tmuxActivePane(listClients out: String, outerTTY: String?) -> String? {
            let rows = out.split(separator: "\n").compactMap { line -> (tty: String, act: Int, pane: String)? in
                let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard f.count >= 3, !f[2].isEmpty else { return nil }
                return (f[0], Int(f[1]) ?? 0, f[2])
            }
            if let outerTTY {
                let want = TerminalBridge.normalize(tty: outerTTY)
                return rows.first { TerminalBridge.normalize(tty: $0.tty) == want }?.pane
            }
            return rows.max { $0.act < $1.act }?.pane
        }

        static func kittyTo(_ socket: String) -> String {
            socket.contains(":") ? socket : "unix:" + socket
        }
        static func kittyBase(_ socket: String) -> [String] { ["@", "--to", kittyTo(socket)] }
        static func kittyFocus(socket: String, window: String) -> [String] {
            kittyBase(socket) + ["focus-window", "--match", "id:\(window)"]
        }
        /// Text comes on stdin, sent as is (no escape processing).
        static func kittySendText(socket: String, window: String) -> [String] {
            kittyBase(socket) + ["send-text", "--match", "id:\(window)", "--stdin"]
        }
        /// Command-line text is escape-processed by kitty, so "\r" becomes the Return key.
        static func kittyEnter(socket: String, window: String) -> [String] {
            kittyBase(socket) + ["send-text", "--match", "id:\(window)", "\\r"]
        }
        static func kittyEscape(socket: String, window: String) -> [String] {
            kittyBase(socket) + ["send-text", "--match", "id:\(window)", "\\x1b"]
        }
        static func kittyGetText(socket: String, window: String) -> [String] {
            kittyBase(socket) + ["get-text", "--match", "id:\(window)"]
        }
        static func kittyLs(socket: String) -> [String] { kittyBase(socket) + ["ls"] }

        /// `kitty @ ls`: os_windows > tabs > windows, each with `is_focused`.
        static func kittyIsFocused(lsJSON: String, window: String) -> Bool? {
            guard let id = Int(window),
                  let osWindows = (try? JSONSerialization.jsonObject(with: Data(lsJSON.utf8))) as? [[String: Any]] else { return nil }
            func focused(_ d: [String: Any]) -> Bool { (d["is_focused"] as? Bool) ?? true }
            for os in osWindows {
                for tab in os["tabs"] as? [[String: Any]] ?? [] {
                    for w in tab["windows"] as? [[String: Any]] ?? [] where (w["id"] as? Int) == id {
                        return focused(os) && focused(tab) && ((w["is_focused"] as? Bool) ?? false)
                    }
                }
            }
            return false
        }

        static func wezFocus(pane: String) -> [String] { ["cli", "activate-pane", "--pane-id", pane] }
        static func wezSendText(pane: String, text: String) -> [String] {
            ["cli", "send-text", "--pane-id", pane, "--no-paste", "--", text]
        }
        static func wezEnter(pane: String) -> [String] { ["cli", "send-text", "--pane-id", pane, "--no-paste", "\r"] }
        static func wezEscape(pane: String) -> [String] { ["cli", "send-text", "--pane-id", pane, "--no-paste", "\u{1B}"] }
        static func wezGetText(pane: String) -> [String] { ["cli", "get-text", "--pane-id", pane] }
        static func wezListClients() -> [String] { ["cli", "list-clients", "--format", "json"] }

        /// `wezterm cli list-clients --format json`: [{..., "focused_pane_id": 3}].
        static func wezIsFocused(listClientsJSON: String, pane: String) -> Bool? {
            guard let id = Int(pane),
                  let clients = (try? JSONSerialization.jsonObject(with: Data(listClientsJSON.utf8))) as? [[String: Any]] else { return nil }
            return clients.contains { ($0["focused_pane_id"] as? Int) == id }
        }
    }
}
