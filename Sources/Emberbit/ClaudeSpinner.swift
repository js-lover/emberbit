import SwiftUI

/// Claude Code style spinner, ember edition: a flickering pixel spark plus a forge-themed verb
/// that changes while the task runs, shimmering with heat.
struct ClaudeSpinnerText: View {
    var seed: Int = 0
    var fontSize: CGFloat = 12
    /// Available width: only verbs that fit are used; below ~40pt just the spark is shown.
    var maxWidth: CGFloat = .infinity
    @AppStorage("spinnerLanguage") private var language = "en"
    @Environment(\.animationsPaused) private var paused

    static let verbsEN = [
        "Kindling", "Smoldering", "Stoking", "Forging", "Tempering", "Annealing", "Smelting", "Igniting",
        "Flickering", "Glowing", "Sparking", "Blazing", "Searing", "Hammering", "Quenching", "Alloying",
        "Casting", "Welding", "Fusing", "Crackling", "Simmering", "Distilling", "Refining", "Burnishing",
        "Etching", "Firing up", "Warming up", "Heating up", "Torching", "Radiating", "Combusting", "Kilning",
        "Brazing", "Soldering", "Hardening", "Honing", "Melting", "Stoking coals", "Banking coals",
        "Incandescing", "Fanning flames", "Banking embers",
    ]
    static let verbsTR = [
        "Közleniyor", "Alevleniyor", "Dövülüyor", "Su veriliyor", "Eritiliyor", "Parlıyor", "Harlanıyor",
        "Tutuşuyor", "Kor oluyor", "Isınıyor", "Dökülüyor", "Cilalanıyor", "Damıtılıyor", "Arıtılıyor",
        "Ateşleniyor", "Çıtırdıyor", "Yanıyor", "Tavlanıyor", "Biçimleniyor", "Körükleniyor", "Kızışıyor",
        "Sertleşiyor", "Şekilleniyor", "Lehimleniyor", "Alaşımlanıyor", "Kızdırılıyor", "Pişiriliyor",
    ]

    nonisolated(unsafe) private static var fitCache: [String: [String]] = [:]

    /// Verbs whose rendered width (+ spark and ellipsis) fits `maxWidth`.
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
        TimelineView(.animation(minimumInterval: 1 / 18, paused: paused)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let verbs = Self.fitting(language == "tr" ? Self.verbsTR : Self.verbsEN, fontSize: fontSize, maxWidth: maxWidth)
            let slot = Int(t / 3.6)
            // Pseudo-random but stable per slot + session.
            let idx = abs((slot &* 7919) &+ (seed &* 104_729)) % max(1, verbs.count)
            let phase = (t.truncatingRemainder(dividingBy: 2.6)) / 2.6 * 2.0 - 0.5 // -0.5 ... 1.5

            HStack(spacing: 5) {
                EmberSpark(tick: Int(t * 9) &+ seed, size: fontSize)
                if !verbs.isEmpty {
                Text(verbs[idx % verbs.count] + "…")
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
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

/// A tiny pixel ember on a 5x5 grid that flickers gold -> orange -> red and now and then pops.
struct EmberSpark: View {
    var tick: Int
    var size: CGFloat = 12

    /// Each frame: pixels as (x, y, heat) with heat 0 white-hot ... 3 deep red.
    static let frames: [[(Int, Int, Int)]] = [
        // bright and round
        [(2, 2, 0), (2, 1, 1), (1, 2, 1), (3, 2, 1), (2, 3, 1), (1, 1, 3), (3, 1, 3), (1, 3, 3), (3, 3, 3)],
        // licking upward
        [(2, 2, 0), (2, 1, 0), (1, 2, 1), (3, 2, 1), (2, 3, 1), (2, 0, 2), (1, 1, 2), (3, 1, 2), (1, 3, 3), (3, 3, 3)],
        // cooling
        [(2, 2, 1), (2, 1, 1), (1, 2, 2), (3, 2, 2), (2, 3, 2), (1, 1, 3), (3, 1, 3)],
        [(2, 2, 1), (2, 1, 2), (1, 2, 3), (3, 2, 3), (2, 3, 2)],
        // nearly out
        [(2, 2, 2), (2, 1, 3), (2, 3, 3)],
        // catching again
        [(2, 2, 1), (2, 1, 2), (1, 2, 2), (3, 2, 2), (2, 3, 2), (1, 1, 3), (3, 3, 3)],
    ]
    /// Irregular order so it flickers like a real ember instead of looping.
    static let sequence = [0, 1, 0, 5, 2, 0, 1, 1, 2, 3, 5, 0, 1, 2, 3, 4, 3, 5, 0, 1]
    /// The pop: a bright core with sparks flying to the corners.
    static let pop: [(Int, Int, Int)] = [(2, 2, 0), (2, 1, 0), (1, 2, 1), (3, 2, 1), (2, 3, 1), (2, 0, 1),
                                         (0, 0, 2), (4, 0, 2), (0, 4, 3), (4, 4, 3)]

    var body: some View {
        Canvas { ctx, sz in
            let cell = max(1, floor(sz.width / 5))
            let o = ((sz.width - cell * 5) / 2).rounded()
            let heat: [Color] = [Palette.whiteHot, Palette.gold, Palette.orange, Palette.emberRed]
            let n = Self.sequence.count
            let m = n * 2
            let t = ((tick % m) + m) % m
            let pix = t == n + 7 ? Self.pop : Self.frames[Self.sequence[t % n]]
            for (x, y, h) in pix {
                ctx.fill(Path(CGRect(x: o + CGFloat(x) * cell, y: o + CGFloat(y) * cell, width: cell, height: cell)),
                         with: .color(heat[h]))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Palette.orange.opacity(0.5), radius: 2)
    }
}
