import XCTest
@testable import Emberbit

final class MultiAgentHostAppTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" }

    func testDisplayNameForTerminalsAndDesktopApps() {
        XCTAssertEqual(TerminalFocus.displayName(for: "Apple_Terminal"), "Terminal")
        XCTAssertEqual(TerminalFocus.displayName(for: "com.apple.Terminal"), "Terminal")
        XCTAssertEqual(TerminalFocus.displayName(for: "iTerm.app"), "iTerm")
        XCTAssertEqual(TerminalFocus.displayName(for: "com.googlecode.iterm2"), "iTerm")
        XCTAssertEqual(TerminalFocus.displayName(for: "ghostty"), "Ghostty")
        XCTAssertEqual(TerminalFocus.displayName(for: "WarpTerminal"), "Warp")
        XCTAssertEqual(TerminalFocus.displayName(for: "kitty"), "kitty")
        XCTAssertEqual(TerminalFocus.displayName(for: "WezTerm"), "WezTerm")
        XCTAssertEqual(TerminalFocus.displayName(for: "vscode"), "VS Code")
        XCTAssertEqual(TerminalFocus.displayName(for: "zed"), "Zed")
        XCTAssertEqual(TerminalFocus.displayName(for: "com.todesktop.230313mzl4w4u92"), "Cursor")
        XCTAssertEqual(TerminalFocus.displayName(for: "com.google.antigravity", agent: "antigravity"), "Antigravity")
        XCTAssertEqual(TerminalFocus.displayName(for: nil, agent: "antigravity"), "Antigravity")
        XCTAssertEqual(TerminalFocus.displayName(for: nil, agent: "claude"), "Terminal")
    }

    func testSessionDynamicLabelsAndPlaceholders() {
        L10n.override = "tr"
        var s = Session(id: "s1", cwd: "/p/app", activity: .done, termApp: "com.google.antigravity", agent: "antigravity")
        XCTAssertEqual(s.agentKind, .antigravity)
        XCTAssertEqual(s.targetAppName, "Antigravity")
        XCTAssertEqual(s.openAppLabel, "Antigravity aç")
        XCTAssertEqual(s.replyPlaceholder, "Antigravity için yanıt yaz…")
        XCTAssertFalse(s.canInterrupt)

        L10n.override = "en"
        XCTAssertEqual(s.openAppLabel, "Open Antigravity")
        XCTAssertEqual(s.replyPlaceholder, "Reply to Antigravity…")

        s.activity = .running
        XCTAssertEqual(s.replyPlaceholder, "Queue a message…")
        L10n.override = "tr"
    }

    func testLaunchCommandForMultiAgentCLIs() {
        XCTAssertEqual(
            TerminalBridge.launchCommand(prompt: "fix tests", dir: "/tmp/my app", agent: .claude),
            "cd '/tmp/my app' && claude 'fix tests'"
        )
        XCTAssertEqual(
            TerminalBridge.launchCommand(prompt: "it's broken\nnow", dir: "/tmp/repo", agent: .codex),
            "cd '/tmp/repo' && codex 'it'\\''s broken now'"
        )
        XCTAssertEqual(
            TerminalBridge.launchCommand(prompt: "   ", dir: "/tmp/repo", agent: .gemini),
            "cd '/tmp/repo' && gemini"
        )
        // Desktop-only agent falls back safely to claude CLI.
        XCTAssertEqual(
            TerminalBridge.launchCommand(prompt: "hi", dir: "/tmp/repo", agent: .antigravity),
            "cd '/tmp/repo' && claude 'hi'"
        )
    }

    func testTerminalEscapeCommands() {
        XCTAssertEqual(
            TerminalBackends.Cmd.tmuxEscape(socket: "/tmp/sock", pane: "%2"),
            ["-S", "/tmp/sock", "send-keys", "-t", "%2", "Escape"]
        )
        XCTAssertEqual(
            TerminalBackends.Cmd.kittyEscape(socket: "/tmp/k", window: "7"),
            ["@", "--to", "unix:/tmp/k", "send-text", "--match", "id:7", "\\x1b"]
        )
        XCTAssertEqual(
            TerminalBackends.Cmd.wezEscape(pane: "4"),
            ["cli", "send-text", "--pane-id", "4", "--no-paste", "\u{1B}"]
        )
    }

    func testTerminalBridgeInterruptActionsAvoidDeprecatedASCIICharacter() {
        let termAction = TerminalBridge.interruptAction(bundle: TerminalBridge.terminal)
        XCTAssertEqual(termAction, "do script (character id 3) in tb")
        XCTAssertFalse(termAction?.contains("ASCII character") ?? true)

        let itermAction = TerminalBridge.interruptAction(bundle: TerminalBridge.iterm)
        XCTAssertEqual(itermAction, "tell s to write text (character id 27) newline no")
        XCTAssertFalse(itermAction?.contains("ASCII character") ?? true)

        XCTAssertNil(TerminalBridge.interruptAction(bundle: "com.google.antigravity"))
    }
}

