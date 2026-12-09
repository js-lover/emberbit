import AppKit
import SwiftUI

enum MascotMood: Equatable {
    case idle, sleeping, thinking, working, reading, searching, alert, happy, waving
}

/// Pixel-art Emberbit: a chubby little bird perched on the notch edge.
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

    // Emberbit palette: sunny butter-yellow body, amber shade, tangerine beak & feet, pink cheeks.
    static let bodyColor = rgb(0xFFD54F)
    static let shadeColor = rgb(0xF0A030)
    static let lightColor = rgb(0xFFF3B8)
    static let bellyColor = rgb(0xFFEBA8)
    static let beakColor = rgb(0xFF8A1F)
    static let beakDark = rgb(0xC85A10)
    static let blushColor = rgb(0xFF8DA1)
    static let eyeColor = rgb(0x22192E)
    static let shineColor = Color.white
    static let sparkA = rgb(0xFFE680)
    static let sparkB = Color.white
    static let zColor = rgb(0xB8C8FF)
    static let alertColor = rgb(0xFF6A5C)
    static let bookCover = rgb(0x4CB7C9)
    static let bookPage = rgb(0xF4F1E8)
    static let lensRim = rgb(0xC9D3E0)
    static let lensGlass = rgb(0x7FC8F0)
    static let handleColor = rgb(0x8A5A3C)

    enum Eyes { case open, closed, happy, wide }

    struct Pose {
        var dx = 0, dy = 0            // body offset
        var airborne = false
        var wingL = 0, wingR = 0      // 0 tucked, 1 out, 2 raised, 3 raised high
        var eyes: Eyes = .open
        var eyeDx = 0, eyeDy = 0
        var beakOpen = false
        var tuftUp = false
    }

    /// Body silhouette, 12x9, relative to the body's top-left. Y body, L highlight, B belly, S shade.
    private static let bodyMap = [
        "...YYYYYY...",
        ".YYLLYYYYYY.",
        ".YLYYYYYYYY.",
        "YYYYYYYYYYYY",
        "YYYYYYYYYYYY",
        "YYYYYYYYYYYY",
        "YYYYYYYYYYYY",
        ".SYYBBBBYYS.",
        "..SSSSSSSS..",
    ]

    static func draw(_ ctx: inout GraphicsContext, p: CGFloat, mood: MascotMood, frame f: Int) {
        func px(_ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1, _ c: Color) {
            ctx.fill(Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: CGFloat(w) * p, height: CGFloat(h) * p)), with: .color(c))
        }
        func sparkle(_ x: Int, _ y: Int, _ phase: Int, _ c: Color) {
            switch phase % 4 {
            case 0: px(x, y, 1, 1, c)
            case 1: px(x - 1, y, 3, 1, c); px(x, y - 1, 1, 3, c)
            case 2: px(x, y, 1, 1, c)
            default: break
            }
        }
        func zed(_ x: Int, _ y: Int) {
            px(x, y, 3, 1, zColor); px(x + 1, y + 1, 1, 1, zColor); px(x, y + 2, 3, 1, zColor)
        }

        let baseX = 3, baseY = 2, ground = 12
        var pose = Pose()
        let blink = f % 52 < 2

        switch mood {
        case .idle:
            pose.dy = (f / 10) % 2
            if blink { pose.eyes = .closed }
            pose.eyeDx = [0, 1, 0, -1][(f / 28) % 4]
            let flutter = f % 90
            if flutter < 6 { pose.wingL = flutter % 2 == 0 ? 1 : 0; pose.wingR = pose.wingL }

        case .sleeping:
            pose.dy = (f / 16) % 2
            pose.eyes = .closed

        case .thinking:
            pose.dy = (f / 12) % 2
            pose.eyeDy = -1
            pose.eyeDx = (f / 24) % 2 == 0 ? 1 : 0
            pose.wingR = 1
            if blink { pose.eyes = .closed }

        case .working:
            let ph = (f / 2) % 2
            pose.dy = ph
            pose.beakOpen = ph == 1
            pose.eyeDy = 1
            pose.wingL = ph == 0 ? 1 : 0
            pose.wingR = ph == 0 ? 0 : 1
            if blink { pose.eyes = .closed }

        case .reading:
            pose.dy = (f / 12) % 2
            pose.eyeDx = [-1, 0, 1, 1, 0, -1][(f / 4) % 6]
            pose.eyeDy = 1
            if f % 64 < 2 { pose.eyes = .closed }

        case .searching:
            let look = (f / 6) % 4
            pose.dx = look >= 2 ? -1 : 0
            pose.eyeDx = look >= 2 ? -1 : 1
            pose.dy = (f / 3) % 4 == 0 ? 1 : 0

        case .alert:
            let seq = [0, -1, -2, -3, -3, -2, -1, 0, 1, 0, 0, 0]
            pose.dy = seq[f % seq.count]
            pose.airborne = pose.dy < 0
            pose.wingL = pose.airborne ? 2 : 1
            pose.wingR = pose.wingL
            pose.eyes = .wide
            pose.tuftUp = true

        case .happy:
            let seq = [0, -2, -3, -3, -3, -2, 0, 1, 0, 0, 0, 0, 0, 0]
            pose.dy = seq[f % seq.count]
            pose.airborne = pose.dy < 0
            pose.wingL = pose.airborne ? ((f / 2) % 2 == 0 ? 3 : 2) : 1
            pose.wingR = pose.wingL
            pose.eyes = .happy
            pose.tuftUp = pose.airborne

        case .waving:
            pose.dy = (f / 10) % 2
            pose.wingR = (f / 3) % 2 == 0 ? 3 : 2
            if blink { pose.eyes = .closed }
        }

        let bx = baseX + pose.dx
        let by = baseY + pose.dy

        // --- feet (behind the body). On the ground they grip the edge; in the air they dangle.
        let fx = baseX
        if pose.airborne {
            let fy = by + 9
            px(fx + 4, fy, 1, 1, beakColor); px(fx + 7, fy, 1, 1, beakColor)
            px(fx + 3, fy + 1, 2, 1, beakColor); px(fx + 7, fy + 1, 2, 1, beakColor)
        } else {
            px(fx + 4, ground - 1, 1, 1, beakColor); px(fx + 7, ground - 1, 1, 1, beakColor)
            px(fx + 3, ground, 2, 1, beakColor); px(fx + 7, ground, 2, 1, beakColor)
        }

        // --- tuft
        px(bx + 6, by - 1, 1, 1, bodyColor)
        px(bx + 7, by - 2, 1, 1, shadeColor)
        if pose.tuftUp { px(bx + 7, by - 3, 1, 1, shadeColor) }

        // --- body
        for (r, row) in bodyMap.enumerated() {
            for (c, ch) in row.enumerated() {
                switch ch {
                case "Y": px(bx + c, by + r, 1, 1, bodyColor)
                case "L": px(bx + c, by + r, 1, 1, lightColor)
                case "S": px(bx + c, by + r, 1, 1, shadeColor)
                case "B": px(bx + c, by + r, 1, 1, bellyColor)
                default: break
                }
            }
        }

        // --- wings
        func wing(_ state: Int, _ side: Int) {
            let x0 = side < 0 ? bx - 1 : bx + 12
            let out = x0 + side
            switch state {
            case 1: px(x0, by + 5, 1, 1, shadeColor); px(out, by + 4, 1, 2, shadeColor)
            case 2: px(x0, by + 4, 1, 2, shadeColor); px(out, by + 3, 1, 2, shadeColor)
            case 3: px(x0, by + 4, 1, 1, shadeColor); px(out, by + 2, 1, 2, shadeColor); px(out + side, by + 1, 1, 1, shadeColor)
            default: px(x0, by + 5, 1, 2, shadeColor)
            }
        }
        wing(pose.wingL, -1)
        if mood != .searching { wing(pose.wingR, 1) }

        // --- cheeks
        px(bx + 1, by + 5, 2, 1, blushColor)
        px(bx + 9, by + 5, 2, 1, blushColor)

        // --- beak
        px(bx + 5, by + 5, 2, 1, beakColor)
        if pose.beakOpen { px(bx + 5, by + 6, 2, 1, beakDark) }

        // --- eyes
        let ey = by + 3 + pose.eyeDy
        for exBase in [bx + 3, bx + 7] {
            let ex = exBase + pose.eyeDx
            switch pose.eyes {
            case .open:
                px(ex, ey, 2, 2, eyeColor); px(ex, ey, 1, 1, shineColor)
            case .closed:
                px(ex, ey + 1, 2, 1, eyeColor)
            case .wide:
                px(ex, ey - 1, 2, 3, eyeColor); px(ex, ey - 1, 1, 1, shineColor)
            case .happy:
                let cx = exBase == bx + 3 ? bx + 3 : bx + 8
                px(cx - 1, ey + 1, 1, 1, eyeColor); px(cx, ey, 1, 1, eyeColor); px(cx + 1, ey + 1, 1, 1, eyeColor)
            }
        }

        // --- extras
        switch mood {
        case .sleeping:
            let ph = f % 40
            zed(15 + ph / 20, 4 - ph / 10)
            let ph2 = (f + 20) % 40
            if ph2 < 32 { zed(14 + ph2 / 20, 4 - ph2 / 10) }
        case .thinking:
            let n = (f / 6) % 4
            let dot = Color(white: 0.9)
            for i in 0..<n { px(13 + i * 2, 1, 1, 1, dot) }
        case .working:
            // little bits flying off the keyboard
            let t = f % 8
            px(15 + (t / 4), 4 - t / 2, 1, 1, sparkA)
            if (f / 4) % 2 == 0 { px(1, 3, 1, 1, sparkB) }
        case .reading:
            // tiny open book held under the beak
            let pageY = by + 6
            px(bx + 3, pageY, 6, 1, bookPage)
            px(bx + 2, pageY + 1, 8, 1, bookCover)
            px(bx + 5 + (f / 30) % 2, pageY, 1, 1, Color(white: 0.75))
            let scan = (f / 4) % 6
            px(bx + 3 + scan, pageY, 1, 1, rgb(0x6A7A8A))
        case .searching:
            // magnifier held in the right wing, glass glints
            let lx = bx + 13, ly = by + 3
            px(lx, ly - 1, 2, 1, lensRim); px(lx, ly + 2, 2, 1, lensRim)
            px(lx - 1, ly, 1, 2, lensRim); px(lx + 2, ly, 1, 2, lensRim)
            px(lx, ly, 2, 2, lensGlass)
            if (f / 3) % 4 == 0 { px(lx, ly, 1, 1, Color.white) }
            px(lx - 1, ly + 2, 1, 1, handleColor); px(bx + 12, ly + 3, 1, 1, handleColor)
            px(bx + 12, by + 6, 1, 1, shadeColor)
        case .alert:
            if (f / 3) % 2 == 0 {
                px(16, 1, 1, 3, alertColor); px(16, 5, 1, 1, alertColor)
            }
        case .happy:
            sparkle(1, 1, f / 2, sparkA)
            sparkle(16, 2, f / 2 + 1, sparkB)
            sparkle(16, 9, f / 2 + 2, sparkA)
            sparkle(1, 8, f / 2 + 3, sparkB)
        default:
            break
        }
    }

    /// Template image for the menu bar: Emberbit's silhouette with eye cut-outs.
    static func statusIcon() -> NSImage {
        let p: CGFloat = 1.25
        let map = [
            ".......X......",
            ".....XXXX.....",
            "...XXXXXXXX...",
            "..XXXXXXXXXX..",
            ".XXX..XX..XXX.",
            ".XXX..XX..XXX.",
            "XXXXXXXXXXXXXX",
            "X.XXXXXXXXXX.X",
            "...XXXXXXXX...",
            ".....X..X.....",
            "....XX..XX....",
        ]
        let img = NSImage(size: NSSize(width: 18, height: 14), flipped: true) { _ in
            NSColor.black.setFill()
            for (r, row) in map.enumerated() {
                for (c, ch) in row.enumerated() where ch == "X" {
                    NSBezierPath(rect: NSRect(x: CGFloat(c) * p, y: CGFloat(r) * p, width: p, height: p)).fill()
                }
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
