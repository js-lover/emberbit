import AppKit
import SwiftUI

// The demo video: a 960x540 pt scene rendered at 2x (1920x1080). Every value is derived from `t`.
//
//  0.0 –  3.5  Intro: the island grows out of the notch (compact, "Forging…"), then expands.
//  3.6 –  7.3  Live progress: plan ticks, status/tool line changes, step count + context grow.
//  7.4 – 11.3  Approve from the notch: blue alert mascot, diff preview, click Allow, back to orange.
// 11.4 – 15.0  Multiple agents: tabs for Claude Code / Codex / Gemini / Antigravity, switching.
// 15.1 – 19.0  Reply & copy: done summary, Copy -> Copied, typing a reply and sending it.
// 19.0 – 23.0  Closing: island folds back to compact; mascot, wordmark and the brew command.

enum Story {
    static let duration = 23.0
    static let size = CGSize(width: 960, height: 540)
    static let notchW: CGFloat = 185
    static let notchH: CGFloat = 32

    // Beat boundaries
    static let tGrow = 0.35, tExpand = 2.05
    static let tPerm = 7.4, tAllow = 9.7, tPermOut = 9.95
    static let tTabs = 11.45
    static let tDone = 15.05, tCopy = 16.1, tTypeStart = 17.25, tSend = 18.6
    static let tCollapse = 19.05, tOutro = 19.55

    static let compactW: CGFloat = notchW + 2 * 112 + 16
    static let expandedW: CGFloat = 548

    static func grow(_ t: Double) -> Double { spring(t, tGrow, response: 0.6, damping: 0.86) }
    static func expansion(_ t: Double) -> Double {
        t < tCollapse ? spring(t, tExpand, response: 0.55, damping: 0.8) : 1 - spring(t, tCollapse, response: 0.5, damping: 0.92)
    }
    /// Island width in points at time t (notch -> compact -> expanded -> compact).
    static func islandWidth(_ t: Double) -> CGFloat {
        t < tExpand ? lerp(notchW, compactW, grow(t)) : lerp(compactW, expandedW, expansion(t))
    }
    /// 0 = menu items fully visible, 1 = hidden: they clear out as soon as the island grows past compact.
    static func menuHide(_ t: Double) -> Double {
        easeInOut(clamp01(Double(islandWidth(t) - compactW - 4) / 36))
    }

    static let reply = "Open a PR with these changes"
    static let summary = "Login form now validates with zod: email format and an 8-character password minimum. Errors show inline, and all 24 tests pass."
}

// MARK: - Sessions

struct SessionScript {
    var header: HeaderModel
    var body: AnyView
}

@MainActor
enum Script {
    static let tabs: [(String, AgentKind)] = [("web-app", .claude), ("api", .codex), ("mobile", .gemini), ("landing", .antigravity)]

    static let selection: [(Double, Int)] = [(0, 0), (12.35, 1), (13.15, 2), (13.95, 3), (14.8, 0)]

    static let todosBase: [(String, String)] = [
        ("Review the login form", "Reviewing the login form"),
        ("Write the validation schema", "Writing the validation schema"),
        ("Show inline errors", "Showing inline errors"),
        ("Run the test suite", "Running the test suite"),
    ]
    /// Time each todo turns in-progress / completed.
    static let todoTimes: [(start: Double, done: Double)] = [(-10, -5), (-5, 4.6), (4.6, 6.2), (6.2, 13.2)]

    static func todos(_ t: Double) -> [TodoModel] {
        todosBase.enumerated().map { i, td in
            let (s, d) = todoTimes[i]
            let status = t >= d ? 2 : (t >= s ? 1 : 0)
            return TodoModel(content: td.0, active: td.1, status: status, changeP: status == 2 ? prog(t, d, 0.6) : 1)
        }
    }

