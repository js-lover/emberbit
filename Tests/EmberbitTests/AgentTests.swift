import XCTest
@testable import Emberbit

final class AgentEventsTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testClaudePassThrough() {
        let j: [String: Any] = ["hook_event_name": "Stop", "session_id": "s"]
        let out = AgentEvents.normalize(j, agent: nil)
        XCTAssertNil(out["agent"])
        XCTAssertEqual(out["hook_event_name"] as? String, "Stop")
        XCTAssertEqual(AgentKind(header: "Gemini "), .gemini)
        XCTAssertEqual(AgentKind(header: "weird"), .claude)
    }

    // Shapes from the Codex hooks docs.
    func testCodexPreToolUseBash() {
        let j: [String: Any] = ["session_id": "c1", "transcript_path": "/tmp/r.jsonl", "cwd": "/p", "hook_event_name": "PreToolUse",
                                "model": "gpt-5", "turn_id": "t1", "tool_name": "Bash", "tool_use_id": "u1",
                                "tool_input": ["command": "ls -la"]]
        let out = AgentEvents.normalize(j, agent: "codex")
        XCTAssertEqual(out["agent"] as? String, "codex")
        XCTAssertEqual(out["tool_name"] as? String, "Bash")
        XCTAssertEqual(out["transcript_path"] as? String, "/tmp/r.jsonl")
        XCTAssertEqual((out["tool_input"] as? [String: Any])?["command"] as? String, "ls -la")
    }

    func testCodexApplyPatchAndPlan() {
        let patch = "*** Begin Patch\n*** Add File: src/new.swift\n+let x = 1\n*** End Patch"
        let out = AgentEvents.codex(["hook_event_name": "PreToolUse", "session_id": "c", "tool_name": "apply_patch",
                                     "tool_input": ["command": patch]])
        XCTAssertEqual(out["tool_name"] as? String, "Write")
        XCTAssertEqual((out["tool_input"] as? [String: Any])?["file_path"] as? String, "src/new.swift")
        XCTAssertEqual(AgentEvents.patchTarget("*** Update File: a/b.txt\n@@")?.path, "a/b.txt")

        let plan = AgentEvents.codex(["tool_name": "update_plan",
                                      "tool_input": ["plan": [["step": "Yaz", "status": "in_progress"]]]])
        XCTAssertEqual(plan["tool_name"] as? String, "TodoWrite")
        let todos = (plan["tool_input"] as? [String: Any])?["todos"] as? [[String: Any]]
        XCTAssertEqual(todos?.first?["content"] as? String, "Yaz")
        XCTAssertEqual(todos?.first?["status"] as? String, "in_progress")
    }

    // Shapes from the Gemini CLI hooks reference.
    func testGeminiEventMapping() {
        let base: [String: Any] = ["session_id": "g1", "transcript_path": "/t.json", "cwd": "/w", "timestamp": "2026-12-01T10:00:00Z"]
        func n(_ extra: [String: Any]) -> [String: Any] { AgentEvents.normalize(base.merging(extra) { $1 }, agent: "gemini") }

        XCTAssertEqual(n(["hook_event_name": "BeforeAgent", "prompt": "hi"])["hook_event_name"] as? String, "UserPromptSubmit")
        let stop = n(["hook_event_name": "AfterAgent", "prompt": "hi", "prompt_response": "Bitti.", "stop_hook_active": false])
        XCTAssertEqual(stop["hook_event_name"] as? String, "Stop")
        XCTAssertEqual(stop["last_assistant_message"] as? String, "Bitti.")
        XCTAssertEqual(n(["hook_event_name": "PreCompress", "trigger": "auto"])["hook_event_name"] as? String, "PreCompact")
        XCTAssertEqual(n(["hook_event_name": "SessionStart", "source": "startup"])["hook_event_name"] as? String, "SessionStart")
        let notif = n(["hook_event_name": "Notification", "notification_type": "ToolPermission", "message": "Run ls?"])
        XCTAssertEqual(notif["notification_type"] as? String, "permission_prompt")
        XCTAssertEqual(notif["agent"] as? String, "gemini")

        let tool = n(["hook_event_name": "BeforeTool", "tool_name": "read_file", "tool_input": ["absolute_path": "/w/a.swift"]])
        XCTAssertEqual(tool["hook_event_name"] as? String, "PreToolUse")
        XCTAssertEqual(tool["tool_name"] as? String, "Read")
        XCTAssertEqual((tool["tool_input"] as? [String: Any])?["file_path"] as? String, "/w/a.swift")

        let after = n(["hook_event_name": "AfterTool", "tool_name": "run_shell_command", "tool_input": ["command": "make"],
                       "tool_response": ["llmContent": "ok"]])
        XCTAssertEqual(after["hook_event_name"] as? String, "PostToolUse")
        XCTAssertEqual(after["tool_name"] as? String, "Bash")
    }

    func testGeminiToolMapping() {
        XCTAssertEqual(AgentEvents.geminiTool("replace", ["file_path": "/x", "old_string": "a", "new_string": "b"]).0, "Edit")
        XCTAssertEqual(AgentEvents.geminiTool("google_web_search", ["query": "q"]).0, "WebSearch")
        let fetch = AgentEvents.geminiTool("web_fetch", ["prompt": "Summarize https://example.com/a please"])
        XCTAssertEqual(fetch.0, "WebFetch")
        XCTAssertEqual(fetch.1["url"] as? String, "https://example.com/a")
        let todos = AgentEvents.geminiTool("write_todos", ["todos": [["description": "Test", "status": "cancelled"]]])
        XCTAssertEqual(todos.0, "TodoWrite")
        XCTAssertEqual((todos.1["todos"] as? [[String: Any]])?.first?["status"] as? String, "completed")
        XCTAssertEqual(AgentEvents.geminiTool("custom_tool", [:]).0, "custom_tool")
    }

    @MainActor
    func testStoreTagsSessionWithAgent() {
        let store = SessionStore()
        let ev = AgentEvents.normalize(["session_id": "g9", "cwd": "/w/proj", "hook_event_name": "BeforeTool",
                                        "tool_name": "write_file", "tool_input": ["file_path": "/w/proj/a.txt"]], agent: "gemini")
        store.handle(event: ev, termApp: nil)
        XCTAssertEqual(store.sessions["g9"]?.agent, "gemini")
        XCTAssertEqual(store.sessions["g9"]?.statusText, "Yazıyor · a.txt")
        store.handle(event: ["session_id": "c9", "hook_event_name": "SessionStart", "cwd": "/w"], termApp: nil)
        XCTAssertEqual(store.sessions["c9"]?.agent, "claude")
    }

    // Shapes from the Antigravity hooks.json contract (camelCase protojson).
    func testAntigravityEventAndToolMapping() {
        let base: [String: Any] = ["conversationId": "ag-1", "workspacePaths": ["/w/app"], "cwd": "/w/app"]
        func n(_ extra: [String: Any]) -> [String: Any] { AgentEvents.normalize(base.merging(extra) { $1 }, agent: "antigravity") }

        let start = n(["hookEventName": "SessionStart"])
        XCTAssertEqual(start["agent"] as? String, "antigravity")
        XCTAssertEqual(start["session_id"] as? String, "ag-1")
        XCTAssertEqual(start["hook_event_name"] as? String, "SessionStart")

        let turn0 = n(["hookEventName": "PreInvocation", "invocationNum": 0, "lastUserInput": "Fix tests"])
        XCTAssertEqual(turn0["hook_event_name"] as? String, "UserPromptSubmit")
        XCTAssertEqual(turn0["prompt"] as? String, "Fix tests")

        let turn2 = n(["hookEventName": "PreInvocation", "invocationNum": 2, "lastUserInput": "Fix tests"])
        XCTAssertEqual(turn2["hook_event_name"] as? String, "PreInvocation")

        let bash = n(["hookEventName": "PreToolUse", "toolCall": ["name": "run_command", "args": ["CommandLine": "swift test", "toolSummary": "Run tests"]]])
        XCTAssertEqual(bash["hook_event_name"] as? String, "PreToolUse")
        XCTAssertEqual(bash["tool_name"] as? String, "Bash")
        XCTAssertEqual((bash["tool_input"] as? [String: Any])?["command"] as? String, "swift test")
        XCTAssertEqual((bash["tool_input"] as? [String: Any])?["description"] as? String, "Run tests")

        let edit = n(["hookEventName": "PreToolUse", "toolCall": ["name": "edit_file", "args": ["Path": "/w/app/A.swift"]]])
        XCTAssertEqual(edit["tool_name"] as? String, "Edit")
        XCTAssertEqual((edit["tool_input"] as? [String: Any])?["file_path"] as? String, "/w/app/A.swift")

        let steps = n(["hookEventName": "PreToolUse", "toolCall": ["name": "update_steps", "args": ["steps": [
            ["title": "Read", "status": "done"], ["title": "Edit", "status": "in_progress"],
        ]]]])
        XCTAssertEqual(steps["tool_name"] as? String, "TodoWrite")
        let todos = (steps["tool_input"] as? [String: Any])?["todos"] as? [[String: Any]]
        XCTAssertEqual(todos?.count, 2)
        XCTAssertEqual(todos?.first?["status"] as? String, "completed")
        XCTAssertEqual(todos?.last?["status"] as? String, "in_progress")

        let mcp = AgentEvents.antigravityTool("call_mcp_tool", ["ServerName": "StitchMCP", "ToolName": "get_screen"])
        XCTAssertEqual(mcp.0, "mcp__StitchMCP__get_screen")
        XCTAssertEqual(AgentEvents.antigravityTool("ask_question", [:]).0, "AskUserQuestion")
        XCTAssertEqual(AgentEvents.antigravityTool("invoke_subagent", ["Role": "Researcher"]).0, "Agent")

        XCTAssertEqual(n(["hookEventName": "Stop", "terminationReason": "NO_TOOL_CALL"])["hook_event_name"] as? String, "Stop")
        let cancel = n(["hookEventName": "Stop", "terminationReason": "USER_CANCELED"])
        XCTAssertEqual(cancel["hook_event_name"] as? String, "Notification")
        XCTAssertEqual(cancel["notification_type"] as? String, "idle_prompt")

        // Fallback to workspacePaths when cwd is absent.
        let noCwd = AgentEvents.normalize(["conversationId": "ag-2", "workspacePaths": ["/w/ws"], "hookEventName": "SessionStart"], agent: "antigravity")
        XCTAssertEqual(noCwd["cwd"] as? String, "/w/ws")
    }

    @MainActor
    func testStoreHandlesAntigravityTurnAndSteps() {
        let store = SessionStore()
        let ev1 = AgentEvents.normalize(["conversationId": "ag-9", "cwd": "/w/proj", "hookEventName": "PreInvocation",
                                         "invocationNum": 0, "lastUserInput": "Build feature"], agent: "antigravity")
        store.handle(event: ev1, termApp: "com.google.antigravity")
        XCTAssertEqual(store.sessions["ag-9"]?.agent, "antigravity")
        XCTAssertEqual(store.sessions["ag-9"]?.prompt, "Build feature")
        XCTAssertEqual(store.sessions["ag-9"]?.termBundle, "com.google.antigravity")

        let ev2 = AgentEvents.normalize(["conversationId": "ag-9", "cwd": "/w/proj", "hookEventName": "PostToolUse",
                                         "toolCall": ["name": "update_steps", "args": ["steps": [
                                             ["title": "Step 1", "status": "done"],
                                             ["title": "Step 2", "status": "in_progress"],
                                         ]]]], agent: "antigravity")
        store.handle(event: ev2, termApp: "com.google.antigravity")
        XCTAssertEqual(store.sessions["ag-9"]?.todos.count, 2)
        XCTAssertEqual(store.sessions["ag-9"]?.doneTodos, 1)

        let ev3 = AgentEvents.normalize(["conversationId": "ag-9", "cwd": "/w/proj", "hookEventName": "PostToolUse",
                                         "toolCall": ["name": "edit_file", "args": ["Path": "/w/proj/App.swift"]]], agent: "antigravity")
        store.handle(event: ev3, termApp: "com.google.antigravity")
        XCTAssertEqual(store.sessions["ag-9"]?.recent.first?.text, "Düzenliyor · App.swift")
    }

    @MainActor
    func testAntigravityPreToolUseDetectsPermissionsQuestionsAndAvoidsDoubleCount() {
        let store = SessionStore()
        store.soundsOn = false
        let base: [String: Any] = ["conversationId": "ag-perm", "workspacePaths": ["/w/app"], "cwd": "/w/app"]
        func send(_ extra: [String: Any]) {
            let ev = AgentEvents.normalize(base.merging(extra) { $1 }, agent: "antigravity")
            store.handle(event: ev, termApp: "com.google.antigravity")
        }

        // 1) Normal sandboxed command -> working, not permission.
        send(["hookEventName": "PreInvocation", "invocationNum": 0, "lastUserInput": "Run checks"])
        send(["hookEventName": "PreToolUse", "toolCall": ["name": "run_command", "args": ["CommandLine": "ls", "BypassSandbox": false]]])
        XCTAssertEqual(store.sessions["ag-perm"]?.activity, .running)
        XCTAssertEqual(store.sessions["ag-perm"]?.toolCount, 1)
        // PostToolUse after PreToolUse does not double-count.
        send(["hookEventName": "PostToolUse", "toolCall": ["name": "run_command", "args": ["CommandLine": "ls"]]])
        XCTAssertEqual(store.sessions["ag-perm"]?.toolCount, 1)

        // 2) BypassSandbox: true -> immediately flags needsPermission + attentionPulse.
        let pulseBefore = store.attentionPulse
        send(["hookEventName": "PreToolUse", "toolCall": ["name": "run_command", "args": ["CommandLine": "git push", "BypassSandbox": true, "toolSummary": "Push branch"]]])
        XCTAssertEqual(store.sessions["ag-perm"]?.activity, .needsPermission)
        XCTAssertTrue(store.sessions["ag-perm"]?.statusText.contains("Antigravity içinde onay bekliyor") ?? false)
        XCTAssertTrue(store.sessions["ag-perm"]?.statusText.contains("Push branch") ?? false)
        XCTAssertEqual(store.attentionPulse, pulseBefore + 1)

        // 3) SafeToAutoRun: false (Antigravity IDE) -> also flags needsPermission.
        send(["hookEventName": "PostToolUse", "toolCall": ["name": "run_command", "args": ["CommandLine": "git push"]]])
        send(["hookEventName": "PreToolUse", "toolCall": ["name": "run_command", "args": ["CommandLine": "rm -rf build", "SafeToAutoRun": false]]])
        XCTAssertEqual(store.sessions["ag-perm"]?.activity, .needsPermission)

        // 4) Write outside workspace -> flags needsPermission; write inside workspace or /tmp does not.
        XCTAssertTrue(AgentEvents.antigravityNeedsPermission(rawName: "write_file", args: [:], filePath: "/Users/other/secret.txt", workspaces: ["/w/app"]))
        XCTAssertFalse(AgentEvents.antigravityNeedsPermission(rawName: "write_file", args: [:], filePath: "/w/app/src/a.swift", workspaces: ["/w/app"]))
        XCTAssertFalse(AgentEvents.antigravityNeedsPermission(rawName: "write_file", args: [:], filePath: "/tmp/scratch.txt", workspaces: ["/w/app"]))

        // 5) ask_question -> waitingInput.
        send(["hookEventName": "PostToolUse", "toolCall": ["name": "run_command", "args": [:]]])
        send(["hookEventName": "PreToolUse", "toolCall": ["name": "ask_question", "args": [:]]])
        XCTAssertEqual(store.sessions["ag-perm"]?.activity, .waitingInput)
    }

    @MainActor
    func testGeminiPermissionNotificationDetailsAndCodexDeferredPermission() {
        let store = SessionStore()
        store.soundsOn = false
        let notif = AgentEvents.normalize([
            "session_id": "g-perm", "cwd": "/w/app", "hook_event_name": "Notification",
            "notification_type": "tool_permission", "details": ["tool_name": "run_shell_command"],
        ], agent: "gemini")
        XCTAssertEqual(notif["notification_type"] as? String, "permission_prompt")
        XCTAssertEqual(notif["tool_name"] as? String, "Bash")
        store.handle(event: notif, termApp: "Apple_Terminal")
        XCTAssertEqual(store.sessions["g-perm"]?.activity, .needsPermission)
        XCTAssertTrue(store.sessions["g-perm"]?.statusText.contains("Bash") ?? false)

        // Codex deferred permission (e.g. VS Code frontmost) still updates notch status instead of staying silent.
        store.frontmostBundle = { "com.microsoft.VSCode" }
        var replyData: Data?
        let codexPerm = AgentEvents.normalize([
            "session_id": "cx-1", "cwd": "/w/app", "hook_event_name": "PermissionRequest",
            "tool_name": "Bash", "tool_input": ["command": "npm test"],
        ], agent: "codex")
        store.handlePermission(json: codexPerm, termApp: "vscode", reply: HookServer.Reply { replyData = $0 })
        XCTAssertEqual(replyData, Data())
        XCTAssertEqual(store.sessions["cx-1"]?.activity, .needsPermission)
        XCTAssertTrue(store.sessions["cx-1"]?.statusText.contains("VS Code") ?? false)
        XCTAssertTrue(store.sessions["cx-1"]?.statusText.contains("Bash") ?? false)
    }
}

