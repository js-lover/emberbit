import AppKit
import SwiftUI

// Frame-driven replicas of the island UI (Sources/Emberbit/IslandView.swift). Same fonts, sizes,
// paddings and colors as the app, but every animated value is passed in explicitly so a frame can
// be rendered for any time `t`. Interactive-only pieces (TextField, Menu, ScrollView) are drawn
// as plain views because they don't render offscreen.

func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .rounded) }
func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .monospaced) }

// MARK: - Mascot

/// The real `MascotRenderer.draw` rendered at 1 px per art pixel, then scaled nearest-neighbor so
/// edges stay perfectly crisp at any position or camera zoom.
@MainActor
enum Sprite {
    private static var cache: [String: CGImage] = [:]

    static func image(_ mood: MascotMood, _ frame: Int) -> CGImage {
        let key = "\(mood)-\(frame)"
        if let hit = cache[key] { return hit }
        let r = ImageRenderer(content:
            Canvas { ctx, _ in MascotRenderer.draw(&ctx, p: 1, mood: mood, frame: frame) }
                .frame(width: MascotView.cols, height: MascotView.rows))
        r.scale = 1
        let img = r.cgImage!
        cache[key] = img
        return img
    }
}

struct Mascot: View {
    var mood: MascotMood
    var pixel: CGFloat
    /// Time in seconds; converted to the renderer's frame counter at `fps` (12 like the app).
    var t: Double
    var fps: Double = 12

    var body: some View {
        Image(decorative: Sprite.image(mood, Int(t * fps) + 600), scale: 1)
            .interpolation(.none)
            .resizable()
            .frame(width: MascotView.cols * pixel, height: MascotView.rows * pixel)
    }
}

// MARK: - Spinner (ClaudeSpinnerText, deterministic)

struct SpinnerText: View {
    var verb: String
    var t: Double
    var fontSize: CGFloat = 11.5
    var seed = 0

    var body: some View {
        let phase = (t.truncatingRemainder(dividingBy: 2.6)) / 2.6 * 2.0 - 0.5
        HStack(spacing: 5) {
            EmberSpark(tick: Int(t * 9) &+ seed, size: fontSize)
            Text(verb + "…")
                .font(rounded(fontSize, .semibold))
                .foregroundStyle(
                    LinearGradient(
                        stops: [
                            .init(color: Palette.orange, location: 0),
                            .init(color: Palette.orangeLight, location: 0.35),
                            .init(color: Palette.gold, location: 0.5),
                            .init(color: Palette.orangeLight, location: 0.65),
                            .init(color: Palette.orange, location: 1),
                        ],
                        startPoint: UnitPoint(x: phase - 0.5, y: 0.5),
                        endPoint: UnitPoint(x: phase + 0.5, y: 0.5)
                    )
                )
                .lineLimit(1)
                .fixedSize()
        }
    }
}

// MARK: - Small pieces

struct ProgressRingView: View {
    var progress: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(AngularGradient(colors: [Palette.emberRed, Palette.orange, Palette.gold, Palette.whiteHot],
                                        center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.05, Double(progress)))),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .shadow(color: Palette.orange.opacity(0.55), radius: 2.5)
                .rotationEffect(.degrees(-90))
        }
    }
}

struct AgentTagView: View {
    let kind: AgentKind
    var body: some View {
        if kind != .claude {
            Text(kind.title)
                .font(rounded(8.5, .bold))
                .foregroundStyle(kind.tint)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(kind.tint.opacity(0.18)))
                .fixedSize()
        }
    }
}

enum Pill { case approval, done, waiting }

struct StatusPillView: View {
    let pill: Pill
    var body: some View {
        let (label, color): (String, Color) = {
            switch pill {
            case .approval: return ("needs approval", Palette.yellow)
            case .done: return ("done", Palette.green)
            case .waiting: return ("waiting for you", Palette.yellow)
            }
        }()
        Text(label)
            .font(rounded(9.5, .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .fixedSize()
    }
}

struct CircleIconButton: View {
    let symbol: String
    var size: CGFloat = 20
    var font: CGFloat = 10
    var fg: Color = Palette.text3
    var bg: Color = Color.white.opacity(0.08)
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: font, weight: .bold))
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(Circle().fill(bg))
    }
}