    static func webStatus(_ t: Double) -> (String, String, Double, MascotMood) {
        let keys: [(Double, (String, MascotMood))] = [
            (0, ("Writing · schema.ts", .working)),
            (4.0, ("Reading · LoginForm.tsx", .reading)),
            (5.15, ("Editing · LoginForm.tsx", .working)),
            (6.35, ("Running · npm test", .working)),
            (Story.tPerm, ("Needs permission · Edit", .alert)),
            (Story.tPermOut, ("Editing · validation.ts", .working)),
            (11.2, ("Running · npm test", .working)),
            (Story.tDone, ("Task completed", .happy)),
            (Story.tSend + 0.05, ("Your reply was sent", .thinking)),
        ]
        let f = fadeTrack(t, keys)
        return (f.prev.0, f.cur.0, f.p, f.cur.1)
    }

    static func webHeader(_ t: Double) -> HeaderModel {
        let (prev, cur, p, mood) = webStatus(t)
        let pill: Pill? = (t >= Story.tPerm && t < Story.tPermOut) ? .approval : ((t >= Story.tDone && t < Story.tSend + 0.05) ? .done : nil)
        let pillStart = pill == .approval ? Story.tPerm : Story.tDone
        let done = t >= Story.tDone && t < Story.tSend + 0.05
        let elapsed = done ? 42 + Int(Story.tDone) : (t >= Story.tSend ? Int(t - Story.tSend) : 42 + Int(t))
        let steps = stepTrack(t, [(0, 6), (4.0, 7), (5.15, 8), (6.35, 9), (Story.tPermOut, 10), (11.2, 11), (13.2, 12)])
        let ctx = 38_000 + Int(min(t, Story.tDone) * 1_450)
        return HeaderModel(name: "web-app", agent: .claude, mood: mood, status: cur, prevStatus: prev, statusP: p,
                           prompt: t >= Story.tSend ? Story.reply : "Add validation to the login form",
                           pill: pill, pillP: easeOut(prog(t, pillStart, 0.3)),
                           elapsed: elapsed, elapsedDone: done, steps: steps, ctxTokens: ctx, canInterrupt: !done)
    }

    static func other(_ i: Int, _ t: Double) -> (HeaderModel, [ToolLine]) {
        switch i {
        case 1:
            return (HeaderModel(name: "api", agent: .codex, mood: .working, status: "Running · cargo test", prevStatus: "", statusP: 1,
                                prompt: "Add rate limiting to /login", pill: nil, elapsed: 133 + Int(t), steps: 14, ctxTokens: 61_000),
                    [ToolLine(icon: "terminal", text: "Running · cargo test", when: "now"),
                     ToolLine(icon: "pencil", text: "Editing · src/limiter.rs", when: "6s"),
                     ToolLine(icon: "doc.text", text: "Reading · src/routes/auth.rs", when: "19s")])
        case 2:
            return (HeaderModel(name: "mobile", agent: .gemini, mood: .searching, status: "Searching · useSession", prevStatus: "", statusP: 1,
                                prompt: "Fix the session refresh bug", pill: nil, elapsed: 58 + Int(t), steps: 5, ctxTokens: 22_000),
                    [ToolLine(icon: "magnifyingglass", text: "Searching · useSession", when: "now"),
                     ToolLine(icon: "doc.text", text: "Reading · app/(auth)/_layout.tsx", when: "8s"),
                     ToolLine(icon: "folder", text: "Finding files · **/*.test.ts", when: "15s")])
        default:
            return (HeaderModel(name: "landing", agent: .antigravity, mood: .working, status: "Writing · Pricing.tsx", prevStatus: "", statusP: 1,
                                prompt: "Redesign the pricing section", pill: nil, elapsed: 247 + Int(t), steps: 22, ctxTokens: 97_000),
                    [ToolLine(icon: "square.and.pencil", text: "Writing · Pricing.tsx", when: "now"),
                     ToolLine(icon: "globe", text: "Web · tailwindcss.com", when: "11s"),
                     ToolLine(icon: "doc.text", text: "Reading · Hero.tsx", when: "24s")])
        }
    }

