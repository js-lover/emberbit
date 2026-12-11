import AppKit
import SwiftUI

// EmberbitPromo banner <out.png>
// EmberbitPromo frames <dir> <t1> <t2> ...      (preview PNGs of the video at given seconds)
// EmberbitPromo video <out.mp4> [fps]           (renders all frames and pipes them into ffmpeg)

_ = NSApplication.shared

@MainActor
func renderCG<V: View>(_ view: V, scale: CGFloat) -> CGImage? {
    let r = ImageRenderer(content: view)
    r.scale = scale
    r.isOpaque = true
    return r.cgImage
}

func writePNG(_ img: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    rep.size = NSSize(width: img.width / 2, height: img.height / 2) // 144 dpi metadata for @2x
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    try? data.write(to: URL(fileURLWithPath: path))
    print("wrote \(path) (\(img.width)x\(img.height))")
}

@MainActor func run() throws {
let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: EmberbitPromo banner <out.png> | frames <dir> <t...> | video <out.mp4> [fps]")
    exit(2)
}

let ffmpeg = ProcessInfo.processInfo.environment["FFMPEG"] ?? "/opt/homebrew/bin/ffmpeg"

switch args[1] {
case "banner":
    if let img = renderCG(BannerView(), scale: 2) { writePNG(img, to: args[2]) }

case "frames":
    let dir = args[2]
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let grain = Grain.make(width: 1920, height: 1080)
    for s in args.dropFirst(3) {
        guard let t = Double(s) else { continue }
        if let img = renderCG(VideoFrame(t: t, grain: grain), scale: 2) {
            writePNG(img, to: "\(dir)/frame-\(String(format: "%05.2f", t)).png")
        }
    }

case "video":
    let out = args[2]
    let fps = args.count > 3 ? Double(args[3]) ?? 60 : 60
    let w = 1920, h = 1080
    let n = Int((Story.duration * fps).rounded())
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: ffmpeg)
    proc.arguments = ["-y", "-hide_banner", "-loglevel", "error",
                      "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(w)x\(h)", "-framerate", "\(Int(fps))", "-i", "-",
                      "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-tune", "animation",
                      "-pix_fmt", "yuv420p", "-profile:v", "high", "-level", "4.2",
                      "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                      "-vf", "scale=out_color_matrix=bt709:out_range=tv",
                      "-movflags", "+faststart", "-an", out]
    let pipe = Pipe()
    proc.standardInput = pipe
    try proc.run()
    let grain = Grain.make(width: w, height: h)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let bpr = w * 4
    var buf = [UInt8](repeating: 0, count: bpr * h)
    let start = Date()
    for i in 0..<n {
        autoreleasepool {
            let t = Double(i) / fps
            guard let img = renderCG(VideoFrame(t: t, grain: grain), scale: 2) else { return }
            buf.withUnsafeMutableBytes { raw in
                let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr, space: cs,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                ctx.interpolationQuality = .none
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            buf.withUnsafeBytes { pipe.fileHandleForWriting.write(Data($0)) }
            if i % 60 == 0 {
                let el = Date().timeIntervalSince(start)
                print(String(format: "frame %d/%d  (%.0fs elapsed)", i, n, el))
                fflush(stdout)
            }
        }
    }
    try pipe.fileHandleForWriting.close()
    proc.waitUntilExit()
    print("wrote \(out) (\(n) frames, exit \(proc.terminationStatus))")

case "audio":
    let (l, r) = SoundTrack.render()
    try SoundTrack.writeWAV(l, r, to: args[2])
    let peak = max(l.map(abs).max() ?? 0, r.map(abs).max() ?? 0)
    print("wrote \(args[2]) (\(l.count) frames, peak \(peak))")

default:
    print("unknown command \(args[1])")
    exit(2)
}
}

try MainActor.assumeIsolated { try run() }