struct NotchButtonView: View {
    enum Style { case primary, subtle, danger }
    let title: String
    var icon: String? = nil
    let style: Style
    var pressed: Double = 0   // 0...1 press depth
    var hover: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
            Text(title).font(rounded(11.5, .bold))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .foregroundStyle(fg)
        .background(Capsule().fill(bg.opacity(hover ? 1 : 0.88)))
        .scaleEffect((hover ? 1.04 : 1) - 0.08 * pressed)
        .fixedSize()
    }
    private var fg: Color {
        switch style { case .primary: .black; case .subtle: Palette.text; case .danger: Palette.red }
    }
    private var bg: Color {
        switch style { case .primary: Palette.orange; case .subtle: Color.white.opacity(0.12); case .danger: Palette.red.opacity(0.16) }
    }
}

/// Two strings cross-fading with a small vertical slide (like `.contentTransition(.opacity)`).
struct XFadeText: View {
    let a: String, b: String
    let p: Double
    var body: some View {
        ZStack(alignment: .leading) {
            if p < 1 { Text(a).opacity(1 - p).offset(y: CGFloat(-4 * p)) }
            Text(b).opacity(p).offset(y: CGFloat(4 * (1 - p)))
        }
    }
}

// MARK: - Compact

struct CompactContent: View {
    var mood: MascotMood
    var t: Double
    var done: Int
    var total: Int
    var ringProgress: CGFloat
    var verb: String
    var notchWidth: CGFloat = 185
    var wing: CGFloat = 112

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Mascot(mood: mood, pixel: 2, t: t)
                HStack(spacing: 4) {
                    ProgressRingView(progress: ringProgress).frame(width: 12, height: 12)
                    Text("\(done)/\(total)")
                        .font(mono(10.5, .bold))
                        .foregroundStyle(Palette.text2)
                }
                Spacer(minLength: 0)
            }
            .frame(width: wing)
            Spacer(minLength: notchWidth)
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                SpinnerText(verb: verb, t: t)
            }
            .frame(width: wing)
            .padding(.trailing, 2)
        }
        .padding(.horizontal, 8)
        .frame(width: notchWidth + wing * 2 + 16, height: 32)
    }
}

// MARK: - Expanded: top bar & tabs

struct TopBar: View {
    var agent: AgentKind
    var agentFade: (AgentKind, Double)? = nil   // previous agent + crossfade progress
    var sessionCount: Int
    var countOpacity: Double = 1
    var notchWidth: CGFloat = 185

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                if let (prev, p) = agentFade, p < 1 { label(prev).opacity(1 - p) }
                label(agent).opacity(agentFade?.1 ?? 1)
            }
            Spacer(minLength: notchWidth + 8)
            HStack(spacing: 6) {
                if sessionCount > 1 {
                    Text("\(sessionCount)")
                        .font(rounded(9.5, .bold))
                        .foregroundStyle(Palette.text2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .opacity(countOpacity)
                }
                CircleIconButton(symbol: "bell", font: 9.5)
                CircleIconButton(symbol: "square.and.pencil", fg: Palette.orangeLight)
                CircleIconButton(symbol: "ellipsis")
            }
        }
        .frame(height: 32)
    }

    @ViewBuilder private func label(_ a: AgentKind) -> some View {
        HStack(spacing: 6) {
            Circle().fill(a.tint).frame(width: 6, height: 6)
            if a == .claude {
                Text("Emberbit").font(rounded(12, .heavy)).foregroundStyle(Palette.orangeLight)
            } else {
                Text(a.title).font(rounded(11.5, .bold)).foregroundStyle(a.tint)
            }
        }
        .fixedSize()
    }
}

enum TabState { case working, attention, done, idle }

struct TabModel {
    var name: String
    var agent: AgentKind
    var state: TabState
}