    static let diff: [DiffLineModel] = [
        .init(kind: .ctx, text: "export const loginSchema = z.object({"),
        .init(kind: .del, text: "  email: z.string(),"),
        .init(kind: .del, text: "  password: z.string(),"),
        .init(kind: .add, text: "  email: z.string().email(),"),
        .init(kind: .add, text: "  password: z.string().min(8),"),
        .init(kind: .ctx, text: "})"),
    ]
}

// MARK: - Island detail views

struct WebAppDetail: View {
    var t: Double
    var body: some View {
        let permP = t < Story.tPermOut ? spring(t, Story.tPerm + 0.05, response: 0.5, damping: 0.86)
                                       : 1 - spring(t, Story.tPermOut, response: 0.45, damping: 1)
        let planP = t < Story.tPerm ? 1 : (t < Story.tDone ? spring(t, Story.tPermOut + 0.1, response: 0.5, damping: 0.9) : 1 - spring(t, Story.tDone, response: 0.45, damping: 1))
        let replyP = t < Story.tPerm ? 1 : spring(t, Story.tPermOut + 0.1, response: 0.5, damping: 0.9)
        let summaryP = spring(t, Story.tDone + 0.05, response: 0.5, damping: 0.86) * (t < Story.tSend + 0.3 ? 1 : 1 - spring(t, Story.tSend + 0.3, response: 0.45, damping: 1))
        let buttonsP = t < Story.tSend + 0.3 ? spring(t, Story.tDone + 0.12, response: 0.5, damping: 0.9) : 1 - spring(t, Story.tSend + 0.3, response: 0.45, damping: 1)
        let todos = Script.todos(t)
        let doneV = springTrack(t, [(0, 1), (4.6, 2), (6.2, 3), (13.2, 4)], response: 0.6, damping: 0.85)

        // copy feedback
        let copied = t < Story.tCopy ? 0 : (t < Story.tCopy + 1.5 ? easeOut(prog(t, Story.tCopy, 0.18)) : 1 - easeOut(prog(t, Story.tCopy + 1.5, 0.2)))
        let copyPress = pressCurve(t, Story.tCopy - 0.08)
        // reply typing
        let typed: String = {
            if t >= Story.tSend { return "" }
            let n = Int(max(0, t - Story.tTypeStart) * 24)
            return String(Story.reply.prefix(n))
        }()
        let focused = t >= 17.05 && t < Story.tSend + 0.1 ? easeOut(prog(t, 17.05, 0.2)) : 0
        let typing = t >= Story.tTypeStart && t < Story.tTypeStart + Double(Story.reply.count) / 24
        let caretOn = focused > 0.5 && (typing || Int(t * 2) % 2 == 0)

        VStack(alignment: .leading, spacing: 0) {
            SessionHeader(m: Script.webHeader(t), t: t)
            if t > Story.tPerm - 0.1 && t < Story.tPermOut + 1.0 {
                PermissionCardView(title: "Wants to edit a file", icon: "pencil", tool: "Edit",
                                   path: "~/code/web-app/src/lib/validation.ts", diff: Script.diff,
                                   allowPressed: pressCurve(t, Story.tAllow), allowHover: t > Story.tAllow - 0.35 && t < Story.tPermOut)
                    .revealed(permP, gap: 11)
            }
            if t > Story.tDone - 0.1 {
                SummaryCardView(text: Story.summary, copied: copied, copyPressed: copyPress,
                                copyHover: t > Story.tCopy - 0.4 && t < Story.tCopy + 0.6)
                    .overlay(alignment: .topTrailing) { copiedToast(t) }
                    .revealed(summaryP, gap: 11)
            }
            PlanCard(todos: todos, doneValue: doneV, t: t)
                .revealed(planP, gap: 11)
            ReplyFieldView(placeholder: t >= Story.tDone && t < Story.tSend ? "Reply to Claude…" : "Queue a message…",
                           text: typed, focused: focused, caretOn: caretOn, sendPressed: pressCurve(t, Story.tSend - 0.05))
                .revealed(replyP, gap: 11)
            HStack {
                Spacer()
                NotchButtonView(title: "Dismiss", style: .subtle)
                NotchButtonView(title: "Open Terminal", icon: "arrow.up.forward.app", style: .primary)
            }
            .revealed(buttonsP, gap: 11)
        }
    }

