import Foundation

// Sound design for the demo video, fully synthesized (no samples, no system sounds).
// Cue times are derived from the same `Story` / `Script` / `CursorPath` constants that drive
// the picture (see Video.swift), so audio stays in sync when the timeline changes.
//
// `EmberbitPromo audio <out.wav>` writes a 48 kHz stereo float WAV; render.sh loudness-normalizes
// it (-16 LUFS, <= -1 dBTP) and muxes it into out/demo.mp4.

let SR = 48_000

// MARK: - Deterministic RNG

struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }        // 0..1
    mutating func bi() -> Float { unit() * 2 - 1 }                                // -1..1
}

// MARK: - Filters

struct Biquad {
    enum Kind { case lowpass, highpass, bandpass }
    var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    init(_ k: Kind, _ f: Double, q: Double = 0.707) { set(k, f, q: q) }

    mutating func set(_ k: Kind, _ f: Double, q: Double = 0.707) {
        let w = 2 * Double.pi * min(f, Double(SR) * 0.45) / Double(SR)
        let cw = cos(w), alpha = sin(w) / (2 * q)
        var nb0 = 0.0, nb1 = 0.0, nb2 = 0.0
        switch k {
        case .lowpass: nb0 = (1 - cw) / 2; nb1 = 1 - cw; nb2 = (1 - cw) / 2
        case .highpass: nb0 = (1 + cw) / 2; nb1 = -(1 + cw); nb2 = (1 + cw) / 2
        case .bandpass: nb0 = alpha; nb1 = 0; nb2 = -alpha
        }
        let a0 = 1 + alpha
        b0 = Float(nb0 / a0); b1 = Float(nb1 / a0); b2 = Float(nb2 / a0)
        a1 = Float(-2 * cw / a0); a2 = Float((1 - alpha) / a0)
    }

