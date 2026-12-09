import XCTest
@testable import Emberbit

@MainActor
final class SessionStoreTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    var store: SessionStore!

    override func setUp() async throws {
        store = SessionStore()
        store.soundsOn = false
        store.approveFromNotch = true
        store.frontmostBundle = { nil } // never ask the real Terminal while tests run
    }

    private func ev(_ name: String, sid: String = "s1", _ extra: [String: Any] = [:]) {
        var d: [String: Any] = ["session_id": sid, "cwd": "/Users/me/proj-\(sid)", "hook_event_name": name]
        d.merge(extra) { $1 }
        store.handle(event: d, termApp: "com.apple.Terminal", tty: "ttys009")
    }

    private func s(_ id: String = "s1") -> Session { store.session(id)! }

    func testPromptToolStopLifecycle() {
        ev("UserPromptSubmit", ["prompt": "  testleri düzelt  "])
        XCTAssertEqual(s().activity, .thinking)
        XCTAssertEqual(s().prompt, "testleri düzelt")
        XCTAssertEqual(s().name, "proj-s1")
        XCTAssertEqual(s().tty, "/dev/ttys009")
        XCTAssertTrue(s().canQuickReply)

        ev("PreToolUse", ["tool_name": "Edit", "tool_input": ["file_path": "/x/a.swift"]])
        XCTAssertEqual(s().activity, .editing)
        XCTAssertEqual(s().statusText, "Düzenliyor · a.swift")
        XCTAssertEqual(s().recent.count, 1)
        XCTAssertEqual(s().toolCount, 1)

        ev("PostToolUse", ["tool_name": "Edit"])
        XCTAssertEqual(s().activity, .thinking)

        ev("Stop", ["last_assistant_message": "**Tamam** bitti"])
        XCTAssertEqual(s().activity, .done)
        XCTAssertEqual(s().summary, "Tamam bitti")
        XCTAssertNotNil(s().finishedAt)

        ev("SessionEnd")
        XCTAssertNil(store.session("s1"))
    }

    func testTodoWriteAndTaskTools() {
        ev("UserPromptSubmit")
        ev("PreToolUse", ["tool_name": "TodoWrite", "tool_input": ["todos": [
            ["content": "A", "activeForm": "A yapıyor", "status": "completed"],
            ["content": "B", "activeForm": "B yapıyor", "status": "in_progress"],
        ]]])
        XCTAssertEqual(s().todos.count, 2)
        XCTAssertEqual(s().doneTodos, 1)
        XCTAssertEqual(s().currentTodo?.activeForm, "B yapıyor")
        XCTAssertTrue(s().recent.isEmpty, "plan tools are not listed as steps")

        ev("UserPromptSubmit") // not all completed -> plan is kept
        XCTAssertEqual(s().todos.count, 2)

        // TaskCreate ids come from PostToolUse responses
        ev("PostToolUse", ["tool_name": "TaskCreate", "tool_input": ["subject": "C"], "tool_response": ["task": ["id": "7", "subject": "C"]]])
        XCTAssertEqual(s().todos.last?.id, "7")
        ev("PreToolUse", ["tool_name": "TaskUpdate", "tool_input": ["taskId": "7", "status": "in_progress", "activeForm": "C yapıyor"]])
        XCTAssertEqual(s().todos.last?.status, "in_progress")
        XCTAssertEqual(s().todos.last?.activeForm, "C yapıyor")
        ev("PreToolUse", ["tool_name": "TaskUpdate", "tool_input": ["taskId": "7", "status": "deleted"]])
        XCTAssertFalse(s().todos.contains { $0.id == "7" })
    }

    func testIdlePromptIsNotAnAlert() {
        // after a finished turn: stays calm, no blinking "waiting for you"
        ev("UserPromptSubmit")
        ev("Stop")
        ev("Notification", ["notification_type": "idle_prompt", "message": "Claude is waiting for your input"])
        XCTAssertEqual(s().activity, .done)
        XCTAssertFalse(s().activity.isAttention)
        XCTAssertEqual(store.attentionPulse, 0, "no auto-expand / sound")

        // still 'working' when it arrives -> the turn was cancelled
        ev("UserPromptSubmit")
        ev("Notification", ["notification_type": "idle_prompt", "message": "Claude is waiting for your input"])
        XCTAssertEqual(s().activity, .idle)
        XCTAssertEqual(s().statusText, "Durduruldu")
    }

    func testPermissionPromptNotificationIsAttention() {
        ev("UserPromptSubmit")
        ev("Notification", ["notification_type": "permission_prompt", "message": "needs permission"])
        XCTAssertEqual(s().activity, .needsPermission)
        XCTAssertEqual(store.attentionPulse, 1)
    }

    func testSubagentThrottling() {
        ev("UserPromptSubmit")
        ev("PreToolUse", ["tool_name": "Task", "tool_input": ["description": "A"]])
        ev("PreToolUse", ["tool_name": "Task", "tool_input": ["description": "B"]])
        XCTAssertEqual(s().subagents, 2)
        let headline = s().statusText
        ev("PreToolUse", ["tool_name": "Read", "tool_input": ["file_path": "/a"]])
        XCTAssertEqual(s().statusText, headline, "burst inside 1.2s is throttled")
        XCTAssertEqual(s().recent.first?.text, "Okuyor · a", "but still recorded as a step")
        ev("PostToolUse", ["tool_name": "Task"])
        ev("PostToolUse", ["tool_name": "Task"])
        XCTAssertEqual(s().subagents, 0)
        XCTAssertEqual(s().activity, .thinking)
    }

    // MARK: Permissions

    private func permission(tool: String = "Bash", input: [String: Any] = ["command": "ls"], hookEvent: String = "PermissionRequest",
                            suggestions: Any? = nil) -> (PendingPermission?, () -> Data?) {
        var captured: Data?
        let reply = HookServer.Reply { captured = $0 }
        var json: [String: Any] = ["session_id": "s1", "cwd": "/p", "tool_name": tool, "tool_input": input, "hook_event_name": hookEvent]
        if let suggestions { json["permission_suggestions"] = suggestions }
        store.handlePermission(json: json, termApp: nil, reply: reply)
        return (store.permissions.last, { captured })
    }

    private func decision(_ data: Data?) -> [String: Any]? {
        guard let data, !data.isEmpty, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let out = obj["hookSpecificOutput"] as? [String: Any] else { return nil }
        return out
    }

    func testAllowDenyAlwaysTerminal() throws {
        let (p1, r1) = permission()
        XCTAssertEqual(s().activity, .needsPermission)
        store.resolve(try XCTUnwrap(p1).id, .allow)
        XCTAssertEqual((decision(r1())?["decision"] as? [String: Any])?["behavior"] as? String, "allow")
        XCTAssertTrue(store.permissions.isEmpty)
        XCTAssertNotEqual(s().activity, .needsPermission)

        let (p2, r2) = permission()
        store.resolve(try XCTUnwrap(p2).id, .deny)
        let d2 = decision(r2())?["decision"] as? [String: Any]
        XCTAssertEqual(d2?["behavior"] as? String, "deny")
        XCTAssertNotNil(d2?["message"])

        let (p3, r3) = permission(suggestions: [["type": "addRules", "rules": [["toolName": "Bash"]]]])
        XCTAssertTrue(try XCTUnwrap(p3).canAlwaysAllow)
        store.resolve(p3!.id, .allowAlways)
        XCTAssertNotNil((decision(r3())?["decision"] as? [String: Any])?["updatedPermissions"])

        let (p4, r4) = permission()
        store.resolve(try XCTUnwrap(p4).id, .terminal)
        XCTAssertEqual(r4(), Data(), "terminal = empty body = Claude asks normally")
    }

    func testEditPermissionCarriesDiff() throws {
        let (p, _) = permission(tool: "Edit", input: ["file_path": "/a.ts", "old_string": "a", "new_string": "b"])
        XCTAssertEqual(try XCTUnwrap(p).diff.map(\.kind), [.del, .add])
        XCTAssertEqual(p?.detail, "/a.ts")
    }

    func testAskUserQuestionViaPreToolUseIsAnswered() throws {
        let input: [String: Any] = ["questions": [["question": "Renk?", "header": "R", "options": [["label": "Kırmızı"], ["label": "Mavi"]]]]]
        let (p, r) = permission(tool: "AskUserQuestion", input: input, hookEvent: "PreToolUse")
        let pending = try XCTUnwrap(p)
        XCTAssertEqual(pending.questions.count, 1)
        XCTAssertEqual(s().activity, .waitingInput)
        store.answer(pending.id, answers: ["Renk?": "Mavi"])
        let out = try XCTUnwrap(decision(r()))
        XCTAssertEqual(out["hookEventName"] as? String, "PreToolUse")
        XCTAssertEqual(out["permissionDecision"] as? String, "allow")
        let updated = try XCTUnwrap(out["updatedInput"] as? [String: Any])
        XCTAssertEqual((updated["answers"] as? [String: String])?["Renk?"], "Mavi")
        XCTAssertNotNil(updated["questions"], "original input is preserved")
        XCTAssertTrue(store.permissions.isEmpty)
    }

    func testAskUserQuestionPermissionRequestIsPassedThrough() {
        let (p, r) = permission(tool: "AskUserQuestion", input: ["questions": [["question": "Q?", "options": [["label": "A"]]]]])
        XCTAssertNil(p)
        XCTAssertEqual(r(), Data())
    }

    func testDisabledNotchApprovalPassesThrough() {
        store.approveFromNotch = false
        defer { store.approveFromNotch = true }
        let (p, r) = permission()
        XCTAssertNil(p)
        XCTAssertEqual(r(), Data())
    }

    func testStopDropsPendingPermissions() {
        let (_, r) = permission()
        ev("Stop")
        XCTAssertTrue(store.permissions.isEmpty)
        XCTAssertEqual(r(), Data())
    }

    // MARK: Selection

    func testTabsSelectionAndAttentionOverride() {
        ev("UserPromptSubmit", sid: "a")
        ev("UserPromptSubmit", sid: "b")
        ev("UserPromptSubmit", sid: "c")
        XCTAssertEqual(store.tabs.map(\.id), ["a", "b", "c"], "tabs keep creation order")

        store.select("a")
        XCTAssertEqual(store.displayed?.id, "a")
        store.cycleSelection(1)
        XCTAssertEqual(store.displayed?.id, "b")
        store.cycleSelection(-2)
        XCTAssertEqual(store.displayed?.id, "c", "wraps around")

        ev("Notification", sid: "a", ["notification_type": "permission_prompt", "message": "needs permission"])
        XCTAssertEqual(store.displayed?.id, "a", "session needing attention takes over")
        XCTAssertNil(store.selectedId)

        store.select("b")
        XCTAssertEqual(store.displayed?.id, "a", "manual pick yields while another session waits")
    }

    func testDismissMarksStopped() {
        ev("UserPromptSubmit")
        store.dismiss("s1")
        XCTAssertEqual(s().activity, .idle)
        XCTAssertEqual(s().statusText, "Durduruldu")
        XCTAssertFalse(store.isActive)
    }

    func testStatsAreRecordedButNotForDemo() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stats-\(UUID().uuidString).json")
        let stats = StatsStore(url: url)
        store.stats = stats
        ev("UserPromptSubmit")
        ev("PreToolUse", ["tool_name": "Read", "tool_input": [:]])
        ev("PreToolUse", ["tool_name": "TodoWrite", "tool_input": ["todos": []]])
        ev("Stop")
        ev("UserPromptSubmit", sid: "demo-1")
        ev("PreToolUse", sid: "demo-1", ["tool_name": "Read", "tool_input": [:]])
        ev("Stop", sid: "demo-1")
        XCTAssertEqual(stats.today.tasks, 1)
        XCTAssertEqual(stats.today.tools, ["Read": 1])
        XCTAssertEqual(stats.today.projects, ["proj-s1": 1])
    }
}

