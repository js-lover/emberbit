import AppKit
import Carbon

/// Talks to Terminal.app / iTerm2 via AppleScript to focus the exact tab running a Claude session
/// (matched by tty) and to type a reply into it.
enum TerminalBridge {
    static let terminal = "com.apple.Terminal"
    static let iterm = "com.googlecode.iterm2"
    private static let queue = DispatchQueue(label: "emberbit.applescript")

    static func supports(bundle: String?) -> Bool { bundle == terminal || bundle == iterm }

    /// "ttys003" -> "/dev/ttys003"; ignores "??" and empty values.
    static func normalize(tty raw: String?) -> String? {
        guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, !t.contains("?") else { return nil }
        return t.hasPrefix("/dev/") ? t : "/dev/\(t)"
    }

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func script(bundle: String, tty: String, action: String) -> String? {
        let t = esc(tty)
        switch bundle {
        case terminal:
            return """
            tell application "Terminal"
                repeat with w in windows
                    repeat with tb in tabs of w
                        if tty of tb is "\(t)" then
                            \(action)
                            return "ok"
                        end if
                    end repeat
                end repeat
            end tell
            return "missing"
            """
        case iterm:
            return """
            tell application "iTerm2"
                repeat with w in windows
                    repeat with tb in tabs of w
                        repeat with s in sessions of tb
                            if tty of s is "\(t)" then
                                \(action)
                                return "ok"
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return "missing"
            """
        default:
            return nil
        }
    }

    private static func run(_ source: String, completion: @escaping (Bool) -> Void) {
        queue.async {
            var err: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
            if let err { NSLog("Emberbit AppleScript error: \(err)") }
            let ok = err == nil && result?.stringValue == "ok"
            DispatchQueue.main.async { completion(ok) }
        }
    }

    /// All open tab TTYs in Terminal.app / iTerm2.
    /// Returns an empty set when the app isn't running, or `nil` when AppleScript fails (e.g. no Automation permission).
    static func openTTYs(bundle: String, completion: @escaping (Set<String>?) -> Void) {
        guard supports(bundle: bundle) else { completion(nil); return }
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty {
            completion([])
            return
        }
        let src: String
        switch bundle {
        case terminal:
            src = """
            tell application "Terminal"
                set out to ""
                repeat with w in windows
                    repeat with tb in tabs of w
                        set out to out & (tty of tb) & linefeed
                    end repeat
                end repeat
                return out
            end tell
            """
        case iterm:
            src = """
            tell application "iTerm2"
                set out to ""
                repeat with w in windows
                    repeat with tb in tabs of w
                        repeat with s in sessions of tb
                            set out to out & (tty of s) & linefeed
                        end repeat
                    end repeat
                end repeat
                return out
            end tell
            """
        default:
            completion(nil); return
        }
        queue.async {
            var err: NSDictionary?
            let raw = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue
            let parsed: Set<String>? = err == nil
                ? Set((raw ?? "").split(separator: "\n").compactMap { normalize(tty: String($0)) })
                : nil
            DispatchQueue.main.async { completion(parsed) }
        }
    }

    /// tty of the tab the user is looking at in that terminal's front window (nil if unknown).
    static func frontTTY(bundle: String, completion: @escaping (String?) -> Void) {
        let src: String
        switch bundle {
        case terminal: src = "tell application \"Terminal\" to return tty of selected tab of front window"
        case iterm: src = "tell application \"iTerm2\" to return tty of current session of current window"
        default: completion(nil); return
        }
        queue.async {
            var err: NSDictionary?
            let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue
            DispatchQueue.main.async { completion(err == nil ? normalize(tty: out) : nil) }
        }
    }

    static func focus(bundle: String, tty: String, completion: @escaping (Bool) -> Void) {
        let action = bundle == terminal
            ? "set selected of tb to true\n set index of w to 1\n activate"
            : "tell w to select\n tell tb to select\n tell s to select\n activate"
        guard let src = script(bundle: bundle, tty: tty, action: action) else { completion(false); return }
        run(src, completion: completion)
    }

