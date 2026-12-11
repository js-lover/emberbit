import SwiftUI

enum Palette {
    /// Ember accent, matched to the mascot's core (see MascotRenderer.ember).
    static let orange = Color(red: 1.0, green: 0.478, blue: 0.184)      // #FF7A2F ember orange
    static let orangeLight = Color(red: 1.0, green: 0.659, blue: 0.4)   // #FFA866
    /// Ember glow ramp used by spinners and progress: deep red -> orange -> gold -> white-hot.
    static let emberRed = Color(red: 0.851, green: 0.227, blue: 0.118)  // #D93A1E
    static let gold = Color(red: 1.0, green: 0.788, blue: 0.29)         // #FFC94A hot gold
    static let whiteHot = Color(red: 1.0, green: 0.945, blue: 0.788)    // #FFF1C9
    static let green = Color(red: 0.49, green: 0.85, blue: 0.56)
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.36)
    static let red = Color(red: 1.0, green: 0.45, blue: 0.42)
    static let text = Color.white
    static let text2 = Color.white.opacity(0.62)
    static let text3 = Color.white.opacity(0.38)
    static let card = Color.white.opacity(0.07)
}

// MARK: - Shape

struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = topRadius, b = bottomRadius
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

private struct SizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

// MARK: - Root

struct IslandRoot: View {
    @ObservedObject var ctl: NotchController
    @ObservedObject var store: SessionStore
    @ObservedObject var system = SystemState.shared
    @AppStorage(L10n.defaultsKey) private var appLanguage = "system" // re-render on UI language change

    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(width: NotchController.windowSize.width, height: NotchController.windowSize.height, alignment: .top)
        .environment(\.animationsPaused, system.away)
    }

    private var topR: CGFloat { ctl.mode == .expanded ? 14 : 8 }
    private var botR: CGFloat { ctl.mode == .expanded ? 28 : 13 }

    private var attention: Bool {
        !store.permissions.isEmpty || store.sessions.values.contains { $0.activity.isAttention }
    }

    @ViewBuilder
    private var island: some View {
        let geo = ctl.geo
        ZStack(alignment: .top) {
            switch ctl.mode {
            case .hidden:
                Color.clear
                    .frame(width: geo.hasNotch ? geo.notchWidth - 6 : 120, height: geo.notchHeight)
            case .compact:
                CompactView(store: store, geo: geo, leftWing: ctl.leftWing, rightWing: ctl.rightWing)
                    .padding(.horizontal, topR)
                    .frame(width: ctl.compactSize.width + topR * 2, height: geo.notchHeight)
                    .transition(.identity)
            case .expanded:
                ExpandedView(store: store, ctl: ctl, geo: geo)
                    .padding(.horizontal, topR)
                    .frame(width: NotchGeometry.expandedWidth + topR * 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .background(Color.black)
        .clipShape(NotchShape(topRadius: topR, bottomRadius: botR))
        .overlay {
            if attention && ctl.mode == .compact {
                PulsingStroke(topR: topR, botR: botR)
            }
        }
        .opacity(ctl.mode == .hidden && !geo.hasNotch ? 0 : 1)
        .shadow(color: .black.opacity(ctl.mode == .expanded ? 0.55 : 0), radius: 22, y: 10)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { ctl.islandSize = $0 }
        .offset(x: ctl.mode == .compact ? ctl.compactOffset : 0)
        .contentShape(Rectangle())
        .onTapGesture { if ctl.mode == .compact { ctl.togglePeek() } }
    }
}

private struct PulsingStroke: View {
    let topR: CGFloat
    let botR: CGFloat
    @State private var on = false
    var body: some View {
        NotchShape(topRadius: topR, bottomRadius: botR)
            .stroke(Palette.orange, lineWidth: 1.5)
            .opacity(on ? 0.9 : 0.15)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

// MARK: - Compact

struct CompactView: View {
    @ObservedObject var store: SessionStore
    let geo: NotchGeometry
    let leftWing: CGFloat
    let rightWing: CGFloat

    var body: some View {
        let s = store.compactDisplayed
        let mood = s?.activity.mood ?? .idle
        let pixel = max(1.4, min(2, floor((geo.notchHeight - 4) / 13 * 4) / 4))
        let activeSessions = store.tabs.filter { $0.activity != .idle }
        let showDots = activeSessions.count > 1 && rightWing >= 70
        let dotsReserve: CGFloat = showDots ? min(36, CGFloat(min(activeSessions.count, 4)) * 7 + (activeSessions.count > 4 ? 14 : 6)) : 4
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                MascotView(mood: mood, pixel: pixel, fps: (s?.activity.isWorking ?? false) || mood == .alert ? 12 : 6)
                if leftWing >= 88 { LeftMeta(session: s) }
                Spacer(minLength: 0)
            }
            .frame(width: leftWing)
            if geo.hasNotch { Spacer(minLength: geo.notchWidth) }
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                RightStatus(session: s, hasPermission: store.permissions.contains { $0.questions.isEmpty },
                            maxWidth: max(20, rightWing - dotsReserve))
                if showDots {
                    MultiAgentDots(sessions: activeSessions, permissions: store.permissions)
                }
            }
            .frame(width: rightWing)
            .padding(.trailing, 2)
        }
        .clipped()
    }
}

/// Colored micro-dots for concurrent active sessions so multiple agents (Claude, Antigravity, Codex, Gemini)
/// are visible at a glance without cluttering the compact notch.
struct MultiAgentDots: View {
    let sessions: [Session]
    let permissions: [PendingPermission]
    var maxDots = 4

    var body: some View {
        HStack(spacing: 3) {
            ForEach(sessions.prefix(maxDots)) { s in
                let urgent = s.activity.isAttention || permissions.contains { $0.sessionId == s.id }
                let done = s.activity == .done
                Circle()
                    .fill(done ? Palette.green : s.agentKind.tint)
                    .frame(width: urgent ? 6.5 : 5, height: urgent ? 6.5 : 5)
                    .overlay {
                        if urgent {
                            Circle().stroke(Palette.yellow.opacity(0.9), lineWidth: 1)
                        }
                    }
            }
            if sessions.count > maxDots {
                Text("+\(sessions.count - maxDots)")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.text2)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

/// Left wing, next to the mascot: plan progress when there is a plan, otherwise elapsed time.
struct LeftMeta: View {
    let session: Session?
    var body: some View {
        if let s = session, !s.todos.isEmpty {
            HStack(spacing: 4) {
                ProgressRing(done: s.doneTodos, total: s.todos.count, showLabel: false)
                    .frame(width: 12, height: 12)
                Text("\(s.doneTodos)/\(s.todos.count)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Palette.text2)
            }
        } else if let s = session, let start = s.startedAt, s.activity != .idle {
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                let secs = Int((s.finishedAt ?? tl.date).timeIntervalSince(start))
                Text(String(format: "%d:%02d", secs / 60, secs % 60))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.text3)
            }
        }
    }
}

/// Right wing: Claude-style spinner while working, or a short state label — sized to fit `maxWidth`.
struct RightStatus: View {
    let session: Session?
    let hasPermission: Bool
    var maxWidth: CGFloat = 120

    var body: some View {
        Group {
            if hasPermission || session?.activity == .needsPermission {
                label(L("Onay lazım", "Needs approval"), color: Palette.orange) { PulseBadge(symbol: "exclamationmark", color: Palette.orange).frame(width: 16, height: 16) }
            } else if session?.activity == .waitingInput {
                label(L("Seni bekliyor", "Waiting for you"), color: Palette.yellow) { PulseBadge(symbol: "questionmark", color: Palette.yellow).frame(width: 16, height: 16) }
            } else if session?.activity == .done {
                label(L("Bitti", "Done"), color: Palette.green) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.green)
                }
            } else if session?.activity.isWorking == true {
                ClaudeSpinnerText(seed: abs(session?.id.hashValue ?? 0) % 997, fontSize: 11.5, maxWidth: maxWidth)
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .animation(.spring(response: 0.35), value: session?.activity)
    }

    @ViewBuilder
    private func label<I: View>(_ text: String, color: Color, @ViewBuilder icon: () -> I) -> some View {
        let fits = TextMetrics.width(text, size: 11.5, weight: .bold) + 21 <= maxWidth
        HStack(spacing: 5) {
            icon()
            if fits {
                Text(text)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

struct PulseBadge: View {
    let symbol: String
    let color: Color
    @State private var big = false
    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.25)).scaleEffect(big ? 1.25 : 0.8)
            Circle().fill(color).frame(width: 15, height: 15)
            Image(systemName: symbol).font(.system(size: 9, weight: .black)).foregroundStyle(.black)
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { big = true } }
    }
}

struct ProgressRing: View {
    let done: Int
    let total: Int
    var showLabel = true
    private var progress: CGFloat { total == 0 ? 0 : CGFloat(done) / CGFloat(total) }
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(AngularGradient(colors: [Palette.emberRed, Palette.orange, Palette.gold, Palette.whiteHot],
                                        center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.05, progress))),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .shadow(color: Palette.orange.opacity(0.55), radius: 2.5)
                .rotationEffect(.degrees(-90))
                .animation(.spring, value: done)
            if showLabel {
                Text("\(done)")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.text)
            }
        }
        .frame(minWidth: 10, minHeight: 10)
    }
}

