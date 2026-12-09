import XCTest
@testable import Emberbit

final class TranscriptReaderTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("tr-\(UUID().uuidString).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: Data())
    }

    override func tearDown() { try? FileManager.default.removeItem(at: url) }

    private func append(_ s: String) throws {
        let fh = try FileHandle(forWritingTo: url)
        try fh.seekToEnd()
        try fh.write(contentsOf: Data(s.utf8))
        try fh.close()
    }

    private func assistant(id: String, text: String? = nil, input: Int = 10, output: Int = 5, cw: Int = 0, cr: Int = 0,
                           model: String = "claude-sonnet-4-6", ts: String = "2030-01-02T10:00:00.000Z") -> String {
        let content = text.map { #"[{"type":"text","text":"\#($0)"}]"# } ?? #"[{"type":"tool_use","id":"t","name":"Read","input":{}}]"#
        return #"{"type":"assistant","timestamp":"\#(ts)","requestId":"req_\#(id)","message":{"id":"\#(id)","model":"\#(model)","role":"assistant","content":\#(content),"usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":\#(cw),"cache_read_input_tokens":\#(cr)}}}"# + "\n"
    }

    private func user(_ text: String, uuid: String = UUID().uuidString) -> String {
        #"{"type":"user","uuid":"\#(uuid)","message":{"role":"user","content":"\#(text)"}}"# + "\n"
    }

    func testIncrementalReadsOnlyNewLines() throws {
        let since = Date(timeIntervalSince1970: 0)
        let r = TranscriptReader(path: url.path, countUsageSince: since)
        try append(user("merhaba") + assistant(id: "m1", text: "Selam!"))
        var res = r.read()
        XCTAssertEqual(res.turns.map(\.text), ["merhaba", "Selam!"])
        XCTAssertEqual(res.newUsage.count, 1)
        XCTAssertEqual(res.contextTokens, 10)
        XCTAssertEqual(res.model, "claude-sonnet-4-6")
        let off = r.offset

        res = r.read()
        XCTAssertEqual(r.offset, off, "nothing new")
        XCTAssertTrue(res.newUsage.isEmpty)
        XCTAssertEqual(res.turns.count, 2, "state is kept")

        try append(user("devam") + assistant(id: "m2", text: "Tamam", input: 20, cr: 100))
        res = r.read()
        XCTAssertEqual(res.newUsage.map(\.messageId), ["m2"])
        XCTAssertEqual(res.contextTokens, 120)
        XCTAssertEqual(res.turns.last?.text, "Tamam")
    }

    func testPartialLastLineIsHeldBack() throws {
        let r = TranscriptReader(path: url.path, countUsageSince: .distantPast)
        let line = assistant(id: "m1", text: "Bitti")
        let cut = line.index(line.startIndex, offsetBy: 40)
        try append(String(line[..<cut]))
        var res = r.read()
        XCTAssertTrue(res.turns.isEmpty)
        XCTAssertTrue(res.newUsage.isEmpty)
        try append(String(line[cut...]))
        res = r.read()
        XCTAssertEqual(res.turns.map(\.text), ["Bitti"])
        XCTAssertEqual(res.newUsage.count, 1)
    }

    func testTruncationResets() throws {
        let r = TranscriptReader(path: url.path, countUsageSince: .distantPast)
        try append(user("eski uzun bir mesaj burada") + assistant(id: "m1", text: "eski yanıt"))
        _ = r.read()
        try Data(user("yeni").utf8).write(to: url) // smaller than offset
        let res = r.read()
        XCTAssertEqual(res.turns.map(\.text), ["yeni"])
        XCTAssertNil(res.contextTokens)
    }

    func testInterruptFlagFollowsLastEntry() throws {
        let r = TranscriptReader(path: url.path)
        try append(assistant(id: "m1", text: "x") + #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}"# + "\n")
        var res = r.read()
        XCTAssertTrue(res.interrupted)
        XCTAssertEqual(res.turns.map(\.text), ["x"], "interrupt marker is not a prompt")
        try append(assistant(id: "m2", text: "y"))
        res = r.read()
        XCTAssertFalse(res.interrupted)
    }

    func testUsageDedupeAcrossContentBlocks() throws {
        let r = TranscriptReader(path: url.path, countUsageSince: .distantPast)
        // Same message id written once per content block (text + tool_use) with repeated usage.
        try append(assistant(id: "m1", text: "Bakıyorum", input: 3, output: 50, cw: 1000, cr: 2000)
                   + assistant(id: "m1", input: 3, output: 50, cw: 1000, cr: 2000)
                   + assistant(id: "m2", input: 1, output: 7))
        let res = r.read()
        XCTAssertEqual(res.newUsage.map(\.messageId), ["m1", "m2"])
        XCTAssertEqual(res.newUsage[0].cacheWrite, 1000)
        // Re-read after more lines of an old id: still not counted again.
        try append(assistant(id: "m1", input: 3, output: 50))
        XCTAssertTrue(r.read().newUsage.isEmpty)
    }

    func testUsageBeforeSinceIsNotCounted() throws {
        let since = TranscriptReader.parseDate("2030-01-02T12:00:00Z")!
        let r = TranscriptReader(path: url.path, countUsageSince: since)
        try append(assistant(id: "old", ts: "2030-01-02T11:59:00.000Z") + assistant(id: "new", ts: "2030-01-02T12:00:01.000Z"))
        XCTAssertEqual(r.read().newUsage.map(\.messageId), ["new"])
    }

    func testFirstReadWithoutSinceIsBaseline() throws {
        let r = TranscriptReader(path: url.path)
        try append(assistant(id: "a"))
        XCTAssertTrue(r.read().newUsage.isEmpty, "existing history is not counted")
        try append(assistant(id: "b"))
        XCTAssertEqual(r.read().newUsage.map(\.messageId), ["b"])
    }

    func testLargeFileFirstReadUsesTail() throws {
        let r = TranscriptReader(path: url.path, initialTailBytes: 300)
        var s = ""
        for i in 0..<20 { s += user("mesaj \(i)") }
        try append(s)
        let res = r.read()
        XCTAssertEqual(res.turns.last?.text, "mesaj 19")
        XCTAssertFalse(res.turns.contains { !$0.text.hasPrefix("mesaj ") }, "no half-parsed first line")
    }

    func testTurnExtractionFilters() throws {
        let r = TranscriptReader(path: url.path, maxTurns: 10)
        let lines = [
            #"{"type":"user","isMeta":true,"message":{"role":"user","content":"<command-name>/clear</command-name>"}}"#,
            #"{"type":"user","message":{"role":"user","content":"<command-name>/model</command-name>\n<command-args></command-args>"}}"#,
            #"{"type":"user","message":{"role":"user","content":"<local-command-stdout>ok</local-command-stdout>"}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"file"}]}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"<system-reminder>x</system-reminder>"},{"type":"text","text":"Gerçek soru"}]}}"#,
            #"{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"thinking","thinking":"hmm"}]}}"#,
            #"{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"text","text":"Birinci"}]}}"#,
            #"{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"tool_use","id":"t","name":"Bash","input":{}}]}}"#,
            #"{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"text","text":"**İkinci**"}]}}"#,
            #"{"type":"summary","summary":"x"}"#,
        ]
        try append(lines.joined(separator: "\n") + "\n")
        let res = r.read()
        XCTAssertEqual(res.turns.map(\.role), [.user, .assistant])
        XCTAssertEqual(res.turns[0].text, "Gerçek soru")
        XCTAssertEqual(res.turns[1].text, "Birinci\n\n**İkinci**", "text blocks of one message merge")
    }

    func testMaxTurnsKeepsLatest() throws {
        let r = TranscriptReader(path: url.path, maxTurns: 6)
        var s = ""
        for i in 0..<5 { s += user("s\(i)") + assistant(id: "m\(i)", text: "c\(i)") }
        try append(s)
        XCTAssertEqual(r.read().turns.map(\.text), ["s2", "c2", "s3", "c3", "s4", "c4"])
    }

    func testMarkdownRendering() {
        let a = RecentChatCard.markdown("**kalın** ve `kod`\nikinci satır")
        XCTAssertEqual(String(a.characters), "kalın ve kod\nikinci satır")
    }
}

final class TokenPricingTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testFamilies() {
        XCTAssertEqual(TokenPricing.price(for: "claude-opus-5-5"), .init(input: 4, output: 20))
        XCTAssertEqual(TokenPricing.price(for: "claude-opus-4-6"), .init(input: 5, output: 25))
        XCTAssertEqual(TokenPricing.price(for: "claude-opus-4-1-20250805"), .init(input: 15, output: 75))
        XCTAssertEqual(TokenPricing.price(for: "claude-sonnet-4-6[1m]"), .init(input: 3, output: 15))
        XCTAssertEqual(TokenPricing.price(for: "claude-sonnet-5-5"), .init(input: 2, output: 10))
        XCTAssertEqual(TokenPricing.price(for: "claude-haiku-4-5-20251001"), .init(input: 1, output: 5))
        XCTAssertEqual(TokenPricing.price(for: "claude-3-5-haiku-20241022"), .init(input: 0.8, output: 4))
        XCTAssertEqual(TokenPricing.price(for: "something-new"), TokenPricing.fallback)
    }

    func testCostMath() {
        // Sonnet 4.6: 1M in = $3, 1M out = $15, 1M cache write = $3.75, 1M cache read = $0.30
        let c = TokenPricing.cost(model: "claude-sonnet-4-6", input: 1_000_000, output: 1_000_000,
                                  cacheWrite: 1_000_000, cacheRead: 1_000_000)
        XCTAssertEqual(c, 3 + 15 + 3.75 + 0.3, accuracy: 1e-9)
        XCTAssertEqual(TokenPricing.cost(model: "claude-opus-5-5", input: 0, output: 1000, cacheWrite: 0, cacheRead: 0),
                       0.02, accuracy: 1e-12)
    }

    func testFormatting() {
        XCTAssertEqual(TokenPricing.compact(812), "812")
        XCTAssertEqual(TokenPricing.compact(34_500), "34,5K")
        XCTAssertEqual(TokenPricing.compact(1_200_000), "1,2M")
        XCTAssertEqual(TokenPricing.usd(1.234), "$1.23")
    }
}

