import SwiftUI

// Deterministic animation helpers: everything is a pure function of time `t` (seconds).

@inline(__always) func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
@inline(__always) func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }
@inline(__always) func lerpD(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Linear 0...1 progress of `t` through [start, start + dur].
func prog(_ t: Double, _ start: Double, _ dur: Double) -> Double { clamp01((t - start) / dur) }

func easeInOut(_ x: Double) -> Double {
    let x = clamp01(x)
    return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
}
func easeOut(_ x: Double) -> Double { let x = clamp01(x); return 1 - pow(1 - x, 4) }
func easeIn(_ x: Double) -> Double { let x = clamp01(x); return x * x * x }

/// SwiftUI-like spring step response (0 -> 1) for an animation that started at `start`.
/// `response` ~ period in seconds, `damping` = damping fraction (1 = critical).
func spring(_ t: Double, _ start: Double, response: Double = 0.5, damping: Double = 0.82) -> Double {
    let x = t - start
    guard x > 0 else { return 0 }
    let w = 2 * Double.pi / response
    let z = damping
    if z >= 1 {
        return 1 - exp(-w * x) * (1 + w * x)
    }
    let wd = w * sqrt(1 - z * z)
    return 1 - exp(-z * w * x) * (cos(wd * x) + (z * w / wd) * sin(wd * x))
}

/// A value that springs between keyframes: [(time, value)]. Each change springs from the
/// value at that moment toward the new target.
func springTrack(_ t: Double, _ keys: [(Double, Double)], response: Double = 0.5, damping: Double = 0.85) -> Double {
    guard !keys.isEmpty else { return 0 }
    var idx = 0
    for (i, k) in keys.enumerated() where t >= k.0 { idx = i }
    guard idx > 0 else { return keys[0].1 }
    // previous segment is assumed settled (keys are spaced longer than the spring)
    let from = keys[idx - 1].1, to = keys[idx].1
    return from + (to - from) * spring(t, keys[idx].0, response: response, damping: damping)
}

/// Step-wise discrete value from keyframes.
func stepTrack<T>(_ t: Double, _ keys: [(Double, T)]) -> T {
    var v = keys[0].1
    for (kt, kv) in keys where t >= kt { v = kv }
    return v
}

/// Index of the active key and progress (0...1, eased) of the crossfade into it.
func fadeTrack<T>(_ t: Double, _ keys: [(Double, T)], dur: Double = 0.28) -> (prev: T, cur: T, p: Double) {
    var idx = 0
    for (i, k) in keys.enumerated() where t >= k.0 { idx = i }
    let p = idx == 0 ? 1 : easeInOut(prog(t, keys[idx].0, dur))
    return (keys[max(0, idx - 1)].1, keys[idx].1, p)
}

// MARK: - Layouts

/// Reports the child's height scaled by `p` (0 = collapsed), placing it top-aligned. Pair with `.clipped()`.
struct Reveal: Layout {
    var p: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let sz = s.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? sz.width, height: max(0, sz.height * p))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

/// Two children stacked at top-center; the reported height blends from the first child's to the second's.
struct Blend: Layout {
    var p: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = ProposedViewSize(width: proposal.width, height: nil)
        let a = subviews.first?.sizeThatFits(ideal) ?? .zero
        let b = subviews.count > 1 ? subviews[1].sizeThatFits(ideal) : a
        return CGSize(width: proposal.width ?? max(a.width, b.width), height: max(0, a.height + (b.height - a.height) * p))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for s in subviews {
            s.place(at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

extension View {
    /// Height-reveal with fade; `gap` is spacing above the element that collapses with it.
    func revealed(_ p: Double, gap: CGFloat = 0) -> some View {
        Reveal(p: CGFloat(max(0, p))) {
            self.padding(.top, gap)
                .opacity(clamp01((p - 0.35) / 0.65))
                .offset(y: CGFloat((1 - clamp01(p)) * -6))
        }
        .clipped()
    }
}

// MARK: - Cursor targets

struct TargetKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func target(_ id: String) -> some View {
        anchorPreference(key: TargetKey.self, value: .bounds) { [id: $0] }
    }
}
