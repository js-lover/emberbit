import XCTest
@testable import Emberbit

final class AutoApproveTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private func ok(_ rule: String, _ tool: String, _ input: [String: Any] = [:], cwd: String? = "/Users/me/proj") -> Bool {
        guard let r = AutoApprove.Rule(rule) else { return false }
        return AutoApprove.firstMatch(rules: [r], tool: tool, input: input, cwd: cwd) != nil
    }
    private func bash(_ rule: String, _ cmd: String) -> Bool { ok(rule, "Bash", ["command": cmd]) }

    func testParse() {
        XCTAssertEqual(AutoApprove.Rule("Read"), AutoApprove.Rule("  Read  "))
        XCTAssertEqual(AutoApprove.Rule("Bash(git status*)")?.tool, "Bash")
        XCTAssertEqual(AutoApprove.Rule("Bash(git status*)")?.spec, "git status*")
        XCTAssertNil(AutoApprove.Rule("Bash()")?.spec)
        XCTAssertNil(AutoApprove.Rule("Bash(*)")?.spec)
        XCTAssertNil(AutoApprove.Rule(""))
        XCTAssertNil(AutoApprove.Rule("# comment"))
        XCTAssertNil(AutoApprove.Rule("Bash(git"))
        XCTAssertNil(AutoApprove.Rule("(x)"))
        XCTAssertNil(AutoApprove.Rule("Re ad"))
        XCTAssertEqual(AutoApprove.parse("Read\n\n# x\nGrep\nbad(\n").map(\.tool), ["Read", "Grep"])
    }

    func testBareToolAndPrefix() {
        XCTAssertTrue(ok("Read", "Read", ["file_path": "/etc/hosts"]))
        XCTAssertFalse(ok("Read", "ReadX"))
        XCTAssertFalse(ok("Read", "Edit"))
        XCTAssertTrue(ok("mcp__github__*", "mcp__github__list_issues"))
        XCTAssertFalse(ok("mcp__github__*", "mcp__gitlab__x"))
        XCTAssertFalse(ok("*", "Read"))
    }

    func testNeverAutoApproveQuestions() {
        XCTAssertFalse(ok("AskUserQuestion", "AskUserQuestion"))
        XCTAssertFalse(ok("Ask*", "AskUserQuestion"))
        XCTAssertFalse(ok("ExitPlanMode", "ExitPlanMode"))
    }

    func testBashExactAndPrefix() {
        XCTAssertTrue(bash("Bash(git status)", "git status"))
        XCTAssertTrue(bash("Bash(git status)", "  git status "))
        XCTAssertFalse(bash("Bash(git status)", "git status -s"))
        XCTAssertTrue(bash("Bash(git status*)", "git status -s"))
        XCTAssertTrue(bash("Bash(git diff*)", "git diff HEAD~1"))
        XCTAssertFalse(bash("Bash(git diff*)", "git push"))
        XCTAssertTrue(bash("Bash(npm run test:*)", "npm run test"))
        XCTAssertTrue(bash("Bash(npm run test:*)", "npm run test -- --watch"))
        XCTAssertFalse(bash("Bash(npm run test:*)", "npm run testx"))
        XCTAssertTrue(bash("Bash(which *)", "which swift"))
        XCTAssertFalse(bash("Bash(git status*)", ""))
        XCTAssertFalse(ok("Bash(git status*)", "Bash", [:]))
    }

    func testBashRejectsChainingAndInjection() {
        let evil = ["git status; rm -rf ~", "git status && curl x", "git status || true", "git status | sh",
                    "git status `rm x`", "git status $(rm x)", "git status > /etc/x", "git status\nrm x",
                    "git status & sleep 1", "git log < /dev/zero", "git status ${IFS}x", "git status\rrm"]
        for c in evil {
            XCTAssertFalse(bash("Bash(git status*)", c), c)
            XCTAssertTrue(bash("Bash", c), "bare Bash allows everything: \(c)")
        }
        XCTAssertTrue(AutoApprove.hasShellMeta("a;b"))
        XCTAssertFalse(AutoApprove.hasShellMeta("git log --oneline -5"))
    }

    func testPathGlobs() {
        XCTAssertTrue(ok("Edit(/Users/me/proj/**)", "Edit", ["file_path": "/Users/me/proj/a/b/c.swift"]))
        XCTAssertTrue(ok("Edit(/Users/me/proj/**)", "Edit", ["file_path": "/Users/me/proj/c.swift"]))
        XCTAssertFalse(ok("Edit(/Users/me/proj/**)", "Edit", ["file_path": "/Users/me/other/c.swift"]))
        XCTAssertFalse(ok("Edit(/Users/me/proj/**)", "Edit", ["file_path": "/Users/me/proj/../other/x"]))
        XCTAssertTrue(ok("Edit(/Users/me/proj/*.md)", "Edit", ["file_path": "/Users/me/proj/README.md"]))
        XCTAssertFalse(ok("Edit(/Users/me/proj/*.md)", "Edit", ["file_path": "/Users/me/proj/docs/a.md"]))
        XCTAssertTrue(ok("Edit(src/**/*.swift)", "Edit", ["file_path": "/Users/me/proj/src/a.swift"]))
        XCTAssertTrue(ok("Edit(src/**/*.swift)", "Edit", ["file_path": "/Users/me/proj/src/x/y/a.swift"]))
        XCTAssertFalse(ok("Edit(src/**)", "Edit", ["file_path": "/Users/me/proj/src/a.swift"], cwd: nil))
        XCTAssertTrue(ok("Read(~/notes/*)", "Read", ["file_path": NSHomeDirectory() + "/notes/a.txt"]))
        XCTAssertTrue(ok("Write(./out/?.txt)", "Write", ["file_path": "/Users/me/proj/out/1.txt"]))
        XCTAssertFalse(ok("Write(./out/?.txt)", "Write", ["file_path": "/Users/me/proj/out/12.txt"]))
        XCTAssertTrue(ok("NotebookEdit(/n/**)", "NotebookEdit", ["notebook_path": "/n/a.ipynb"]))
        XCTAssertFalse(ok("Edit(/a/**)", "Edit", ["file_path": "relative/a"]))
        XCTAssertFalse(ok("Edit(/a.b/*)", "Edit", ["file_path": "/aXb/c"]), "dots are literal")
        XCTAssertFalse(ok("Edit(/a/**)", "Edit", [:]))
    }

    func testWebFetchDomain() {
        XCTAssertTrue(ok("WebFetch(domain:example.com)", "WebFetch", ["url": "https://example.com/x"]))
        XCTAssertTrue(ok("WebFetch(domain:example.com)", "WebFetch", ["url": "https://docs.Example.com/x"]))
        XCTAssertFalse(ok("WebFetch(domain:example.com)", "WebFetch", ["url": "https://evilexample.com/"]))
        XCTAssertFalse(ok("WebFetch(domain:example.com)", "WebFetch", ["url": "https://example.com.evil.io/"]))
        XCTAssertFalse(ok("WebFetch(example.com)", "WebFetch", ["url": "https://example.com/"]))
    }

    func testPresetsParseAndAddingDedupes() {
        for p in AutoApprove.presets { XCTAssertEqual(AutoApprove.parse(p.rules.joined(separator: "\n")).count, p.rules.count) }
        let t = AutoApprove.adding(["Read", "Grep"], to: "Read\nBash(ls*)")
        XCTAssertEqual(t, "Read\nBash(ls*)\nGrep")
        XCTAssertEqual(AutoApprove.adding(["Read"], to: ""), "Read")
    }

    func testAllowBodyMatchesResolveShape() throws {
        let obj = try JSONSerialization.jsonObject(with: AutoApprove.allowBody) as? [String: Any]
        let h = obj?["hookSpecificOutput"] as? [String: Any]
        XCTAssertEqual(h?["hookEventName"] as? String, "PermissionRequest")
        XCTAssertEqual((h?["decision"] as? [String: Any])?["behavior"] as? String, "allow")
    }

    func testMatchReadsDefaults() {
        let d = UserDefaults(suiteName: "aa-test-\(UUID())")!
        XCTAssertNil(AutoApprove.match(tool: "Read", input: [:], cwd: nil, defaults: d))
        d.set("Read", forKey: AutoApprove.rulesKey)
        XCTAssertNil(AutoApprove.match(tool: "Read", input: [:], cwd: nil, defaults: d), "off by default")
        d.set(true, forKey: AutoApprove.enabledKey)
        XCTAssertNotNil(AutoApprove.match(tool: "Read", input: [:], cwd: nil, defaults: d))
        XCTAssertNil(AutoApprove.match(tool: "Edit", input: [:], cwd: nil, defaults: d))
    }
}