    /// A small "Copied" label beside the copy button (the app shows it as the button's tooltip).
    private func copiedToast(_ t: Double) -> some View {
        let a = t < Story.tCopy ? 0 : (t < Story.tCopy + 1.3 ? easeOut(prog(t, Story.tCopy + 0.05, 0.25)) : 1 - easeOut(prog(t, Story.tCopy + 1.3, 0.3)))
        return Text("Copied")
            .font(rounded(10, .bold))
            .foregroundStyle(Palette.green)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color(white: 0.13)).overlay(Capsule().stroke(Palette.green.opacity(0.35), lineWidth: 1)))
            .fixedSize()
            .offset(x: -26, y: -13 + CGFloat(4 * (1 - a)))
            .opacity(a)
    }
}

/// 0 -> 1 -> 0 over ~0.25 s: a click.
func pressCurve(_ t: Double, _ at: Double) -> Double {
    let x = t - at
    guard x > 0 && x < 0.32 else { return 0 }
    return x < 0.09 ? easeOut(x / 0.09) : 1 - easeInOut((x - 0.09) / 0.23)
}

struct OtherDetail: View {
    var i: Int
    var t: Double
    var body: some View {
        let (h, lines) = Script.other(i, t)
        VStack(alignment: .leading, spacing: 11) {
            SessionHeader(m: h, t: t)
            RecentList(events: lines)
            ReplyFieldView(placeholder: "Queue a message…", text: "", focused: 0, caretOn: false)
        }
    }
}

struct ExpandedIsland: View {
    var t: Double
    var body: some View {
        let tabsP = spring(t, Story.tTabs, response: 0.5, damping: 0.88)
        let sel = fadeTrack(t, Script.selection, dur: 0.3)
        let agentOf = { (i: Int) in Script.tabs[i].1 }
        VStack(alignment: .leading, spacing: 0) {
            TopBar(agent: agentOf(sel.cur), agentFade: (agentOf(sel.prev), sel.p),
                   sessionCount: t > Story.tTabs ? 4 : 1, countOpacity: clamp01(tabsP))
            if t > Story.tTabs - 0.05 {
                TabsRow(tabs: tabModels(t), selPrev: sel.prev, sel: sel.cur, selP: sel.p)
                    .revealed(tabsP, gap: 12)
            }
            Blend(p: CGFloat(sel.p)) {
                detail(sel.prev).opacity(1 - sel.p)
                detail(sel.cur).opacity(sel.p)
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .frame(width: 520)
    }

    @ViewBuilder private func detail(_ i: Int) -> some View {
        if i == 0 { WebAppDetail(t: t) } else { OtherDetail(i: i, t: t) }
    }

    private func tabModels(_ t: Double) -> [TabModel] {
        let webState: TabState = t >= Story.tDone && t < Story.tSend + 0.05 ? .done : .working
        return [TabModel(name: "web-app", agent: .claude, state: webState),
                TabModel(name: "api", agent: .codex, state: .working),
                TabModel(name: "mobile", agent: .gemini, state: .working),
                TabModel(name: "landing", agent: .antigravity, state: .working)]
    }
}

// MARK: - Island (notch -> compact -> expanded)

struct Island: View {
    var t: Double
    var body: some View {
        let grow = Story.grow(t)
        let exp = Story.expansion(t)
        let width = Story.islandWidth(t)
        let e = clamp01(exp)
        let topR = lerp(8, 14, e), botR = lerp(13, 28, e)
        let compactOpacity = t < Story.tExpand ? clamp01((grow - 0.45) / 0.5) : (t < Story.tCollapse ? clamp01(1 - e * 3) : clamp01((0.38 - e) / 0.28))
        let expandedOpacity = t < Story.tCollapse ? clamp01((e - 0.25) / 0.6) : clamp01((e - 0.4) / 0.3)
        let todos = Script.todos(t)
        let done = todos.filter { $0.status == 2 }.count
        let ring = springTrack(t, [(0, 0.25), (4.6, 0.5), (6.2, 0.75), (13.2, 1)], response: 0.6)
        let (_, _, _, mood) = Script.webStatus(t)
        let verb = t < Story.tCollapse ? "Forging" : "Kindling"

        Blend(p: CGFloat(exp)) {
            CompactContent(mood: t < Story.tCollapse ? .working : mood, t: t, done: done, total: 4,
                           ringProgress: CGFloat(ring), verb: verb)
                .opacity(compactOpacity)
            ExpandedIsland(t: t)
                .padding(.horizontal, 14)
                .opacity(expandedOpacity)
                .scaleEffect(0.96 + 0.04 * e, anchor: .top)
        }
        .frame(width: width)
        .background(Color.black)
        .clipShape(NotchShape(topRadius: topR, bottomRadius: botR))
        .shadow(color: .black.opacity(0.55 * e), radius: 22, y: 10)
    }
}

// MARK: - Desktop

struct Wallpaper: View {
    var dim: Double = 0
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.075, green: 0.063, blue: 0.075), Color(red: 0.035, green: 0.031, blue: 0.039)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Palette.orange.opacity(0.17), Palette.emberRed.opacity(0.06), .clear],
                           center: UnitPoint(x: 0.5, y: 0.0), startRadius: 10, endRadius: 520)
                .scaleEffect(x: 1.5, y: 1, anchor: .top)
            RadialGradient(colors: [Color(red: 0.35, green: 0.45, blue: 1).opacity(0.05), .clear],
                           center: UnitPoint(x: 0.1, y: 1.0), startRadius: 10, endRadius: 520)
            Color.black.opacity(dim)
        }
    }
}