struct TabsRow: View {
    var tabs: [TabModel]
    /// Selection blend: index of the previous and current selected tab and progress.
    var selPrev: Int
    var sel: Int
    var selP: Double

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, s in
                let w = i == sel ? selP : (i == selPrev ? 1 - selP : 0)
                pill(s, w: w).target("tab-\(i)")
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
    }

    private func pill(_ s: TabModel, w: Double) -> some View {
        let tint = s.agent.tint
        return HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 6, height: 6)
            ZStack(alignment: .leading) {
                Text(s.name).font(rounded(10.5, .bold)).foregroundStyle(Palette.text).opacity(w)
                Text(s.name).font(rounded(10.5, .semibold)).foregroundStyle(Palette.text2).opacity(1 - w)
            }
            .fixedSize()
            if s.agent != .claude {
                Text(s.agent.shortTitle)
                    .font(rounded(8.5, .bold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(tint.opacity(0.16)))
                    .fixedSize()
            }
            Group {
                switch s.state {
                case .attention: Circle().fill(Palette.yellow).frame(width: 6, height: 6)
                case .done: Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Palette.green)
                case .working: Circle().fill(Palette.orange).frame(width: 6, height: 6)
                case .idle: Circle().fill(Palette.text3.opacity(0.6)).frame(width: 5, height: 5)
                }
            }
            .frame(width: 8)
        }
        .fixedSize()
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .padding(.vertical, 4.5)
        .background(
            ZStack {
                Capsule().fill(Palette.card).opacity(1 - w)
                Capsule().fill(tint.opacity(0.16)).opacity(w)
                Capsule().stroke(tint.opacity(0.65 * w), lineWidth: 1)
            }
        )
    }
}

// MARK: - Session header

struct HeaderModel {
    var name: String
    var agent: AgentKind
    var mood: MascotMood
    var status: String
    var prevStatus: String
    var statusP: Double
    var prompt: String
    var pill: Pill?
    var pillP: Double = 1
    var elapsed: Int
    var elapsedDone = false
    var steps: Int
    var ctxTokens: Int
    var canInterrupt = true
}

struct SessionHeader: View {
    var m: HeaderModel
    var t: Double

    var body: some View {
        let tint = m.agent.tint
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(RadialGradient(colors: [tint.opacity(0.24), .clear], center: .center, startRadius: 2, endRadius: 44))
                Mascot(mood: m.mood, pixel: 3.5, t: t)
            }
            .frame(width: 72, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(m.name)
                        .font(rounded(14, .bold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    AgentTagView(kind: m.agent)
                    if let pill = m.pill {
                        StatusPillView(pill: pill)
                            .opacity(m.pillP)
                            .scaleEffect(0.9 + 0.1 * m.pillP, anchor: .leading)
                    }
                }
                XFadeText(a: m.prevStatus, b: m.status, p: m.statusP)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
                Text("“\(m.prompt)”")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 6) {
                    Text(String(format: "%d:%02d", m.elapsed / 60, m.elapsed % 60))
                        .font(mono(13, .semibold))
                        .foregroundStyle(m.elapsedDone ? Palette.green : Palette.text)
                    if m.canInterrupt {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 7.5, weight: .heavy))
                            .foregroundStyle(Palette.red)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(Palette.red.opacity(0.16)))
                    }
                }
                HStack(spacing: 6) {
                    Text("\(m.steps) steps")
                        .font(rounded(10, .medium))
                        .foregroundStyle(Palette.text3)
                    ContextGaugeView(tokens: m.ctxTokens, window: 200_000)
                }
            }
        }
    }
}

struct ContextGaugeView: View {
    let tokens: Int
    let window: Int
    var body: some View {
        let frac = min(1, Double(tokens) / Double(max(1, window)))
        let color = frac < 0.5 ? Palette.green : (frac < 0.8 ? Palette.yellow : Palette.red)
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(color).frame(width: max(2, 34 * frac))
            }
            .frame(width: 34, height: 4)
            Text("\(tokens / 1000)k")
                .font(mono(9.5, .semibold))
                .foregroundStyle(Palette.text3)
        }
    }
}

// MARK: - Plan

