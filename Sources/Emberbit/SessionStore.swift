import AppKit
import Foundation
import SwiftUI

enum Activity: Equatable {
    case idle, thinking, reading, editing, running, searching, web, delegating, compacting
    case waitingInput, needsPermission, done

    var isAttention: Bool { self == .waitingInput || self == .needsPermission }
    var isWorking: Bool {
        switch self {
        case .thinking, .reading, .editing, .running, .searching, .web, .delegating, .compacting: return true
        default: return false
        }
    }

    var mood: MascotMood {
        switch self {
        case .idle: return .sleeping
        case .thinking, .compacting: return .thinking
        case .reading: return .reading
        case .editing, .running, .delegating, .web: return .working
        case .searching: return .searching
        case .waitingInput, .needsPermission: return .alert
        case .done: return .happy
        }
    }
}

struct TodoItem: Identifiable, Equatable {
    let id: String
    var content: String
    var activeForm: String
    var status: String // pending | in_progress | completed
}

struct ToolEvent: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let text: String
    let date: Date
}

struct Session: Identifiable, Equatable {
    let id: String
    var cwd: String
    var activity: Activity = .idle
    var statusText: String = L("Hazır", "Ready")
    var todos: [TodoItem] = []
    var recent: [ToolEvent] = []
    var prompt: String = ""
    var startedAt: Date?
    var finishedAt: Date?
    var lastUpdate = Date()
    let createdAt = Date()
    var termApp: String?
    var toolCount = 0
    var transcriptPath: String?
    var transcriptSize: UInt64 = 0
    var summary: String = ""
    /// Un-truncated raw assistant message from the last Stop event (for full Markdown & copy).
    var lastMessage: String = ""
    var tty: String?
    var termEnv = TermEnv()
    var contextTokens = 0
    var model = ""
    var subagents = 0
    var lastStatusChange = Date.distantPast
    /// Last few user prompts / assistant text replies from the transcript (oldest first).
    var recentTurns: [ChatTurn] = []
    var subagentTracker = SubagentTracker()
    var activeSubagents: [ActiveSubagent] { subagentTracker.active }
    /// Tracks whether PreToolUse ran in the current turn so Antigravity PostToolUse fallback doesn't double-count.
    var sawPreToolUse = false
    /// "claude", "codex", "gemini" or "antigravity" (see AgentEvents).
    var agent = "claude"
    var agentKind: AgentKind { AgentKind(header: agent) }

    /// Best guess of the context window: 1M when the model says so or usage already passed 200k.
    var contextWindow: Int { (model.contains("[1m]") || contextTokens > 200_000) ? 1_000_000 : 200_000 }

    var termBundle: String? { TerminalFocus.bundleId(for: termApp) }
    var termTarget: TerminalTarget { TerminalTarget(bundle: termBundle, tty: tty, env: termEnv) }
    var canQuickReply: Bool { TerminalBackends.caps(for: termTarget).canSend }
    var canInterrupt: Bool { activity.isWorking && canQuickReply }

    /// Human-readable host app name ("Terminal", "iTerm", "Ghostty", "Antigravity", "VS Code", ...).
    var targetAppName: String { TerminalFocus.displayName(for: termApp, agent: agent) }

    /// Action label for jumping to the host app ("Terminal aç" / "Open Terminal", "Antigravity aç" / "Open Antigravity").
    var openAppLabel: String { L("\(targetAppName) aç", "Open \(targetAppName)") }

    /// Context-aware placeholder for the quick-reply input field.
    var replyPlaceholder: String {
        activity.isWorking
            ? L("Sıraya mesaj ekle…", "Queue a message…")
            : L("\(agentKind.shortTitle) için yanıt yaz…", "Reply to \(agentKind.shortTitle)…")
    }

    var name: String {
        let n = URL(fileURLWithPath: cwd).lastPathComponent
        return n.isEmpty ? "Claude" : n
    }
    var doneTodos: Int { todos.filter { $0.status == "completed" }.count }
    var currentTodo: TodoItem? { todos.first { $0.status == "in_progress" } }
}

struct PendingPermission: Identifiable {
    let id = UUID()
    let sessionId: String
    let toolName: String
    let title: String
    let detail: String
    let icon: String
    let canAlwaysAllow: Bool
    let terminalOnly: Bool
    let suggestions: Any?
    var diff: [DiffLine] = []
    var questions: [AskQuestion] = []
    var rawInput: [String: Any] = [:]
    /// "PermissionRequest" or "PreToolUse" (AskUserQuestion) — decides the reply shape.
    var hookEvent = "PermissionRequest"
    let createdAt = Date()
    let reply: HookServer.Reply
}

enum PermissionChoice { case allow, allowAlways, deny, terminal }

struct AskQuestion: Identifiable {
    struct Option: Identifiable { let id: Int; let label: String; let description: String }
    let id: Int
    let question: String
    let header: String
    let options: [Option]
    let multiSelect: Bool

