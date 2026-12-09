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

        // soft drop shadow
        var sh = ctx
        sh.addFilter(.shadow(color: .black.opacity(0.35), radius: 14 * k, x: 0, y: 10 * k))
        sh.fill(shape, with: .color(.black))

        // twilight gradient
        ctx.fill(shape, with: .linearGradient(
            Gradient(colors: [Color(red: 0.36, green: 0.42, blue: 0.95), Color(red: 0.20, green: 0.17, blue: 0.52)]),
            startPoint: CGPoint(x: tile.midX, y: tile.minY), endPoint: CGPoint(x: tile.midX, y: tile.maxY)))
        // top sheen
        ctx.fill(shape, with: .radialGradient(
            Gradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0)]),
            center: CGPoint(x: tile.midX, y: tile.minY + 120 * k), startRadius: 0, endRadius: 520 * k))

        ctx.drawLayer { c in
            c.clip(to: shape)
            // a few pixel stars
            let star = Color(red: 1, green: 0.95, blue: 0.75)
            for (x, y, r) in [(230.0, 250.0, 14.0), (790.0, 220.0, 18.0), (720.0, 370.0, 10.0), (300.0, 420.0, 9.0), (860.0, 520.0, 9.0)] {
                let q = max(1, (r * k).rounded())
                c.fill(Path(CGRect(x: (x * k).rounded(), y: (y * k).rounded(), width: q, height: q)), with: .color(star.opacity(0.9)))
            }
            // the notch / island Emberbit perches on
            let bar = CGRect(x: 190 * k, y: 752 * k, width: 644 * k, height: 96 * k)
            c.fill(Path(roundedRect: bar, cornerRadius: 48 * k, style: .continuous), with: .color(Color(white: 0.05)))
        }

        // Emberbit, centered above the island, crisp integer pixels when possible
        var p = 38 * k
        if p >= 2 { p = p.rounded(.down) }
        // resting bird occupies grid cols 2..<16, rows 1..<13
        let birdW = 14 * p
        let ox = (s - birdW) / 2 - 2 * p
        let feetY = 752 * k                      // feet stand on the island's top edge
        let oy = feetY - 13 * p
        var b = ctx
        b.translateBy(x: p >= 2 ? ox.rounded() : ox, y: p >= 2 ? oy.rounded() : oy)
        MascotRenderer.draw(&b, p: p, mood: .idle, frame: 6)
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