struct TodoModel {
    var content: String
    var active: String
    /// 0 pending, 1 in progress, 2 completed
    var status: Int
    /// 0...1 progress of the latest status change (for the check pop).
    var changeP: Double = 1
}

struct PlanCard: View {
    var todos: [TodoModel]
    var doneValue: Double   // animated count for the bar
    var t: Double

    var body: some View {
        let done = todos.filter { $0.status == 2 }.count
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("PLAN")
                    .font(rounded(11, .heavy))
                    .foregroundStyle(Palette.text3)
                Spacer()
                Text("\(done)/\(todos.count)")
                    .font(mono(11, .bold))
                    .foregroundStyle(Palette.text2)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.emberRed, Palette.orange, Palette.gold], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: Palette.orange.opacity(0.45), radius: 3)
                        .frame(width: max(6, g.size.width * CGFloat(doneValue) / CGFloat(max(1, todos.count))))
                }
            }
            .frame(height: 5)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(todos.enumerated()), id: \.offset) { _, td in row(td) }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
    }

    private func row(_ td: TodoModel) -> some View {
        HStack(spacing: 8) {
            ZStack {
                switch td.status {
                case 2:
                    let pop = td.changeP
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
                        .scaleEffect(0.6 + 0.4 * spring(pop, 0, response: 0.35, damping: 0.55))
                        .opacity(clamp01(pop * 3))
                case 1:
                    Image(systemName: "circle.dotted.circle").foregroundStyle(Palette.orange)
                        .opacity(0.55 + 0.45 * (0.5 + 0.5 * cos(t * 2 * .pi / 1.4)))
                default:
                    Image(systemName: "circle").foregroundStyle(Palette.text3)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 14)
            Text(td.status == 1 ? td.active : td.content)
                .font(.system(size: 12, weight: td.status == 1 ? .semibold : .regular))
                .foregroundStyle(td.status == 2 ? Palette.text3 : (td.status == 1 ? Palette.text : Palette.text2))
                .strikethrough(td.status == 2, color: Palette.text3)
                .lineLimit(1)
        }
    }
}

// MARK: - Recent tool lines

struct ToolLine { var icon: String; var text: String; var when: String }

struct RecentList: View {
    var events: [ToolLine]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { i, e in
                HStack(spacing: 8) {
                    Image(systemName: e.icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(i == 0 ? Palette.orange : Palette.text3)
                        .frame(width: 16)
                    Text(e.text)
                        .font(.system(size: 11.5, weight: i == 0 ? .semibold : .regular))
                        .foregroundStyle(i == 0 ? Palette.text : Palette.text2)
                        .lineLimit(1)
                    Spacer()
                    Text(e.when)
                        .font(mono(10))
                        .foregroundStyle(Palette.text3)
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
    }
}

// MARK: - Permission + diff

enum DiffKind { case add, del, ctx }
struct DiffLineModel { var kind: DiffKind; var text: String }

struct DiffBlock: View {
    var lines: [DiffLineModel]
    var body: some View {
        let adds = lines.filter { $0.kind == .add }.count
        let dels = lines.filter { $0.kind == .del }.count
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: 6) {
                    Text(line.kind == .add ? "+" : (line.kind == .del ? "−" : " "))
                        .foregroundStyle(line.kind == .add ? Palette.green : (line.kind == .del ? Palette.red : Palette.text3))
                        .frame(width: 8)
                    Text(line.text.isEmpty ? " " : line.text)
                        .foregroundStyle(line.kind == .ctx ? Palette.text3 : Palette.text.opacity(0.92))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(mono(10.5))
                .padding(.horizontal, 7)
                .padding(.vertical, 1.5)
                .background(line.kind == .add ? Palette.green.opacity(0.13) : (line.kind == .del ? Palette.red.opacity(0.13) : .clear))
            }
            HStack(spacing: 8) {
                Spacer()
                if adds > 0 { Text("+\(adds)").foregroundStyle(Palette.green) }
                if dels > 0 { Text("−\(dels)").foregroundStyle(Palette.red) }
            }
            .font(mono(10, .semibold))
            .padding(.horizontal, 7)
            .padding(.top, 4)
        }
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct PermissionCardView: View {
    var title: String
    var icon: String
    var tool: String
    var path: String
    var diff: [DiffLineModel]
    var allowPressed: Double = 0
    var allowHover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Palette.orange))
                Text(title)
                    .font(rounded(13, .bold))
                    .foregroundStyle(Palette.text)
                Spacer()
                Text(tool)
                    .font(mono(10, .semibold))
                    .foregroundStyle(Palette.text3)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(path)
                    .font(mono(10.5, .medium))
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
                DiffBlock(lines: diff)
            }
            HStack(spacing: 7) {
                NotchButtonView(title: "Deny", style: .danger)
                NotchButtonView(title: "Terminal", icon: "arrow.up.forward.app", style: .subtle)
                Spacer(minLength: 0)
                NotchButtonView(title: "Always allow", style: .subtle)
                NotchButtonView(title: "Allow", icon: "checkmark", style: .primary, pressed: allowPressed, hover: allowHover)
                    .target("allow")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.orange.opacity(0.45), lineWidth: 1))
        )
    }
}