    static func parse(_ input: [String: Any]) -> [AskQuestion] {
        let qs = input["questions"] as? [[String: Any]] ?? []
        return qs.enumerated().compactMap { i, q in
            guard let text = q["question"] as? String else { return nil }
            let opts = (q["options"] as? [[String: Any]] ?? []).enumerated().map { j, o in
                Option(id: j, label: o["label"] as? String ?? "", description: o["description"] as? String ?? "")
            }
            return AskQuestion(id: i, question: text, header: q["header"] as? String ?? "",
                               options: opts, multiSelect: q["multiSelect"] as? Bool ?? false)
        }
    }
}

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [String: Session] = [:]
    @Published private(set) var permissions: [PendingPermission] = []
    /// Bumps every time a session finishes — views use it to trigger a celebration.
    @Published private(set) var celebration = 0
    /// Bumps when something needs the user's eyes — controller auto-expands.
    @Published private(set) var attentionPulse = 0

    @AppStorage("soundsOn") var soundsOn = true
    @AppStorage("approveFromNotch") var approveFromNotch = true
    @AppStorage("permissionTimeout") var permissionTimeout: Double = 300
    @AppStorage("terminalFirstWhenFront") var terminalFirstWhenFront = true
    @AppStorage("attentionSound") var attentionSound = "Glass"
    @AppStorage("doneSound") var doneSound = "Hero"
    @AppStorage("smartSuppress") var smartSuppress = true
    /// A card is waiting and the user switches to that session's terminal tab: hand it over to the terminal.
    @AppStorage("handOffWhenTerminalFront") var handOffWhenTerminalFront = true

    /// Seams for tests: frontmost app bundle id, and the tty of the tab in front in a terminal.
    var frontmostBundle: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    var frontTTY: (String, @escaping (String?) -> Void) -> Void = { TerminalBridge.frontTTY(bundle: $0, completion: $1) }
    /// Front-pane check for tmux / kitty / WezTerm / Ghostty (nil = unknown).
    var isFrontTarget: (TerminalTarget, @escaping (Bool?) -> Void) -> Void = { TerminalBackends.isFront($0, completion: $1) }
    /// Seam for tests: sends an interrupt (Esc / Ctrl+C) to a session's terminal.
    var interruptTarget: (TerminalTarget, @escaping (Bool) -> Void) -> Void = { TerminalBackends.interrupt($0, completion: $1) }
    /// Seam for tests: returns currently open TTYs in Terminal.app / iTerm2 (nil = unknown).
    var openTTYs: (String, @escaping (Set<String>?) -> Void) -> Void = { TerminalBridge.openTTYs(bundle: $0, completion: $1) }

    /// (title, body, sessionId) — AppDelegate decides whether to show a system notification.
    var onNotify: ((String, String, String) -> Void)?
    /// Usage stats sink; nil in snapshots. Demo sessions are never counted.
    var stats: StatsStore?
    private func statsFor(_ sid: String) -> StatsStore? { sid.hasPrefix("demo-") ? nil : stats }

    private var timer: Timer?
    /// Terminal-screen probe state per session: consecutive "not running" readings, probe in flight.
    private var probeMisses: [String: Int] = [:]
    private var probing: Set<String> = []
    private var checkingOpenTTYs: Set<String> = []
    private var lastOpenTTYCheck = Date.distantPast
    private let transcripts = TranscriptReaders()

    private var handOffChecking: Set<UUID> = []
    private var activationObserver: NSObjectProtocol?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handOffToFrontTerminal() }
        }
    }

    /// Continue in the terminal: when the user is looking at the exact tab of a session that has a waiting
    /// permission / question card, release the hook so Claude Code shows its own prompt there.
    /// Unknown tab (no tty, unsupported terminal) = no hand-off, the card stays.
    func handOffToFrontTerminal(minAge: TimeInterval = 1) {
        guard terminalFirstWhenFront, handOffWhenTerminalFront, !permissions.isEmpty, let front = frontmostBundle() else { return }
        for p in permissions where !handOffChecking.contains(p.id) {
            guard Date().timeIntervalSince(p.createdAt) >= minAge, let s = sessions[p.sessionId],
                  let bundle = s.termBundle, bundle == front else { continue }
            let pid = p.id
            let finish: (Bool) -> Void = { [weak self] isFront in
                guard let self else { return }
                self.handOffChecking.remove(pid)
                if isFront, self.frontmostBundle() == bundle { self.resolve(pid, .terminal, focus: false) }
            }
            let target = s.termTarget
            if TerminalBackends.usesCustomFront(target) {
                handOffChecking.insert(pid)
                isFrontTarget(target) { finish($0 == true) }
            } else if let t = s.tty, TerminalBridge.supports(bundle: bundle) {
                handOffChecking.insert(pid)
                frontTTY(bundle) { finish($0 == t) }
            }
        }
    }

    // MARK: Derived

    var isActive: Bool { !permissions.isEmpty || sessions.values.contains { $0.activity != .idle } }

    var ordered: [Session] {
        sessions.values.sorted { a, b in
            let pa = priority(a), pb = priority(b)
            return pa != pb ? pa > pb : a.lastUpdate > b.lastUpdate
        }
    }

    var primary: Session? { ordered.first }

    /// Session the user picked in the island (tabs / ⌥⌘[ ]). Nil = follow `primary` automatically.
    @Published var selectedId: String?

    /// What the island shows: the user's pick, unless another session needs attention right now.
    var displayed: Session? {
        if let id = selectedId, let s = sessions[id] {
            let urgentElsewhere = ordered.first { o in o.id != id && (permissions.contains { $0.sessionId == o.id } || o.activity.isAttention) }
            if urgentElsewhere == nil || s.activity.isAttention || permissions.contains(where: { $0.sessionId == id }) { return s }
        }
        return primary
    }

    /// What the compact notch shows: follows `displayed` if active, otherwise falls back to `primary`
    /// so a sleeping idle mascot never stays on screen while another session is working.
    var compactDisplayed: Session? {
        if let d = displayed, d.activity != .idle || permissions.contains(where: { $0.sessionId == d.id }) {
            return d
        }
        return primary
    }

    /// Releases a manual tab selection when that tab is idle and another session is actively running.
    func releaseIdleSelectionIfAnotherActive() {
        guard let id = selectedId,
              let s = sessions[id],
              s.activity == .idle,
              !permissions.contains(where: { $0.sessionId == id }),
              let top = primary, top.id != id, top.activity != .idle else { return }
        selectedId = nil
    }

    /// Tab order: stable, by when each session first appeared (so tabs don't jump around).
    var tabs: [Session] { sessions.values.sorted { $0.createdAt < $1.createdAt } }

    func select(_ id: String?) { selectedId = id }

    /// Cycles the selection through `tabs`; returns the newly shown session.
    @discardableResult
    func cycleSelection(_ step: Int) -> Session? {
        let list = tabs
        guard !list.isEmpty else { return nil }
        let cur = displayed.flatMap { d in list.firstIndex { $0.id == d.id } } ?? 0
        let next = list[((cur + step) % list.count + list.count) % list.count]
        selectedId = next.id
        return next
    }

    private func priority(_ s: Session) -> Int {
        if permissions.contains(where: { $0.sessionId == s.id }) { return 5 }
        if s.activity.isAttention { return 4 }
        if s.activity.isWorking { return 3 }
        if s.activity == .done { return 2 }
        return 1
    }

    func permissions(for id: String) -> [PendingPermission] { permissions.filter { $0.sessionId == id } }

    // MARK: Event intake

    func handle(event json: [String: Any], termApp: String?, tty: String? = nil, env: String? = nil) {
        guard let sid = json["session_id"] as? String,
              let name = json["hook_event_name"] as? String else { return }
        let cwd = json["cwd"] as? String ?? ""

        if name == "SessionEnd" {
            sessions[sid] = nil
            if selectedId == sid { selectedId = nil }
            dropPermissions(for: sid)
            return
        }

        var s = sessions[sid] ?? Session(id: sid, cwd: cwd)
        if let a = json["agent"] as? String, !a.isEmpty { s.agent = a }
        if !cwd.isEmpty { s.cwd = cwd }
        if let termApp, !termApp.isEmpty { s.termApp = termApp }
        if let tp = json["transcript_path"] as? String, !tp.isEmpty { s.transcriptPath = tp }
        if let t = TerminalBridge.normalize(tty: tty) { s.tty = t }
        if let env { s.termEnv = TermEnv.parse(env) }
        if name == "SessionStart" || name == "UserPromptSubmit" { rememberProject(s.cwd) }
        s.lastUpdate = Date()
        s.subagentTracker.apply(event: name, json: json)
        let wasAttention = s.activity.isAttention
        var doneAlert: (String, String)?

        switch name {
        case "SessionStart":
            if s.activity == .done { s.activity = .idle }
            s.statusText = L("Oturum açıldı", "Session started")

        case "UserPromptSubmit":
            s.activity = .thinking
            s.statusText = L("Düşünüyor…", "Thinking…")
            s.prompt = (json["prompt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            s.startedAt = Date()
            s.finishedAt = nil
            s.recent = []
            s.toolCount = 0
            s.summary = ""
            s.lastMessage = ""
            s.subagents = 0
            s.sawPreToolUse = false
            if s.todos.allSatisfy({ $0.status == "completed" }) { s.todos = [] }
            // If the user previously left selection on an idle session, follow the newly active one.
            if let sel = selectedId, sel != sid,
               let cur = sessions[sel], cur.activity == .idle,
               !permissions.contains(where: { $0.sessionId == sel }) {
                selectedId = nil
            }

        case "PreToolUse":
            let tool = json["tool_name"] as? String ?? "?"
            let input = json["tool_input"] as? [String: Any] ?? [:]
            let d = ToolDescriber.describe(tool: tool, input: input)
            let needsPerm = (json["needs_permission"] as? Bool) == true
            if s.startedAt == nil { s.startedAt = Date() }
            s.sawPreToolUse = true
            let isAgent = tool == "Task" || tool == "Agent"
            if isAgent { s.subagents += 1 }
            // Parallel subagents fire tool events in bursts: throttle the headline so it doesn't flicker.
            let throttled = s.subagents > 0 && !isAgent && !needsPerm && !d.activity.isAttention && Date().timeIntervalSince(s.lastStatusChange) < 1.2
            if needsPerm {
                s.activity = .needsPermission
                s.statusText = L("\(s.targetAppName) içinde onay bekliyor · \(d.text)", "Waiting for approval in \(s.targetAppName) · \(d.text)")
                s.lastStatusChange = Date()
            } else if !throttled {
                s.activity = d.activity
                s.statusText = (s.subagents > 0 && !isAgent) ? L("\(s.subagents) alt ajan · \(d.text)", "\(L10n.count(s.subagents, "subagent")) · \(d.text)") : d.text
                s.lastStatusChange = Date()
            }
            s.toolCount += 1
            if !ToolDescriber.planTools.contains(tool) { statsFor(sid)?.recordTool(tool) }
            if tool == "TodoWrite", let todos = input["todos"] as? [[String: Any]] {
                s.todos = todos.enumerated().map { i, t in
                    TodoItem(id: "\(i)",
                             content: t["content"] as? String ?? "",
                             activeForm: t["activeForm"] as? String ?? (t["content"] as? String ?? ""),
                             status: t["status"] as? String ?? "pending")
                }
            }
            if tool == "TaskUpdate", let tid = input["taskId"].map({ "\($0)" }) {
                applyTaskUpdate(&s, id: tid, input: input)
            }
            if !ToolDescriber.planTools.contains(tool) {
                s.recent.insert(ToolEvent(icon: d.icon, text: d.text, date: Date()), at: 0)
                if s.recent.count > 4 { s.recent.removeLast(s.recent.count - 4) }
            }

        case "PostToolUse", "PostToolUseFailure":
            let postTool = json["tool_name"] as? String ?? ""
            let postInput = json["tool_input"] as? [String: Any] ?? [:]
            if postTool == "TaskCreate",
               let resp = json["tool_response"] as? [String: Any],
               let task = resp["task"] as? [String: Any], let tid = task["id"].map({ "\($0)" }) {
                let subject = task["subject"] as? String ?? postInput["subject"] as? String ?? ""
                if !s.todos.contains(where: { $0.id == tid }) {
                    s.todos.append(TodoItem(id: tid, content: subject,
                                            activeForm: postInput["activeForm"] as? String ?? subject,
                                            status: "pending"))
                }
            }
            // Fallback for older Antigravity hook configs that only installed PostToolUse (no PreToolUse).
            if s.agent == AgentKind.antigravity.rawValue, !s.sawPreToolUse, !postTool.isEmpty {
                let d = ToolDescriber.describe(tool: postTool, input: postInput)
                if s.startedAt == nil { s.startedAt = Date() }
                s.toolCount += 1
                if !ToolDescriber.planTools.contains(postTool) {
                    statsFor(sid)?.recordTool(postTool)
                    s.recent.insert(ToolEvent(icon: d.icon, text: d.text, date: Date()), at: 0)
                    if s.recent.count > 4 { s.recent.removeLast(s.recent.count - 4) }
                }
                if postTool == "TodoWrite", let todos = postInput["todos"] as? [[String: Any]] {
                    s.todos = todos.enumerated().map { i, t in
                        TodoItem(id: "\(i)",
                                 content: t["content"] as? String ?? "",
                                 activeForm: t["activeForm"] as? String ?? (t["content"] as? String ?? ""),
                                 status: t["status"] as? String ?? "pending")
                    }
                }
            }
            if postTool == "Task" || postTool == "Agent" { s.subagents = max(0, s.subagents - 1) }
            if !permissions.contains(where: { $0.sessionId == sid }) {
                if s.subagents > 0 {
                    s.activity = .delegating
                    if Date().timeIntervalSince(s.lastStatusChange) > 1.2 {
                        s.statusText = L("\(s.subagents) alt ajan çalışıyor", "\(L10n.count(s.subagents, "subagent")) running")
                        s.lastStatusChange = Date()
                    }
                } else {
                    s.activity = .thinking
                    s.statusText = L("Düşünüyor…", "Thinking…")
                }
            }

        case "Notification":
            let msg = json["message"] as? String ?? ""
            let type = json["notification_type"] as? String ?? ""
            let hasPending = permissions.contains { $0.sessionId == sid }
            if type == "permission_prompt" || msg.localizedCaseInsensitiveContains("permission") {
                if !hasPending {
                    s.activity = .needsPermission
                    let tool = json["tool_name"] as? String ?? ""
                    s.statusText = tool.isEmpty
                        ? L("\(s.targetAppName) içinde onay bekliyor", "Waiting for approval in \(s.targetAppName)")
                        : L("\(s.targetAppName) içinde onay bekliyor · \(tool)", "Waiting for approval in \(s.targetAppName) · \(tool)")
                }
            } else if type == "idle_prompt" || msg.localizedCaseInsensitiveContains("waiting for your input") {
                // Claude Code sends this after ~60 s with no new message: it just means "idle".
                // After a finished turn there's nothing to flag. If we still think it's working, the turn
                // was cancelled (Esc before the first token leaves no other trace) -> mark it stopped.
                if s.activity.isWorking {
                    s.activity = .idle
                    s.statusText = L("Durduruldu", "Stopped")
                    s.finishedAt = Date()
                    statsFor(sid)?.recordInterrupt()
                } else if s.activity == .waitingInput && !hasPending {
                    s.activity = .idle
                }
            } else if !msg.isEmpty, type != "auth_success" {
                s.statusText = msg
            }

        case "PreCompact":
            s.activity = .compacting
            s.statusText = L("Bağlamı sıkıştırıyor…", "Compacting context…")

        case "Stop":
            s.activity = .done
            s.finishedAt = Date()
            s.statusText = L("Görev tamamlandı", "Task completed")
            s.subagents = 0
            let rawMessage = (json["last_assistant_message"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            s.lastMessage = rawMessage
            s.summary = Self.cleanSummary(rawMessage)
            dropPermissions(for: sid)
            celebration += 1
            statsFor(sid)?.recordTask(duration: s.startedAt.map { Date().timeIntervalSince($0) }, project: s.name)
            doneAlert = (s.name, s.summary.isEmpty ? L("Görev tamamlandı", "Task completed") : s.summary)

        default:
            break
        }

        sessions[sid] = s
        if let (name, body) = doneAlert {
            alertUser(sid: sid, sound: doneSound, title: L("\(name) · bitti", "\(name) · done"), body: body)
            Push.shared.notify(.done, sid: sid, project: name, detail: body)
        }
        if s.activity.isAttention && !wasAttention {
            if selectedId != sid { selectedId = nil } // jump to whoever needs us
            attentionPulse += 1
            alertUser(sid: sid, sound: attentionSound,
                      title: "\(s.name) · \(s.activity == .waitingInput ? L("seni bekliyor", "waiting for you") : L("onay bekliyor", "needs approval"))", body: s.statusText)
            Push.shared.notify(s.activity == .waitingInput ? .question : .permission, sid: sid, project: s.name, detail: s.statusText)
        }
    }

    private func applyTaskUpdate(_ s: inout Session, id: String, input: [String: Any]) {
        guard let i = s.todos.firstIndex(where: { $0.id == id }) else { return }
        if let st = input["status"] as? String {
            if st == "deleted" { s.todos.remove(at: i); return }
            s.todos[i].status = st
        }
        if let sub = input["subject"] as? String { s.todos[i].content = sub }
        if let af = input["activeForm"] as? String { s.todos[i].activeForm = af }
    }

    // MARK: Permissions

    func handlePermission(json: [String: Any], termApp: String?, tty: String? = nil, env: String? = nil, reply: HookServer.Reply) {
        guard let sid = json["session_id"] as? String else {
            reply.respond(Data()); return
        }
        let tool = json["tool_name"] as? String ?? "?"
        let hookEvent = json["hook_event_name"] as? String ?? "PermissionRequest"
        // Questions are handled by the PreToolUse hook; if that one deferred to the terminal, don't ask twice.
        if tool == "AskUserQuestion" && hookEvent == "PermissionRequest" { reply.respond(Data()); return }
        if !approveFromNotch {
            deferPermission(json: json, sid: sid, tool: tool, termApp: termApp, tty: tty, env: env, alert: true, reply: reply)
            return
        }
        if hookEvent == "PermissionRequest" && autoApproved(json: json, sid: sid, tool: tool, reply: reply) { return }

        // The user is already looking at this session's terminal: let the agent ask there as usual.
        // With a known tty we check the exact tab, so another tab of the same terminal still gets the card.
        if terminalFirstWhenFront, let bundle = TerminalFocus.bundleId(for: termApp), frontmostBundle() == bundle {
            let target = TerminalTarget(bundle: bundle, tty: TerminalBridge.normalize(tty: tty), env: TermEnv.parse(env))
            if TerminalBackends.usesCustomFront(target) {
                isFrontTarget(target) { [weak self] front in
                    if front != false {
                        self?.deferPermission(json: json, sid: sid, tool: tool, termApp: termApp, tty: tty, env: env, alert: false, reply: reply)
                        if self == nil { reply.respond(Data()) }
                        return
                    }
                    self?.presentPermission(json: json, sid: sid, termApp: termApp, tty: tty, env: env, reply: reply)
                }
                return
            }
            guard let t = TerminalBridge.normalize(tty: tty), TerminalBridge.supports(bundle: bundle) else {
                deferPermission(json: json, sid: sid, tool: tool, termApp: termApp, tty: tty, env: env, alert: false, reply: reply)
                return
            }
            frontTTY(bundle) { [weak self] front in
                if front == nil || front == t {
                    self?.deferPermission(json: json, sid: sid, tool: tool, termApp: termApp, tty: tty, env: env, alert: false, reply: reply)
                    if self == nil { reply.respond(Data()) }
                    return
                }
                self?.presentPermission(json: json, sid: sid, termApp: termApp, tty: tty, env: env, reply: reply)
            }
            return
        }
        presentPermission(json: json, sid: sid, termApp: termApp, tty: tty, env: env, reply: reply)
    }

    /// Releases the hook back to the host terminal/app while still reflecting the waiting permission state in the notch
    /// (important for Codex which has no Notification hook, and IDEs like VS Code / Antigravity without tab-level TTY detection).
    private func deferPermission(json: [String: Any], sid: String, tool: String, termApp: String?, tty: String?, env: String?,
                                 alert: Bool, reply: HookServer.Reply) {
        reply.respond(Data())
        var s = sessions[sid] ?? Session(id: sid, cwd: json["cwd"] as? String ?? "")
        if let a = json["agent"] as? String, !a.isEmpty { s.agent = a }
        if let termApp, !termApp.isEmpty { s.termApp = termApp }
        if let t = TerminalBridge.normalize(tty: tty) { s.tty = t }
        if let env { s.termEnv = TermEnv.parse(env) }
        let isQuestion = tool == "AskUserQuestion"
        s.activity = isQuestion ? .waitingInput : .needsPermission
        s.statusText = isQuestion
            ? L("Sana bir soru soruyor", "Has a question for you")
            : L("\(s.targetAppName) içinde onay bekliyor · \(tool)", "Waiting for approval in \(s.targetAppName) · \(tool)")
        s.lastUpdate = Date()
        sessions[sid] = s
        if alert {
            if selectedId != sid { selectedId = nil }
            attentionPulse += 1
        }
    }

    private func presentPermission(json: [String: Any], sid: String, termApp: String?, tty: String?, env: String? = nil, reply: HookServer.Reply) {
        let tool = json["tool_name"] as? String ?? "?"
        let input = json["tool_input"] as? [String: Any] ?? [:]
        let suggestions = json["permission_suggestions"]
        let hookEvent = json["hook_event_name"] as? String ?? "PermissionRequest"
        let d = ToolDescriber.describe(tool: tool, input: input)
        let questions = tool == "AskUserQuestion" ? AskQuestion.parse(input) : []
        let terminalOnly = tool == "AskUserQuestion" && questions.isEmpty

        var p = PendingPermission(
            sessionId: sid,
            toolName: tool,
            title: ToolDescriber.permissionTitle(tool: tool),
            detail: ToolDescriber.permissionDetail(tool: tool, input: input),
            icon: d.icon,
            canAlwaysAllow: (suggestions as? [Any])?.isEmpty == false,
            terminalOnly: terminalOnly,
            suggestions: suggestions,
            reply: reply
        )
        p.diff = DiffBuilder.forTool(tool, input: input)
        p.questions = questions
        p.rawInput = input
        p.hookEvent = hookEvent
        let pid = p.id
        reply.onPeerClosed = { [weak self] in
            Task { @MainActor in self?.removePermission(pid) }
        }
        permissions.append(p)

        var s = sessions[sid] ?? Session(id: sid, cwd: json["cwd"] as? String ?? "")
        if let a = json["agent"] as? String, !a.isEmpty { s.agent = a }
        if let termApp, !termApp.isEmpty { s.termApp = termApp }
        if let t = TerminalBridge.normalize(tty: tty) { s.tty = t }
        if let env { s.termEnv = TermEnv.parse(env) }
        s.activity = questions.isEmpty ? .needsPermission : .waitingInput
        s.statusText = (terminalOnly || !questions.isEmpty) ? L("Sana bir soru soruyor", "Has a question for you") : L("İzin istiyor · \(tool)", "Needs permission · \(tool)")
        s.lastUpdate = Date()
        sessions[sid] = s
        if selectedId != sid { selectedId = nil }
        attentionPulse += 1
        alertUser(sid: sid, sound: attentionSound, title: "\(s.name) · \(p.title)", body: p.detail)
        Push.shared.notify(tool == "AskUserQuestion" ? .question : .permission, sid: sid, project: s.name, tool: tool, detail: p.detail)

        let timeout = permissionTimeout
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            // Automatic hand-off: never pull the user to another app on their behalf.
            MainActor.assumeIsolated { self?.resolve(pid, .terminal, focus: false) }
        }
    }

    /// Auto-approve list (AutoApprove.swift): allow like `resolve(.allow)`, with no card and no sound.
    private func autoApproved(json: [String: Any], sid: String, tool: String, reply: HookServer.Reply) -> Bool {
        let input = json["tool_input"] as? [String: Any] ?? [:]
        guard AutoApprove.match(tool: tool, input: input, cwd: json["cwd"] as? String) != nil else { return false }
        reply.respond(AutoApprove.allowBody)
        statsFor(sid)?.recordDecision(.allow)
        if var s = sessions[sid] {
            s.statusText = L("Otomatik onaylandı: \(tool)", "Auto-approved: \(tool)")
            s.lastUpdate = Date()
            sessions[sid] = s
        }
        return true
    }

    /// `focus`: bring the session's terminal forward for `.terminal` — only when the user asked for it.
    func resolve(_ id: UUID, _ choice: PermissionChoice, focus: Bool = true) {
        guard let p = permissions.first(where: { $0.id == id }) else { return }
        if p.questions.isEmpty { statsFor(p.sessionId)?.recordDecision(choice) }
        var decision: [String: Any]?
        switch choice {
        case .allow: decision = ["behavior": "allow"]
        case .allowAlways:
            decision = ["behavior": "allow"]
            if let sug = p.suggestions { decision?["updatedPermissions"] = sug }
        case .deny: decision = ["behavior": "deny", "message": L("Kullanıcı Emberbit üzerinden reddetti.", "The user denied this via Emberbit.")]
        case .terminal: decision = nil
        }
        if p.hookEvent == "PreToolUse" {
            // Only answering or deferring makes sense for questions.
            p.reply.respond(Data())
        } else if let decision {
            let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
            p.reply.respond((try? JSONSerialization.data(withJSONObject: out)) ?? Data())
        } else {
            p.reply.respond(Data())
        }
        if choice == .terminal, focus, let s = sessions[p.sessionId] { focusTerminal(for: s) }
        removePermission(id, newActivity: choice == .terminal ? .needsPermission : (choice == .deny ? .thinking : .running))
    }

    /// Answers an AskUserQuestion request: allow it with the chosen labels filled in.
    func answer(_ id: UUID, answers: [String: String]) {
        guard let p = permissions.first(where: { $0.id == id }) else { return }
        statsFor(p.sessionId)?.recordQuestion()
        var input = p.rawInput
        input["answers"] = answers
        let out: [String: Any]
        if p.hookEvent == "PreToolUse" {
            out = ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "allow",
                                          "permissionDecisionReason": "Answered from Emberbit", "updatedInput": input]]
        } else {
            out = ["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                          "decision": ["behavior": "allow", "updatedInput": input]]]
        }
        p.reply.respond((try? JSONSerialization.data(withJSONObject: out)) ?? Data())
        removePermission(id, newActivity: .thinking)
    }

    private func removePermission(_ id: UUID, newActivity: Activity = .thinking) {
        guard let idx = permissions.firstIndex(where: { $0.id == id }) else { return }
        let p = permissions.remove(at: idx)
        if var s = sessions[p.sessionId], !permissions.contains(where: { $0.sessionId == p.sessionId }) {
            if s.activity.isAttention {
                s.activity = newActivity
                s.statusText = newActivity == .needsPermission ? L("Terminalde onay bekliyor", "Waiting for approval in terminal") : L("Devam ediyor…", "Continuing…")
            }
            sessions[p.sessionId] = s
        }
    }

    private func dropPermissions(for sid: String) {
        for p in permissions where p.sessionId == sid { p.reply.respond(Data()) }
        permissions.removeAll { $0.sessionId == sid }
    }

    // MARK: Misc

    func focusTerminal(for session: Session?) {
        guard let session, TerminalBackends.caps(for: session.termTarget).canFocusTab else {
            TerminalFocus.activate(session?.termApp); return
        }
        TerminalBackends.focus(session.termTarget) { ok in
            if !ok { TerminalFocus.activate(session.termApp) }
        }
    }

    // MARK: New chats

    @AppStorage("recentProjects") private var recentProjectsRaw = ""

    /// Recently seen project folders (most recent first), used by the "new chat" composer.
    var recentProjects: [String] {
        let list = recentProjectsRaw.split(separator: "\n").map(String.init).filter(Self.isDirectory)
        return list.isEmpty ? [FileManager.default.homeDirectoryForCurrentUser.path] : list
    }

    func rememberProject(_ path: String) {
        guard !path.isEmpty, !path.hasPrefix("/private/tmp"), Self.isDirectory(path) else { return }
        var list = recentProjectsRaw.split(separator: "\n").map(String.init).filter { $0 != path }
        list.insert(path, at: 0)
        let joined = list.prefix(8).joined(separator: "\n")
        if joined != recentProjectsRaw { recentProjectsRaw = joined }
    }

    nonisolated static func isDirectory(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    /// Terminal app for new chats: the one the user last ran Claude in (Terminal / iTerm), else Terminal.
    var preferredTerminal: String {
        let b = ordered.compactMap(\.termBundle).first { TerminalBridge.supports(bundle: $0) }
        return b ?? TerminalBridge.terminal
    }

    func startChat(prompt: String, dir: String, agent: AgentKind = .claude, completion: @escaping (Bool) -> Void) {
        rememberProject(dir)
        TerminalBridge.startChat(prompt: prompt, dir: dir, bundle: preferredTerminal, agent: agent, completion: completion)
    }

    /// Sends Escape to interrupt a running terminal-backed session.
    func interrupt(_ id: String) {
        guard let s = sessions[id], s.canInterrupt else { return }
        interruptTarget(s.termTarget) { [weak self] ok in
            guard let self, var cur = self.sessions[id] else { return }
            if ok {
                cur.statusText = L("Durdurma gönderildi…", "Interrupt sent…")
                cur.lastUpdate = Date()
            } else {
                cur.statusText = L("Durdurulamadı — Otomasyon iznini kontrol et", "Couldn't interrupt — check Automation permission")
            }
            self.sessions[id] = cur
        }
    }

    func sendReply(_ text: String, to id: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let s = sessions[id], TerminalBackends.caps(for: s.termTarget).canSend else { return }
        TerminalBackends.send(text: text, to: s.termTarget) { [weak self] ok in
            guard let self, var cur = self.sessions[id] else { return }
            if ok {
                cur.activity = .thinking
                cur.statusText = L("Yanıtın gönderildi", "Your reply was sent")
                cur.prompt = text
                cur.lastUpdate = Date()
            } else {
                cur.statusText = L("Gönderilemedi — Ayarlar › Gizlilik › Otomasyon iznini kontrol et", "Couldn't send — check System Settings › Privacy › Automation")
            }
            self.sessions[id] = cur
        }
    }

    func dismiss(_ id: String) {
        guard var s = sessions[id] else { return }
        if s.activity.isWorking { s.statusText = L("Durduruldu", "Stopped"); s.finishedAt = Date() }
        s.activity = .idle
        s.summary = ""
        s.lastMessage = ""
        sessions[id] = s
    }

    /// Removes a session tab completely (used by tab close, demo reset, and closed-terminal pruning).
    func remove(_ id: String) {
        sessions[id] = nil
        if selectedId == id { selectedId = nil }
        dropPermissions(for: id)
    }

    /// Removes all idle sessions that have no pending permission cards.
    func clearIdle() {
        let removable = sessions.values.filter { s in
            s.activity == .idle && !permissions.contains { $0.sessionId == s.id }
        }.map(\.id)
        for id in removable { remove(id) }
    }

    /// Removes any previous demo sessions before starting a fresh demo.
    func clearDemos() {
        for id in Array(sessions.keys) where id.hasPrefix("demo-") { remove(id) }
    }

    /// Whether there is at least one idle session that can be cleared.
    var hasIdleSessions: Bool {
        sessions.values.contains { s in s.activity == .idle && !permissions.contains { $0.sessionId == s.id } }
    }

    /// Pure age threshold for forgetting silent sessions without a SessionEnd hook.
    nonisolated static func staleTimeout(for session: Session) -> TimeInterval {
        if session.id.hasPrefix("demo-") { return 45 }
        return session.activity == .idle ? 60 * 15 : 60 * 60
    }

    /// Removes sessions for `bundle` whose terminal tab TTY is no longer present in `liveTTYs`.
    func pruneClosedTabs(bundle: String, liveTTYs: Set<String>, now: Date = Date()) {
        for (id, s) in sessions {
            guard s.termBundle == bundle, let tty = s.tty, !liveTTYs.contains(tty),
                  now.timeIntervalSince(s.createdAt) > 10,
                  !permissions.contains(where: { $0.sessionId == id }) else { continue }
            remove(id)
        }
    }

    private func checkClosedTerminals(now: Date) {
        guard now.timeIntervalSince(lastOpenTTYCheck) >= 8 else { return }
        let bundles = Set(sessions.values.compactMap { s -> String? in
            guard let b = s.termBundle, s.tty != nil, TerminalBridge.supports(bundle: b) else { return nil }
            return b
        })
        guard !bundles.isEmpty else { return }
        lastOpenTTYCheck = now
        for bundle in bundles where !checkingOpenTTYs.contains(bundle) {
            checkingOpenTTYs.insert(bundle)
            openTTYs(bundle) { [weak self] live in
                guard let self else { return }
                self.checkingOpenTTYs.remove(bundle)
                guard let live else { return }
                self.pruneClosedTabs(bundle: bundle, liveTTYs: live)
            }
        }
    }

    private func tick() {
        let now = Date()
        handOffToFrontTerminal()
        for (id, s) in sessions {
            if s.agent == "claude", let path = s.transcriptPath, let size = Self.fileSize(path), size != s.transcriptSize {
                let scan = transcripts.read(path, countUsageSince: s.createdAt)
                if let u = scan.contextTokens { sessions[id]?.contextTokens = u }
                if let m = scan.model { sessions[id]?.model = m }
                if scan.turns != s.recentTurns { sessions[id]?.recentTurns = scan.turns }
                if let st = statsFor(id) { scan.newUsage.forEach(st.recordUsage) }
                let busy = s.activity.isWorking || s.activity.isAttention
                let canJudge = now.timeIntervalSince(s.lastUpdate) > 2.5
                // Don't consume this size while we can't judge yet, so the interrupt check retries next tick.
                if canJudge || !busy { sessions[id]?.transcriptSize = size }
                if scan.interrupted, canJudge, busy, !permissions.contains(where: { $0.sessionId == id }) {
                    sessions[id]?.activity = .idle
                    sessions[id]?.statusText = L("Durduruldu", "Stopped")
                    statsFor(id)?.recordInterrupt()
                    sessions[id]?.finishedAt = now
                    continue
                }
            }
            if s.subagentTracker.hasStale(now: now) { sessions[id]?.subagentTracker.pruneStale(now: now) }
            if s.activity == .done, let f = s.finishedAt, now.timeIntervalSince(f) > 9 {
                sessions[id]?.activity = .idle
            }
            probeTerminal(id: id, session: s, now: now)
            // A working session that went quiet (crashed / killed without Stop) falls back to idle.
            if (s.activity.isWorking && now.timeIntervalSince(s.lastUpdate) > 60 * 20) ||
                (s.activity.isAttention && now.timeIntervalSince(s.lastUpdate) > 60 * 10 &&
                 !permissions.contains(where: { $0.sessionId == id })) {
                sessions[id]?.activity = .idle
            }
            // Forget sessions that went silent (closed terminals/demos without SessionEnd).
            if now.timeIntervalSince(s.lastUpdate) > Self.staleTimeout(for: s),
               !permissions.contains(where: { $0.sessionId == id }) {
                remove(id)
            }
        }
        checkClosedTerminals(now: now)
        transcripts.retain(Set(sessions.values.compactMap(\.transcriptPath)))
    }

    /// Esc before the first token puts the prompt back into the input box without writing anything
    /// to the transcript and without any hook. For Terminal / iTerm we can read the tab instead:
    /// two readings in a row without "esc to interrupt" mean the turn is over.
    private func probeTerminal(id: String, session s: Session, now: Date) {
        guard s.agent == "claude", s.activity.isWorking, now.timeIntervalSince(s.lastUpdate) > 3, !probing.contains(id),
              TerminalBackends.caps(for: s.termTarget).canRead,
              !permissions.contains(where: { $0.sessionId == id }) else {
            if !(sessions[id]?.activity.isWorking ?? false) { probeMisses[id] = nil }
            return
        }
        probing.insert(id)
        TerminalBackends.read(s.termTarget) { [weak self] screen in
            guard let self else { return }
            self.probing.remove(id)
            guard let screen, var cur = self.sessions[id], cur.activity.isWorking,
                  Date().timeIntervalSince(cur.lastUpdate) > 3 else { return }
            if TerminalBridge.looksRunning(screen) {
                self.probeMisses[id] = 0
                return
            }
            let misses = (self.probeMisses[id] ?? 0) + 1
            self.probeMisses[id] = misses
            if misses >= 2 {
                self.probeMisses[id] = nil
                cur.activity = .idle
                cur.statusText = L("Durduruldu", "Stopped")
                cur.finishedAt = Date()
                self.sessions[id] = cur
                self.statsFor(id)?.recordInterrupt()
            }
        }
    }

    nonisolated static func fileSize(_ path: String) -> UInt64? {
        (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value
    }

    struct TranscriptScan { var interrupted = false; var contextTokens: Int?; var model: String? }

    /// Reads the transcript tail: was the last turn interrupted, and how full is the context.
    nonisolated static func scanTranscript(_ path: String) -> TranscriptScan {
        // One-shot read; the app itself uses incremental `TranscriptReaders` in `tick()`.
        let res = TranscriptReader(path: path).read()
        return TranscriptScan(interrupted: res.interrupted, contextTokens: res.contextTokens, model: res.model)
    }

    nonisolated static func cleanSummary(_ raw: String) -> String {
        var t = raw
        for token in ["**", "__", "`", "#"] { t = t.replacingOccurrences(of: token, with: "") }
        t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return t.count > 320 ? String(t.prefix(320)) + "…" : t
    }

    func session(_ id: String) -> Session? { sessions[id] }

    /// "Bugün 5 görev · 42 dk · en çok Edit" — nil when nothing happened today.
    var todayLine: String? {
        guard let t = stats?.today, t.tasks > 0 else { return nil }
        var line = L("Bugün \(t.tasks) görev · \(StatsStore.duration(t.seconds))", "Today \(L10n.count(t.tasks, "task")) · \(StatsStore.duration(t.seconds))")
        if let top = t.tools.max(by: { $0.value < $1.value }) { line += L(" · en çok \(top.key)", " · mostly \(top.key)") }
        return line
    }

    func playSound(_ name: String) {
        guard soundsOn, !Quiet.soundsMuted else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }

    /// Sound + system notification, skipped when the user is already looking at this session's tab.
    func alertUser(sid: String, sound: String, title: String, body: String) {
        let deliver = { [weak self] in
            guard let self else { return }
            self.playSound(sound)
            self.onNotify?(title, body, sid)
        }
        if smartSuppress, let s = sessions[sid], let b = s.termBundle, frontmostBundle() == b,
           TerminalBackends.usesCustomFront(s.termTarget) {
            isFrontTarget(s.termTarget) { front in if front != true { deliver() } }
            return
        }
        guard smartSuppress, let s = sessions[sid], let bundle = s.termBundle, let tty = s.tty,
              TerminalBridge.supports(bundle: bundle), frontmostBundle() == bundle else { deliver(); return }
        frontTTY(bundle) { front in if front != tty { deliver() } }
    }

    // MARK: Demo

    func injectDemo(_ json: [String: Any]) { handle(event: json, termApp: nil) }

    func resolveAll(sessionId: String, _ choice: PermissionChoice) {
        for p in permissions where p.sessionId == sessionId { resolve(p.id, choice) }
    }

    func injectDemoPermission(sessionId: String) {
        let reply = HookServer.Reply { _ in }
        handlePermission(json: [
            "session_id": sessionId,
            "cwd": "/Users/demo/emberbit-demo",
            "tool_name": "Bash",
            "tool_input": ["command": "npm run test -- --coverage", "description": L("Testleri çalıştır", "Run the tests")],
            "permission_suggestions": [["type": "addRules"]],
        ], termApp: nil, reply: reply)
    }
}

// MARK: - Tool descriptions

enum ToolDescriber {
    static let planTools: Set<String> = ["TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ToolSearch"]
    struct Desc { let activity: Activity; let text: String; let icon: String }

    static func describe(tool: String, input: [String: Any]) -> Desc {
        func str(_ k: String) -> String? {
            guard let v = input[k] as? String, !v.isEmpty else { return nil }
            return v.components(separatedBy: .newlines).first ?? v
        }
        func file(_ k: String = "file_path") -> String {
            str(k).map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        }
        switch tool {
        case "Bash":
            return Desc(activity: .running, text: str("description") ?? str("command") ?? L("Komut çalıştırıyor", "Running a command"), icon: "terminal")
        case "BashOutput", "KillShell", "KillBash":
            return Desc(activity: .running, text: L("Arka plan komutunu izliyor", "Watching a background command"), icon: "terminal")
        case "Read":
            return Desc(activity: .reading, text: L("Okuyor · \(file())", "Reading · \(file())"), icon: "doc.text")
        case "Edit", "MultiEdit":
            return Desc(activity: .editing, text: L("Düzenliyor · \(file())", "Editing · \(file())"), icon: "pencil")
        case "Write":
            return Desc(activity: .editing, text: L("Yazıyor · \(file())", "Writing · \(file())"), icon: "square.and.pencil")
        case "NotebookEdit":
            return Desc(activity: .editing, text: "Notebook · \(file("notebook_path"))", icon: "book")
        case "Grep":
            return Desc(activity: .searching, text: L("Arıyor · \(str("pattern") ?? "")", "Searching · \(str("pattern") ?? "")"), icon: "magnifyingglass")
        case "Glob":
            return Desc(activity: .searching, text: L("Dosya arıyor · \(str("pattern") ?? "")", "Finding files · \(str("pattern") ?? "")"), icon: "folder")
        case "LS":
            return Desc(activity: .searching, text: L("Klasöre bakıyor", "Looking at a folder"), icon: "folder")
        case "WebFetch":
            let host = str("url").flatMap { URL(string: $0)?.host } ?? ""
            return Desc(activity: .web, text: "Web · \(host)", icon: "globe")
        case "WebSearch":
            return Desc(activity: .web, text: L("Web'de arıyor · \(str("query") ?? "")", "Searching the web · \(str("query") ?? "")"), icon: "globe")
        case "Task", "Agent":
            return Desc(activity: .delegating, text: L("Alt ajan · \(str("description") ?? "görev")", "Subagent · \(str("description") ?? "task")"), icon: "person.2")
        case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet":
            return Desc(activity: .thinking, text: L("Planı güncelliyor", "Updating the plan"), icon: "checklist")
        case "ToolSearch":
            return Desc(activity: .thinking, text: L("Araç kutusunu karıştırıyor", "Rummaging through the toolbox"), icon: "wrench.and.screwdriver")
        case "AskUserQuestion":
            return Desc(activity: .waitingInput, text: L("Sana bir soru soruyor", "Has a question for you"), icon: "questionmark.bubble")
        case "ExitPlanMode":
            return Desc(activity: .waitingInput, text: L("Plan hazır, onay bekliyor", "Plan ready, awaiting approval"), icon: "list.bullet.clipboard")
        case "Skill":
            return Desc(activity: .thinking, text: L("Yetenek · \(str("skill") ?? "")", "Skill · \(str("skill") ?? "")"), icon: "sparkles")
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.components(separatedBy: "__")
                let server = parts.count > 1 ? parts[1] : "mcp"
                let name = parts.count > 2 ? parts[2] : ""
                return Desc(activity: .web, text: "\(server) · \(name)", icon: "puzzlepiece.extension")
            }
            return Desc(activity: .running, text: tool, icon: "hammer")
        }
    }

    static func permissionTitle(tool: String) -> String {
        switch tool {
        case "Bash": return L("Komut çalıştırmak istiyor", "Wants to run a command")
        case "Edit", "MultiEdit": return L("Dosya düzenlemek istiyor", "Wants to edit a file")
        case "Write": return L("Dosya yazmak istiyor", "Wants to write a file")
        case "Read": return L("Dosya okumak istiyor", "Wants to read a file")
        case "WebFetch": return L("Web sayfası açmak istiyor", "Wants to open a web page")
        case "WebSearch": return L("Web'de aramak istiyor", "Wants to search the web")
        case "ExitPlanMode": return L("Planı onaylıyor musun?", "Approve the plan?")
        case "AskUserQuestion": return L("Sana bir soru soruyor", "Has a question for you")
        default:
            if tool.hasPrefix("mcp__") { return L("MCP aracı kullanmak istiyor", "Wants to use an MCP tool") }
            return L("\(tool) kullanmak istiyor", "Wants to use \(tool)")
        }
    }

    static func permissionDetail(tool: String, input: [String: Any]) -> String {
        if let c = input["command"] as? String { return c }
        if let f = input["file_path"] as? String { return f }
        if let u = input["url"] as? String { return u }
        if let q = input["query"] as? String { return q }
        if let p = input["plan"] as? String { return p }
        if let qs = input["questions"] as? [[String: Any]], let q = qs.first?["question"] as? String { return q }
        if let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes]),
           let s = String(data: data, encoding: .utf8) { return s }
        return ""
    }
}