final class UsageAndLayoutTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" }

    func testUsageChipOnlyShowsForSupportedAgents() {
        XCTAssertTrue(UsageLimits.shouldShowChip(enabled: true, hasData: true, agent: .claude))
        XCTAssertTrue(UsageLimits.shouldShowChip(enabled: true, hasData: true, agent: nil), "idle shows Claude plan")
        XCTAssertFalse(UsageLimits.shouldShowChip(enabled: true, hasData: true, agent: .antigravity))
        XCTAssertFalse(UsageLimits.shouldShowChip(enabled: true, hasData: true, agent: .codex))
        XCTAssertFalse(UsageLimits.shouldShowChip(enabled: true, hasData: true, agent: .gemini))
        XCTAssertFalse(UsageLimits.shouldShowChip(enabled: false, hasData: true, agent: .claude))
        XCTAssertFalse(UsageLimits.shouldShowChip(enabled: true, hasData: false, agent: .claude))
    }

    @MainActor
    func testUsageTooltipIdentifiesClaudeProvider() {
        let limits = UsageLimits.shared
        limits.debugSet(five: .init(percent: 24, resetsAt: nil), seven: .init(percent: 50, resetsAt: nil))
        defer { limits.debugSet(five: nil, seven: nil) }
        XCTAssertTrue(limits.tooltip.contains("Claude plan limitleri"))
        XCTAssertTrue(limits.tooltip.contains("%24"))
        XCTAssertTrue(limits.tooltip.contains("%50"))
    }

    func testSessionDetailFocusAndSummaryMergeRules() {
        // Pending permission/question hides secondary progress/chat cards.
        XCTAssertFalse(SessionDetailLayout.showSecondaryCards(hasPendingCard: true))
        XCTAssertFalse(SessionDetailLayout.showSeparateRecentChat(activity: .running, summary: "", hasPendingCard: true))
        XCTAssertTrue(SessionDetailLayout.showSecondaryCards(hasPendingCard: false))

        // Done or idle with summary merges into a single expandable SummaryCard (no duplicate RecentChatCard).
        XCTAssertTrue(SessionDetailLayout.showSummaryCard(activity: .done, summary: "Tamamlandı.", hasPendingCard: false))
        XCTAssertTrue(SessionDetailLayout.showSummaryCard(activity: .idle, summary: "Tamamlandı.", hasPendingCard: false))
        XCTAssertFalse(SessionDetailLayout.showSummaryCard(activity: .thinking, summary: "önceki", hasPendingCard: false))
        XCTAssertFalse(SessionDetailLayout.showSeparateRecentChat(activity: .done, summary: "Tamamlandı.", hasPendingCard: false))
        XCTAssertFalse(SessionDetailLayout.showSeparateRecentChat(activity: .idle, summary: "Tamamlandı.", hasPendingCard: false))
        // Done without summary or still working keeps RecentChatCard visible.
        XCTAssertTrue(SessionDetailLayout.showSeparateRecentChat(activity: .done, summary: "", hasPendingCard: false))
        XCTAssertTrue(SessionDetailLayout.showSeparateRecentChat(activity: .thinking, summary: "önceki", hasPendingCard: false))
    }

    func testStatusPillOnlyShowsHighSignalStates() {
        XCTAssertFalse(StatusPill.shouldShow(for: .thinking))
        XCTAssertFalse(StatusPill.shouldShow(for: .editing))
        XCTAssertFalse(StatusPill.shouldShow(for: .running))
        XCTAssertFalse(StatusPill.shouldShow(for: .reading))
        XCTAssertFalse(StatusPill.shouldShow(for: .idle))
        XCTAssertTrue(StatusPill.shouldShow(for: .needsPermission))
        XCTAssertTrue(StatusPill.shouldShow(for: .waitingInput))
        XCTAssertTrue(StatusPill.shouldShow(for: .done))
    }
}