struct MenuBar: View {
    /// 0 visible ... 1 hidden. Items slide away from the notch, blur and fade.
    var hide: Double = 0
    var body: some View {
        let h = CGFloat(hide)
        HStack(spacing: 0) {
            // Only items that keep >= 24 pt clear of the compact island (which spans x 267...693).
            HStack(spacing: 19) {
                Text("Terminal").fontWeight(.bold)
                Text("Shell"); Text("Edit"); Text("View")
            }
            .offset(x: -14 * h)
            Spacer()
            HStack(spacing: 17) {
                Image(nsImage: MascotRenderer.statusIcon()).renderingMode(.template)
                Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
                Image(systemName: "switch.2").font(.system(size: 12.5, weight: .semibold))
                Text("Thu 11 Dec  9:41")
            }
            .offset(x: 14 * h)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Color.white.opacity(0.9))
        .blur(radius: 2.5 * h)
        .opacity(1 - hide)
        .padding(.horizontal, 22)
        .frame(height: Story.notchH)
        .background(Color.black.opacity(0.22))
    }
}

struct HardwareNotch: View {
    var body: some View {
        NotchShape(topRadius: 6, bottomRadius: 11)
            .fill(Color.black)
            .frame(width: Story.notchW + 12, height: Story.notchH)
    }
}

// MARK: - Captions

struct Caption: View {
    var kicker: String
    var title: String
    var a: Double   // 0...1 visibility
    var body: some View {
        VStack(spacing: 7) {
            Text(kicker)
                .font(rounded(11, .bold))
                .tracking(1.6)
                .foregroundStyle(Palette.orangeLight)
            Text(title)
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Color.white.opacity(0.94))
        }
        .opacity(a)
        .offset(y: CGFloat(8 * (1 - a)))
        .blur(radius: CGFloat(3 * (1 - a)))
    }
}

enum Captions {
    static let list: [(Double, Double, String, String)] = [
        (3.75, 7.25, "LIVE PROGRESS", "Plan, steps and status, always in view."),
        (7.55, 11.3, "APPROVE FROM THE NOTCH", "Review the diff. Allow or deny in one click."),
        (11.55, 15.0, "EVERY AGENT, ONE ISLAND", "Claude Code · Codex · Gemini · Antigravity"),
        (15.25, 18.95, "REPLY AND COPY", "Grab the summary or answer without switching windows."),
    ]
    static func vis(_ t: Double, _ s: Double, _ e: Double) -> Double {
        if t < s || t > e { return 0 }
        return min(easeOut(prog(t, s, 0.5)), 1 - easeIn(prog(t, e - 0.35, 0.35)))
    }
}