// MARK: - Terminal focus

enum TerminalFocus {
    static let termProgramMap: [String: String] = [
        "Apple_Terminal": "com.apple.Terminal",
        "iTerm.app": "com.googlecode.iterm2",
        "vscode": "com.microsoft.VSCode",
        "ghostty": "com.mitchellh.ghostty",
        "WarpTerminal": "dev.warp.Warp-Stable",
        "WezTerm": "com.github.wez.wezterm",
        "Hyper": "co.zeit.hyper",
        "Tabby": "org.tabby",
        "kitty": "net.kovidgoyal.kitty",
        "zed": "dev.zed.Zed",
    ]

    static let appDisplayNames: [String: String] = [
        "com.apple.Terminal": "Terminal",
        "com.googlecode.iterm2": "iTerm",
        "com.microsoft.VSCode": "VS Code",
        "com.mitchellh.ghostty": "Ghostty",
        "dev.warp.Warp-Stable": "Warp",
        "com.github.wez.wezterm": "WezTerm",
        "co.zeit.hyper": "Hyper",
        "org.tabby": "Tabby",
        "net.kovidgoyal.kitty": "kitty",
        "dev.zed.Zed": "Zed",
        "com.google.antigravity": "Antigravity",
        "com.todesktop.230313mzl4w4u92": "Cursor",
    ]

