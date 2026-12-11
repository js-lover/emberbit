import SwiftUI

// GitHub README banner: 1280x480 pt rendered at 2x (2560x960).

struct BannerIsland: View {
    /// Frozen moment of the demo: web-app running tests, plan 3/4, four agent tabs.
    let t = 6.6
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TopBar(agent: .claude, sessionCount: 4)
            TabsRow(tabs: [TabModel(name: "web-app", agent: .claude, state: .working),
                           TabModel(name: "api", agent: .codex, state: .working),
                           TabModel(name: "mobile", agent: .gemini, state: .attention),
                           TabModel(name: "landing", agent: .antigravity, state: .done)],
                    selPrev: 0, sel: 0, selP: 1)
                .padding(.top, 12)
            WebAppDetail(t: t).padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .frame(width: 520)
        .padding(.horizontal, 14)
        .background(Color.black)
        .clipShape(NotchShape(topRadius: 14, bottomRadius: 28))
        .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
    }
}

struct AgentChip: View {
    let kind: AgentKind
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(kind.tint).frame(width: 7, height: 7)
            Text(kind.title).font(rounded(13.5, .semibold)).foregroundStyle(Color.white.opacity(0.86))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.white.opacity(0.055)).overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 1)))
        .fixedSize()
    }
}

struct BannerView: View {
    var body: some View {
        let slabX: CGFloat = 612, slabW: CGFloat = 628
        ZStack(alignment: .topLeading) {
            Color(red: 0.043, green: 0.035, blue: 0.043)
            RadialGradient(colors: [Palette.orange.opacity(0.16), Palette.emberRed.opacity(0.05), .clear],
                           center: UnitPoint(x: (slabX + slabW / 2) / 1280, y: 0.15), startRadius: 10, endRadius: 560)
            RadialGradient(colors: [Palette.orange.opacity(0.10), .clear],
                           center: UnitPoint(x: 0.12, y: 0.42), startRadius: 4, endRadius: 260)

            // Left: identity
            VStack(alignment: .leading, spacing: 0) {
                Mascot(mood: .happy, pixel: 5, t: 3.2)
                    .padding(.leading, -20)
                Text("Emberbit")
                    .font(rounded(64, .heavy))
                    .tracking(-0.8)
                    .foregroundStyle(Color.white)
                    .padding(.top, 14)
                Text("Your coding agents, live in the notch.")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.64))
                    .padding(.top, 4)
                HStack(spacing: 8) {
                    AgentChip(kind: .claude); AgentChip(kind: .codex); AgentChip(kind: .gemini); AgentChip(kind: .antigravity)
                }
                .padding(.top, 30)
            }
            .padding(.leading, 84)
            .frame(maxHeight: .infinity, alignment: .center)
            .padding(.top, 6)

            // Right: a slice of a MacBook screen with the island in the notch
            ZStack(alignment: .top) {
                Wallpaper()
                Color.clear
                .frame(height: 32)
                .background(Color.black.opacity(0.22))
                HardwareNotch()
                BannerIsland()
            }
            .frame(width: slabW, height: 480, alignment: .top)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous))
            .overlay(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1))
            .padding(7)
            .background(UnevenRoundedRectangle(topLeadingRadius: 27, topTrailingRadius: 27, style: .continuous)
                .fill(Color(white: 0.02))
                .overlay(UnevenRoundedRectangle(topLeadingRadius: 27, topTrailingRadius: 27, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)))
            .shadow(color: .black.opacity(0.6), radius: 30, y: 10)
            .offset(x: slabX - 7, y: 38)

            if let g = Grain.make(width: 2560, height: 960, alpha: 7) {
                Image(decorative: g, scale: 2).resizable()
            }
        }
        .frame(width: 1280, height: 480)
        .clipped()
        .environment(\.colorScheme, .dark)
    }
}