/// An ember swirling around a 3x3 ring: white-hot head, trail cooling to gold, orange, deep red.
struct PixelSpinner: View {
    @Environment(\.animationsPaused) private var paused
    private static let trail: [Color] = [Palette.whiteHot, Palette.gold, Palette.orange,
                                         Palette.emberRed.opacity(0.85), Palette.emberRed.opacity(0.4)]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: paused)) { tl in
            let f = Int(tl.date.timeIntervalSinceReferenceDate * 10) % 8
            let spots: [(Int, Int)] = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]
            Canvas { ctx, _ in
                // a faint coal in the middle
                ctx.fill(Path(CGRect(x: 5, y: 5, width: 4, height: 4)),
                         with: .color(Palette.emberRed.opacity(f % 4 == 0 ? 0.35 : 0.22)))
                for i in 0..<8 {
                    let age = (f - i + 8) % 8
                    guard age < Self.trail.count else { continue }
                    let (x, y) = spots[i]
                    ctx.fill(Path(CGRect(x: CGFloat(x) * 5, y: CGFloat(y) * 5, width: 4, height: 4)), with: .color(Self.trail[age]))
                }
            }
            .frame(width: 14, height: 14)
        }
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var ctl: NotchController
    @ObservedObject var limits = UsageLimits.shared
    @ObservedObject var quiet = QuietState.shared
    let geo: NotchGeometry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            if ctl.composing {
                NewChatComposer(store: store, ctl: ctl)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if store.sessions.count > 1 {
                SessionTabs(store: store)
            }
            if let s = store.displayed,
               s.activity != .idle || !store.permissions(for: s.id).isEmpty || store.sessions.count == 1 || store.selectedId == s.id {
                SessionDetail(session: s, store: store, ctl: ctl)
                    .id(s.id)
                    .transition(.opacity)
            } else {
                EmptyStateView(store: store, recent: store.primary)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: store.displayed?.id)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .modifier(ImageDropModifier(ctl: ctl))
        .onAppear { limits.refresh() }
    }

    private var topBar: some View {
        let shownAgent = store.displayed?.agentKind
        let showUsage = UsageLimits.shouldShowChip(enabled: limits.enabled, hasData: limits.hasData, agent: shownAgent)
        return HStack(spacing: 6) {
            Circle().fill(shownAgent?.tint ?? Palette.orange).frame(width: 6, height: 6)
            if showUsage {
                UsageChip()
            } else if let shownAgent, shownAgent != .claude {
                Text(shownAgent.title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(shownAgent.tint)
                    .lineLimit(1)
            } else {
                Text("Emberbit")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.orangeLight)
                    .lineLimit(1)
            }
            Spacer(minLength: geo.hasNotch ? geo.notchWidth + 8 : 10)
            HStack(spacing: 6) {
                if store.sessions.count > 1 {
                    Text("\(store.sessions.count)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.text2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .help(L("\(store.sessions.count) oturum\(cycleHint)", "\(store.sessions.count) sessions\(cycleHint)"))
                }
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { quiet.toggleMute() }
                } label: {
                    Image(systemName: quiet.isMuted ? "bell.slash.fill" : "bell")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(quiet.isMuted ? Palette.yellow : Palette.text3)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(quiet.isMuted ? Palette.yellow.opacity(0.16) : Color.white.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(quiet.statusText ?? L("Ses ve bildirimleri sessize al", "Mute sounds and notifications"))

                Button {
                    withAnimation(.spring(response: 0.3)) { ctl.setComposing(!ctl.composing) }
                } label: {
                    Image(systemName: ctl.composing ? "xmark" : "square.and.pencil")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ctl.composing ? Palette.text2 : Palette.orangeLight)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L("Yeni sohbet başlat", "Start a new chat"))

                Menu {
                    if quiet.isMuted {
                        Button(L("Sessizden çıkar", "Unmute alerts")) { quiet.clearMute() }
                    } else {
                        Button(L("1 saat sessize al", "Mute for 1 hour")) { quiet.mute(forMinutes: 60) }
                        Button(L("Sessize al (DND)", "Mute alerts (DND)")) { quiet.toggleMute() }
                    }
                    if store.hasIdleSessions {
                        Divider()
                        Button(L("Boşta sekmeleri temizle", "Clear idle tabs")) { store.clearIdle() }
                    }
                    Divider()
                    Button(L("İstatistikler", "Statistics")) {
                        NotificationCenter.default.post(name: .emberbitOpenStats, object: nil)
                    }
                    Button(L("Ayarlar…", "Settings…")) {
                        NotificationCenter.default.post(name: .emberbitOpenSettings, object: nil)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.text3)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .contentShape(Circle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 20, height: 20)
                .help(L("Hızlı menü", "Quick menu"))
            }
        }
        .frame(height: geo.notchHeight)
        .onAppear { quiet.refresh() }
    }

    private var cycleHint: String {
        guard let b = HotKeyAction.next.current() else { return "" }
        return " · " + b.display
    }
}

/// Horizontally scrollable session tabs; click to show, double-click to open host app, hover × to close.
struct SessionTabs: View {
    @ObservedObject var store: SessionStore

    var body: some View {
        let shownId = store.displayed?.id
        let list = store.tabs
        let nameCounts = Dictionary(grouping: list, by: \.name).mapValues(\.count)
        let mixedAgents = Set(list.map(\.agentKind)).count > 1
        let showNav = list.count > 3

        HStack(spacing: 4) {
            if showNav {
                navButton("chevron.left", step: -1, help: L("Önceki oturum", "Previous session"))
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(list) { s in
                            let selected = s.id == shownId
                            let hasPermission = store.permissions.contains { $0.sessionId == s.id }
                            let duplicateName = (nameCounts[s.name] ?? 0) > 1
                            let showTag = s.agentKind != .claude || (duplicateName && mixedAgents)
                            SessionTabPill(
                                session: s,
                                selected: selected,
                                hasPermission: hasPermission,
                                showTag: showTag,
                                onSelect: { withAnimation(.spring(response: 0.28)) { store.select(s.id) } },
                                onOpen: { store.focusTerminal(for: s) },
                                onClose: { withAnimation(.easeOut(duration: 0.2)) { store.remove(s.id) } }
                            )
                            .id(s.id)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .onAppear {
                    if let shownId { proxy.scrollTo(shownId, anchor: .center) }
                }
                .onChange(of: shownId) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
            if showNav {
                navButton("chevron.right", step: 1, help: L("Sonraki oturum", "Next session"))
            }
        }
    }

    private func navButton(_ symbol: String, step: Int, help: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.28)) { _ = store.cycleSelection(step) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Palette.text3)
                .frame(width: 18, height: 22)
                .background(Capsule().fill(Color.white.opacity(0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct SessionTabPill: View {
    let session: Session
    let selected: Bool
    let hasPermission: Bool
    let showTag: Bool
    let onSelect: () -> Void
    let onOpen: () -> Void
    let onClose: () -> Void
    @State private var hover = false

    private var canQuickClose: Bool { !session.activity.isWorking && !hasPermission }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(session.agentKind.tint)
                .frame(width: 6, height: 6)
            Text(session.name)
                .font(.system(size: 10.5, weight: selected ? .bold : .semibold, design: .rounded))
                .foregroundStyle(selected ? Palette.text : Palette.text2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 115, alignment: .leading)
            if showTag {
                Text(session.agentKind.shortTitle)
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(session.agentKind.tint)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(session.agentKind.tint.opacity(0.16)))
                    .fixedSize()
            }
            if hover && canQuickClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 7.5, weight: .heavy))
                        .foregroundStyle(Palette.text2)
                        .frame(width: 13, height: 13)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L("Sekmeyi kapat", "Close tab"))
            } else {
                TabBadge(activity: session.activity, hasPermission: hasPermission)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .padding(.vertical, 4.5)
        .background(
            Capsule().fill(selected ? session.agentKind.tint.opacity(0.16) : Palette.card)
                .overlay(Capsule().stroke(selected ? session.agentKind.tint.opacity(0.65) : .clear, lineWidth: 1))
        )
        .contentShape(Capsule())
        .onHover { hover = $0 }
        .onTapGesture(count: 2, perform: onOpen)
        .onTapGesture(perform: onSelect)
        .contextMenu {
            Button(session.openAppLabel, action: onOpen)
            Button(L("Sekmeyi kapat", "Close tab"), role: .destructive, action: onClose)
        }
        .help(L("Tıkla: göster · Çift tıkla: \(session.targetAppName) aç", "Click: show · Double-click: open \(session.targetAppName)"))
    }
}

struct TabBadge: View {
    let activity: Activity
    let hasPermission: Bool
    var body: some View {
        Group {
            if hasPermission || activity.isAttention {
                Circle().fill(Palette.yellow).frame(width: 6, height: 6)
            } else if activity == .done {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Palette.green)
            } else if activity.isWorking {
                Circle().fill(Palette.orange).frame(width: 6, height: 6)
            } else {
                Circle().fill(Palette.text3.opacity(0.6)).frame(width: 5, height: 5)
            }
        }
        .frame(width: 8)
    }
}

