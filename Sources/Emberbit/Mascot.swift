import AppKit
import SwiftUI

enum MascotMood: Equatable {
    case idle, sleeping, thinking, working, reading, searching, alert, happy, waving
}

/// Pixel-art Emberbit: a small ember spirit, a living flame with a solid rounded base.
/// Drawn procedurally on an 18x13 logical grid, no image assets.
struct MascotView: View {
    var mood: MascotMood
    var pixel: CGFloat = 2
    var fps: Double = 12
    @Environment(\.animationsPaused) private var paused

    static let cols: CGFloat = 18
    static let rows: CGFloat = 13

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: paused)) { tl in
            Canvas { ctx, _ in
                let frame = Int(tl.date.timeIntervalSinceReferenceDate * fps)
                MascotRenderer.draw(&ctx, p: pixel, mood: mood, frame: frame)
            }
        }
        .frame(width: Self.cols * pixel, height: Self.rows * pixel)
        .drawingGroup()
    }
}

enum MascotRenderer {
    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// One set of flame colors: rim shade, outer body, core, inner glow, white-hot.
    struct Heat {
        let deep: Color, base: Color, core: Color, glow: Color, hot: Color
    }

    // Ember palette: deep red-orange rim, bright orange body, gold glow, white-hot tips.
    static let ember = Heat(deep: rgb(0xA8301C), base: rgb(0xE8492A), core: rgb(0xFF7A2F),
                            glow: rgb(0xFFC94A), hot: rgb(0xFFF1C9))
    /// Alert: the flame burns hot blue with white tips.
    static let blue = Heat(deep: rgb(0x1E3FA8), base: rgb(0x2F6BF0), core: rgb(0x58A6FF),
                           glow: rgb(0xB8E2FF), hot: rgb(0xFFFFFF))
    /// Sleeping coal: charcoal with glowing cracks.
    static let ashDark = rgb(0x2E292B)
    static let ash = rgb(0x5A5053)
    static let ashLight = rgb(0x786C6F)
    static let crackDim = rgb(0x9A2E18)
    static let crackHot = rgb(0xFF6A2A)
    static let smoke = rgb(0x8A8486)

    static let eyeColor = rgb(0x1A0C0E)
    static let sparkA = rgb(0xFFC94A)
    static let sparkB = rgb(0xFFF1C9)
    static let sparkC = rgb(0xFF7A2F)
    static let alertColor = rgb(0xFFFFFF)

    enum Eyes { case open, closed, happy, wide, focused }

    struct Pose {
        var dx = 0                    // whole-body sway
        var lean = 0                  // tip rows shift (top 5 rows)
        var tips = 0                  // tip frame index
        var tall = false              // use the tall (flaring) tip frames
        var heat = MascotRenderer.ember
        var glowUp = false            // breathing: inner glow swells
        var eyes: Eyes = .open
        var eyeDx = 0, eyeDy = 0
        var arm = -1                  // waving tendril state, -1 none
    }

    // Flame body on a 10-wide box (grid cols 4..13), rows map 1:1 to grid rows 0..12.
    // d deep rim, b outer body, c core, g glow, w white-hot.
    private static let tipFrames: [[String]] = [
        [".........." ,
         "......b...",
         "..b..bb...",
         ".bb..bcb.b",
         ".bbbbccbbb"],
        ["..........",
         ".....b....",
         ".b...bb...",
         ".bb.bccb..",
         ".bbbbccbbb"],
        ["..........",
         ".......b..",
         "..b...bb.b",
         ".bb..bcbbb",
         ".bbbbccbbb"],
        ["..........",
         "..........",
         "......b...",
         ".b...bcb.b",
         ".bbbbccbbb"],
    ]
    private static let tallFrames: [[String]] = [
        ["......b...",
         ".....bb...",
         ".b...bcb.b",
         ".bb.bccb.b",
         ".bbbbccbbb"],
        [".....b....",
         ".....bb..b",
         "..b..bcb.b",
         ".bb.bccbbb",
         ".bbbbccbbb"],
        [".......b..",
         ".b....bb..",
         ".b...bcb.b",
         ".bb.bccbbb",
         ".bbbbccbbb"],
    ]
    private static let lowerBody = [
        "bbbcccbbbb",
        "bbccccccbb",
        "bbccccccbb",
        "bbccccccbb",
        "bbccccccbb",
        "dbccccccbd",
        ".dbccccbd.",
        "..dddddd..",
    ]
    private static let coal = [
        "..........",
        "..........",
        "...aaaa...",
        ".aaaaaaaa.",
        "aaLaaaaaaa",
        "aaaaaaaaaa",
        ".aaaaaaaa.",
        "..AAAAAA..",
    ]

