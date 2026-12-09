import XCTest
@testable import Emberbit

// MARK: - OrderedJSON

final class OrderedJSONTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testRoundTripKeepsKeyOrderAndNumberText() throws {
        let src = #"{"zeta": 1.50, "alpha": [1, {"b": 2, "a": 3}], "flag": true, "none": null}"#
        let v = try OJSON.parse(Data(src.utf8))
        guard case .object(let kv) = v else { return XCTFail("not an object") }
        XCTAssertEqual(kv.map(\.0), ["zeta", "alpha", "flag", "none"])
        XCTAssertEqual(v["zeta"], .number("1.50"))
        let again = try OJSON.parse(Data(v.serialized().utf8))
        XCTAssertEqual(again, v)
    }

    func testUnicodeEscapesAndSurrogatePairs() throws {
        let v = try OJSON.parse(Data(#"{"s": "😀 ç \"q\" \\ \n"}"#.utf8))
        XCTAssertEqual(v["s"]?.stringValue, "😀 ç \"q\" \\ \n")
        XCTAssertTrue(v.serialized().contains("😀 ç"))
        XCTAssertTrue(v.serialized().contains(#"\"q\""#))
    }

    func testInvalidJSONThrows() {
        XCTAssertThrowsError(try OJSON.parse(Data(#"{"a": }"#.utf8)))
        XCTAssertThrowsError(try OJSON.parse(Data(#"{"a": 1} trailing"#.utf8)))
        XCTAssertThrowsError(try OJSON.parse(Data(#"["unterminated"#.utf8)))
    }

    func testSettingReplacesInPlaceAppendsAndRemoves() throws {
        let v = try OJSON.parse(Data(#"{"a": 1, "b": 2, "c": 3}"#.utf8))
        let replaced = v.setting("b", .string("x"))
        guard case .object(let kv) = replaced else { return XCTFail() }
        XCTAssertEqual(kv.map(\.0), ["a", "b", "c"])
        XCTAssertEqual(replaced["b"]?.stringValue, "x")
        guard case .object(let kv2) = v.setting("d", .null) else { return XCTFail() }
        XCTAssertEqual(kv2.map(\.0), ["a", "b", "c", "d"])
        guard case .object(let kv3) = v.setting("a", nil) else { return XCTFail() }
        XCTAssertEqual(kv3.map(\.0), ["b", "c"])
    }
}

// MARK: - HookInstaller

final class HookInstallerTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    var path: URL!

    override func setUp() {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("emberbit-settings-\(UUID().uuidString).json")
        setenv("EMBERBIT_SETTINGS_PATH", path.path, 1)
    }

    override func tearDown() {
        unsetenv("EMBERBIT_SETTINGS_PATH")
        try? FileManager.default.removeItem(at: path)
        try? FileManager.default.removeItem(at: path.deletingLastPathComponent().appendingPathComponent("settings.json.emberbit.bak"))
    }

    private func load() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [String: Any]
    }

    private func ourCommandCount(_ settings: [String: Any]) -> Int {
        let hooks = settings["hooks"] as? [String: Any] ?? [:]
        return hooks.values.reduce(0) { acc, groups in
            acc + (groups as? [[String: Any]] ?? []).reduce(0) { a, g in
                a + (g["hooks"] as? [[String: Any]] ?? []).filter { ($0["command"] as? String)?.contains("/emberbit/") == true }.count
            }
        }
    }

    func testInstallOnMissingFileAddsAllHooks() throws {
        try HookInstaller.install()
        let s = try load()
        let hooks = try XCTUnwrap(s["hooks"] as? [String: Any])
        for e in HookInstaller.eventHooks + ["PermissionRequest"] { XCTAssertNotNil(hooks[e], e) }
        // PreToolUse: event hook (*) + blocking AskUserQuestion hook
        let pre = try XCTUnwrap(hooks["PreToolUse"] as? [[String: Any]])
        XCTAssertEqual(Set(pre.compactMap { $0["matcher"] as? String }), ["*", "AskUserQuestion"])
        XCTAssertTrue(HookInstaller.isInstalled())
        XCTAssertFalse(HookInstaller.isOutdated())
        XCTAssertEqual(ourCommandCount(s), HookInstaller.eventHooks.count + 2)
    }

    func testInstallIsIdempotent() throws {
        try HookInstaller.install()
        try HookInstaller.install()
        XCTAssertEqual(ourCommandCount(try load()), HookInstaller.eventHooks.count + 2)
    }

    func testKeepsUserHooksAndKeyOrder() throws {
        let original = """
        {
          "zeta": 1.50,
          "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "echo mine"}]}]},
          "alpha": true
        }
        """
        try Data(original.utf8).write(to: path)
        try HookInstaller.install()
        let text = try String(contentsOf: path, encoding: .utf8)
        XCTAssertTrue(text.contains("echo mine"))
        XCTAssertTrue(text.contains("1.50"))
        let zeta = try XCTUnwrap(text.range(of: "\"zeta\"")), hooks = try XCTUnwrap(text.range(of: "\"hooks\"")), alpha = try XCTUnwrap(text.range(of: "\"alpha\""))
        XCTAssertTrue(zeta.lowerBound < hooks.lowerBound && hooks.lowerBound < alpha.lowerBound)

        try HookInstaller.uninstall()
        let after = try String(contentsOf: path, encoding: .utf8)
        XCTAssertTrue(after.contains("echo mine"))
        XCTAssertFalse(after.contains("/emberbit/"))
        XCTAssertFalse(HookInstaller.isInstalled())
    }

    func testUninstallDropsEmptyHooksKey() throws {
        try Data(#"{"model": "x"}"#.utf8).write(to: path)
        try HookInstaller.install()
        try HookInstaller.uninstall()
        let s = try load()
        XCTAssertNil(s["hooks"])
        XCTAssertEqual(s["model"] as? String, "x")
    }

    func testOutdatedDetection() throws {
        try Data(#"{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "curl http://127.0.0.1:47811/emberbit/event"}]}]}}"#.utf8).write(to: path)
        XCTAssertTrue(HookInstaller.isOutdated())
        try HookInstaller.install()
        XCTAssertFalse(HookInstaller.isOutdated())
    }

    func testBackupIsWritten() throws {
        try Data(#"{"model": "x"}"#.utf8).write(to: path)
        try HookInstaller.install()
        let bak = path.deletingLastPathComponent().appendingPathComponent("settings.json.emberbit.bak")
        XCTAssertEqual(try String(contentsOf: bak, encoding: .utf8), #"{"model": "x"}"#)
    }

    func testRejectsNonObjectSettings() throws {
        try Data("[1,2]".utf8).write(to: path)
        XCTAssertThrowsError(try HookInstaller.install())
    }
}

// MARK: - Diff

final class DiffBuilderTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testDeletionsComeBeforeAdditions() {
        let d = DiffBuilder.diff(old: "a\nb\nc", new: "a\nB\nc")
        XCTAssertEqual(d.map(\.kind), [.ctx, .del, .add, .ctx])
        XCTAssertEqual(d.map(\.text), ["a", "b", "B", "c"])
    }

    func testDistantContextIsCollapsedIntoGap() {
        let old = (1...10).map { "l\($0)" }.joined(separator: "\n")
        var lines = (1...10).map { "l\($0)" }
        lines[0] = "X"; lines[9] = "Y"
        let d = DiffBuilder.diff(old: old, new: lines.joined(separator: "\n"))
        XCTAssertTrue(d.contains { $0.kind == .gap })
        XCTAssertFalse(d.contains { $0.text == "l5" })
        XCTAssertEqual(d.filter { $0.kind == .add }.map(\.text), ["X", "Y"])
    }

    func testWriteIsAllAdditionsAndIdsAreUnique() {
        let d = DiffBuilder.forTool("Write", input: ["content": "x\ny\nz"])
        XCTAssertEqual(d.map(\.kind), [.add, .add, .add])
        XCTAssertEqual(Set(d.map(\.id)).count, d.count)
    }

    func testMultiEditSeparatesEditsWithGap() {
        let d = DiffBuilder.forTool("MultiEdit", input: ["edits": [
            ["old_string": "a", "new_string": "b"], ["old_string": "c", "new_string": "d"],
        ]])
        XCTAssertEqual(d.map(\.kind), [.del, .add, .gap, .del, .add])
        XCTAssertEqual(Set(d.map(\.id)).count, d.count)
    }

    func testUnknownToolHasNoDiff() {
        XCTAssertTrue(DiffBuilder.forTool("Bash", input: ["command": "ls"]).isEmpty)
    }
}

// MARK: - Small helpers

final class HelperTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testToolDescriber() {
        XCTAssertEqual(ToolDescriber.describe(tool: "Edit", input: ["file_path": "/a/b/c.swift"]).text, "Düzenliyor · c.swift")
        XCTAssertEqual(ToolDescriber.describe(tool: "Edit", input: [:]).activity, .editing)
        XCTAssertEqual(ToolDescriber.describe(tool: "Bash", input: ["command": "npm test\nmore", "description": "Testler"]).text, "Testler")
        XCTAssertEqual(ToolDescriber.describe(tool: "Bash", input: ["command": "npm test\nmore"]).text, "npm test")
        XCTAssertEqual(ToolDescriber.describe(tool: "mcp__github__search", input: [:]).text, "github · search")
        XCTAssertEqual(ToolDescriber.describe(tool: "WebFetch", input: ["url": "https://example.com/x"]).text, "Web · example.com")
        XCTAssertEqual(ToolDescriber.describe(tool: "Grep", input: ["pattern": "foo"]).activity, .searching)
    }

    func testPermissionDetail() {
        XCTAssertEqual(ToolDescriber.permissionDetail(tool: "Bash", input: ["command": "ls -la"]), "ls -la")
        XCTAssertEqual(ToolDescriber.permissionDetail(tool: "AskUserQuestion", input: ["questions": [["question": "Q?"]]]), "Q?")
    }

    func testTerminalHelpers() {
        XCTAssertEqual(TerminalBridge.normalize(tty: "ttys003"), "/dev/ttys003")
        XCTAssertEqual(TerminalBridge.normalize(tty: " /dev/ttys004\n"), "/dev/ttys004")
        XCTAssertNil(TerminalBridge.normalize(tty: "??"))
        XCTAssertNil(TerminalBridge.normalize(tty: ""))
        XCTAssertNil(TerminalBridge.normalize(tty: nil))
        XCTAssertEqual(TerminalFocus.bundleId(for: "Apple_Terminal"), "com.apple.Terminal")
        XCTAssertEqual(TerminalFocus.bundleId(for: "com.googlecode.iterm2"), "com.googlecode.iterm2")
        XCTAssertNil(TerminalFocus.bundleId(for: "xterm"))
        XCTAssertTrue(TerminalBridge.supports(bundle: "com.apple.Terminal"))
        XCTAssertFalse(TerminalBridge.supports(bundle: "com.microsoft.VSCode"))
    }

    func testLooksRunning() {
        XCTAssertTrue(TerminalBridge.looksRunning("output\n✻ Musing… (3s · esc to interrupt)\n❯ "))
        XCTAssertFalse(TerminalBridge.looksRunning("output\n❯ Write an essay\n⏵⏵ auto mode on"))
        // only the bottom of the screen counts
        let old = "esc to interrupt\n" + String(repeating: "line\n", count: 40) + "❯ "
        XCTAssertFalse(TerminalBridge.looksRunning(old))
    }

    func testCleanSummary() {
        XCTAssertEqual(SessionStore.cleanSummary("**Bitti**\n\n`kod`  ve # başlık"), "Bitti kod ve başlık")
        let long = String(repeating: "a", count: 400)
        XCTAssertEqual(SessionStore.cleanSummary(long).count, 321)
        XCTAssertTrue(SessionStore.cleanSummary(long).hasSuffix("…"))
    }

    func testAskQuestionParse() {
        let qs = AskQuestion.parse(["questions": [
            ["question": "Renk?", "header": "Renk", "multiSelect": true,
             "options": [["label": "Kırmızı", "description": "d"], ["label": "Mavi"]]],
            ["header": "eksik soru"],
        ]])
        XCTAssertEqual(qs.count, 1)
        XCTAssertEqual(qs[0].options.map(\.label), ["Kırmızı", "Mavi"])
        XCTAssertTrue(qs[0].multiSelect)
    }

    func testSpinnerVerbFitting() {
        let all = ClaudeSpinnerText.verbsEN
        let unlimited = ClaudeSpinnerText.fitting(all, fontSize: 11.5, maxWidth: .infinity)
        XCTAssertTrue(unlimited.allSatisfy { $0.count <= 13 })
        let narrow = ClaudeSpinnerText.fitting(all, fontSize: 11.5, maxWidth: 70)
        XCTAssertFalse(narrow.isEmpty)
        XCTAssertLessThan(narrow.count, unlimited.count)
        XCTAssertTrue(narrow.allSatisfy { TextMetrics.width($0 + "…", size: 11.5) + 16.5 <= 70 })
        XCTAssertTrue(ClaudeSpinnerText.fitting(all, fontSize: 11.5, maxWidth: 30).isEmpty)
    }
}

// MARK: - Transcript scanning

final class TranscriptTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private func write(_ lines: [String]) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url.path
    }

    func testDetectsInterruptAndContext() throws {
        let p = try write([
            #"{"type":"assistant","message":{"model":"claude-opus-5-5","usage":{"input_tokens":2,"cache_creation_input_tokens":100,"cache_read_input_tokens":50000,"output_tokens":9}}}"#,
            #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#,
            #"{"type":"last-prompt","lastPrompt":"x"}"#,
        ])
        let r = SessionStore.scanTranscript(p)
        XCTAssertTrue(r.interrupted)
        XCTAssertEqual(r.contextTokens, 50102)
        XCTAssertEqual(r.model, "claude-opus-5-5")
    }

    func testNotInterruptedWhenAssistantIsLast() throws {
        let p = try write([
            #"{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}}"#,
            #"{"type":"assistant","message":{"usage":{"input_tokens":10}}}"#,
        ])
        let r = SessionStore.scanTranscript(p)
        XCTAssertFalse(r.interrupted)
        XCTAssertEqual(r.contextTokens, 10)
    }

    func testMissingFile() {
        let r = SessionStore.scanTranscript("/nonexistent/x.jsonl")
        XCTAssertFalse(r.interrupted)
        XCTAssertNil(r.contextTokens)
    }
}
