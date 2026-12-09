import XCTest
@testable import Emberbit

final class L10nTests: XCTestCase {
    override func setUp() { super.setUp(); L10n.override = "en" }
    override func tearDown() { L10n.override = "tr"; super.tearDown() }

    func testLanguageResolution() {
        XCTAssertTrue(L10n.resolveTurkish(setting: "tr", preferred: ["en-US"]))
        XCTAssertFalse(L10n.resolveTurkish(setting: "en", preferred: ["tr-TR"]))
        XCTAssertTrue(L10n.resolveTurkish(setting: "system", preferred: ["tr-TR", "en-US"]))
        XCTAssertTrue(L10n.resolveTurkish(setting: nil, preferred: ["tr"]))
        XCTAssertFalse(L10n.resolveTurkish(setting: "system", preferred: ["en-GB", "tr-TR"]))
        XCTAssertFalse(L10n.resolveTurkish(setting: nil, preferred: []))
        XCTAssertFalse(L10n.resolveTurkish(setting: "garbage", preferred: ["de-DE"]))
    }

    func testEnglishCount() {
        XCTAssertEqual(L10n.count(1, "task"), "1 task")
        XCTAssertEqual(L10n.count(3, "task"), "3 tasks")
        XCTAssertEqual(L10n.count(0, "child", "children"), "0 children")
    }

    func testOverrideSwitchesL() {
        XCTAssertEqual(L("Merhaba", "Hello"), "Hello")
        L10n.override = "tr"
        XCTAssertEqual(L("Merhaba", "Hello"), "Merhaba")
    }

    @MainActor func testEnglishDurations() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(UsageLimits.until(now.addingTimeInterval(2 * 3600 + 14 * 60 + 5), now: now), "2 h 14 min")
        XCTAssertEqual(UsageLimits.until(now.addingTimeInterval(90), now: now), "1 min")
        XCTAssertEqual(UsageLimits.until(now.addingTimeInterval(3 * 86_400 + 60), now: now), "3 days")
        XCTAssertEqual(StatsStore.duration(42), "42 s")
        XCTAssertEqual(StatsStore.duration(3 * 3600 + 5 * 60), "3 h 5 min")
    }

    func testEnglishToolTexts() {
        XCTAssertEqual(ToolDescriber.describe(tool: "Edit", input: ["file_path": "/a/b/c.swift"]).text, "Editing · c.swift")
        XCTAssertEqual(ToolDescriber.describe(tool: "Bash", input: [:]).text, "Running a command")
        XCTAssertEqual(ToolDescriber.permissionTitle(tool: "Write"), "Wants to write a file")
        XCTAssertEqual(ToolDescriber.permissionTitle(tool: "Foo"), "Wants to use Foo")
        XCTAssertEqual(HotKeyAction.allow.title, "Allow")
    }

    @MainActor func testEnglishPushMessage() {
        let d = Push.buildMessage(kind: .done, project: "p", tool: "", detail: "", hideDetail: false, topic: "t")
        XCTAssertEqual(d.message, "Task completed")
        let p = Push.buildMessage(kind: .permission, project: "p", tool: "Bash", detail: "", hideDetail: false, topic: "t")
        XCTAssertEqual(p.message, "Needs permission · Bash")
    }
}