/// Layout decisions for `SessionDetail` — pure and unit-tested to keep the island calm and focused.
enum SessionDetailLayout {
    /// Hide secondary progress / chat cards while a permission or question card needs the user's decision.
    static func showSecondaryCards(hasPendingCard: Bool) -> Bool { !hasPendingCard }

    /// Keep the finished summary (with copy & expand) visible while done or idle until the next prompt or dismiss.
    static func showSummaryCard(activity: Activity, summary: String, hasPendingCard: Bool) -> Bool {
        !hasPendingCard && !summary.isEmpty && (activity == .done || activity == .idle)
    }

    /// Merge the done summary and last reply into a single card when the summary card is shown.
    static func showSeparateRecentChat(activity: Activity, summary: String, hasPendingCard: Bool) -> Bool {
        guard !hasPendingCard else { return false }
        return !showSummaryCard(activity: activity, summary: summary, hasPendingCard: hasPendingCard)
    }
}

struct SessionDetail: View {
    let session: Session
    @ObservedObject var store: SessionStore
    @ObservedObject var ctl: NotchController

    var body: some View {
        let pending = store.permissions(for: session.id)
        let hasPendingCard = !pending.isEmpty
        let showSecondary = SessionDetailLayout.showSecondaryCards(hasPendingCard: hasPendingCard)
        let showSummary = SessionDetailLayout.showSummaryCard(activity: session.activity, summary: session.summary, hasPendingCard: hasPendingCard)
        let showRecentChat = SessionDetailLayout.showSeparateRecentChat(activity: session.activity, summary: session.summary, hasPendingCard: hasPendingCard)

        VStack(alignment: .leading, spacing: 11) {
            header
            ForEach(pending.prefix(1)) { p in
                Group {
                    if p.questions.isEmpty {
                        PermissionCard(permission: p, store: store)
                    } else {
                        QuestionCard(permission: p, store: store, ctl: ctl)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if showSummary {
                SummaryCard(text: session.summary, rawText: session.lastMessage, turns: session.recentTurns)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if showSecondary {
                if !session.todos.isEmpty {
                    TodoListView(todos: session.todos)
                } else if !session.recent.isEmpty {
                    RecentListView(events: session.recent)
                }
            }
            if showRecentChat {
                RecentChatCard(turns: session.recentTurns, showPreview: true)
            }
            if session.canQuickReply && !hasPendingCard {
                QuickReplyField(sessionId: session.id, store: store, ctl: ctl)
            }
            if session.activity == .waitingInput || session.activity == .done || (session.activity == .needsPermission && !hasPendingCard) {
                HStack {
                    Spacer()
                    if session.activity == .done {
                        NotchButton(title: L("Kapat", "Dismiss"), style: .subtle) { store.dismiss(session.id) }
                    }
                    NotchButton(title: session.openAppLabel, icon: "arrow.up.forward.app", style: .primary) {
                        store.focusTerminal(for: session)
                    }
                }
            }
        }
    }

    private var header: some View {
        let tint = session.agentKind.tint
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(RadialGradient(colors: [tint.opacity(0.24), .clear], center: .center, startRadius: 2, endRadius: 44))
                MascotView(mood: session.activity.mood, pixel: 3.5)
            }
            .frame(width: 72, height: 54)
            .overlay(alignment: .bottom) { SubagentMascots(agents: session.activeSubagents).offset(y: 8) }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.name)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    AgentTag(agent: session.agent)
                    StatusPill(activity: session.activity)
                }
                Text(session.statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: session.statusText)
                if !session.prompt.isEmpty {
                    Text("“\(session.prompt)”")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 6) {
                    if let start = session.startedAt {
                        ElapsedText(start: start, end: session.finishedAt)
                    }
                    if session.canInterrupt {
                        Button { store.interrupt(session.id) } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 7.5, weight: .heavy))
                                .foregroundStyle(Palette.red)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Palette.red.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                        .help(L("Görevi durdur (Ctrl+C / Esc)", "Interrupt task (Ctrl+C / Esc)"))
                        .contextMenu {
                            Button(L("Durdu olarak işaretle", "Mark as stopped")) { store.dismiss(session.id) }
                        }
                    } else if session.activity.isWorking {
                        Button { store.dismiss(session.id) } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .heavy))
                                .foregroundStyle(Palette.text3)
                                .frame(width: 18, height: 18)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help(L("Takılı kaldıysa: bu oturumu durdu olarak işaretle", "If it's stuck: mark this session as stopped"))
                    }
                }
                if session.toolCount > 0 || session.contextTokens > 0 {
                    HStack(spacing: 6) {
                        if session.toolCount > 0 {
                            Text(L("\(session.toolCount) adım", L10n.count(session.toolCount, "step")))
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(Palette.text3)
                        }
                        if session.contextTokens > 0 {
                            ContextGauge(tokens: session.contextTokens, window: session.contextWindow)
                        }
                    }
                }
            }
        }
    }
}