@MainActor
final class StatsStoreTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testRecordingAggregationAndPersistence() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stats-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let st = StatsStore(url: url)
        st.recordTask(duration: 90, project: "web")
        st.recordTask(duration: 60 * 60 * 24, project: "web") // absurd duration ignored
        st.recordTool("mcp__github__search")
        st.recordTool("mcp__github__issue")
        st.recordTool("Edit")
        st.recordDecision(.allow); st.recordDecision(.allowAlways); st.recordDecision(.deny); st.recordDecision(.terminal)
        st.recordInterrupt(); st.recordQuestion()

        let t = st.today
        XCTAssertEqual(t.tasks, 2)
        XCTAssertEqual(t.seconds, 90)
        XCTAssertEqual(t.tools["mcp:github"], 2)
        XCTAssertEqual(t.approved, 2)
        XCTAssertEqual(t.denied, 1)
        XCTAssertEqual(t.interrupted, 1)
        XCTAssertEqual(t.questions, 1)
        XCTAssertEqual(st.topTools(days: 7).first?.0, "mcp:github")
        XCTAssertEqual(st.lastDays(7).count, 7)
        XCTAssertEqual(st.lastDays(30).count, 30)

        try await Task.sleep(nanoseconds: 2_200_000_000) // debounced save
        let reloaded = StatsStore(url: url)
        XCTAssertEqual(reloaded.today, t)
    }

    func testDurationFormatting() {
        XCTAssertEqual(StatsStore.duration(42), "42 sn")
        XCTAssertEqual(StatsStore.duration(125), "2 dk")
        XCTAssertEqual(StatsStore.duration(3720), "1 sa 2 dk")
    }
}