final class AgentInstallerTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("emberbit-agents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        unsetenv("EMBERBIT_CODEX_HOOKS_PATH")
        unsetenv("EMBERBIT_GEMINI_SETTINGS_PATH")
        unsetenv("EMBERBIT_ANTIGRAVITY_HOOKS_PATH")
    }

    private func object(_ url: URL) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
    }

    func testGeminiInstallPreservesUserEntriesAndOrder() throws {
        let file = dir.appendingPathComponent("settings.json")
        setenv("EMBERBIT_GEMINI_SETTINGS_PATH", file.path, 1)
        let original = """
        {
          "theme": "Dracula",
          "hooks": {
            "BeforeTool": [
              { "matcher": "write_file|replace", "hooks": [ { "name": "security-check", "type": "command", "command": "./sec.sh", "timeout": 5000 } ] }
            ]
          },
          "zzz": 1.50
        }
        """
        try original.write(to: file, atomically: true, encoding: .utf8)
        let inst = AgentHookInstaller.gemini
        XCTAssertFalse(inst.isInstalled())
        try inst.install()
        try inst.install() // idempotent
        XCTAssertTrue(inst.isInstalled())
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("X-Emberbit-Agent: gemini"))
        XCTAssertTrue(text.contains("1.50"))
        XCTAssertLessThan(text.range(of: "theme")!.lowerBound, text.range(of: "zzz")!.lowerBound)
        XCTAssertFalse(text.contains("/emberbit/permission"), "Gemini is display only")

        let hooks = try object(file)["hooks"] as? [String: Any]
        let before = hooks?["BeforeTool"] as? [[String: Any]]
        XCTAssertEqual(before?.count, 2)
        XCTAssertEqual(before?.first?["matcher"] as? String, "write_file|replace")
        let ours = (before?.last?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(ours?["timeout"] as? Int, 5000)
        XCTAssertEqual(ours?["name"] as? String, "emberbit")
        XCTAssertNotNil(hooks?["AfterAgent"])

        // Backup is the untouched original even after two writes.
        XCTAssertEqual(try String(contentsOf: inst.backupURL, encoding: .utf8), original)

        try inst.uninstall()
        XCTAssertFalse(inst.isInstalled())
        let after = try object(file)
        XCTAssertEqual(((after["hooks"] as? [String: Any])?["BeforeTool"] as? [[String: Any]])?.count, 1)
        XCTAssertNil((after["hooks"] as? [String: Any])?["AfterAgent"])
        XCTAssertEqual(after["theme"] as? String, "Dracula")
    }

    func testCodexInstallCreatesFileWithPermissionHook() throws {
        let file = dir.appendingPathComponent("codex/hooks.json")
        setenv("EMBERBIT_CODEX_HOOKS_PATH", file.path, 1)
        let inst = AgentHookInstaller.codex
        XCTAssertFalse(inst.cliDetected)
        try inst.install()
        XCTAssertTrue(inst.cliDetected)
        XCTAssertFalse(FileManager.default.fileExists(atPath: inst.backupURL.path), "nothing to back up")
        let hooks = try object(file)["hooks"] as? [String: Any]
        let perm = (hooks?["PermissionRequest"] as? [[String: Any]])?.first
        XCTAssertEqual(perm?["matcher"] as? String, "*")
        let cmd = (perm?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(cmd?["timeout"] as? Int, 600)
        XCTAssertTrue((cmd?["command"] as? String ?? "").contains("/emberbit/permission"))
        XCTAssertTrue((cmd?["command"] as? String ?? "").contains("X-Emberbit-Agent: codex"))
        let end = ((hooks?["SessionEnd"] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(end?["timeout"] as? Int, 3)
        XCTAssertNil((hooks?["Stop"] as? [[String: Any]])?.first?["matcher"])

        try inst.uninstall()
        XCTAssertNil(try object(file)["hooks"])
    }

    func testUninstallWithoutFileIsNoop() throws {
        setenv("EMBERBIT_CODEX_HOOKS_PATH", dir.appendingPathComponent("none/hooks.json").path, 1)
        XCTAssertNoThrow(try AgentHookInstaller.codex.uninstall())
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("none").path))
    }

    func testAntigravityInstallUsesNamedHookAndPreservesOthers() throws {
        let file = dir.appendingPathComponent("config/hooks.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        setenv("EMBERBIT_ANTIGRAVITY_HOOKS_PATH", file.path, 1)
        let original = """
        {
          "lint-checker": {
            "PostToolUse": [
              { "matcher": "edit_file", "hooks": [ { "type": "command", "command": "./lint.sh" } ] }
            ]
          }
        }
        """
        try original.write(to: file, atomically: true, encoding: .utf8)
        let inst = AgentHookInstaller.antigravity
        XCTAssertTrue(inst.cliDetected)
        XCTAssertFalse(inst.isInstalled())
        try inst.install()
        try inst.install() // idempotent
        XCTAssertTrue(inst.isInstalled())

        let root = try object(file)
        XCTAssertNotNil(root["lint-checker"])
        let eb = try XCTUnwrap(root["emberbit"] as? [String: Any])
        // Flat lifecycle events
        let preInv = try XCTUnwrap((eb["PreInvocation"] as? [[String: Any]])?.first)
        XCTAssertEqual(preInv["type"] as? String, "command")
        let cmd = preInv["command"] as? String ?? ""
        XCTAssertTrue(cmd.contains("X-Emberbit-Agent: antigravity"))
        XCTAssertTrue(cmd.contains("com.google.antigravity"))
        XCTAssertTrue(cmd.contains("X-Emberbit-TTY"))
        XCTAssertTrue(cmd.contains("printf '{}'"))
        XCTAssertNil(preInv["matcher"])
        // Grouped tool events (observer-only: PreToolUse omitted because Antigravity requires an explicit decision)
        XCTAssertNil(eb["PreToolUse"])
        let postTool = try XCTUnwrap((eb["PostToolUse"] as? [[String: Any]])?.first)
        XCTAssertEqual(postTool["matcher"] as? String, "*")
        XCTAssertEqual((postTool["hooks"] as? [[String: Any]])?.first?["type"] as? String, "command")
        XCTAssertFalse(inst.isOutdated())
        XCTAssertEqual(try String(contentsOf: inst.backupURL, encoding: .utf8), original)

        try inst.uninstall()
        XCTAssertFalse(inst.isInstalled())
        let after = try object(file)
        XCTAssertNotNil(after["lint-checker"])
        XCTAssertNil(after["emberbit"])

        // Older Antigravity install missing X-Emberbit-TTY or carrying PreToolUse is flagged outdated for auto-upgrade.
        let oldJSON = #"{"emberbit":{"PostToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"curl http://127.0.0.1:47811/emberbit/event"}]}]}}"#
        try oldJSON.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(inst.isInstalled())
        XCTAssertTrue(inst.isOutdated())

        let badPreJSON = #"{"emberbit":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"curl -H X-Emberbit-TTY http://127.0.0.1:47811/emberbit/event"}]}]}}"#
        try badPreJSON.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(inst.isOutdated())
    }
}

final class UpdaterConfigTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testDisabledUnlessFeedAndKey() {
        XCTAssertFalse(AppUpdater.isConfigured(info: nil))
        XCTAssertFalse(AppUpdater.isConfigured(info: ["SUFeedURL": "", "SUPublicEDKey": ""]))
        XCTAssertFalse(AppUpdater.isConfigured(info: ["SUFeedURL": "https://x.dev/appcast.xml", "SUPublicEDKey": " "]))
        XCTAssertFalse(AppUpdater.isConfigured(info: ["SUFeedURL": "not a url", "SUPublicEDKey": "abc"]))
        XCTAssertTrue(AppUpdater.isConfigured(info: ["SUFeedURL": "https://x.dev/appcast.xml", "SUPublicEDKey": "abc="]))
    }

    func testShippedInfoPlistHasSparkleKeys() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        let feed = try XCTUnwrap(info?["SUFeedURL"] as? String)
        XCTAssertTrue(feed.hasPrefix("https://"), "SUFeedURL should use HTTPS")
        XCTAssertTrue(info?["SUPublicEDKey"] is String, "SUPublicEDKey key must exist in Info.plist")
    }
}