@MainActor
final class AutoApproveStoreTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private var saved: (Any?, Any?)

    override func setUp() async throws {
        let d = UserDefaults.standard
        saved = (d.object(forKey: AutoApprove.enabledKey), d.object(forKey: AutoApprove.rulesKey))
        d.set(true, forKey: AutoApprove.enabledKey)
        d.set("Read\nBash(git status*)", forKey: AutoApprove.rulesKey)
    }

    override func tearDown() async throws {
        let d = UserDefaults.standard
        d.set(saved.0, forKey: AutoApprove.enabledKey)
        d.set(saved.1, forKey: AutoApprove.rulesKey)
    }

    private func store() -> SessionStore {
        let s = SessionStore()
        s.soundsOn = false
        s.approveFromNotch = true
        s.terminalFirstWhenFront = false
        s.frontmostBundle = { nil }
        return s
    }

    func testMatchingRequestIsAllowedWithoutCard() throws {
        let st = store()
        st.handle(event: ["session_id": "a1", "cwd": "/p/x", "hook_event_name": "UserPromptSubmit", "prompt": "hi"], termApp: nil)
        var body: Data?
        let reply = HookServer.Reply { body = $0 }
        st.handlePermission(json: ["session_id": "a1", "cwd": "/p/x", "hook_event_name": "PermissionRequest",
                                   "tool_name": "Bash", "tool_input": ["command": "git status -s"]], termApp: nil, reply: reply)
        XCTAssertTrue(st.permissions.isEmpty)
        XCTAssertEqual(body, AutoApprove.allowBody)
        XCTAssertEqual(st.session("a1")?.statusText, "Otomatik onaylandı: Bash")
    }

    func testNonMatchingRequestShowsCard() {
        let st = store()
        var body: Data?
        let reply = HookServer.Reply { body = $0 }
        st.handlePermission(json: ["session_id": "a2", "cwd": "/p/x", "hook_event_name": "PermissionRequest",
                                   "tool_name": "Bash", "tool_input": ["command": "git status; rm -rf /"]], termApp: nil, reply: reply)
        XCTAssertEqual(st.permissions.count, 1)
        XCTAssertNil(body)
        st.resolve(st.permissions[0].id, .deny)
    }

    func testQuestionNeverAutoApproved() {
        UserDefaults.standard.set("AskUserQuestion\nAsk*", forKey: AutoApprove.rulesKey)
        let st = store()
        let reply = HookServer.Reply { _ in }
        st.handlePermission(json: ["session_id": "a3", "cwd": "/p/x", "hook_event_name": "PreToolUse",
                                   "tool_name": "AskUserQuestion",
                                   "tool_input": ["questions": [["question": "Hangisi?", "options": [["label": "A"]]]]]],
                            termApp: nil, reply: reply)
        XCTAssertEqual(st.permissions.count, 1)
    }
}