    /// Reads the visible text of the session's tab (nil when not found / not permitted).
    static func readContents(bundle: String, tty: String, completion: @escaping (String?) -> Void) {
        let t = esc(tty)
        let src: String
        switch bundle {
        case terminal:
            src = """
            tell application "Terminal"
                repeat with w in windows
                    repeat with tb in tabs of w
                        if tty of tb is "\(t)" then return contents of tb
                    end repeat
                end repeat
            end tell
            return ""
            """
        case iterm:
            src = """
            tell application "iTerm2"
                repeat with w in windows
                    repeat with tb in tabs of w
                        repeat with s in sessions of tb
                            if tty of s is "\(t)" then return contents of s
                        end repeat
                    end repeat
                end repeat
            end tell
            return ""
            """
        default:
            completion(nil); return
        }
        queue.async {
            var err: NSDictionary?
            let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue
            let result = (err == nil && !(out ?? "").isEmpty) ? out : nil
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Claude Code shows "esc to interrupt" in its footer only while a turn is running.
    static func looksRunning(_ screen: String) -> Bool {
        let tail = screen.split(separator: "\n", omittingEmptySubsequences: false).suffix(30).joined(separator: "\n").lowercased()
        return tail.contains("to interrupt")
    }

    /// Types `text` + Return into the session's tab.
    /// Claude Code submits only on CR ("\r", the Return key); LF ("\n" = Ctrl+J) adds a line to the draft.
    /// A long chunk is also treated as a paste, so a CR inside it doesn't submit. Hence: type the text,
    /// wait a moment, then send Return as its own small write ("\r\n" via Terminal's `do script`).
    static func send(text: String, bundle: String, tty: String, completion: @escaping (Bool) -> Void) {
        let line = esc(text.replacingOccurrences(of: "\n", with: " "))
        let action = bundle == terminal
            ? "do script \"\(line)\" in tb\n delay 0.35\n do script return in tb"
            : "tell s to write text \"\(line)\" newline false\n delay 0.35\n tell s to write text (return & linefeed) newline false"
        guard let src = script(bundle: bundle, tty: tty, action: action) else { completion(false); return }
        run(src, completion: completion)
    }

    /// AppleScript action for interrupting a running turn in Terminal.app or iTerm2.
    /// Terminal.app's `do script` always appends LF (`\n`), which turns ESC+LF into Meta+Enter in Node readline;
    /// sending Ctrl+C (`character id 3`) interrupts cleanly in both raw-mode TUIs and foreground shell tools.
    /// iTerm2 supports `newline no`, so it receives a clean standalone Escape (`character id 27`).
    static func interruptAction(bundle: String) -> String? {
        switch bundle {
        case terminal: return "do script (character id 3) in tb"
        case iterm: return "tell s to write text (character id 27) newline no"
        default: return nil
        }
    }

    /// Interrupts a running turn in the session's tab without killing the CLI.
    static func interrupt(bundle: String, tty: String, completion: @escaping (Bool) -> Void) {
        guard let action = interruptAction(bundle: bundle),
              let src = script(bundle: bundle, tty: tty, action: action) else { completion(false); return }
        run(src, completion: completion)
    }

    /// Builds the shell command used to start a new chat in `dir` with the chosen CLI agent.
    static func launchCommand(prompt: String, dir: String, agent: AgentKind = .claude) -> String {
        func sq(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        let cli = agent.cliCommand ?? "claude"
        return "cd \(sq(dir)) && \(cli)" + (p.isEmpty ? "" : " \(sq(p))")
    }

    /// Opens a new Terminal / iTerm window in `dir` and starts the chosen CLI agent (with an optional first prompt).
    static func startChat(prompt: String, dir: String, bundle: String, agent: AgentKind = .claude, completion: @escaping (Bool) -> Void) {
        let c = esc(launchCommand(prompt: prompt, dir: dir, agent: agent))
        let src: String
        if bundle == iterm {
            src = """
            tell application "iTerm2"
                set w to (create window with default profile)
                tell current session of w to write text "\(c)"
            end tell
            return "ok"
            """
        } else {
            src = """
            tell application "Terminal"
                do script "\(c)"
            end tell
            return "ok"
            """
        }
        run(src, completion: completion)
    }
}

/// System-wide shortcuts via Carbon hot keys (no Accessibility permission needed).
enum HotKeys {
    nonisolated(unsafe) private static var handlers: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) private static var installed = false
    nonisolated(unsafe) private static var refs: [UInt32: EventHotKeyRef] = [:]
    /// Ids whose combination another app already owns.
    nonisolated(unsafe) private(set) static var failed: Set<UInt32> = []

    @discardableResult
    static func register(id: UInt32, keyCode: Int, mods: UInt32 = HotKeyBinding.optCmd, _ handler: @escaping () -> Void) -> Bool {
        installIfNeeded()
        unregister(id: id)
        var ref: EventHotKeyRef?
        let hk = EventHotKeyID(signature: OSType(0x434C_5744), id: id) // 'CLWD'
        if RegisterEventHotKey(UInt32(keyCode), mods, hk, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
            refs[id] = ref
            handlers[id] = handler
            failed.remove(id)
            return true
        }
        failed.insert(id)
        return false
    }

    static func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers[id] = nil
    }

    static func unregisterAll() {
        for id in Array(refs.keys) { unregister(id: id) }
        failed = []
    }

    private static func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKeys.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