struct StatusPill: View {
    let activity: Activity

    /// Only show a pill for high-signal states; working states are already described by `statusText` right below.
    static func shouldShow(for activity: Activity) -> Bool {
        switch activity {
        case .waitingInput, .needsPermission, .done: return true
        default: return false
        }
    }

    var body: some View {
        if Self.shouldShow(for: activity) {
            let (label, color): (String, Color) = {
                switch activity {
                case .waitingInput: return (L("seni bekliyor", "waiting for you"), Palette.yellow)
                case .needsPermission: return (L("onay lazım", "needs approval"), Palette.yellow)
                case .done: return (L("bitti", "done"), Palette.green)
                default: return ("", Palette.text3)
                }
            }()
            Text(label)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(color.opacity(0.16)))
        }
    }
}

struct ElapsedText: View {
    let start: Date
    let end: Date?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let secs = Int((end ?? tl.date).timeIntervalSince(start))
            Text(secs >= 3600 ? String(format: "%d:%02d:%02d", secs / 3600, secs / 60 % 60, secs % 60)
                              : String(format: "%d:%02d", secs / 60, secs % 60))
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(end == nil ? Palette.text : Palette.green)
        }
    }
}

// MARK: - Permission card

struct PermissionCard: View {
    let permission: PendingPermission
    @ObservedObject var store: SessionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: permission.icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Palette.orange))
                Text(permission.title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.text)
                Spacer()
                Text(permission.toolName)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.text3)
            }
            if !permission.diff.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(permission.detail)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                        .truncationMode(.head)
                    DiffView(lines: permission.diff)
                }
            } else if !permission.detail.isEmpty {
                Text(permission.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.text.opacity(0.88))
                    .lineLimit(4)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
            }
            HStack(spacing: 7) {
                if permission.terminalOnly {
                    Spacer()
                    NotchButton(title: L("Terminalde yanıtla", "Answer in terminal"), icon: "arrow.up.forward.app", style: .primary) {
                        store.resolve(permission.id, .terminal)
                    }
                } else {
                    NotchButton(title: L("Reddet", "Deny"), style: .danger) { store.resolve(permission.id, .deny) }
                        .help(L("Reddet (⌥⌘⌫)", "Deny (⌥⌘⌫)"))
                    NotchButton(title: "Terminal", icon: "arrow.up.forward.app", style: .subtle) { store.resolve(permission.id, .terminal) }
                    Spacer(minLength: 0)
                    if permission.canAlwaysAllow {
                        NotchButton(title: L("Hep izin ver", "Always allow"), style: .subtle) { store.resolve(permission.id, .allowAlways) }
                    }
                    NotchButton(title: L("İzin ver", "Allow"), icon: "checkmark", style: .primary) { store.resolve(permission.id, .allow) }
                        .help(L("İzin ver (⌥⌘↩)", "Allow (⌥⌘↩)"))
                }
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

struct NotchButton: View {
    enum Style { case primary, subtle, danger }
    let title: String
    var icon: String? = nil
    let style: Style
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
                Text(title).font(.system(size: 11.5, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .foregroundStyle(fg)
            .background(Capsule().fill(bg.opacity(hover ? 1 : 0.88)))
            .scaleEffect(hover ? 1.04 : 1)
            .animation(.spring(response: 0.25), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    private var fg: Color {
        switch style {
        case .primary: return .black
        case .subtle: return Palette.text
        case .danger: return Palette.red
        }
    }
    private var bg: Color {
        switch style {
        case .primary: return Palette.orange
        case .subtle: return Color.white.opacity(0.12)
        case .danger: return Palette.red.opacity(0.16)
        }
    }
}

// MARK: - Todos / recent

struct TodoListView: View {
    let todos: [TodoItem]

    var body: some View {
        let done = todos.filter { $0.status == "completed" }.count
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Plan")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.text3)
                    .textCase(.uppercase)
                Spacer()
                Text("\(done)/\(todos.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Palette.text2)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.emberRed, Palette.orange, Palette.gold], startPoint: .leading, endPoint: .trailing))
                        .shadow(color: Palette.orange.opacity(0.45), radius: 3)
                        .frame(width: max(6, g.size.width * CGFloat(done) / CGFloat(max(1, todos.count))))
                        .animation(.spring(response: 0.5), value: done)
                }
            }
            .frame(height: 5)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(window) { t in
                    TodoRow(todo: t)
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
    }

    private var window: [TodoItem] {
        let maxRows = 5
        guard todos.count > maxRows else { return todos }
        let cur = todos.firstIndex { $0.status == "in_progress" }
            ?? todos.firstIndex { $0.status == "pending" } ?? todos.count - 1
        let start = max(0, min(cur - 1, todos.count - maxRows))
        return Array(todos[start..<start + maxRows])
    }
}

struct TodoRow: View {
    let todo: TodoItem
    var body: some View {
        HStack(spacing: 8) {
            Group {
                switch todo.status {
                case "completed":
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
                case "in_progress":
                    Image(systemName: "circle.dotted.circle").foregroundStyle(Palette.orange)
                        .symbolEffect(.pulse, options: .repeating)
                default:
                    Image(systemName: "circle").foregroundStyle(Palette.text3)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            Text(todo.status == "in_progress" ? todo.activeForm : todo.content)
                .font(.system(size: 12, weight: todo.status == "in_progress" ? .semibold : .regular))
                .foregroundStyle(todo.status == "completed" ? Palette.text3 : (todo.status == "in_progress" ? Palette.text : Palette.text2))
                .strikethrough(todo.status == "completed", color: Palette.text3)
                .lineLimit(1)
        }
    }
}

struct RecentListView: View {
    let events: [ToolEvent]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(events.prefix(3).enumerated()), id: \.element.id) { i, e in
                HStack(spacing: 8) {
                    Image(systemName: e.icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(i == 0 ? Palette.orange : Palette.text3)
                        .frame(width: 16)
                    Text(e.text)
                        .font(.system(size: 11.5, weight: i == 0 ? .semibold : .regular))
                        .foregroundStyle(i == 0 ? Palette.text : Palette.text2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 5)) { tl in
                        Text(rel(e.date, now: tl.date))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.text3)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35), value: events.map(\.id))
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
    }

    private func rel(_ d: Date, now: Date) -> String {
        let s = Int(now.timeIntervalSince(d))
        if s < 5 { return L("şimdi", "now") }
        if s < 60 { return L("\(s)sn", "\(s)s") }
        return L("\(s / 60)dk", "\(s / 60)m")
    }
}

struct EmptyStateView: View {
    @ObservedObject var store: SessionStore
    let recent: Session?
    @State private var installed = HookInstaller.isInstalled()

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(RadialGradient(colors: [Palette.orange.opacity(0.22), .clear], center: .center, startRadius: 2, endRadius: 46))
                MascotView(mood: installed ? .waving : .idle, pixel: 3.5)
            }
            .frame(width: 76, height: 58)
            VStack(alignment: .leading, spacing: 4) {
                Text(installed ? L("Selam! Ben Emberbit.", "Hi! I'm Emberbit.") : L("Hook'lar kurulu değil", "Hooks aren't installed"))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.text)
                Text(installed
                     ? (recent.map { L("Son iş: \($0.name) · \($0.statusText)", "Last task: \($0.name) · \($0.statusText)") } ?? store.todayLine ?? L("Claude Code, Codex, Gemini veya Antigravity'ye bir görev ver; ilerlemeyi burada izle.", "Give Claude Code, Codex, Gemini or Antigravity a task and watch progress here."))
                     : L("Ajan olaylarını görebilmem için hook'ları kurmam lazım.", "I need to install hooks to see agent events."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.text2)
                    .lineLimit(2)
                if installed {
                    NotchButton(title: L("Yeni sohbet", "New chat"), icon: "square.and.pencil", style: .primary) {
                        NotificationCenter.default.post(name: .emberbitStartCompose, object: nil)
                    }
                    .padding(.top, 2)
                }
                if !installed {
                    NotchButton(title: L("Hook'ları kur", "Install hooks"), icon: "wand.and.stars", style: .primary) {
                        if (try? HookInstaller.install()) != nil { installed = true }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Diff / summary

struct DiffView: View {
    let lines: [DiffLine]
    var maxLines = 9

    var body: some View {
        let shown = Array(lines.prefix(maxLines))
        let adds = lines.filter { $0.kind == .add }.count
        let dels = lines.filter { $0.kind == .del }.count
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { line in
                HStack(spacing: 6) {
                    Text(prefix(line.kind))
                        .foregroundStyle(color(line.kind))
                        .frame(width: 8)
                    Text(line.kind == .gap ? "⋯" : (line.text.isEmpty ? " " : line.text))
                        .foregroundStyle(line.kind == .ctx || line.kind == .gap ? Palette.text3 : Palette.text.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 10.5, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 1.5)
                .background(background(line.kind))
            }
            HStack(spacing: 8) {
                if lines.count > maxLines {
                    Text(L("+\(lines.count - maxLines) satır daha", "+" + L10n.count(lines.count - maxLines, "more line")))
                        .foregroundStyle(Palette.text3)
                }
                Spacer()
                if adds > 0 { Text("+\(adds)").foregroundStyle(Palette.green) }
                if dels > 0 { Text("−\(dels)").foregroundStyle(Palette.red) }
            }
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 7)
            .padding(.top, 4)
        }
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func prefix(_ k: DiffLine.Kind) -> String {
        switch k { case .add: return "+"; case .del: return "−"; case .ctx: return " "; case .gap: return " " }
    }
    private func color(_ k: DiffLine.Kind) -> Color {
        switch k { case .add: return Palette.green; case .del: return Palette.red; default: return Palette.text3 }
    }
    private func background(_ k: DiffLine.Kind) -> Color {
        switch k {
        case .add: return Palette.green.opacity(0.13)
        case .del: return Palette.red.opacity(0.13)
        default: return .clear
        }
    }
}

struct SummaryCard: View {
    let text: String
    var rawText: String = ""
    var turns: [ChatTurn] = []
    @State private var expanded = false
    @State private var showHistory = false

    private var lastReply: ChatTurn? { turns.last { $0.role == .assistant } }
    private var history: [ChatTurn] {
        guard let last = lastReply, let i = turns.lastIndex(of: last) else { return turns }
        return Array(turns[..<i])
    }
    private var fullText: String {
        if let reply = lastReply { return reply.text }
        return rawText.isEmpty ? text : rawText
    }
    private var canExpand: Bool { lastReply != nil || !rawText.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.bubble.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.green)
                    .padding(.top, 2)
                if !expanded {
                    Text(text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.text.opacity(0.88))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if canExpand { withAnimation(.spring(response: 0.3)) { expanded = true } }
                        }
                } else {
                    Text(L("Tam yanıt", "Full reply"))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.green)
                        .padding(.top, 3)
                    Spacer()
                }
                HStack(spacing: 4) {
                    CopyTextButton(text: fullText)
                    if canExpand {
                        Button {
                            withAnimation(.spring(response: 0.3)) { expanded.toggle() }
                        } label: {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(Palette.text2)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(expanded ? L("Daralt", "Collapse") : L("Tam yanıtı ve geçmişi göster", "Show full reply and history"))
                    }
                }
            }
            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if showHistory {
                            ForEach(history) { t in ChatTurnRow(turn: t) }
                            Divider().overlay(Palette.text3.opacity(0.4))
                        }
                        Text(RecentChatCard.markdown(fullText))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.text.opacity(0.88))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxHeight: 170)
                if !history.isEmpty {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { showHistory.toggle() }
                    } label: {
                        Label(showHistory ? L("Geçmişi gizle", "Hide history") : L("Kısa geçmiş (\(history.count))", "Recent history (\(history.count))"),
                              systemImage: showHistory ? "chevron.up.circle" : "clock.arrow.circlepath")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Palette.green)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.green.opacity(0.08)))
    }
}

