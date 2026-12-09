import XCTest
@testable import Emberbit

@MainActor
final class HandOffTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" }
    var store: SessionStore!
    var front = "com.apple.Safari"
    var frontTab = "/dev/ttys009"

    override func setUp() async throws {
        store = SessionStore()
        store.soundsOn = false
        store.approveFromNotch = true
        store.terminalFirstWhenFront = true
        store.handOffWhenTerminalFront = true
        store.frontmostBundle = { [unowned self] in front }
        store.frontTTY = { [unowned self] _, done in done(frontTab) }
    }

    private func ask(_ sid: String, tty: String, tool: String = "Bash", event: String = "PermissionRequest",
                     input: [String: Any] = ["command": "ls"]) -> () -> Data? {
        var body: Data?
        store.handlePermission(json: ["session_id": sid, "cwd": "/p/\(sid)", "tool_name": tool, "tool_input": input,
                                      "hook_event_name": event],
                               termApp: "Apple_Terminal", tty: tty, reply: HookServer.Reply { body = $0 })
        return { body }
    }

    func testSwitchingToThatTabHandsOffTheCard() {
        let body = ask("a", tty: "ttys001")
        XCTAssertEqual(store.permissions.count, 1, "terminal not in front: card shown")
        front = "com.apple.Terminal"; frontTab = "/dev/ttys001"
        store.handOffToFrontTerminal(minAge: 0)
        XCTAssertEqual(body(), Data(), "released so Claude asks in the terminal")
        XCTAssertTrue(store.permissions.isEmpty)
    }

    func testQuestionIsHandedOffToo() {
        let body = ask("a", tty: "ttys001", tool: "AskUserQuestion", event: "PreToolUse",
                       input: ["questions": [["question": "Q?", "header": "H", "options": [["label": "x"]]]]])
        XCTAssertEqual(store.permissions.first?.questions.count, 1)
        front = "com.apple.Terminal"; frontTab = "/dev/ttys001"
        store.handOffToFrontTerminal(minAge: 0)
        XCTAssertEqual(body(), Data())
        XCTAssertTrue(store.permissions.isEmpty)
    }

    func testOtherTabKeepsTheCard() {
        let body = ask("a", tty: "ttys001")
        front = "com.apple.Terminal"; frontTab = "/dev/ttys002"
        store.handOffToFrontTerminal(minAge: 0)
        XCTAssertNil(body())
        XCTAssertEqual(store.permissions.count, 1)
    }

    func testDisabledKeepsTheCard() {
        store.handOffWhenTerminalFront = false
        let body = ask("a", tty: "ttys001")
        front = "com.apple.Terminal"; frontTab = "/dev/ttys001"
        store.handOffToFrontTerminal(minAge: 0)
        XCTAssertNil(body())
        XCTAssertEqual(store.permissions.count, 1)
    }

    func testFreshCardIsNotHandedOffImmediately() {
        let body = ask("a", tty: "ttys001")
        front = "com.apple.Terminal"; frontTab = "/dev/ttys001"
        store.handOffToFrontTerminal()
        XCTAssertNil(body(), "1 s grace so a card that just appeared isn't yanked away")
    }
}