@MainActor
final class TokenStatsTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private func tmp() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("stats-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    func testOldStatsJSONStillDecodes() throws {
        let old = #"{"2025-01-01":{"tasks":3,"seconds":120.5,"interrupted":1,"approved":2,"denied":0,"questions":1,"tools":{"Edit":4},"projects":{"x":3}}}"#
        let decoded = try JSONDecoder().decode([String: DayStats].self, from: Data(old.utf8))
        let d = try XCTUnwrap(decoded["2025-01-01"])
        XCTAssertEqual(d.tasks, 3)
        XCTAssertEqual(d.tools["Edit"], 4)
        XCTAssertEqual(d.tokensIn, 0)
        XCTAssertEqual(d.costUSD, 0)

        let u = tmp()
        try Data(old.utf8).write(to: u)
        let store = StatsStore(url: u)
        XCTAssertEqual(store.days["2025-01-01"]?.tasks, 3, "store loads old file")
    }

    func testRoundTripKeepsTokenFields() throws {
        var d = DayStats()
        d.tasks = 1; d.tokensIn = 5; d.tokensOut = 6; d.tokensCacheWrite = 7; d.tokensCacheRead = 8; d.costUSD = 0.5
        let back = try JSONDecoder().decode(DayStats.self, from: JSONEncoder().encode(d))
        XCTAssertEqual(back, d)
    }

    func testRecordUsageBucketsByDayWithCost() {
        let store = StatsStore(url: tmp())
        let day = Date(timeIntervalSince1970: 1_900_000_000)
        store.recordUsage(UsageEntry(messageId: "m", model: "claude-sonnet-4-6", date: day,
                                     input: 1_000_000, output: 0, cacheWrite: 0, cacheRead: 0))
        store.recordUsage(UsageEntry(messageId: "n", model: "claude-sonnet-4-6", date: day,
                                     input: 0, output: 1_000_000, cacheWrite: 0, cacheRead: 0))
        let s = store.days[StatsStore.key(day)]
        XCTAssertEqual(s?.tokensIn, 1_000_000)
        XCTAssertEqual(s?.tokensOut, 1_000_000)
        XCTAssertEqual(s?.costUSD ?? 0, 18, accuracy: 1e-9)
        XCTAssertEqual(TokenUsageBox.sum([s!, s!]).tokensTotal, 4_000_000)
    }
}