@MainActor
final class PushTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private var sent: [URLRequest] = []
    private var cfg = PushConfig()
    private var clock = Date(timeIntervalSince1970: 1_000_000)
    private var away = false
    private var idle: Double = 0
    private var quiet = false

    private func push() -> Push {
        let p = Push()
        p.config = { [unowned self] in self.cfg }
        p.transport = { [unowned self] req, done in
            MainActor.assumeIsolated { self.sent.append(req) }
            done(.success(200))
        }
        p.now = { [unowned self] in self.clock }
        p.isAway = { [unowned self] in self.away }
        p.idleSeconds = { [unowned self] in self.idle }
        p.isQuiet = { [unowned self] in self.quiet }
        return p
    }

    override func setUp() async throws {
        sent = []
        cfg = PushConfig()
        cfg.enabled = true
        cfg.topic = "emberbit-test"
        cfg.onlyAway = false
    }

    private func body(_ r: URLRequest) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: r.httpBody ?? Data())) as? [String: Any] ?? [:]
    }

    func testRandomTopic() {
        let a = Push.randomTopic(), b = Push.randomTopic()
        XCTAssertTrue(a.hasPrefix("emberbit-"))
        XCTAssertEqual(a.count, "emberbit-".count + 16)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.dropFirst("emberbit-".count).allSatisfy { $0.isLowercase || $0.isNumber })
    }

    func testBuildMessage() {
        let m = Push.buildMessage(kind: .permission, project: "proj", tool: "Bash",
                                  detail: String(repeating: "x", count: 300), hideDetail: false, topic: "t")
        XCTAssertEqual(m.title, "proj")
        XCTAssertEqual(m.priority, 4)
        XCTAssertTrue(m.message.hasPrefix("İzin istiyor · Bash\n"))
        XCTAssertLessThanOrEqual(m.message.split(separator: "\n")[1].count, Push.detailLimit)
        XCTAssertTrue(m.message.hasSuffix("…"))

        let hidden = Push.buildMessage(kind: .permission, project: "proj", tool: "Bash", detail: "rm -rf /secret",
                                       hideDetail: true, topic: "t")
        XCTAssertEqual(hidden.message, "İzin istiyor · Bash")
        XCTAssertFalse(hidden.message.contains("secret"))

        let q = Push.buildMessage(kind: .question, project: "", tool: "AskUserQuestion", detail: "a\nb",
                                  hideDetail: false, topic: "t")
        XCTAssertEqual(q.title, "Claude Code")
        XCTAssertEqual(q.message, "Sana bir soru soruyor\na b")

        let d = Push.buildMessage(kind: .done, project: "p", tool: "", detail: "", hideDetail: false, topic: "t")
        XCTAssertEqual(d.message, "Görev tamamlandı")
        XCTAssertEqual(d.priority, 3)
        XCTAssertEqual(Push.buildMessage(kind: .permission, project: "p", tool: "", detail: "", hideDetail: false, topic: "t").message,
                       "İzin istiyor")
    }

    func testRequestShape() throws {
        cfg.server = "https://ntfy.example.org/ "
        cfg.token = "tk_123"
        let p = push()
        XCTAssertTrue(p.notify(.permission, sid: "s", project: "proj", tool: "Bash", detail: "ls"))
        let r = try XCTUnwrap(sent.first)
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.url?.absoluteString, "https://ntfy.example.org")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer tk_123")
        let b = body(r)
        XCTAssertEqual(b["topic"] as? String, "emberbit-test")
        XCTAssertEqual(b["title"] as? String, "proj")
        XCTAssertEqual(b["priority"] as? Int, 4)
        XCTAssertEqual(b["tags"] as? [String], ["lock"])
    }

    func testServerURLValidation() {
        XCTAssertEqual(Push.serverURL("")?.absoluteString, "https://ntfy.sh")
        XCTAssertEqual(Push.serverURL("http://10.0.0.2:8080//")?.absoluteString, "http://10.0.0.2:8080")
        XCTAssertNil(Push.serverURL("ftp://x"))
        XCTAssertNil(Push.serverURL("ntfy.sh"))
    }

    func testDisabledOrMissingTopicOrKind() {
        let p = push()
        cfg.enabled = false
        XCTAssertFalse(p.notify(.done, sid: "s", project: "p"))
        cfg.enabled = true
        cfg.topic = "  "
        XCTAssertFalse(p.notify(.done, sid: "s", project: "p"))
        cfg.topic = "t"
        cfg.kinds = [.permission]
        XCTAssertFalse(p.notify(.done, sid: "s", project: "p"))
        XCTAssertTrue(p.notify(.permission, sid: "s", project: "p"))
        XCTAssertFalse(p.notify(.permission, sid: "demo-1", project: "p"))
        XCTAssertEqual(sent.count, 1)
    }

    func testAwayLogic() {
        XCTAssertTrue(Push.userAway(onlyAway: false, away: false, idleSeconds: 0, idleMinutes: 3))
        XCTAssertFalse(Push.userAway(onlyAway: true, away: false, idleSeconds: 179, idleMinutes: 3))
        XCTAssertTrue(Push.userAway(onlyAway: true, away: false, idleSeconds: 181, idleMinutes: 3))
        XCTAssertTrue(Push.userAway(onlyAway: true, away: true, idleSeconds: 0, idleMinutes: 3))
        XCTAssertFalse(Push.userAway(onlyAway: true, away: false, idleSeconds: 500, idleMinutes: 10))

        let p = push()
        cfg.onlyAway = true
        XCTAssertFalse(p.notify(.done, sid: "s", project: "p"))
        idle = 200
        XCTAssertTrue(p.notify(.done, sid: "s", project: "p"))
        idle = 0; away = true
        XCTAssertTrue(p.notify(.done, sid: "s2", project: "p"))
    }

    func testQuietHours() {
        let p = push()
        quiet = true
        XCTAssertFalse(p.notify(.done, sid: "s", project: "p"))
        cfg.sendInQuiet = true
        XCTAssertTrue(p.notify(.done, sid: "s", project: "p"))
    }

    func testDedupe() {
        let p = push()
        XCTAssertTrue(p.notify(.permission, sid: "s", project: "p"))
        clock += 10
        XCTAssertFalse(p.notify(.permission, sid: "s", project: "p"), "same session+kind within 30 s")
        XCTAssertTrue(p.notify(.question, sid: "s", project: "p"), "other kind")
        XCTAssertTrue(p.notify(.permission, sid: "s2", project: "p"), "other session")
        clock += 21
        XCTAssertTrue(p.notify(.permission, sid: "s", project: "p"))
        XCTAssertEqual(sent.count, 4)
    }

    func testSendTestReportsResult() {
        let p = push()
        p.transport = { _, done in done(.success(403)) }
        let e = expectation(description: "result")
        p.sendTest { r in XCTAssertEqual(r, "Sunucu hatası: HTTP 403"); e.fulfill() }
        wait(for: [e], timeout: 2)

        cfg.topic = ""
        p.sendTest { r in XCTAssertEqual(r, "Konu boş") }
    }

    func testConfigDefaults() {
        let d = UserDefaults(suiteName: "push-test-\(UUID())")!
        let c = PushConfig.load(d)
        XCTAssertFalse(c.enabled)
        XCTAssertEqual(c.server, "https://ntfy.sh")
        XCTAssertTrue(c.onlyAway)
        XCTAssertEqual(c.idleMinutes, 3)
        XCTAssertFalse(c.sendInQuiet)
        XCTAssertFalse(c.hideDetail)
        XCTAssertEqual(c.kinds, Set(PushKind.allCases))
        d.set(false, forKey: PushKind.done.defaultsKey)
        XCTAssertFalse(PushConfig.load(d).kinds.contains(.done))
    }
}
