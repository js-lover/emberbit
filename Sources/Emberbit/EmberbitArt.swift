import AppKit
import SwiftUI

/// Offline art generation for Emberbit:
/// - `Emberbit --icon <dir>`: AppIcon.iconset + AppIcon.icns + AppIcon-1024.png
/// - `Emberbit --mascot-sheet <dir>`: contact sheets of every mood (large + real size)
@MainActor
enum EmberbitArt {
    static let moods: [(String, MascotMood)] = [
        ("idle", .idle), ("sleeping", .sleeping), ("thinking", .thinking), ("working", .working),
        ("reading", .reading), ("searching", .searching), ("alert", .alert), ("happy", .happy), ("waving", .waving),
    ]

    // MARK: Icon

    /// Draws the icon into a `size`x`size` canvas (macOS icon grid: 824/1024 rounded square).
    static func drawIcon(_ ctx: inout GraphicsContext, size s: CGFloat) {
        let k = s / 1024
        let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
        let shape = Path(roundedRect: tile, cornerRadius: 185 * k, style: .continuous)
        func hex(_ v: UInt32, _ a: Double = 1) -> Color {
            Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255).opacity(a)
        }

        // soft drop shadow
        var sh = ctx
        sh.addFilter(.shadow(color: .black.opacity(0.4), radius: 14 * k, x: 0, y: 10 * k))
        sh.fill(shape, with: .color(.black))

        // charcoal -> warm black, lit from where the ember sits
        let center = CGPoint(x: tile.midX, y: 600 * k)
        ctx.fill(shape, with: .radialGradient(
            Gradient(stops: [.init(color: hex(0x2E1C14), location: 0), .init(color: hex(0x16100D), location: 0.55),
                             .init(color: hex(0x0A0807), location: 1)]),
            center: center, startRadius: 0, endRadius: 560 * k))

        // pixel size for the spirit, crisp integer pixels whenever possible
        var p = 46 * k
        if p >= 2 { p = p.rounded(.down) }
        let ox = tile.midX - 9 * p            // body spans grid cols 4..<14, centered on col 9
        let oy = 505 * k - 6.5 * p            // 13 rows (row 0 is effects space, so this sits optically centered)
        let floorY = oy + 13 * p

        ctx.drawLayer { c in
            c.clip(to: shape)
            // ember glow behind the spirit
            c.fill(Path(tile), with: .radialGradient(
                Gradient(stops: [.init(color: hex(0xFF7A2F, 0.55), location: 0), .init(color: hex(0xD93A1E, 0.2), location: 0.45),
                                 .init(color: hex(0xD93A1E, 0), location: 1)]),
                center: CGPoint(x: tile.midX, y: oy + 7 * p), startRadius: 0, endRadius: 420 * k))
            // a hot bed of coals under it: an elliptical haze (radial gradient squashed vertically)
            c.drawLayer { f in
                f.translateBy(x: tile.midX, y: floorY)
                f.scaleBy(x: 1, y: 0.16)
                f.fill(Path(CGRect(x: -400 * k, y: -400 * k, width: 800 * k, height: 800 * k)), with: .radialGradient(
                    Gradient(colors: [hex(0xFFC94A, 0.55), hex(0xFF7A2F, 0.22), hex(0xFF7A2F, 0)]),
                    center: .zero, startRadius: 0, endRadius: 300 * k))
            }
            // embers rising off the flame, on the spirit's pixel grid (offsets in grid pixels from the body center)
            let sparks: [(CGFloat, CGFloat, UInt32, Double, CGFloat)] = [
                (2.8, -0.8, 0xFFF1C9, 0.95, 0.5), (-4.2, 0.8, 0xFFC94A, 0.9, 0.5), (5.6, -1.6, 0xFFC94A, 0.7, 0.5),
                (-2.3, -1.8, 0xFF7A2F, 0.6, 0.5), (6.6, 3.2, 0xFF7A2F, 0.5, 0.5), (-6.4, 4.5, 0xFFC94A, 0.4, 0.5),
            ]
            for (gx, gy, col, a, sz) in sparks {
                let q = max(1, (p * sz).rounded())
                let x = (tile.midX + gx * p).rounded(), y = (oy + gy * p).rounded()
                c.fill(Path(CGRect(x: x, y: y, width: q, height: q)), with: .color(hex(col, a)))
            }
        }

        // the ember spirit itself, with a faint warm bloom
        var b = ctx
        b.addFilter(.shadow(color: hex(0xFF7A2F, 0.6), radius: 30 * k))
        b.translateBy(x: p >= 2 ? ox.rounded() : ox, y: p >= 2 ? oy.rounded() : oy)
        // frame 13: eyes centered, inner glow lit, no blink
        MascotRenderer.draw(&b, p: p, mood: .idle, frame: 13)

        // fine inner rim for a crisp edge
        ctx.stroke(shape, with: .color(.white.opacity(0.07)), lineWidth: max(1, 3 * k))
    }

    static func iconPNG(size: Int) -> Data? {
        let s = CGFloat(size)
        let r = ImageRenderer(content: Canvas { ctx, _ in drawIcon(&ctx, size: s) }.frame(width: s, height: s))
        r.scale = 1
        guard let cg = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    static func writeIcon(outDir: String) {
        let out = URL(fileURLWithPath: outDir)
        let set = out.appendingPathComponent("AppIcon.iconset")
        try? FileManager.default.removeItem(at: set)
        try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                try? iconPNG(size: base * scale)?.write(to: set.appendingPathComponent(name))
            }
        }
        try? iconPNG(size: 1024)?.write(to: out.appendingPathComponent("AppIcon-1024.png"))
        try? iconPNG(size: 64)?.write(to: out.appendingPathComponent("AppIcon-64.png"))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        p.arguments = ["-c", "icns", set.path, "-o", out.appendingPathComponent("AppIcon.icns").path]
        try? p.run(); p.waitUntilExit()
        print("wrote \(out.appendingPathComponent("AppIcon.icns").path) (iconutil exit \(p.terminationStatus))")
    }

    // MARK: Contact sheet

    static func writeSheet(outDir: String) {
        let frames = 10
        func sheet(pixel: CGFloat, step: Int, scale: CGFloat, name: String) {
            let cw = MascotView.cols * pixel + 12, ch = MascotView.rows * pixel + 12
            let labelW: CGFloat = 80
            let view = VStack(alignment: .leading, spacing: 0) {
                ForEach(moods, id: \.0) { label, mood in
                    HStack(spacing: 0) {
                        Text(label).font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.8)).frame(width: labelW, alignment: .leading)
                        ForEach(0..<frames, id: \.self) { i in
                            Canvas { ctx, _ in
                                ctx.translateBy(x: 6, y: 6)
                                MascotRenderer.draw(&ctx, p: pixel, mood: mood, frame: 100 + i * step)
                            }
                            .frame(width: cw, height: ch)
                        }
                    }
                }
            }
            .padding(10)
            .background(Color.black)
            let r = ImageRenderer(content: view)
            r.scale = scale
            if let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
                try? png.write(to: url)
                print("wrote \(url.path)")
            }
        }
        sheet(pixel: 8, step: 2, scale: 1, name: "mascot-sheet.png")
        sheet(pixel: 2, step: 2, scale: 2, name: "mascot-sheet-2x.png")
        sheet(pixel: 1, step: 2, scale: 2, name: "mascot-sheet-mini.png")
    }
}