// MARK: - Quick reply

struct QuickReplyField: View {
    let sessionId: String
    @ObservedObject var store: SessionStore
    @ObservedObject var ctl: NotchController
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
        if !ctl.attachments.isEmpty && !ctl.composing {
            AttachmentStrip(ctl: ctl)
        }
        HStack(spacing: 8) {
            AttachButton(ctl: ctl) { focused = true }
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Palette.text3))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Palette.text)
                .focused($focused)
                .onSubmit(send)
                .onExitCommand { focused = false }
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(canSend ? Palette.orange : Palette.text3))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
        .padding(.leading, 12)
        .padding(.trailing, 5)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(Color.white.opacity(0.07))
                .overlay(Capsule().stroke(focused ? Palette.orange.opacity(0.6) : Color.white.opacity(0.08), lineWidth: 1))
        )
        .contentShape(Capsule())
        .onTapGesture { ctl.setTyping(true); focused = true }
        .onChange(of: focused) { _, on in ctl.setTyping(on) }
        .onDisappear { if focused { ctl.setTyping(false) } }
        }
    }

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty || (!ctl.attachments.isEmpty && !ctl.composing)
    }

    private var placeholder: String {
        store.session(sessionId)?.replyPlaceholder ?? L("Yanıt yaz…", "Write a reply…")
    }

    private func send() {
        guard canSend else { return }
        store.sendReply(ImageAttachments.compose(text, ctl.composing ? [] : ctl.attachments), to: sessionId)
        if !ctl.composing { ctl.clearAttachments() }
        text = ""
        focused = false
    }
}

