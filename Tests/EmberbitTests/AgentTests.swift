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

    func testShippedInfoPlistKeepsUpdatesOff() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        XCTAssertNotNil(info?["SUFeedURL"])
        XCTAssertNotNil(info?["SUPublicEDKey"])
        XCTAssertFalse(AppUpdater.isConfigured(info: info))
    }
}