    mutating func run(_ x: Float) -> Float {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

// MARK: - Reverb (Freeverb-style, stereo)

struct Reverb {
    var feedback: Float = 0.86
    var damp: Float = 0.35

    func process(_ input: [Float]) -> ([Float], [Float]) {
        let k = Double(SR) / 44_100
        let combLens = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
        let apLens = [556, 441, 341, 225]
        var result: [[Float]] = []
        for ch in 0..<2 {
            var cb = combLens.map { [Float](repeating: 0, count: Int(Double($0 + ch * 23) * k)) }
            var ci = [Int](repeating: 0, count: cb.count)
            var store = [Float](repeating: 0, count: cb.count)
            var ab = apLens.map { [Float](repeating: 0, count: Int(Double($0 + ch * 23) * k)) }
            var ai = [Int](repeating: 0, count: ab.count)
            var out = [Float](repeating: 0, count: input.count)
            for n in 0..<input.count {
                let x = input[n] * 0.015
                var acc: Float = 0
                for j in 0..<cb.count {
                    let y = cb[j][ci[j]]
                    store[j] = y * (1 - damp) + store[j] * damp
                    cb[j][ci[j]] = x + store[j] * feedback
                    ci[j] += 1; if ci[j] == cb[j].count { ci[j] = 0 }
                    acc += y
                }
                for j in 0..<ab.count {
                    let bv = ab[j][ai[j]]
                    ab[j][ai[j]] = acc + bv * 0.5
                    acc = bv - acc
                    ai[j] += 1; if ai[j] == ab[j].count { ai[j] = 0 }
                }
                out[n] = acc
            }
            result.append(out)
        }
        return (result[0], result[1])
    }
}

// MARK: - Mixer

struct Mixer {
    let count: Int
    var l: [Float], r: [Float], send: [Float]

    init(seconds: Double) {
        count = Int(seconds * Double(SR))
        l = [Float](repeating: 0, count: count); r = l; send = l
    }

    /// Mono source placed at `t` with equal-power pan (-1...1) and a reverb send amount.
    mutating func add(_ s: [Float], at t: Double, gain: Float, pan: Float = 0, rev: Float = 0) {
        let start = Int(t * Double(SR))
        let a = (Double(pan) + 1) * .pi / 4
        let gl = gain * Float(cos(a)) * 1.414, gr = gain * Float(sin(a)) * 1.414
        for (i, x) in s.enumerated() {
            let n = start + i
            guard n >= 0 && n < count else { continue }
            l[n] += x * gl; r[n] += x * gr; send[n] += x * gain * rev
        }
    }

    mutating func addStereo(_ sl: [Float], _ sr: [Float], at t: Double, gain: Float, rev: Float = 0) {
        let start = Int(t * Double(SR))
        for i in 0..<min(sl.count, sr.count) {
            let n = start + i
            guard n >= 0 && n < count else { continue }
            l[n] += sl[i] * gain; r[n] += sr[i] * gain; send[n] += (sl[i] + sr[i]) * 0.5 * gain * rev
        }
    }
}

// MARK: - Voices

enum Synth {
    static func n(_ sec: Double) -> Int { Int(sec * Double(SR)) }

    /// Additive tone with exponential decay. partials: (ratio, amp).
    static func tone(_ f: Double, dur: Double, attack: Double = 0.004, decay: Double = 0.35,
                     partials: [(Double, Double)] = [(1, 1)], glideTo: Double? = nil) -> [Float] {
        let len = n(dur)
        var out = [Float](repeating: 0, count: len)
        var phase = [Double](repeating: 0, count: partials.count)
        for i in 0..<len {
            let t = Double(i) / Double(SR)
            let p = Double(i) / Double(max(1, len - 1))
            let freq = glideTo.map { f * pow($0 / f, min(1, p * 3)) } ?? f
            let env = min(1, t / attack) * exp(-t / decay) * min(1, Double(len - i) / Double(n(0.01)))
            var v = 0.0
            for (k, (ratio, amp)) in partials.enumerated() {
                phase[k] += 2 * .pi * freq * ratio / Double(SR)
                // higher partials decay faster
                v += amp * sin(phase[k]) * exp(-t / (decay / max(1, ratio * 0.6)))
            }
            out[i] = Float(v * env)
        }
        return out
    }

    /// Soft bell / chime: slightly inharmonic partials.
    static func chime(_ f: Double, decay: Double = 0.9) -> [Float] {
        tone(f, dur: decay * 4, attack: 0.006, decay: decay, partials: [(1, 1), (2.01, 0.18), (2.76, 0.07), (4.07, 0.025)])
    }

    /// Plucked tick with a quick pitch drop and a touch of body.
    static func pluck(_ f: Double, decay: Double = 0.22) -> [Float] {
        tone(f * 1.012, dur: decay * 5, attack: 0.002, decay: decay, partials: [(1, 1), (2, 0.28), (3, 0.08)], glideTo: f)
    }

    /// Filtered noise swept between two band centers with a smooth swell envelope.
    static func whoosh(dur: Double, from f0: Double, to f1: Double, q: Double = 0.9, peak: Double = 0.55, seed: UInt64) -> [Float] {
        let len = n(dur)
        var rng = RNG(seed)
        var bp = Biquad(.bandpass, f0, q: q)
        var lp = Biquad(.lowpass, 9000)
        var out = [Float](repeating: 0, count: len)
        for i in 0..<len {
            let p = Double(i) / Double(len)
            if i % 32 == 0 { bp.set(.bandpass, f0 * pow(f1 / f0, p), q: q) }
            let env = p < peak ? pow(sin(p / peak * .pi / 2), 2) : pow(cos((p - peak) / (1 - peak) * .pi / 2), 2)
            out[i] = lp.run(bp.run(rng.bi())) * Float(env)
        }
        return out
    }

    /// Tiny UI click: bright transient + a short tick tone + soft low body.
    static func click(seed: UInt64, bright: Double = 3200) -> [Float] {
        var rng = RNG(seed)
        var hp = Biquad(.highpass, 1800)
        let len = n(0.06)
        var out = [Float](repeating: 0, count: len)
        for i in 0..<len {
            let t = Double(i) / Double(SR)
            let noise = hp.run(rng.bi()) * Float(exp(-t / 0.0025))
            let tick = Float(sin(2 * .pi * bright * t) * exp(-t / 0.006)) * 0.35
            let body = Float(sin(2 * .pi * 140 * t) * exp(-t / 0.012)) * 0.45
            out[i] = noise * 0.7 + tick + body
        }
        return out
    }

    /// Keyboard tap: short band-limited noise with a muted "thock".
    static func key(seed: UInt64, space: Bool = false) -> [Float] {
        var rng = RNG(seed)
        let center = space ? 1300.0 : 2200 + Double(rng.unit()) * 1400
        var bp = Biquad(.bandpass, center, q: 1.4)
        let len = n(0.05)
        let low = space ? 150.0 : 210 + Double(rng.unit()) * 60
        var out = [Float](repeating: 0, count: len)
        for i in 0..<len {
            let t = Double(i) / Double(SR)
            let click = bp.run(rng.bi()) * Float(exp(-t / 0.004)) * 1.6
            let thock = Float(sin(2 * .pi * low * t) * exp(-t / 0.009)) * 0.5
            out[i] = click + thock
        }
        return out
    }

    /// Low warm swell (sub + fifth + octave) for the island growing out of the notch.
    static func swell(_ root: Double, dur: Double, attack: Double) -> [Float] {
        let len = n(dur)
        var out = [Float](repeating: 0, count: len)
        for i in 0..<len {
            let t = Double(i) / Double(SR)
            let env = t < attack ? pow(sin(t / attack * .pi / 2), 2) : exp(-(t - attack) / (dur * 0.35))
            let v = sin(2 * .pi * root * t) + 0.5 * sin(2 * .pi * root * 1.5 * t) + 0.3 * sin(2 * .pi * root * 2 * t + 0.4)
            out[i] = Float(v * env * min(1, Double(len - i) / Double(n(0.05))))
        }
        return out
    }

    /// Closing bloom: sub drop + soft low noise puff.
    static func hit() -> [Float] {
        let len = n(3.2)
        var rng = RNG(77)
        var lp = Biquad(.lowpass, 700)
        var out = [Float](repeating: 0, count: len)
        var ph = 0.0
        for i in 0..<len {
            let t = Double(i) / Double(SR)
            let f = 50 + 30 * exp(-t / 0.06)
            ph += 2 * .pi * f / Double(SR)
            let sub = sin(ph) * exp(-t / 0.9) * min(1, t / 0.004)
            let puff = Double(lp.run(rng.bi())) * exp(-t / 0.18) * 1.6
            out[i] = Float(sub * 0.9 + puff)
        }
        return out
    }

    /// Ambient bed: detuned soft chord, gently breathing, low-passed.
    static func pad(dur: Double, notes: [Double]) -> ([Float], [Float]) {
        let len = n(dur)
        var l = [Float](repeating: 0, count: len), r = l
        var lpL = Biquad(.lowpass, 1100), lpR = Biquad(.lowpass, 1100)
        for i in 0..<len {
            let t = Double(i) / Double(SR)
            var vl = 0.0, vr = 0.0
            for (k, f) in notes.enumerated() {
                let breathe = 0.75 + 0.25 * sin(2 * .pi * (0.07 + 0.013 * Double(k)) * t + Double(k))
                let a = (sin(2 * .pi * f * 0.998 * t) + 0.25 * sin(2 * .pi * f * 2 * t)) * breathe
                let b = (sin(2 * .pi * f * 1.002 * t + 1.3) + 0.25 * sin(2 * .pi * f * 2.003 * t)) * breathe
                vl += a; vr += b
            }
            l[i] = lpL.run(Float(vl)); r[i] = lpR.run(Float(vr))
        }
        return (l, r)
    }

    /// Ember crackle texture: sparse tiny pops, bright and dark, scattered in the stereo field.
    static func crackle(dur: Double, rate: Double, seed: UInt64) -> ([Float], [Float]) {
        let len = n(dur)
        var l = [Float](repeating: 0, count: len), r = l
        var rng = RNG(seed)
        var t = 0.0
        while t < dur {
            t += -log(Double(max(1e-4, rng.unit()))) / rate
            let start = Int(t * Double(SR))
            let pan = rng.bi() * 0.8
            let dark = rng.unit() < 0.25
            var f = Biquad(dark ? .lowpass : .bandpass, dark ? 900 : 2500 + Double(rng.unit()) * 3500, q: 1.2)
            let g = (0.3 + rng.unit() * 0.7) * (dark ? 1.4 : 1)
            let bursts = 1 + Int(rng.unit() * 3)
            for b in 0..<bursts {
                let off = start + b * Int(SR / 1000) * (1 + Int(rng.unit() * 4))
                let blen = Int(Double(SR) * (dark ? 0.012 : 0.004))
                for i in 0..<blen {
                    let n = off + i
                    guard n < len else { break }
                    let e = Float(exp(-Double(i) / Double(blen) * 4))
                    let x = f.run(rng.bi()) * e * g
                    l[n] += x * (1 - pan) * 0.7; r[n] += x * (1 + pan) * 0.7
                }
            }
        }
        return (l, r)
    }
}

// MARK: - Cue sheet (synced to Video.swift)

@MainActor
enum SoundTrack {
    static func render() -> ([Float], [Float]) {
        var m = Mixer(seconds: Story.duration)
        func midi(_ n: Double) -> Double { 440 * pow(2, (n - 69) / 12) }

        // Bed: very quiet D-major-ish pad + ember crackle under everything.
        let (pl, pr) = Synth.pad(dur: Story.duration, notes: [midi(38), midi(45), midi(50), midi(54), midi(57)])
        var padL = pl, padR = pr
        for i in 0..<padL.count {   // fade in over 2.5 s, out over the last 2.5 s
            let t = Double(i) / Double(SR)
            let e = Float(min(1, t / 2.5) * min(1, (Story.duration - t) / 2.5))
            padL[i] *= e; padR[i] *= e
        }
        m.addStereo(padL, padR, at: 0, gain: 0.016, rev: 0.4)
        let (cl, cr) = Synth.crackle(dur: Story.duration - 0.6, rate: 5.5, seed: 11)
        m.addStereo(cl, cr, at: 0.3, gain: 0.06, rev: 0.25)

        // 0.35 s: island grows out of the notch — airy whoosh + warm low swell.
        m.add(Synth.whoosh(dur: 0.9, from: 350, to: 3200, seed: 1), at: Story.tGrow - 0.25, gain: 0.30, pan: -0.15, rev: 0.35)
        m.add(Synth.swell(midi(38), dur: 2.2, attack: 0.45), at: Story.tGrow - 0.2, gain: 0.10, rev: 0.2)
        // 2.05 s: expand — softer whoosh and a gentle tonal bloom.
        m.add(Synth.whoosh(dur: 0.7, from: 500, to: 4200, seed: 2), at: Story.tExpand - 0.15, gain: 0.22, pan: 0.15, rev: 0.35)
        m.add(Synth.chime(midi(74), decay: 0.6), at: Story.tExpand + 0.08, gain: 0.040, rev: 0.6)
        m.add(Synth.chime(midi(81), decay: 0.6), at: Story.tExpand + 0.14, gain: 0.030, pan: 0.2, rev: 0.6)

        // Plan items checking off while web-app is on screen: pitch steps up.
        let checks = Script.todoTimes.map(\.done).filter { $0 > 0 && $0 < Story.tPerm }
        for (k, ct) in checks.enumerated() {
            m.add(Synth.pluck(midi(78 + Double(k) * 3)), at: ct + 0.02, gain: 0.18, pan: -0.1, rev: 0.45)
        }
        // Status line updates: barely-there ticks.
        for st in [4.0, 5.15, 6.35] {
            m.add(Synth.click(seed: UInt64(st * 100), bright: 4200), at: st, gain: 0.05, pan: 0.2, rev: 0.2)
        }

        // Permission card + blue alert mascot: two-note soft chime (down a fourth).
        m.add(Synth.chime(midi(88), decay: 0.7), at: Story.tPerm + 0.05, gain: 0.12, pan: 0.1, rev: 0.55)
        m.add(Synth.chime(midi(83), decay: 0.9), at: Story.tPerm + 0.21, gain: 0.12, pan: -0.1, rev: 0.55)
        m.add(Synth.whoosh(dur: 0.45, from: 900, to: 2600, seed: 3), at: Story.tPerm, gain: 0.08, rev: 0.3)
        // Allow: warm confirm (D4 + A4, then D5 + F#5).
        let ok = Story.tAllow + 0.05
        m.add(Synth.tone(midi(62), dur: 1.6, attack: 0.008, decay: 0.45, partials: [(1, 1), (2, 0.2)]), at: ok, gain: 0.10, rev: 0.4)
        m.add(Synth.tone(midi(69), dur: 1.6, attack: 0.008, decay: 0.45, partials: [(1, 1), (2, 0.15)]), at: ok, gain: 0.075, rev: 0.4)
        m.add(Synth.chime(midi(74), decay: 0.6), at: ok + 0.09, gain: 0.08, rev: 0.5)
        m.add(Synth.chime(midi(78), decay: 0.6), at: ok + 0.09, gain: 0.055, pan: 0.2, rev: 0.5)
        m.add(Synth.whoosh(dur: 0.4, from: 2600, to: 600, seed: 4), at: Story.tPermOut, gain: 0.10, rev: 0.3)

        // Tabs row reveal.
        m.add(Synth.whoosh(dur: 0.45, from: 700, to: 2400, seed: 5), at: Story.tTabs - 0.1, gain: 0.12, pan: -0.2, rev: 0.3)

        // Cursor clicks (Allow, tabs, copy, reply field, send). Tab switches get a faint tonal tick too.
        for (k, c) in CursorPath.clicks.enumerated() {
            m.add(Synth.click(seed: UInt64(100 + k)), at: c + 0.02, gain: 0.16, pan: 0.15, rev: 0.12)
        }
        for (k, (st, _)) in Script.selection.dropFirst().enumerated() {
            m.add(Synth.pluck(midi(86 + [0, 2, 4, -3][k % 4]), decay: 0.08), at: st + 0.03, gain: 0.05, pan: 0.1, rev: 0.3)
        }

        // Task done: soft rising arpeggio.
        for (k, nt) in [74.0, 78, 81, 86].enumerated() {
            m.add(Synth.chime(midi(nt), decay: 0.7), at: Story.tDone + 0.04 + Double(k) * 0.07, gain: 0.07, pan: Float(k) * 0.12 - 0.18, rev: 0.6)
        }
        // Copied: micro blip gliding up.
        m.add(Synth.tone(midi(93), dur: 0.16, attack: 0.002, decay: 0.05, glideTo: midi(98)), at: Story.tCopy + 0.03, gain: 0.08, pan: 0.25, rev: 0.3)

        // Typing the reply.
        let reply = Array(Story.reply)
        var rng = RNG(9)
        for i in 0..<reply.count {
            let jitter = Double(rng.bi()) * 0.006
            let space = reply[i] == " "
            m.add(Synth.key(seed: UInt64(200 + i), space: space), at: Story.tTypeStart + Double(i) / 24 + 0.005 + jitter,
                  gain: (space ? 0.085 : 0.07) * (0.75 + 0.25 * rng.unit()), pan: 0.05 + rng.bi() * 0.12, rev: 0.08)
        }
        // Send: short lift.
        m.add(Synth.whoosh(dur: 0.35, from: 800, to: 4500, peak: 0.4, seed: 6), at: Story.tSend - 0.02, gain: 0.08, pan: 0.2, rev: 0.3)
        m.add(Synth.pluck(midi(86), decay: 0.12), at: Story.tSend + 0.03, gain: 0.045, pan: 0.2, rev: 0.4)

        // Collapse back to compact: falling whoosh.
        m.add(Synth.whoosh(dur: 0.6, from: 3000, to: 400, peak: 0.35, seed: 7), at: Story.tCollapse - 0.05, gain: 0.18, rev: 0.35)

        // Closing: riser into a soft low bloom with a wide chord, then a clean decay.
        let riseStart = Story.tOutro - 1.25
        var riser = Synth.whoosh(dur: 1.3, from: 300, to: 6000, q: 1.1, peak: 0.97, seed: 8)
        for i in 0..<riser.count { riser[i] *= Float(pow(Double(i) / Double(riser.count), 1.6)) }
        m.add(riser, at: riseStart, gain: 0.26, rev: 0.4)
        m.add(Synth.hit(), at: Story.tOutro, gain: 0.20, rev: 0.25)
        for (k, nt) in [50.0, 57, 62, 66, 69].enumerated() {
            m.add(Synth.tone(midi(nt), dur: 3.4, attack: 0.03, decay: 1.2, partials: [(1, 1), (2, 0.12)]),
                  at: Story.tOutro + Double(k) * 0.012, gain: 0.045, pan: Float(k) * 0.15 - 0.3, rev: 0.7)
        }
        m.add(Synth.chime(midi(86), decay: 1.1), at: Story.tOutro + 0.18, gain: 0.03, pan: 0.3, rev: 0.8)

        // Reverb bus.
        let (wl, wr) = Reverb().process(m.send)
        var outL = m.l, outR = m.r
        for i in 0..<m.count {
            outL[i] += wl[i] * 0.9
            outR[i] += wr[i] * 0.9
        }
        // DC-safe high-pass at 25 Hz and master fades.
        var hl = Biquad(.highpass, 25), hr = Biquad(.highpass, 25)
        for i in 0..<m.count {
            let t = Double(i) / Double(SR)
            let f = Float(min(1, t / 0.25) * min(1, (Story.duration - t) / 0.6))
            outL[i] = hl.run(outL[i]) * f
            outR[i] = hr.run(outR[i]) * f
        }
        return (outL, outR)
    }

    /// 32-bit float stereo WAV.
    static func writeWAV(_ l: [Float], _ r: [Float], to path: String) throws {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let frames = l.count, bytes = frames * 2 * 4
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + bytes)); d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); u32(16); u16(3); u16(2); u32(UInt32(SR)); u32(UInt32(SR * 8)); u16(8); u16(32)
        d.append("data".data(using: .ascii)!); u32(UInt32(bytes))
        var inter = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames { inter[2 * i] = l[i]; inter[2 * i + 1] = r[i] }
        inter.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: URL(fileURLWithPath: path))
    }
}