// MARK: - Context gauge

struct ContextGauge: View {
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
            Text(Self.short(tokens))
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.text3)
        }
        .help(L("Bağlam: \(tokens) / \(window) token (%\(Int(frac * 100)))", "Context: \(tokens) / \(window) tokens (\(Int(frac * 100))%)"))
    }

    static func short(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000) : "\(n / 1000)k"
    }
}

// MARK: - AskUserQuestion

struct QuestionCard: View {
    let permission: PendingPermission
    @ObservedObject var store: SessionStore
    var ctl: NotchController? = nil
    @State private var picks: [Int: Set<Int>] = [:]
    @State private var notes: [Int: String] = [:]
    @State private var step = 0
    @State private var forward = true
    @FocusState private var noteFocused: Bool

    private var questions: [AskQuestion] { permission.questions }
    private var q: AskQuestion { questions[min(step, questions.count - 1)] }
    private var isLast: Bool { step >= questions.count - 1 }

    private func note(_ id: Int) -> String { (notes[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private func answered(_ id: Int) -> Bool { !(picks[id] ?? []).isEmpty || !note(id).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            progress
            questionView(q)
                .id(step)
                .transition(.asymmetric(
                    insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .opacity))
            HStack(spacing: 8) {
                if step > 0 {
                    NotchButton(title: L("Geri", "Back"), icon: "chevron.left", style: .subtle) { go(step - 1) }
                }
                NotchButton(title: L("Terminalde", "In terminal"), icon: "arrow.up.forward.app", style: .subtle) {
                    store.resolve(permission.id, .terminal)
                }
                Spacer()
                // Single choice advances on tap; multi choice / a typed note needs an explicit step.
                if q.multiSelect || !note(q.id).isEmpty {
                    NotchButton(title: isLast ? L("Gönder", "Send") : L("İleri", "Next"),
                                icon: isLast ? "paperplane.fill" : "chevron.right", style: .primary) { advance() }
                        .opacity(answered(q.id) ? 1 : 0.4)
                        .disabled(!answered(q.id))
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Palette.yellow.opacity(0.45), lineWidth: 1))
        )
        .onDisappear { if noteFocused { ctl?.setTyping(false) } }
    }

    @ViewBuilder private var progress: some View {
        if questions.count > 1 {
            HStack(spacing: 5) {
                ForEach(questions) { item in
                    Capsule()
                        .fill(item.id == step ? Palette.yellow : (answered(item.id) ? Palette.orange.opacity(0.8) : Color.white.opacity(0.15)))
                        .frame(width: item.id == step ? 18 : 7, height: 5)
                        .onTapGesture { if item.id < step || answered(item.id) { go(item.id) } }
                }
                Spacer()
                Text("\(step + 1)/\(questions.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.text3)
                    .monospacedDigit()
            }
        }
    }

    private func questionView(_ q: AskQuestion) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !q.header.isEmpty {
                    Text(q.header)
                        .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Palette.yellow))
                }
                Text(q.question)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.text)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(q.question)
            }
            ForEach(q.options) { o in optionRow(q, o) }
            noteField(q)
        }
    }

    private func optionRow(_ q: AskQuestion, _ o: AskQuestion.Option) -> some View {
        let selected = picks[q.id]?.contains(o.id) ?? false
        return Button {
            var set = picks[q.id] ?? []
            if q.multiSelect { if selected { set.remove(o.id) } else { set.insert(o.id) } } else { set = [o.id] }
            picks[q.id] = set
            if !q.multiSelect {
                notes[q.id] = nil
                advance()
            }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: q.multiSelect ? (selected ? "checkmark.square.fill" : "square")
                                                : (selected ? "largecircle.fill.circle" : "circle"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Palette.orange : Palette.text3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(o.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.text)
                    if !o.description.isEmpty {
                        Text(o.description)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Palette.text3)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Palette.orange.opacity(0.16) : Color.white.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Free-text answer ("Other"), sent as the answer for this question (alongside picks for multi choice).
    private func noteField(_ q: AskQuestion) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.text3)
            TextField("", text: Binding(get: { notes[q.id] ?? "" }, set: { notes[q.id] = $0 }),
                      prompt: Text(L("Başka bir şey yaz…", "Type something else…")).foregroundStyle(Palette.text3))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(Palette.text)
                .focused($noteFocused)
                .onSubmit { if answered(q.id) { advance() } }
                .onExitCommand { noteFocused = false }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(noteFocused ? Palette.orange.opacity(0.6) : Color.clear, lineWidth: 1)))
        .contentShape(Rectangle())
        .onTapGesture { ctl?.setTyping(true); noteFocused = true }
        .onChange(of: noteFocused) { _, on in ctl?.setTyping(on) }
    }

    private func go(_ target: Int) {
        guard target >= 0, target < questions.count, target != step else { return }
        noteFocused = false
        forward = target > step
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { step = target }
    }

    /// Next unanswered question, or send once everything has an answer.
    private func advance() {
        guard answered(q.id) else { return }
        if let next = questions.firstIndex(where: { $0.id > step && !answered($0.id) })
            ?? questions.firstIndex(where: { !answered($0.id) }) {
            go(next)
        } else {
            noteFocused = false
            submit()
        }
    }

    private func submit() {
        var answers: [String: String] = [:]
        for q in questions {
            var parts = q.options.filter { picks[q.id]?.contains($0.id) ?? false }.map(\.label)
            if !note(q.id).isEmpty { parts.append(note(q.id)) }
            answers[q.question] = parts.joined(separator: ", ")
        }
        store.answer(permission.id, answers: answers)
    }
}