final class FocusSafetyTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testNoGuessingWhichAppToActivate() {
        XCTAssertNil(TerminalFocus.target(for: nil), "unknown session app -> do nothing (used to fall back to Claude Desktop)")
        XCTAssertNil(TerminalFocus.target(for: ""))
        XCTAssertNil(TerminalFocus.target(for: "xterm"))
        XCTAssertEqual(TerminalFocus.target(for: "Apple_Terminal"), "com.apple.Terminal")
        XCTAssertEqual(TerminalFocus.target(for: "com.anthropic.claudefordesktop"), "com.anthropic.claudefordesktop")
    }

    func testComposerFolderName() {
        XCTAssertEqual(NewChatComposer.folderName("/Users/me/Documents/xox/macbook-dinamic-island-claude"), "macbook-dinamic-island-claude")
        XCTAssertEqual(NewChatComposer.folderName(FileManager.default.homeDirectoryForCurrentUser.path), "~")
    }
}

@MainActor
final class TimeoutFocusTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testTimeoutHandsOffWithoutTouchingSessionApp() async throws {
        let store = SessionStore()
        store.soundsOn = false
        store.permissionTimeout = 0.2
        defer { store.permissionTimeout = 300 }
        var body: Data?
        let reply = HookServer.Reply { body = $0 }
        // Session claims to run in an app that isn't running; with focus it would try to activate it.
        store.handlePermission(json: ["session_id": "t", "cwd": "/p", "tool_name": "Bash", "tool_input": ["command": "ls"]],
                               termApp: "com.example.not-running", reply: reply)
        XCTAssertEqual(store.permissions.count, 1)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(store.permissions.isEmpty, "timed out")
        XCTAssertEqual(body, Data(), "handed to the terminal (empty decision)")
        XCTAssertEqual(store.session("t")?.activity, .needsPermission, "terminal now asks; island shows it")
    }
}

@MainActor
final class RecentProjectsTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testOnlyExistingFoldersAreRemembered() {
        let store = SessionStore()
        store.rememberProject("/Users/nobody/does-not-exist-\(UUID().uuidString)")
        XCTAssertFalse(store.recentProjects.contains { $0.contains("does-not-exist") })
        XCTAssertTrue(store.recentProjects.allSatisfy(SessionStore.isDirectory))
    }
}
