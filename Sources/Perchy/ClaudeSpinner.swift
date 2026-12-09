import SwiftUI

/// Claude Code style spinner: a bouncing star glyph plus a whimsical verb that changes while the task runs.
struct ClaudeSpinnerText: View {
    var seed: Int = 0
    var fontSize: CGFloat = 12
    /// Available width: only verbs that fit are used; below ~40pt just the star glyph is shown.
    var maxWidth: CGFloat = .infinity
    @AppStorage("spinnerLanguage") private var language = "en"
    @Environment(\.animationsPaused) private var paused

    static let glyphs = ["·", "✢", "✳", "∗", "✻", "✽"]
    static let glyphCycle = glyphs + glyphs.reversed().dropFirst().dropLast()

    static let verbsEN = [
        "Levitating", "Pondering", "Cogitating", "Ruminating", "Percolating", "Perching", "Noodling",
        "Marinating", "Simmering", "Brewing", "Conjuring", "Moseying", "Schlepping", "Reticulating",
        "Synthesizing", "Mulling", "Musing", "Finagling", "Hatching", "Forging", "Crafting", "Vibing",
        "Transmuting", "Manifesting", "Coalescing", "Deliberating", "Puttering", "Smooshing", "Spelunking",
        "Tinkering", "Wrangling", "Whirring", "Caffeinating", "Doodling", "Galavanting", "Honking",
        "Flibbertigibbeting", "Combobulating", "Incubating", "Sautéing", "Shimmying", "Zigzagging",
        "Fluttering", "Chirping", "Preening", "Nesting", "Pecking", "Hopping", "Soaring", "Twittering",
    ]
    static let verbsTR = [
        "Demleniyor", "Kafa yoruyor", "Kurcalıyor", "Mayalanıyor", "Süzülüyor", "Harmanlıyor", "Pişiriyor",
        "Kod örüyor", "Düşünceye dalıyor", "Evreni tartıyor", "Kahve içiyor", "Tasarlıyor", "Bulmaca çözüyor",
        "Fikir topluyor", "Mırıldanıyor", "İlham bekliyor", "Hesap kitap yapıyor", "Kıvırıyor", "Yoğuruyor",
        "Tüy gibi uçuyor", "Fokurduyor", "Dokuyor", "Kalıba döküyor", "Gezinti yapıyor",
        "Cıvıldıyor", "Kanat çırpıyor", "Gagalıyor", "Tüylerini düzeltiyor", "Yuva yapıyor", "Zıplıyor",
    ]

    nonisolated(unsafe) private static var fitCache: [String: [String]] = [:]

    /// Verbs whose rendered width (+ glyph and ellipsis) fits `maxWidth`.
    static func fitting(_ verbs: [String], fontSize: CGFloat, maxWidth: CGFloat) -> [String] {
        guard maxWidth.isFinite else { return verbs.filter { $0.count <= 13 } }
        let key = "\(verbs.first ?? "")|\(fontSize)|\(Int(maxWidth))"
        if let hit = fitCache[key] { return hit }
        let glyph = fontSize + 5
        let out = verbs.filter { TextMetrics.width($0 + "…", size: fontSize) + glyph <= maxWidth }
        fitCache[key] = out
        return out
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: paused)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let verbs = Self.fitting(language == "tr" ? Self.verbsTR : Self.verbsEN, fontSize: fontSize, maxWidth: maxWidth)
            let slot = Int(t / 3.6)
            // Pseudo-random but stable per slot + session.
            let idx = abs((slot &* 7919) &+ (seed &* 104_729)) % max(1, verbs.count)
            let glyph = Self.glyphCycle[Int(t * 7) % Self.glyphCycle.count]
            let phase = (t.truncatingRemainder(dividingBy: 2.2)) / 2.2 * 2.0 - 0.5 // -0.5 ... 1.5

            HStack(spacing: 5) {
                Text(glyph)
                    .font(.system(size: fontSize + 1, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [Palette.sun, Palette.orange], startPoint: .top, endPoint: .bottom))
                    .frame(width: fontSize, alignment: .center)
                if !verbs.isEmpty {
                Text(verbs[idx % verbs.count] + "…")
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Palette.sun, Palette.sunLight, Palette.sun],
                            startPoint: UnitPoint(x: phase - 0.35, y: 0.5),
                            endPoint: UnitPoint(x: phase + 0.35, y: 0.5)
                        )
                    )
                    .lineLimit(1)
                    .fixedSize()
                    .id(idx)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
                }
            }
            .animation(.easeOut(duration: 0.35), value: idx)
            .clipped()
        }
    }
}
