import AppKit
import SwiftUI

// Copies of the small app types the symlinked sources (Mascot, ClaudeSpinner, AgentEvents)
// depend on. Keep in sync with Sources/Emberbit/IslandView.swift, SystemState.swift and
// MenuBarScanner.swift.

enum Palette {
    static let orange = Color(red: 1.0, green: 0.478, blue: 0.184)      // #FF7A2F
    static let orangeLight = Color(red: 1.0, green: 0.659, blue: 0.4)   // #FFA866
    static let emberRed = Color(red: 0.851, green: 0.227, blue: 0.118)  // #D93A1E
    static let gold = Color(red: 1.0, green: 0.788, blue: 0.29)         // #FFC94A
    static let whiteHot = Color(red: 1.0, green: 0.945, blue: 0.788)    // #FFF1C9
    static let green = Color(red: 0.49, green: 0.85, blue: 0.56)
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.36)
    static let red = Color(red: 1.0, green: 0.45, blue: 0.42)
    static let text = Color.white
    static let text2 = Color.white.opacity(0.62)
    static let text3 = Color.white.opacity(0.38)
    static let card = Color.white.opacity(0.07)
}

struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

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

enum TextMetrics {
    static func width(_ s: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> CGFloat {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }
}

private struct AnimationsPausedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var animationsPaused: Bool {
        get { self[AnimationsPausedKey.self] }
        set { self[AnimationsPausedKey.self] = newValue }
    }
}