// MARK: - Summary + reply

struct SummaryCardView: View {
    var text: String
    var copied: Double      // 0...1 crossfade doc.on.doc -> checkmark
    var copyPressed: Double = 0
    var copyHover = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.bubble.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.green)
                .padding(.top, 2)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.text.opacity(0.88))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.08 + (copyHover ? 0.06 : 0) + 0.02 * copied))
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(copyHover ? Palette.text : Palette.text2)
                        .opacity(1 - copied)
                        .scaleEffect(1 - 0.4 * copied)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.green)
                        .opacity(copied)
                        .scaleEffect(0.6 + 0.4 * copied)
                }
                .frame(width: 24, height: 24)
                .scaleEffect(1 - 0.1 * copyPressed)
                .target("copy")
                CircleIconButton(symbol: "chevron.down", size: 24, font: 9.5, fg: Palette.text2)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.green.opacity(0.08)))
    }
}

struct ReplyFieldView: View {
    var placeholder: String
    var text: String
    var focused: Double
    var caretOn: Bool
    var sendPressed: Double = 0

    var body: some View {
        let canSend = !text.isEmpty
        HStack(spacing: 8) {
            Image(systemName: "paperclip")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.text3)
            HStack(spacing: 1) {
                if text.isEmpty {
                    if focused > 0.5 && caretOn { caret }
                    Text(placeholder).foregroundStyle(Palette.text3)
                } else {
                    Text(text).foregroundStyle(Palette.text)
                    if caretOn { caret }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .frame(height: 16)
            Image(systemName: "arrow.up")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 22, height: 22)
                .background(Circle().fill(canSend ? Palette.orange : Palette.text3))
                .scaleEffect(1 - 0.12 * sendPressed)
                .target("send")
        }
        .padding(.leading, 12)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
        .background(
            ZStack {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1).opacity(1 - focused)
                Capsule().stroke(Palette.orange.opacity(0.6), lineWidth: 1).opacity(focused)
            }
        )
        .target("reply")
    }

    private var caret: some View {
        Rectangle().fill(Palette.text).frame(width: 1.2, height: 14)
    }
}

// MARK: - Cursor

struct CursorArrow: View {
    var pressed: Double = 0
    var body: some View {
        Canvas { ctx, _ in
            var p = Path()
            p.move(to: CGPoint(x: 1, y: 1))
            p.addLine(to: CGPoint(x: 1, y: 17.5))
            p.addLine(to: CGPoint(x: 5.1, y: 13.6))
            p.addLine(to: CGPoint(x: 7.9, y: 20))
            p.addLine(to: CGPoint(x: 10.6, y: 18.9))
            p.addLine(to: CGPoint(x: 7.9, y: 12.6))
            p.addLine(to: CGPoint(x: 13.4, y: 12.6))
            p.closeSubpath()
            ctx.fill(p, with: .color(.black))
            ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
        }
        .frame(width: 16, height: 22)
        .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1.5)
        .scaleEffect(1 - 0.12 * pressed, anchor: .topLeading)
    }
}