// MARK: - New chat

struct NewChatComposer: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var ctl: NotchController
    @State private var text = ""
    @State private var dir = ""
    @State private var agent: AgentKind = .claude
    @State private var status: String?
    @FocusState private var focused: Bool

    private var availableAgents: [AgentKind] {
        var list: [AgentKind] = [.claude]
        if AgentHookInstaller.codex.cliDetected || TerminalBackends.findExecutable("codex") != nil {
            list.append(.codex)
        }
        if AgentHookInstaller.gemini.cliDetected || TerminalBackends.findExecutable("gemini") != nil {
            list.append(.gemini)
        }
        return list
    }

    var body: some View {
        let agents = availableAgents
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(agent.tint)
                Text(L("Yeni sohbet", "New chat"))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .fixedSize()
                if agents.count > 1 {
                    HStack(spacing: 3) {
                        ForEach(agents) { kind in
                            let on = agent == kind
                            Button { agent = kind } label: {
                                Text(kind.shortTitle)
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(on ? .black : Palette.text2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(on ? kind.tint : Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Spacer(minLength: 6)
                Menu {
                    ForEach(store.recentProjects, id: \.self) { p in
                        Button(Self.pretty(p)) { dir = p }
                    }
                    Divider()
                    Button(L("Klasör seç…", "Choose folder…")) { pickFolder() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.fill")
                        Text(Self.folderName(currentDir)).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.text2)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.visible)
                .frame(maxWidth: 165, alignment: .trailing)
                .help(Self.pretty(currentDir))
            }
            if !ctl.attachments.isEmpty {
                AttachmentStrip(ctl: ctl)
            }
            HStack(spacing: 8) {
                AttachButton(ctl: ctl) { focused = true }
                TextField("", text: $text, prompt: Text(L("\(agent.shortTitle) için ne yaptıralım?", "What should \(agent.shortTitle) do?")).foregroundStyle(Palette.text3))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.text)
                    .focused($focused)
                    .onSubmit(start)
                    .onExitCommand { ctl.setComposing(false) }
                Button(action: start) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(agent.tint))
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.07))
                .overlay(Capsule().stroke(focused ? agent.tint.opacity(0.6) : Color.white.opacity(0.08), lineWidth: 1)))
            if let status {
                Text(status).font(.system(size: 10.5)).foregroundStyle(Palette.text3)
            } else {
                Text(L("Yeni bir \(store.preferredTerminal == TerminalBridge.iterm ? "iTerm" : "Terminal") penceresinde açılır, ilerleme burada görünür. Görsel için ⌘V, sürükle-bırak ya da 📎.", "Opens in a new \(store.preferredTerminal == TerminalBridge.iterm ? "iTerm" : "Terminal") window; progress shows up here. For images use ⌘V, drag and drop or 📎."))
                    .font(.system(size: 10)).foregroundStyle(Palette.text3)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(agent.tint.opacity(0.08)))
        .onAppear {
            dir = store.recentProjects.first ?? ""
            if let current = store.displayed?.agentKind, agents.contains(current) { agent = current }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
        }
    }

    private var currentDir: String { dir.isEmpty ? (store.recentProjects.first ?? "~") : dir }

    static func folderName(_ path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty || path == FileManager.default.homeDirectoryForCurrentUser.path ? "~" : name
    }

    static func pretty(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Seç", "Choose")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url { dir = url.path }
    }

    private func start() {
        let target = dir.isEmpty ? (store.recentProjects.first ?? FileManager.default.homeDirectoryForCurrentUser.path) : dir
        status = L("Başlatılıyor…", "Starting…")
        store.startChat(prompt: ImageAttachments.compose(text, ctl.attachments), dir: target, agent: agent) { ok in
            if ok {
                text = ""
                status = nil
                ctl.setComposing(false)
            } else {
                status = L("Açılamadı — Sistem Ayarları › Gizlilik › Otomasyon'da Terminal iznini kontrol et.", "Couldn't open — check the Terminal permission in System Settings › Privacy › Automation.")
            }
        }
    }
}

