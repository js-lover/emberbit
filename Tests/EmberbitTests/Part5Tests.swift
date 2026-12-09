import Carbon
import XCTest
@testable import Emberbit

final class QuietHoursTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testWrapsPastMidnight() {
        let start = 23 * 60, end = 8 * 60
        XCTAssertTrue(Quiet.inQuietHours(minute: 23 * 60, start: start, end: end))
        XCTAssertTrue(Quiet.inQuietHours(minute: 2 * 60, start: start, end: end))
        XCTAssertFalse(Quiet.inQuietHours(minute: 8 * 60, start: start, end: end))
        XCTAssertFalse(Quiet.inQuietHours(minute: 12 * 60, start: start, end: end))
    }

    func testSameDayRangeAndOff() {
        XCTAssertTrue(Quiet.inQuietHours(minute: 13 * 60, start: 12 * 60, end: 14 * 60))
        XCTAssertFalse(Quiet.inQuietHours(minute: 14 * 60, start: 12 * 60, end: 14 * 60))
        XCTAssertFalse(Quiet.inQuietHours(minute: 600, start: 600, end: 600), "start == end means off")
    }
}

final class UsageLimitsTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testParsesWindows() {
        let json = #"""
        {"five_hour":{"utilization":23.4,"resets_at":"2026-12-09T18:00:00.123+00:00"},
         "seven_day":{"utilization":41,"resets_at":"2026-12-12T09:00:00Z"},
         "seven_day_opus":null}
        """#
        let (five, seven) = UsageLimits.parse(Data(json.utf8))
        XCTAssertEqual(five?.percent ?? 0, 23.4, accuracy: 0.01)
        XCTAssertNotNil(five?.resetsAt)
        XCTAssertEqual(seven?.percent, 41)
        XCTAssertNotNil(seven?.resetsAt)
    }

    func testMissingOrNullWindows() {
        let (five, seven) = UsageLimits.parse(Data(#"{"five_hour":null}"#.utf8))
        XCTAssertNil(five); XCTAssertNil(seven)
        XCTAssertNil(UsageLimits.parse(Data("nope".utf8)).0)
    }

    func testTokenFromCredentials() {
        let future = Date().addingTimeInterval(3600).timeIntervalSince1970 * 1000
        let ok = Data(#"{"claudeAiOauth":{"accessToken":"abc","expiresAt":\#(future)}}"#.utf8)
        if case .success(let t) = UsageLimits.token(fromCredentials: ok) { XCTAssertEqual(t, "abc") } else { XCTFail() }

        let past = Data(#"{"claudeAiOauth":{"accessToken":"abc","expiresAt":1000}}"#.utf8)
        if case .success = UsageLimits.token(fromCredentials: past) { XCTFail("expired") }

        if case .success = UsageLimits.token(fromCredentials: Data(#"{"other":1}"#.utf8)) { XCTFail("no oauth") }
    }

    func testUntil() {
        let now = Date()
        XCTAssertEqual(UsageLimits.until(now.addingTimeInterval(2 * 3600 + 14 * 60 + 5), now: now), "2 sa 14 dk")
        XCTAssertEqual(UsageLimits.until(now.addingTimeInterval(90), now: now), "1 dk")
        XCTAssertEqual(UsageLimits.until(now.addingTimeInterval(3 * 86_400 + 60), now: now), "3 gün")
        XCTAssertNil(UsageLimits.until(nil))
    }
}

final class HotKeyBindingTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    func testEncodeDecodeAndDisplay() {
        let b = HotKeyBinding(keyCode: UInt32(kVK_ANSI_K), mods: UInt32(controlKey | shiftKey | cmdKey), label: "K")
        XCTAssertEqual(HotKeyBinding(encoded: b.encoded), b)
        XCTAssertEqual(b.display, "⌃⇧⌘K")
        XCTAssertEqual(HotKeyAction.allow.defaultBinding.display, "⌥⌘↩")
        XCTAssertNil(HotKeyBinding(encoded: ""))
        // A label containing the separator still round-trips.
        let pipe = HotKeyBinding(keyCode: 42, mods: HotKeyBinding.optCmd, label: "|")
        XCTAssertEqual(HotKeyBinding(encoded: pipe.encoded), pipe)
    }

    func testNeedsARealModifier() {
        XCTAssertFalse(HotKeyBinding(keyCode: 0, mods: UInt32(shiftKey), label: "A").isUsable)
        XCTAssertTrue(HotKeyBinding(keyCode: 0, mods: UInt32(controlKey), label: "A").isUsable)
        XCTAssertEqual(HotKeyBinding.carbonMods([.command, .option]), HotKeyBinding.optCmd)
    }

    func testStorageDefaultsDisableAndCustom() {
        let d = UserDefaults(suiteName: "emberbit-test-\(UUID().uuidString)")!
        XCTAssertEqual(HotKeyAction.next.current(d), HotKeyAction.next.defaultBinding)
        HotKeyAction.next.set(nil, d)
        XCTAssertNil(HotKeyAction.next.current(d), "disabled")
        let custom = HotKeyBinding(keyCode: UInt32(kVK_ANSI_N), mods: HotKeyBinding.optCmd, label: "N")
        HotKeyAction.next.set(custom, d)
        XCTAssertEqual(HotKeyAction.next.current(d), custom)
        HotKeyAction.next.set(HotKeyAction.next.defaultBinding, d)
        XCTAssertNil(d.string(forKey: HotKeyAction.next.defaultsKey), "default is stored as 'no override'")
    }
}

@MainActor
final class SmartSuppressTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" } // UI strings are asserted in Turkish
    var store: SessionStore!
    var notified: [String] = []

    override func setUp() async throws {
        store = SessionStore()
        store.soundsOn = false
        store.approveFromNotch = true
        store.smartSuppress = true
        store.terminalFirstWhenFront = true
        store.frontmostBundle = { "com.apple.Terminal" }
        notified = []
        store.onNotify = { [weak self] title, _, _ in self?.notified.append(title) }
    }

    private func start(_ sid: String, tty: String) {
        store.handle(event: ["session_id": sid, "cwd": "/p/\(sid)", "hook_event_name": "UserPromptSubmit", "prompt": "x"],
                     termApp: "Apple_Terminal", tty: tty)
    }

    private func stop(_ sid: String, tty: String) {
        store.handle(event: ["session_id": sid, "cwd": "/p/\(sid)", "hook_event_name": "Stop"], termApp: "Apple_Terminal", tty: tty)
    }

    func testDoneIsSilentWhenLookingAtThatTab() {
        store.frontTTY = { _, done in done("/dev/ttys001") }
        start("a", tty: "ttys001")
        stop("a", tty: "ttys001")
        XCTAssertTrue(notified.isEmpty, "user is watching this very tab")
    }

    func testDoneAlertsWhenAnotherTabIsInFront() {
        store.frontTTY = { _, done in done("/dev/ttys002") }
        start("a", tty: "ttys001")
        stop("a", tty: "ttys001")
        XCTAssertEqual(notified, ["a · bitti"])
    }

    func testDoneAlertsWhenTerminalIsNotFront() {
        store.frontmostBundle = { "com.apple.Safari" }
        store.frontTTY = { _, _ in XCTFail("no need to ask the terminal") }
        start("a", tty: "ttys001")
        stop("a", tty: "ttys001")
        XCTAssertEqual(notified.count, 1)
    }

    private func permissionJSON(_ sid: String) -> [String: Any] {
        ["session_id": sid, "cwd": "/p/\(sid)", "tool_name": "Bash", "tool_input": ["command": "ls"], "hook_event_name": "PermissionRequest"]
    }

    func testPermissionGoesToTerminalOnlyForTheFrontTab() {
        store.frontTTY = { _, done in done("/dev/ttys001") }
        var body: Data?
        store.handlePermission(json: permissionJSON("a"), termApp: "Apple_Terminal", tty: "ttys001",
                               reply: HookServer.Reply { body = $0 })
        XCTAssertEqual(body, Data(), "asked in the terminal the user is looking at")
        XCTAssertTrue(store.permissions.isEmpty)
    }

    func testPermissionCardForBackgroundTabOfSameTerminal() {
        store.frontTTY = { _, done in done("/dev/ttys002") }
        var body: Data?
        store.handlePermission(json: permissionJSON("b"), termApp: "Apple_Terminal", tty: "ttys001",
                               reply: HookServer.Reply { body = $0 })
        XCTAssertNil(body, "held open for the notch card")
        XCTAssertEqual(store.permissions.count, 1)
        store.resolve(store.permissions[0].id, .deny, focus: false)
    }

    func testUnknownFrontTabFallsBackToTerminal() {
        store.frontTTY = { _, done in done(nil) }
        var body: Data?
        store.handlePermission(json: permissionJSON("c"), termApp: "Apple_Terminal", tty: "ttys001",
                               reply: HookServer.Reply { body = $0 })
        XCTAssertEqual(body, Data())
    }
}