final class SubagentTrackerTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    private func pre(_ id: String?, _ desc: String, type: String = "general-purpose") -> [String: Any] {
        var j: [String: Any] = ["tool_name": "Task", "tool_input": ["description": desc, "subagent_type": type]]
        if let id { j["tool_use_id"] = id }
        return j
    }

    func testStartEndByToolUseId() {
        var t = SubagentTracker()
        t.apply(event: "PreToolUse", json: pre("a", "Kodu ara"))
        t.apply(event: "PreToolUse", json: pre("b", "Testleri incele", type: "Explore"))
        t.apply(event: "PreToolUse", json: ["tool_name": "Read", "tool_use_id": "r"])
        XCTAssertEqual(t.count, 2)
        XCTAssertEqual(t.active.map(\.label), ["Kodu ara (general-purpose)", "Testleri incele (Explore)"])
        t.apply(event: "PostToolUse", json: ["tool_name": "Agent", "tool_use_id": "b"])
        XCTAssertEqual(t.active.map(\.id), ["a"])
        t.apply(event: "PostToolUse", json: ["tool_name": "Task", "tool_use_id": "zzz"])
        XCTAssertEqual(t.count, 1, "unknown id is ignored")
    }

    func testSubagentStopAndClear() {
        var t = SubagentTracker()
        t.apply(event: "PreToolUse", json: pre("a", "A"))
        t.apply(event: "PreToolUse", json: pre("b", "B", type: "Explore"))
        t.apply(event: "SubagentStop", json: ["agent_type": "Explore"])
        XCTAssertEqual(t.active.map(\.id), ["a"])
        t.apply(event: "PostToolUse", json: ["tool_name": "Task", "tool_use_id": "b"]) // already gone
        XCTAssertEqual(t.count, 1)
        t.apply(event: "PreToolUse", json: pre("c", "C"))
        t.apply(event: "Stop", json: [:])
        XCTAssertEqual(t.count, 0)
    }

    func testStaleTimeout() {
        var t = SubagentTracker()
        let start = Date()
        t.apply(event: "PreToolUse", json: pre("a", "A"), now: start)
        t.apply(event: "PreToolUse", json: pre("b", "B"), now: start.addingTimeInterval(500))
        let later = start.addingTimeInterval(SubagentTracker.staleAfter + 1)
        XCTAssertTrue(t.hasStale(now: later))
        t.pruneStale(now: later)
        XCTAssertEqual(t.active.map(\.id), ["b"])
    }

    @MainActor
    func testStoreExposesActiveSubagents() {
        let store = SessionStore()
        store.soundsOn = false
        store.frontmostBundle = { nil }
        func ev(_ name: String, _ extra: [String: Any] = [:]) {
            var d: [String: Any] = ["session_id": "s", "cwd": "/tmp/p", "hook_event_name": name]
            d.merge(extra) { $1 }
            store.handle(event: d, termApp: nil)
        }
        ev("UserPromptSubmit")
        ev("PreToolUse", pre("a", "Arama"))
        ev("PreToolUse", pre("b", "Okuma"))
        XCTAssertEqual(store.session("s")?.activeSubagents.count, 2)
        XCTAssertEqual(store.session("s")?.subagents, 2, "old counter unchanged")
        ev("PostToolUse", ["tool_name": "Task", "tool_use_id": "a"])
        XCTAssertEqual(store.session("s")?.activeSubagents.map(\.description), ["Okuma"])
        ev("Stop")
        XCTAssertEqual(store.session("s")?.activeSubagents.count, 0)
    }
}