extension Notification.Name {
    static let emberbitStartCompose = Notification.Name("emberbitStartCompose")
    static let emberbitOpenSettings = Notification.Name("emberbitOpenSettings")
    static let emberbitOpenStats = Notification.Name("emberbitOpenStats")
}

// MARK: - Image attachments

struct AttachButton: View {
    @ObservedObject var ctl: NotchController
    var after: () -> Void = {}
    var body: some View {
        Button {
            ctl.setTyping(true)
            ctl.addAttachments(ImageAttachments.pickFiles())
            after()
        } label: {
            Image(systemName: "paperclip")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ctl.attachments.isEmpty ? Palette.text3 : Palette.orange)
        }
        .buttonStyle(.plain)
        .help(L("Görsel ekle (⌘V ile yapıştır ya da sürükle-bırak)", "Add image (paste with ⌘V or drag and drop)"))
    }
}

struct AttachmentStrip: View {
    @ObservedObject var ctl: NotchController
    var body: some View {
        HStack(spacing: 6) {
            ForEach(ctl.attachments, id: \.self) { url in
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let img = NSImage(contentsOf: url) {
                            Image(nsImage: img).resizable().scaledToFill()
                        } else {
                            Image(systemName: "photo").foregroundStyle(Palette.text3)
                        }
                    }
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.white.opacity(0.15), lineWidth: 1))
                    Button { ctl.removeAttachment(url) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 7, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 14, height: 14)
                            .background(Circle().fill(Color.black.opacity(0.75)))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                }
                .transition(.scale.combined(with: .opacity))
            }
            Text(L("\(ctl.attachments.count) görsel", L10n.count(ctl.attachments.count, "image")))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.text3)
            Spacer(minLength: 0)
        }
    }
}

/// Lets image files (Finder, browsers, screenshots) be dropped anywhere on the open island.
struct ImageDropModifier: ViewModifier {
    @ObservedObject var ctl: NotchController
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Palette.orange, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .overlay(Label(L("Görseli bırak", "Drop image"), systemImage: "photo.badge.plus")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.orange))
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .image], isTargeted: $targeted) { providers in
                for p in providers {
                    if p.canLoadObject(ofClass: URL.self) {
                        _ = p.loadObject(ofClass: URL.self) { url, _ in
                            guard let url, ImageAttachments.isImageFile(url) else { return }
                            let saved = ImageAttachments.save(fileURLs: [url])
                            DispatchQueue.main.async { MainActor.assumeIsolated { ctl.attachFromDrop(saved) } }
                        }
                    } else if p.canLoadObject(ofClass: NSImage.self) {
                        _ = p.loadObject(ofClass: NSImage.self) { img, _ in
                            guard let img = img as? NSImage, let url = ImageAttachments.save(image: img) else { return }
                            DispatchQueue.main.async { MainActor.assumeIsolated { ctl.attachFromDrop([url]) } }
                        }
                    }
                }
                return true
            }
    }
}