    static func bundleId(for hint: String?) -> String? {
        guard let hint, !hint.isEmpty else { return nil }
        return termProgramMap[hint] ?? (hint.contains(".") ? hint : nil)
    }

    /// Display name for the app hosting a session ("Terminal", "iTerm", "Antigravity", "VS Code", ...).
    static func displayName(for hint: String?, agent: String = "claude") -> String {
        if let id = bundleId(for: hint) {
            if let known = appDisplayNames[id] { return known }
            if id.lowercased().contains("antigravity") { return "Antigravity" }
            if id.lowercased().contains("cursor") { return "Cursor" }
        }
        if let hint, !hint.isEmpty, !hint.contains(".") {
            if hint.lowercased().contains("antigravity") { return "Antigravity" }
        }
        return AgentKind(header: agent) == .antigravity ? "Antigravity" : "Terminal"
    }

    /// The app to bring forward for a session — only the one it actually runs in, never a guess.
    static func target(for hint: String?) -> String? { bundleId(for: hint) }

    static func activate(_ hint: String?) {
        guard let id = target(for: hint),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return }
        app.activate()
    }
}

// MARK: - Diff

struct DiffLine: Identifiable, Equatable {
    enum Kind { case add, del, ctx, gap }
    let id: Int
    let kind: Kind
    let text: String
}