@MainActor
final class ManualMuteAndInterruptTests: XCTestCase {
    override class func setUp() { super.setUp(); L10n.override = "tr" }

    func testManualMuteToggleAndTimedSnooze() {
        let suite = "emberbit-mute-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let state = QuietState(defaults: defaults)
        XCTAssertFalse(state.isMuted)
        XCTAssertNil(state.statusText)

        state.toggleMute()
        XCTAssertTrue(state.isMuted)
        XCTAssertTrue(Quiet.isManuallyMuted(defaults: defaults))
        XCTAssertNotNil(state.statusText)

        state.toggleMute()
        XCTAssertFalse(state.isMuted)
        XCTAssertFalse(Quiet.isManuallyMuted(defaults: defaults))

        let start = Date(timeIntervalSince1970: 1_700_000_000)
        state.mute(forMinutes: 60, now: start)
        XCTAssertTrue(Quiet.isManuallyMuted(now: start.addingTimeInterval(30 * 60), defaults: defaults))
        XCTAssertEqual(Quiet.muteStatusText(now: start.addingTimeInterval(30 * 60), defaults: defaults), "30 dk boyunca sessiz — açmak için tıkla")
        XCTAssertFalse(Quiet.isManuallyMuted(now: start.addingTimeInterval(61 * 60), defaults: defaults))

        state.refresh(now: start.addingTimeInterval(61 * 60))
        XCTAssertFalse(state.isMuted)
        XCTAssertNil(state.statusText)
    }

    func testStoreInterruptSendsEscapeForControllableTerminalSession() {
        let store = SessionStore()
        store.soundsOn = false
        var sentTarget: TerminalTarget?
        store.interruptTarget = { target, done in
            sentTarget = target
            done(true)
        }
        store.handle(event: ["session_id": "c1", "cwd": "/p/web", "hook_event_name": "UserPromptSubmit", "prompt": "build"],
                     termApp: "Apple_Terminal", tty: "ttys009")
        XCTAssertEqual(store.session("c1")?.canInterrupt, true)

        store.interrupt("c1")
        XCTAssertEqual(sentTarget?.bundle, "com.apple.Terminal")
        XCTAssertEqual(sentTarget?.tty, "/dev/ttys009")
        XCTAssertEqual(store.session("c1")?.statusText, "Durdurma gönderildi…")
    }

    func testStoreInterruptIgnoresDesktopAntigravitySession() {
        let store = SessionStore()
        store.soundsOn = false
        var called = false
        store.interruptTarget = { _, done in called = true; done(true) }
        store.handle(event: ["session_id": "ag1", "cwd": "/p/web", "agent": "antigravity",
                             "hook_event_name": "UserPromptSubmit", "prompt": "inspect"],
                     termApp: "com.google.antigravity", tty: nil)
        XCTAssertEqual(store.session("ag1")?.canInterrupt, false)
        store.interrupt("ag1")
        XCTAssertFalse(called)
    }

    func testStopPreservesRawLastMessageAndDismissClearsSummary() {
        let store = SessionStore()
        store.soundsOn = false
        store.handle(event: ["session_id": "s1", "cwd": "/p/web", "hook_event_name": "UserPromptSubmit", "prompt": "özetle"], termApp: nil)
        store.handle(event: ["session_id": "s1", "cwd": "/p/web", "hook_event_name": "Stop",
                             "last_assistant_message": "**Tamamlandı:** 3 dosya güncellendi."], termApp: nil)
        XCTAssertEqual(store.session("s1")?.lastMessage, "**Tamamlandı:** 3 dosya güncellendi.")
        XCTAssertEqual(store.session("s1")?.summary, "Tamamlandı: 3 dosya güncellendi.")

        store.dismiss("s1")
        XCTAssertEqual(store.session("s1")?.summary, "")
        XCTAssertEqual(store.session("s1")?.lastMessage, "")
    }