struct IntroTitle: View {
    var t: Double
    var body: some View {
        let a = Captions.vis(t, 0.95, 3.5)
        let b = Captions.vis(t, 1.15, 3.5)
        VStack(spacing: 8) {
            Text("Emberbit")
                .font(rounded(30, .heavy))
                .foregroundStyle(Color.white)
                .opacity(a).offset(y: CGFloat(8 * (1 - a))).blur(radius: CGFloat(3 * (1 - a)))
            Text("Your coding agents, live in the notch.")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Palette.text2)
                .opacity(b).offset(y: CGFloat(8 * (1 - b))).blur(radius: CGFloat(3 * (1 - b)))
        }
    }
}

// MARK: - Closing

struct CommandPill: View {
    var size: CGFloat = 14
    var body: some View {
        HStack(spacing: 9) {
            Text("$").foregroundStyle(Palette.orange)
            Text("brew install --cask js-lover/tap/emberbit").foregroundStyle(Color.white.opacity(0.92))
        }
        .font(mono(size, .medium))
        .padding(.horizontal, size * 1.15)
        .padding(.vertical, size * 0.72)
        .background(
            Capsule().fill(Color.white.opacity(0.06))
                .overlay(Capsule().stroke(Color.white.opacity(0.11), lineWidth: 1))
        )
        .fixedSize()
    }
}

struct Outro: View {
    var t: Double
    private func v(_ d: Double) -> Double { easeOut(prog(t, Story.tOutro + d, 0.7)) }
    var body: some View {
        let s = Story.tOutro
        let mood: MascotMood = t < s + 1.6 ? .happy : .waving
        VStack(spacing: 0) {
            ZStack {
                RadialGradient(colors: [Palette.orange.opacity(0.30), Palette.emberRed.opacity(0.08), .clear],
                               center: .center, startRadius: 4, endRadius: 120)
                    .frame(width: 300, height: 220)
                    .opacity(v(0))
                Mascot(mood: mood, pixel: 8, t: t)
                    .scaleEffect(0.85 + 0.15 * spring(t, s, response: 0.6, damping: 0.7))
                    .opacity(v(0))
            }
            .frame(height: 150)
            Text("Emberbit")
                .font(rounded(50, .heavy))
                .foregroundStyle(Color.white)
                .padding(.top, 6)
                .opacity(v(0.12)).offset(y: CGFloat(10 * (1 - v(0.12))))
            Text("Your coding agents, live in the notch.")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Palette.text2)
                .padding(.top, 4)
                .opacity(v(0.22)).offset(y: CGFloat(10 * (1 - v(0.22))))
            CommandPill()
                .padding(.top, 26)
                .opacity(v(0.4)).offset(y: CGFloat(10 * (1 - v(0.4))))
            Text("Open source · MIT · macOS 14+")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.text3)
                .padding(.top, 14)
                .opacity(v(0.55))
        }
    }
}

// MARK: - Cursor path

enum CursorPath {
    enum P { case pt(CGFloat, CGFloat); case target(String, CGFloat, CGFloat) }
    /// (arrive time, move duration, destination)
    static let keys: [(Double, Double, P)] = [
        (8.3, 0, .pt(860, 600)),
        (9.45, 1.0, .target("allow", 6, 4)),
        (10.75, 0.9, .pt(800, 330)),
        (12.3, 0.85, .target("tab-1", 0, 3)),
        (13.1, 0.6, .target("tab-2", 0, 3)),
        (13.9, 0.6, .target("tab-3", 0, 3)),
        (14.75, 0.7, .target("tab-0", 0, 3)),
        (16.0, 0.85, .target("copy", 2, 3)),
        (17.0, 0.7, .target("reply", -150, 2)),
        (18.5, 0.55, .target("send", 1, 2)),
        (19.6, 0.9, .pt(900, 620)),
    ]
    static let clicks: [Double] = [Story.tAllow, 12.35, 13.15, 13.95, 14.8, Story.tCopy - 0.08, 17.05, Story.tSend - 0.05]
    static let visible = (8.3, 19.6)