enum DiffBuilder {
    static func forTool(_ tool: String, input: [String: Any]) -> [DiffLine] {
        switch tool {
        case "Edit":
            return diff(old: input["old_string"] as? String ?? "", new: input["new_string"] as? String ?? "")
        case "MultiEdit":
            let edits = input["edits"] as? [[String: Any]] ?? []
            var out: [DiffLine] = []
            for (i, e) in edits.enumerated() {
                if i > 0 { out.append(DiffLine(id: 0, kind: .gap, text: "")) }
                out += diff(old: e["old_string"] as? String ?? "", new: e["new_string"] as? String ?? "")
            }
            return renumber(out)
        case "Write":
            let lines = (input["content"] as? String ?? "").components(separatedBy: "\n")
            return renumber(lines.map { DiffLine(id: 0, kind: .add, text: $0) })
        default:
            return []
        }
    }

    /// Line-level LCS diff with one line of context around changes.
    static func diff(old: String, new: String) -> [DiffLine] {
        let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
        var raw: [(DiffLine.Kind, String)] = []
        if a.count * b.count > 60_000 {
            raw = a.map { (.del, $0) } + b.map { (.add, $0) }
        } else {
            var dp = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
            var i = 0, j = 0
            while i < a.count || j < b.count {
                if i < a.count, j < b.count, a[i] == b[j] { raw.append((.ctx, a[i])); i += 1; j += 1 }
                else if i < a.count, j == b.count || dp[i + 1][j] >= dp[i][j + 1] { raw.append((.del, a[i])); i += 1 }
                else { raw.append((.add, b[j])); j += 1 }
            }
        }
        // keep context only next to changes
        var out: [DiffLine] = []
        var skipped = false
        for (k, (kind, text)) in raw.enumerated() {
            let near = kind != .ctx
                || (k > 0 && raw[k - 1].0 != .ctx)
                || (k + 1 < raw.count && raw[k + 1].0 != .ctx)
            if near {
                if skipped, !out.isEmpty { out.append(DiffLine(id: 0, kind: .gap, text: "")) }
                skipped = false
                out.append(DiffLine(id: 0, kind: kind, text: text))
            } else {
                skipped = true
            }
        }
        return renumber(out)
    }

    private static func renumber(_ lines: [DiffLine]) -> [DiffLine] {
        lines.enumerated().map { DiffLine(id: $0.offset, kind: $0.element.kind, text: $0.element.text) }
    }
}