    func testCompactDisplayedFollowsActiveSessionWhenSelectedIsIdle() {
        let store = SessionStore()
        store.soundsOn = false
        store.handle(event: ["session_id": "old", "cwd": "/p/old", "hook_event_name": "UserPromptSubmit", "prompt": "a"], termApp: nil)
        store.dismiss("old") // now idle
        store.handle(event: ["session_id": "live", "cwd": "/p/live", "hook_event_name": "UserPromptSubmit", "prompt": "b"], termApp: nil)

        // User explicitly clicks the old idle tab while inspecting expanded view.
        store.select("old")
        XCTAssertEqual(store.displayed?.id, "old", "expanded view stays on manually clicked tab")
        XCTAssertEqual(store.compactDisplayed?.id, "live", "compact notch never shows sleeping mascot while another session runs")

        // When collapsing back to compact, stale idle selection is released.
        store.releaseIdleSelectionIfAnotherActive()
        XCTAssertNil(store.selectedId)
        XCTAssertEqual(store.displayed?.id, "live")
    }

    func testNewTurnReleasesStaleIdleSelection() {
        let store = SessionStore()
        store.soundsOn = false
        store.handle(event: ["session_id": "old", "cwd": "/p/old", "hook_event_name": "UserPromptSubmit", "prompt": "a"], termApp: nil)
        store.dismiss("old") // idle
        store.select("old")
        XCTAssertEqual(store.selectedId, "old")

        // Starting a new prompt in another session automatically switches away from stale idle pick.
        store.handle(event: ["session_id": "fresh", "cwd": "/p/fresh", "hook_event_name": "UserPromptSubmit", "prompt": "run"], termApp: nil)
        XCTAssertNil(store.selectedId)
        XCTAssertEqual(store.displayed?.id, "fresh")
    }

    func testTabRemovalClearIdleAndClearDemos() {
        let store = SessionStore()
        store.soundsOn = false
        store.handle(event: ["session_id": "demo-1", "cwd": "/p/demo", "hook_event_name": "UserPromptSubmit", "prompt": "d1"], termApp: nil)
        store.handle(event: ["session_id": "work", "cwd": "/p/work", "hook_event_name": "UserPromptSubmit", "prompt": "w"], termApp: nil)
        store.handle(event: ["session_id": "idle-1", "cwd": "/p/idle", "hook_event_name": "UserPromptSubmit", "prompt": "i"], termApp: nil)
        store.dismiss("idle-1")
        XCTAssertTrue(store.hasIdleSessions)

        store.clearDemos()
        XCTAssertNil(store.session("demo-1"))
        XCTAssertNotNil(store.session("work"))

        store.clearIdle()
        XCTAssertNil(store.session("idle-1"))
        XCTAssertNotNil(store.session("work"))
        XCTAssertFalse(store.hasIdleSessions)

        store.select("work")
        store.remove("work")
        XCTAssertNil(store.session("work"))
        XCTAssertNil(store.selectedId)
    }

    func testPruneClosedTerminalTabsAndStaleTimeouts() {
        let store = SessionStore()
        store.soundsOn = false
        store.handle(event: ["session_id": "t1", "cwd": "/p/a", "hook_event_name": "UserPromptSubmit", "prompt": "a"],
                     termApp: "Apple_Terminal", tty: "ttys001")
        store.handle(event: ["session_id": "t2", "cwd": "/p/b", "hook_event_name": "UserPromptSubmit", "prompt": "b"],
                     termApp: "Apple_Terminal", tty: "ttys002")

        // Too fresh (<10s) -> not pruned yet.
        store.pruneClosedTabs(bundle: TerminalBridge.terminal, liveTTYs: ["/dev/ttys001"], now: Date().addingTimeInterval(2))
        XCTAssertNotNil(store.session("t2"))

        // Older than 10s -> closed tab t2 is pruned, live tab t1 stays.
        store.pruneClosedTabs(bundle: TerminalBridge.terminal, liveTTYs: ["/dev/ttys001"], now: Date().addingTimeInterval(30))
        XCTAssertNotNil(store.session("t1"))
        XCTAssertNil(store.session("t2"))

        let demo = Session(id: "demo-99", cwd: "/p/d", activity: .idle)
        let idle = Session(id: "s-idle", cwd: "/p/i", activity: .idle)
        XCTAssertEqual(SessionStore.staleTimeout(for: demo), 45)
        XCTAssertEqual(SessionStore.staleTimeout(for: idle), 15 * 60)
    }
}