    static func resolve(_ p: P, _ anchors: [String: Anchor<CGRect>], _ g: GeometryProxy) -> CGPoint? {
        switch p {
        case let .pt(x, y): return CGPoint(x: x, y: y)
        case let .target(id, dx, dy):
            guard let a = anchors[id] else { return nil }
            let r = g[a]
            return CGPoint(x: r.midX + dx, y: r.midY + dy)
        }
    }

    static func position(_ t: Double, _ anchors: [String: Anchor<CGRect>], _ g: GeometryProxy) -> CGPoint? {
        var idx = 0
        for (i, k) in keys.enumerated() where t >= k.0 - k.1 { idx = i }
        let (arrive, dur, dest) = keys[idx]
        guard let to = resolve(dest, anchors, g) else { return nil }
        if idx == 0 || t >= arrive { return to }
        guard let from = resolve(keys[idx - 1].2, anchors, g) else { return to }
        let p = easeInOut(prog(t, arrive - dur, dur))
        // slight arc for a natural hand motion
        let arc = CGFloat(sin(p * .pi)) * min(40, hypot(to.x - from.x, to.y - from.y) * 0.12)
        return CGPoint(x: lerp(from.x, to.x, p), y: lerp(from.y, to.y, p) - arc)
    }
}

// MARK: - Frame

struct VideoFrame: View {
    var t: Double
    var grain: CGImage?

    var body: some View {
        let outro = easeInOut(prog(t, Story.tOutro - 0.2, 0.9))
        let zoom = 1.0 + 0.045 * easeInOut(prog(t, 2.0, 15.5)) - 0.045 * easeInOut(prog(t, Story.tCollapse, 1.0)) * (t > Story.tCollapse ? 1 : 0)
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                Wallpaper(dim: 0.35 * outro)
                MenuBar(hide: Story.menuHide(t)).opacity(1 - 0.5 * outro)
                HardwareNotch()
                Island(t: t)
            }
            .scaleEffect(zoom, anchor: .top)

            IntroTitle(t: t)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 44)

            ForEach(Array(Captions.list.enumerated()), id: \.offset) { _, c in
                let a = Captions.vis(t, c.0, c.1)
                if a > 0 {
                    Caption(kicker: c.2, title: c.3, a: a)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 40)
                }
            }

            if t > Story.tOutro - 0.1 {
                Outro(t: t)
                    .frame(maxHeight: .infinity, alignment: .center)
                    .padding(.top, 40)
            }

            if let grain {
                Image(decorative: grain, scale: 2).resizable().allowsHitTesting(false)
            }

            Color.black.opacity(1 - easeOut(prog(t, 0, 0.45)))
        }
        .frame(width: Story.size.width, height: Story.size.height)
        .overlayPreferenceValue(TargetKey.self) { anchors in
            GeometryReader { g in
                if t >= CursorPath.visible.0 && t <= CursorPath.visible.1, let pos = CursorPath.position(t, anchors, g) {
                    let pressed = CursorPath.clicks.map { pressCurve(t, $0) }.max() ?? 0
                    CursorArrow(pressed: pressed)
                        .position(x: pos.x + 7, y: pos.y + 10)
                }
            }
        }
        .clipped()
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Grain

enum Grain {
    /// Static luminance noise; breaks up gradient banding after H.264 compression.
    static func make(width: Int, height: Int, alpha: UInt8 = 9) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var rng = SystemRandomNumberGenerator()
        for i in 0..<(width * height) {
            let white = Bool.random(using: &rng)
            let a = UInt8.random(in: 0...alpha, using: &rng)
            let v: UInt8 = white ? a : 0 // premultiplied
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = a
        }
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: cs,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