final class HookCommandTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testEventCommandHasConnectTimeoutAndPermissionKeepsLongTimeout() {
        XCTAssertTrue(HookInstaller.eventCommand.contains("-m 2 --connect-timeout 1"))
        XCTAssertTrue(HookInstaller.permissionCommand.contains("-m 590"))
        XCTAssertFalse(HookInstaller.permissionCommand.contains("--connect-timeout"))
        XCTAssertTrue(HookInstaller.questionCommand.contains("-m 590"))
    }

    func testPreviousCommandFormatIsOutdated() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("emberbit-settings-\(UUID().uuidString).json")
        setenv("EMBERBIT_SETTINGS_PATH", path.path, 1)
        defer { unsetenv("EMBERBIT_SETTINGS_PATH"); try? FileManager.default.removeItem(at: path) }
        let old = HookInstaller.eventCommand.replacingOccurrences(of: " --connect-timeout 1", with: "")
        let json: [String: Any] = ["hooks": [
            "Stop": [["hooks": [["type": "command", "command": old]]]],
            "PreToolUse": [["matcher": "AskUserQuestion", "hooks": [["type": "command", "command": HookInstaller.questionCommand]]]],
        ]]
        try JSONSerialization.data(withJSONObject: json, options: .withoutEscapingSlashes).write(to: path)
        XCTAssertTrue(HookInstaller.isOutdated())
        try HookInstaller.install()
        XCTAssertFalse(HookInstaller.isOutdated())
        try? FileManager.default.removeItem(at: path.deletingLastPathComponent().appendingPathComponent("settings.json.emberbit.bak"))
    }
}
