import XCTest
@testable import Emberbit

final class TerminalBackendTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    typealias Cmd = TerminalBackends.Cmd

    func testEnvHeaderParsing() {
        let e = TermEnv.parse("tmux=%3;tmuxsock=/private/tmp/tmux-501/default;kitty=;kittysock=;wez=7;wezsock=")
        XCTAssertEqual(e.tmuxPane, "%3")
        XCTAssertEqual(e.tmuxSocket, "/private/tmp/tmux-501/default")
        XCTAssertNil(e.kittyWindow)
        XCTAssertNil(e.kittySocket)
        XCTAssertEqual(e.wezPane, "7")
        XCTAssertNil(e.wezSocket)
        XCTAssertTrue(TermEnv.parse("tmux=;tmuxsock=;kitty=;kittysock=;wez=;wezsock=").isEmpty)
        XCTAssertTrue(TermEnv.parse(nil).isEmpty)
        let k = TermEnv.parse("kitty=12;kittysock=unix:/tmp/kitty-99;junk;x=y")
        XCTAssertEqual(k.kittyWindow, "12")
        XCTAssertEqual(k.kittySocket, "unix:/tmp/kitty-99", "only the first '=' splits")
    }

    func testTmuxSocketFromTMUX() {
        XCTAssertEqual(TermEnv.tmuxSocket(fromTMUX: "/private/tmp/tmux-501/default,12345,0"), "/private/tmp/tmux-501/default")
        XCTAssertEqual(TermEnv.tmuxSocket(fromTMUX: "/tmp/sock"), "/tmp/sock")
        XCTAssertNil(TermEnv.tmuxSocket(fromTMUX: ""))
        XCTAssertNil(TermEnv.tmuxSocket(fromTMUX: nil))
    }

    func testHookHeaderCapturesEnvAndTriggersReinstall() throws {
        XCTAssertTrue(HookInstaller.termHeader.contains("X-Emberbit-Env: tmux=$TMUX_PANE;tmuxsock=${TMUX%%,*};kitty=$KITTY_WINDOW_ID"))
        XCTAssertTrue(HookInstaller.eventCommand.contains("X-Emberbit-Env"))
        // The shell expansion yields exactly what TermEnv.parse expects.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "printf '%s' \"tmux=$TMUX_PANE;tmuxsock=${TMUX%%,*};kitty=$KITTY_WINDOW_ID;kittysock=$KITTY_LISTEN_ON;wez=$WEZTERM_PANE;wezsock=$WEZTERM_UNIX_SOCKET\""]
        p.environment = ["TMUX": "/tmp/tmux-501/default,999,2", "TMUX_PANE": "%5", "KITTY_WINDOW_ID": "4", "KITTY_LISTEN_ON": "unix:/tmp/k-1"]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        p.waitUntilExit()
        let e = TermEnv.parse(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
        XCTAssertEqual(e, TermEnv(tmuxPane: "%5", tmuxSocket: "/tmp/tmux-501/default", kittyWindow: "4", kittySocket: "unix:/tmp/k-1"))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("settings.json")
        setenv("EMBERBIT_SETTINGS_PATH", path.path, 1)
        defer { unsetenv("EMBERBIT_SETTINGS_PATH") }
        let old = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"curl -H \"X-Emberbit-TTY: x\" http://127.0.0.1:47811/emberbit/event http://127.0.0.1:47811/emberbit/question"}]}]}}"#
        try Data(old.utf8).write(to: path)
        XCTAssertTrue(HookInstaller.isOutdated(), "hooks without X-Emberbit-Env must be re-installed")
        try HookInstaller.install()
        XCTAssertFalse(HookInstaller.isOutdated())
    }

    func testBundleMapping() {
        XCTAssertEqual(TerminalFocus.bundleId(for: "ghostty"), TerminalBackends.ghostty)
        XCTAssertEqual(TerminalFocus.bundleId(for: "WarpTerminal"), TerminalBackends.warp)
        XCTAssertEqual(TerminalFocus.bundleId(for: "WezTerm"), TerminalBackends.wezterm)
        XCTAssertEqual(TerminalFocus.bundleId(for: "kitty"), TerminalBackends.kitty)
        XCTAssertEqual(TerminalFocus.bundleId(for: "net.kovidgoyal.kitty"), TerminalBackends.kitty)
        XCTAssertNil(TerminalFocus.bundleId(for: "tmux"), "TERM_PROGRAM=tmux says nothing about the outer app")
    }

    func testBackendSelection() {
        typealias K = TerminalBackends.Kind
        func kind(_ b: String?, _ tty: String? = nil, _ env: String? = nil, tmux: Bool = true) -> K {
            TerminalBackends.kind(for: TerminalTarget(bundle: b, tty: tty, env: TermEnv.parse(env)), tmuxAvailable: tmux)
        }
        XCTAssertEqual(kind(TerminalBridge.terminal, "/dev/ttys001"), .appleScript)
        XCTAssertEqual(kind(TerminalBridge.iterm, nil), .activateOnly)
        XCTAssertEqual(kind(TerminalBridge.terminal, "/dev/ttys001", "tmux=%1"), .tmux, "tmux wins: the tty is the pane's")
        XCTAssertEqual(kind(TerminalBridge.terminal, "/dev/ttys001", "tmux=%1", tmux: false), .appleScript)
        XCTAssertEqual(kind(nil, nil, "tmux=%1"), .tmux)
        XCTAssertEqual(kind(TerminalBackends.ghostty, "/dev/ttys004"), .ghostty)
        XCTAssertEqual(kind(TerminalBackends.warp, "/dev/ttys004"), .activateOnly)
        XCTAssertEqual(kind(TerminalBackends.warp, "/dev/ttys004", "tmux=%2"), .tmux)
        XCTAssertEqual(kind(TerminalBackends.kitty, "/dev/ttys004", "kitty=3;kittysock=unix:/tmp/k"), .kitty)
        XCTAssertEqual(kind(nil, nil, "kitty=3;kittysock=unix:/tmp/k"), .kitty)
        XCTAssertEqual(kind(TerminalBackends.kitty, "/dev/ttys004", "kitty=3"), .activateOnly, "no remote control socket")
        XCTAssertEqual(kind(TerminalBackends.wezterm, nil, "wez=0"), .wezterm)
        XCTAssertEqual(kind("com.microsoft.VSCode", "/dev/ttys004", "wez=0"), .activateOnly)

        let ghostty = TerminalBackends.caps(for: TerminalTarget(bundle: TerminalBackends.ghostty, tty: "/dev/ttys1"))
        XCTAssertTrue(ghostty.canSend && ghostty.canFocusTab && ghostty.canFrontTTY)
        XCTAssertFalse(ghostty.canRead)
        XCTAssertEqual(TerminalBackends.caps(for: TerminalTarget(bundle: TerminalBackends.warp, tty: "/dev/ttys1")), .none)
        XCTAssertFalse(TerminalBackends.usesCustomFront(TerminalTarget(bundle: TerminalBridge.terminal, tty: "/dev/ttys1")))
        XCTAssertTrue(TerminalBackends.usesCustomFront(TerminalTarget(bundle: TerminalBackends.ghostty, tty: "/dev/ttys1")))
    }

    func testSessionCapabilities() {
        var s = Session(id: "a", cwd: "/x")
        s.termApp = "WarpTerminal"; s.tty = "/dev/ttys001"
        XCTAssertFalse(s.canQuickReply)
        s.termApp = "Apple_Terminal"
        XCTAssertTrue(s.canQuickReply)
        s.termApp = "WezTerm"; s.termEnv = TermEnv.parse("wez=2")
        XCTAssertTrue(s.canQuickReply)
    }

    @MainActor func testStoreRecordsEnvHeader() {
        let store = SessionStore()
        store.handle(event: ["session_id": "tb1", "cwd": "/tmp/x", "hook_event_name": "SessionStart"],
                     termApp: "ghostty", tty: "ttys002", env: "tmux=%9;tmuxsock=/tmp/t")
        XCTAssertEqual(store.sessions["tb1"]?.termEnv.tmuxPane, "%9")
        XCTAssertEqual(store.sessions["tb1"]?.termTarget.bundle, TerminalBackends.ghostty)
        store.handle(event: ["session_id": "tb1", "cwd": "/tmp/x", "hook_event_name": "Stop"], termApp: "ghostty", tty: "ttys002")
        XCTAssertEqual(store.sessions["tb1"]?.termEnv.tmuxPane, "%9", "old hooks without the header keep the env")
    }

    func testTmuxCommands() {
        XCTAssertEqual(Cmd.tmuxSendText(socket: "/tmp/s", pane: "%3", text: "-hi there"),
                       ["-S", "/tmp/s", "send-keys", "-t", "%3", "-l", "--", "-hi there"])
        XCTAssertEqual(Cmd.tmuxEnter(socket: nil, pane: "%3"), ["send-keys", "-t", "%3", "Enter"])
        XCTAssertEqual(Cmd.tmuxCapture(socket: "", pane: "%3"), ["capture-pane", "-p", "-t", "%3"])
        XCTAssertEqual(Cmd.tmuxSelectPane(socket: "/s", pane: "%1"), ["-S", "/s", "select-pane", "-t", "%1"])
        XCTAssertEqual(Cmd.tmuxClients(socket: nil, pane: "%1"), ["list-clients", "-t", "%1", "-F", "#{client_tty}"])
        XCTAssertEqual(Cmd.tmuxClients(socket: nil, pane: nil), ["list-clients", "-F", "#{client_tty}"])
        XCTAssertEqual(Cmd.tmuxSwitchClient(socket: nil, client: "/dev/ttys001", pane: "%1"),
                       ["switch-client", "-c", "/dev/ttys001", "-t", "%1"])
    }

    func testTmuxActivePane() {
        let out = "/dev/ttys001\t1700000000\t%1\n/dev/ttys004\t1700000050\t%7\n"
        XCTAssertEqual(Cmd.tmuxActivePane(listClients: out, outerTTY: "/dev/ttys001"), "%1")
        XCTAssertEqual(Cmd.tmuxActivePane(listClients: out, outerTTY: "ttys004"), "%7")
        XCTAssertNil(Cmd.tmuxActivePane(listClients: out, outerTTY: "/dev/ttys009"), "front tab isn't a tmux client")
        XCTAssertEqual(Cmd.tmuxActivePane(listClients: out, outerTTY: nil), "%7", "most recently active client")
        XCTAssertNil(Cmd.tmuxActivePane(listClients: "", outerTTY: nil))
    }

    func testKittyCommands() {
        XCTAssertEqual(Cmd.kittyFocus(socket: "unix:/tmp/k-1", window: "4"),
                       ["@", "--to", "unix:/tmp/k-1", "focus-window", "--match", "id:4"])
        XCTAssertEqual(Cmd.kittySendText(socket: "/tmp/k", window: "4"),
                       ["@", "--to", "unix:/tmp/k", "send-text", "--match", "id:4", "--stdin"])
        XCTAssertEqual(Cmd.kittyEnter(socket: "tcp:localhost:5000", window: "4").last, "\\r")
        XCTAssertEqual(Cmd.kittyGetText(socket: "unix:/k", window: "2"), ["@", "--to", "unix:/k", "get-text", "--match", "id:2"])
        let ls = #"[{"id":1,"is_focused":true,"tabs":[{"id":1,"is_focused":true,"windows":[{"id":4,"is_focused":true},{"id":5,"is_focused":false}]}]}]"#
        XCTAssertEqual(Cmd.kittyIsFocused(lsJSON: ls, window: "4"), true)
        XCTAssertEqual(Cmd.kittyIsFocused(lsJSON: ls, window: "5"), false)
        XCTAssertEqual(Cmd.kittyIsFocused(lsJSON: ls, window: "9"), false)
        XCTAssertNil(Cmd.kittyIsFocused(lsJSON: "garbage", window: "4"))
    }

    func testWeztermCommands() {
        XCTAssertEqual(Cmd.wezFocus(pane: "3"), ["cli", "activate-pane", "--pane-id", "3"])
        XCTAssertEqual(Cmd.wezSendText(pane: "3", text: "hi"), ["cli", "send-text", "--pane-id", "3", "--no-paste", "--", "hi"])
        XCTAssertEqual(Cmd.wezEnter(pane: "3").last, "\r")
        XCTAssertEqual(Cmd.wezGetText(pane: "3"), ["cli", "get-text", "--pane-id", "3"])
        let clients = #"[{"username":"me","focused_pane_id":3},{"focused_pane_id":null}]"#
        XCTAssertEqual(Cmd.wezIsFocused(listClientsJSON: clients, pane: "3"), true)
        XCTAssertEqual(Cmd.wezIsFocused(listClientsJSON: clients, pane: "4"), false)
        XCTAssertNil(Cmd.wezIsFocused(listClientsJSON: "", pane: "3"))
    }

    func testGhosttyScriptMatchesBothTTYForms() {
        let src = TerminalBackends.ghosttyScript(tty: "/dev/ttys003", action: "focus t")
        XCTAssertTrue(src.contains("tell application \"Ghostty\""))
        XCTAssertTrue(src.contains("tt is \"/dev/ttys003\" or tt is \"ttys003\""))
        XCTAssertTrue(src.contains("focus t"))
    }

    func testFindExecutableUsesPath() {
        XCTAssertEqual(TerminalBackends.findExecutable("sh", path: "/bin"), "/bin/sh")
        XCTAssertNil(TerminalBackends.findExecutable("definitely-not-a-binary-xyz", path: "/bin"))
    }
}