    static func draw(_ ctx: inout GraphicsContext, p: CGFloat, mood: MascotMood, frame f: Int) {
        func px(_ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1, _ c: Color) {
            ctx.fill(Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: CGFloat(w) * p, height: CGFloat(h) * p)), with: .color(c))
        }
        func spark(_ x: Int, _ y: Int, _ phase: Int, _ c: Color) {
            switch phase % 4 {
            case 0: px(x, y, 1, 1, c)
            case 1: px(x - 1, y, 3, 1, c); px(x, y - 1, 1, 3, c); px(x, y, 1, 1, sparkB)
            case 2: px(x, y, 1, 1, c)
            default: break
            }
        }

        let bx0 = 4
        var pose = Pose()
        let blink = f % 56 < 2
        let slowTips = [0, 1, 0, 2, 0, 3]

        switch mood {
        case .idle:
            pose.tips = slowTips[(f / 5) % slowTips.count]
            pose.glowUp = (f / 18) % 2 == 0
            if blink { pose.eyes = .closed }
            pose.eyeDx = [0, 0, 1, 0, 0, -1][(f / 24) % 6]

        case .sleeping:
            break // coal, handled below

        case .thinking:
            pose.tips = slowTips[(f / 6) % slowTips.count]
            pose.lean = [0, 1, 1, 0, -1, -1][(f / 10) % 6]
            pose.eyeDy = -1
            pose.eyeDx = (f / 30) % 2 == 0 ? 1 : 0
            if blink { pose.eyes = .closed }

        case .working:
            pose.tall = true
            pose.tips = f % 3
            pose.lean = (f / 4) % 3 == 0 ? 1 : 0
            pose.glowUp = (f / 3) % 2 == 0
            pose.eyes = .focused

        case .reading:
            pose.tips = slowTips[(f / 7) % slowTips.count]
            pose.glowUp = (f / 12) % 2 == 0
            pose.eyeDx = [-1, -1, 0, 0, 1, 1, 1, 0][(f / 3) % 8]
            if f % 64 < 2 { pose.eyes = .closed }

        case .searching:
            pose.tips = slowTips[(f / 4) % slowTips.count]
            pose.dx = [0, -1, -1, 0, 1, 1][(f / 6) % 6]
            pose.lean = -pose.dx
            pose.eyeDx = [1, -1, -1, 1, 1, 0, -1, 1][(f / 4) % 8]

        case .alert:
            pose.tall = true
            pose.heat = blue
            pose.tips = f % 3
            pose.dx = (f / 2) % 4 == 0 ? (f % 2 == 0 ? 1 : -1) : 0
            pose.glowUp = true
            pose.eyes = .wide

        case .happy:
            pose.tall = (f / 2) % 7 < 5
            pose.tips = f % 3
            pose.glowUp = true
            pose.eyes = .happy

        case .waving:
            pose.tips = slowTips[(f / 5) % slowTips.count]
            pose.arm = (f / 3) % 2
            pose.glowUp = (f / 18) % 2 == 0
            if blink { pose.eyes = .closed }
        }

        // --- sleeping coal
        if mood == .sleeping {
            let bx = bx0
            let breathe = (f / 14) % 2 == 0
            for (r, row) in coal.enumerated() {
                for (c, ch) in row.enumerated() {
                    let x = bx + c, y = 5 + r
                    switch ch {
                    case "a": px(x, y, 1, 1, ash)
                    case "L": px(x, y, 1, 1, ashLight)
                    case "A": px(x, y, 1, 1, ashDark)
                    default: break
                    }
                }
            }
            // glowing cracks pulse slowly
            let crack = breathe ? crackHot : crackDim
            for (x, y) in [(3, 8), (4, 9), (7, 9), (8, 10), (5, 11), (1, 11)] { px(bx + x, y + 1, 1, 1, crack) }
            if breathe { px(bx + 4, 10, 1, 1, crackDim) }
            // a last flicker on top
            if (f / 9) % 3 != 0 { px(bx + 5, 6, 1, 1, crackDim) }
            // closed eyes
            px(bx + 2, 10, 2, 1, eyeColor); px(bx + 6, 10, 2, 1, eyeColor)
            // a tiny smoke wisp rising
            let t = f % 36
            if t < 30 {
                let sy = 5 - t / 6
                let sx = bx + 6 + [0, 1, 1, 0, 0, 1][(t / 5) % 6]
                px(sx, sy, 1, 1, smoke.opacity(1 - Double(t) / 34))
            }
            let t2 = (f + 18) % 36
            if t2 < 24 { px(bx + 3 + (t2 / 8) % 2, 5 - t2 / 6, 1, 1, smoke.opacity(0.6 - Double(t2) / 48)) }
            return
        }

        let h = pose.heat
        func color(_ ch: Character) -> Color? {
            switch ch {
            case "d": return h.deep
            case "b": return h.base
            case "c": return h.core
            case "g": return h.glow
            case "w": return h.hot
            default: return nil
            }
        }

        let bx = bx0 + pose.dx
        let tips = pose.tall ? tallFrames[pose.tips % tallFrames.count] : tipFrames[pose.tips % tipFrames.count]
        let lower = lowerBody
        let rows = tips + lower
        for (r, row) in rows.enumerated() {
            let shift = r < 3 ? pose.lean : (r < 5 && pose.lean != 0 && (f / 2) % 2 == 0 ? pose.lean : 0)
            for (c, ch) in row.enumerated() {
                guard var col = color(ch) else { continue }
                // the very tips burn hottest when flaring
                if pose.tall && r <= 1 && ch == "b" { col = r == 0 ? h.hot : h.glow }
                // the inner tongue glows when breathing in
                if r < 5 && ch == "c" && (pose.glowUp || pose.tall) { col = r < 3 && pose.tall ? h.hot : h.glow }
                px(bx + c + shift, r, 1, 1, col)
            }
        }

        // --- waving arm on the right side (stubby flame hand pivoting up/down from shoulder)
        if pose.arm >= 0 {
            let ax = bx + 10
            if pose.arm == 0 {
                // raised up beside the face
                px(ax, 6, 1, 2, h.base)
                px(ax + 1, 7, 1, 1, h.base)
                px(ax + 1, 6, 2, 1, h.core)
                px(ax + 2, 5, 1, 1, h.core)
                px(ax + 1, 5, 1, 1, h.glow)
            } else {
                // lowered out horizontally from the shoulder
                px(ax, 7, 1, 2, h.base)
                px(ax + 1, 8, 1, 1, h.base)
                px(ax + 1, 7, 1, 1, h.core)
                px(ax + 2, 8, 1, 1, h.core)
                px(ax + 2, 7, 1, 1, h.glow)
            }
        }

        // --- eyes
        let ey = 8 + pose.eyeDy
        for (i, exBase) in [bx + 2, bx + 6].enumerated() {
            let ex = exBase + pose.eyeDx
            switch pose.eyes {
            case .open:
                px(ex, ey, 2, 2, eyeColor)
            case .closed:
                px(ex, ey + 1, 2, 1, eyeColor)
            case .wide:
                px(ex, ey - 1, 2, 3, eyeColor)
            case .focused:
                // narrowed: a heavy lid over the top half
                px(ex, ey, 2, 1, h.deep)
                px(ex, ey + 1, 2, 1, eyeColor)
            case .happy:
                let cx = i == 0 ? bx + 2 : bx + 7
                px(cx, ey - 1, 1, 1, eyeColor)
                px(cx - 1, ey, 3, 1, eyeColor)
                px(cx - 1, ey + 1, 1, 1, eyeColor)
                px(cx + 1, ey + 1, 1, 1, eyeColor)
            }
        }

        // --- effects
        switch mood {
        case .thinking:
            // two sparks drifting up beside the head
            for k in 0..<2 {
                let t = (f + k * 11) % 22
                let y = 7 - t / 3
                guard y >= 0 else { continue }
                let x = 15 + (k == 0 ? 0 : 1) + ((t / 4) % 2 == 0 ? 0 : 1) * (k == 0 ? 1 : -1)
                px(x, y, 1, 1, t < 12 ? sparkB : sparkA.opacity(1 - Double(t - 12) / 12))
            }
        case .working:
            // sparks shooting up from the tips
            for k in 0..<3 {
                let t = (f * 2 + k * 5) % 14
                let x = bx + [1, 6, 9][k] + (t > 7 ? [-1, 1, 1][k] : 0) + pose.lean
                let y = 2 - t / 2 + (k == 1 ? -1 : 0)
                if y >= 0 && t < 10 { px(x, y, 1, 1, t < 4 ? sparkB : sparkA) }
            }
            if f % 7 == 0 { px(2, 4, 1, 1, sparkC) }
            if f % 9 == 4 { px(15, 6, 1, 1, sparkA) }
        case .reading:
            break
        case .searching:
            // a scout spark circling the flame
            let path = [(15, 9), (16, 7), (16, 5), (15, 3), (13, 1), (10, 0), (7, 0), (4, 1), (2, 3), (1, 5), (1, 7), (2, 9)]
            let (sx, sy) = path[(f / 2) % path.count]
            px(sx, sy, 1, 1, sparkB)
            let (tx, ty) = path[((f / 2) + path.count - 1) % path.count]
            px(tx, ty, 1, 1, sparkC.opacity(0.7))
        case .alert:
            if (f / 3) % 2 == 0 {
                px(16, 2, 1, 3, alertColor); px(16, 6, 1, 1, alertColor)
            } else {
                px(16, 2, 1, 3, h.glow.opacity(0.6)); px(16, 6, 1, 1, h.glow.opacity(0.6))
            }
        case .happy:
            // embers popping outward from the flare, cooling as they fly
            for k in 0..<4 {
                let t = (f + k * 3) % 12
                guard t < 9 else { continue }
                let (sx, sy, vx, vy) = [(3, 4, -1, -1), (14, 3, 1, -1), (2, 9, -1, 0), (15, 8, 1, 0)][k]
                let x = sx + vx * (t / 3), y = sy + vy * (t / 3) - (vy == 0 ? t / 4 : 0)
                if x >= 0 && x < 18 && y >= 0 { px(x, y, 1, 1, t < 3 ? sparkB : (t < 6 ? sparkA : sparkC)) }
            }
            if (f / 2) % 8 == 0 { spark(16, 1, 1, sparkA) }
        case .idle:
            // rare lone ember drifting up
            let t = f % 70
            if t < 12 { px(bx + 7 + (t / 6), 2 - t / 4, 1, 1, sparkA.opacity(1 - Double(t) / 12)) }
        default:
            break
        }
    }

    /// Template image for the menu bar: the ember spirit's flame silhouette with eye cut-outs.
    static func statusIcon() -> NSImage {
        let p: CGFloat = 1.25
        let map = [
            "......X....",
            ".....XX....",
            ".X...XXX...",
            ".XX.XXXX..X",
            "XXXXXXXXXXX",
            "XXXXXXXXXXX",
            "XX..XXX..XX",
            "XX..XXX..XX",
            "XXXXXXXXXXX",
            ".XXXXXXXXX.",
            "...XXXXX...",
        ]
        let ox = ((18 - CGFloat(map[0].count) * p) / 2).rounded()
        let oy = ((14 - CGFloat(map.count) * p) / 2).rounded()
        let img = NSImage(size: NSSize(width: 18, height: 14), flipped: true) { _ in
            NSColor.black.setFill()
            for (r, row) in map.enumerated() {
                for (c, ch) in row.enumerated() where ch == "X" {
                    NSBezierPath(rect: NSRect(x: ox + CGFloat(c) * p, y: oy + CGFloat(r) * p, width: p, height: p)).fill()
                }
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
