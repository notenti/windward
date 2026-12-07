// Birds seen from above: a body, a head and bill, two crooked swept-back wings and a tail, turned to face
// the way the bird is flying and drawn afresh each frame at its point in the wingbeat. The shape is worked out
// in the bird's own frame (u forward, v to its right) and every art pixel near it asks which part it falls in,
// so it reads the same at any heading. Colours are the caller's: this only says which part each pixel is.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

enum BirdPart: Int { case body, head, bill, wing, tip, tail }

struct BirdShape {
    /// the right wing: shoulder, wrist (the crook) and tip, in (u, v); the left is its mirror
    var shoulder: (Double, Double), wrist: (Double, Double), tip: (Double, Double)
    /// the body from the base of the tail to the back of the head, how wide it is, the head's size and the bill's length
    var tailEnd: Double, headAt: Double, girth: Double, head: Double, bill: Double
    /// the tail: how long, and how far its two points spread when it's fanned open (0 is a plain wedge)
    var tailLen: Double, fork: Double
    /// how thick a wing is at the shoulder and at the tip
    var inner: Double, outer: Double
    /// wingbeats a second while it flaps
    var beat: Double
    /// a tropicbird's two long tail streamers, beyond the tail
    var streamer = 0.0

    /// ʻiwa: long, narrow, sharply crooked wings and a long forked tail; it soars and seldom flaps
    static let frigate = BirdShape(shoulder: (0.4, 0.8), wrist: (0.7, 3.4), tip: (-1.7, 7.2), tailEnd: -1.6, headAt: 1.6,
                                   girth: 0.95, head: 0.8, bill: 0.9, tailLen: 3.2, fork: 1.4, inner: 0.72, outer: 0.42, beat: 1.4)
    /// manu-o-Kū (white tern): small, slim, quick on the wing, a short forked tail
    static let tern = BirdShape(shoulder: (0.3, 0.6), wrist: (0.6, 2.5), tip: (-1.0, 5.2), tailEnd: -1.2, headAt: 1.3,
                                girth: 0.8, head: 0.7, bill: 0.9, tailLen: 2.2, fork: 0.9, inner: 0.68, outer: 0.4, beat: 2.6)
    /// a gull and the like: broader, straighter wings and a square tail
    static let gull = BirdShape(shoulder: (0.3, 0.7), wrist: (0.6, 3.0), tip: (-1.2, 6.0), tailEnd: -1.4, headAt: 1.4,
                                girth: 0.95, head: 0.8, bill: 1.0, tailLen: 1.8, fork: 0, inner: 0.8, outer: 0.48, beat: 2.0)
    /// a pelican: big, broad, slow wings and a long bill
    static let pelican = BirdShape(shoulder: (0.4, 1.0), wrist: (0.6, 4.0), tip: (-0.8, 8.0), tailEnd: -2.0, headAt: 2.0,
                                   girth: 1.3, head: 0.9, bill: 3.4, tailLen: 1.6, fork: 0, inner: 1.05, outer: 0.65, beat: 1.1)

    /// ʻewaʻewa (sooty tern): a bigger tern, long wings and a deeply forked tail
    static let sootytern = BirdShape(shoulder: (0.35, 0.7), wrist: (0.7, 3.0), tip: (-1.3, 6.4), tailEnd: -1.4, headAt: 1.4,
                                     girth: 0.85, head: 0.75, bill: 1.0, tailLen: 2.8, fork: 1.3, inner: 0.7, outer: 0.4, beat: 2.2)
    /// noio and noio kōhā (black and brown noddies): tern-like, with a long wedge of a tail
    static let noddy = BirdShape(shoulder: (0.3, 0.7), wrist: (0.6, 2.8), tip: (-1.1, 5.8), tailEnd: -1.3, headAt: 1.3,
                                 girth: 0.85, head: 0.75, bill: 0.9, tailLen: 2.4, fork: 0.3, inner: 0.72, outer: 0.42, beat: 2.4)
    /// ʻuaʻu kani (wedge-tailed shearwater): stiff, straight wings held out flat, skimming the waves
    static let shearwater = BirdShape(shoulder: (0.3, 0.7), wrist: (0.2, 3.0), tip: (-0.8, 6.6), tailEnd: -1.4, headAt: 1.3,
                                      girth: 0.9, head: 0.7, bill: 0.8, tailLen: 2.0, fork: 0, inner: 0.7, outer: 0.4, beat: 3.0)
    /// mōlī (Laysan albatross): very long, narrow, straight wings; it glides for miles without a beat
    static let albatross = BirdShape(shoulder: (0.4, 0.9), wrist: (0.3, 4.6), tip: (-0.9, 10.0), tailEnd: -1.8, headAt: 1.8,
                                     girth: 1.1, head: 0.9, bill: 1.2, tailLen: 1.4, fork: 0, inner: 0.8, outer: 0.45, beat: 1.0)
    /// koaʻe (tropicbirds): white, quick-winged, two long streamers trailing from the tail
    static let tropicbird = BirdShape(shoulder: (0.3, 0.7), wrist: (0.5, 2.8), tip: (-0.9, 5.6), tailEnd: -1.3, headAt: 1.4,
                                      girth: 0.9, head: 0.75, bill: 0.9, tailLen: 1.6, fork: 0, inner: 0.75, outer: 0.42, beat: 2.4, streamer: 4.5)
    /// rose-ringed parakeets: small, fast, with a long pointed tail
    static let parakeet = BirdShape(shoulder: (0.2, 0.5), wrist: (0.3, 1.8), tip: (-0.8, 3.6), tailEnd: -1.0, headAt: 1.0,
                                    girth: 0.7, head: 0.6, bill: 0.5, tailLen: 3.0, fork: 0, inner: 0.6, outer: 0.4, beat: 4.0)

    static func of(_ kind: String) -> BirdShape {
        switch kind {
        case "frigate": return .frigate
        case "tern": return .tern
        case "pelican": return .pelican
        case "sootytern": return .sootytern
        case "noddy", "blacknoddy": return .noddy
        case "shearwater": return .shearwater
        case "albatross": return .albatross
        case "tropicbird", "tropicbirdW": return .tropicbird
        case "parakeet": return .parakeet
        default: return .gull
        }
    }
}

enum BirdSprite {
    /// The pixels of a bird centred on (0, 0) facing `heading` (radians, screen axes, y down).
    /// `beat` is its place in a wingbeat (0..1; 0 and 0.5 are the wings level), `flap` how hard it's flapping
    /// (0 is a glide), `bank` how far it leans into a turn (-1 left .. 1 right), `fan` how open the tail is (0..1).
    static func pixels(_ s: BirdShape, heading: Double, beat: Double, flap: Double, bank: Double, fan: Double) -> [(Int, Int, BirdPart)] {
        // the wingbeat seen from above: a raised or lowered wing looks shorter, and on the upstroke it's half folded
        let lift = sin(beat * 2 * .pi) * flap, rising = max(0, cos(beat * 2 * .pi)) * flap
        func wing(_ side: Double) -> [(Double, Double)] {
            let lean = 1 - 0.1 * bank * side           // the wing on the inside of a turn dips, and looks shorter
            let span = (1 - 0.28 * abs(lift)) * lean, fold = 1 - 0.2 * rising
            let sh = (s.shoulder.0, s.shoulder.1 * side)
            let wr = (s.wrist.0 + 0.3 * rising, s.wrist.1 * span * side)
            let tp = (s.tip.0 - 0.7 * rising, s.tip.1 * span * fold * side)
            return [sh, wr, tp]
        }
        let L = wing(-1), R = wing(1)
        let fork = s.fork * (0.25 + 0.75 * fan), reach = s.tip.1 + 1.5

        // each art pixel is sampled 4×4 and drawn if enough of it is bird, as the part most of it is: so a wing
        // keeps much the same weight whether it lies along the pixels or across them
        let c = cos(heading), sn = sin(heading), n = Int(reach.rounded(.up)) + 1
        var out: [(Int, Int, BirdPart)] = []
        var votes = [Int](repeating: 0, count: 6)
        for dy in -n...n {
            for dx in -n...n {
                for k in 0..<6 { votes[k] = 0 }
                var hit = 0
                for sy in 0..<4 {
                    for sx in 0..<4 {
                        let X = Double(dx) + (Double(sx) - 1.5) / 4, Y = Double(dy) + (Double(sy) - 1.5) / 4
                        let u = X * c + Y * sn, v = -X * sn + Y * c
                        if let p = part(s, u, v, L, R, fork) { votes[p.rawValue] += 1; hit += 1 }
                    }
                }
                if hit < 6 { continue }
                // the small parts that make it a bird win any pixel they're much of
                let p: BirdPart = votes[BirdPart.bill.rawValue] >= 4 ? .bill : votes[BirdPart.head.rawValue] >= 5 ? .head
                    : BirdPart(rawValue: votes.indices.max(by: { votes[$0] < votes[$1] })!)!
                out.append((dx, dy, p))
            }
        }
        return out
    }

    private static func part(_ s: BirdShape, _ u: Double, _ v: Double, _ L: [(Double, Double)], _ R: [(Double, Double)], _ fork: Double) -> BirdPart? {
        // bill, then head, then body: the front of the bird wins where they meet
        let billTip = s.headAt + s.head + s.bill
        if s.bill > 0, abs(v) < 0.42, u > s.headAt + s.head * 0.6, u < billTip { return .bill }
        if hypot(u - s.headAt - 0.2, v) < s.head + 0.05 { return .head }
        if u >= s.tailEnd - 0.2 && u <= s.headAt {
            // fullest at the chest, slimmer to the tail
            let f = (u - s.tailEnd) / (s.headAt - s.tailEnd), w = s.girth * (0.55 + 0.45 * sin(min(1, f * 1.25) * .pi / 2))
            if abs(v) < w { return .body }
        }
        for W in [L, R] {
            let (d1, _) = seg(u, v, W[0], W[1])
            if d1 < s.inner { return .wing }
            let (d2, t) = seg(u, v, W[1], W[2])
            if d2 < s.inner + (s.outer - s.inner) * t { return t > 0.62 ? .tip : .wing }
        }
        // the tail: a wedge, or two points when it's forked and fanned
        let tu = s.tailEnd - u
        if s.streamer > 0 && tu >= s.tailLen * 0.5 && tu < s.tailLen + s.streamer && abs(v) < 0.32 { return .tail }
        if tu > 0 && tu < s.tailLen {
            let f = tu / s.tailLen
            if fork < 0.35 {
                if abs(v) < 0.55 * (1 - f) + 0.35 { return .tail }
            } else {
                let a = seg(u, v, (s.tailEnd, 0), (s.tailEnd - s.tailLen, fork)).0
                let b = seg(u, v, (s.tailEnd, 0), (s.tailEnd - s.tailLen, -fork)).0
                if min(a, b) < 0.4 || (f < 0.15 && abs(v) < 0.5) { return .tail }
            }
        }
        return nil
    }

    /// distance from (u, v) to the segment a–b, and how far along it the nearest point is (0..1)
    private static func seg(_ u: Double, _ v: Double, _ a: (Double, Double), _ b: (Double, Double)) -> (Double, Double) {
        let ex = b.0 - a.0, ey = b.1 - a.1, l2 = ex * ex + ey * ey
        let t = l2 > 0 ? max(0, min(1, ((u - a.0) * ex + (v - a.1) * ey) / l2)) : 0
        return (hypot(u - a.0 - ex * t, v - a.1 - ey * t), t)
    }
}

/// Each scene's birds, worked out once per shape and pose and kept: heading to sixteenths of a turn, the wingbeat
/// to eighths, and the flap, bank and tail to a few steps, so the shapes stay steady from frame to frame.
/// They're kept for every scene alike (a new day's scene flies the same kinds of bird), only drawn on
/// Engine.queue, and forgotten if ever there are a great many.
final class BirdLooks {
    private static var seen: [String: [Int: [(Int, Int, BirdPart)]]] = [:], count = 0

    func pixels(_ kind: String, heading: Double, beat: Double, flap: Double, bank: Double, fan: Double) -> [(Int, Int, BirdPart)] {
        let dir = Int((heading / (2 * .pi) * 16).rounded()) & 15
        let b = flap > 0.05 ? Int((beat - beat.rounded(.down)) * 8) & 7 : 0
        let f = Int((max(0, min(1, flap)) * 2).rounded()), k = Int((max(-1, min(1, bank)) * 2).rounded()) + 2
        let n = Int((max(0, min(1, fan)) * 2).rounded())
        let key = ((((dir * 8 + b) * 3 + f) * 5 + k) * 3 + n)
        if let p = BirdLooks.seen[kind]?[key] { return p }
        let p = BirdSprite.pixels(BirdShape.of(kind), heading: Double(dir) * .pi / 8, beat: Double(b) / 8, flap: Double(f) / 2,
                                  bank: Double(k - 2) / 2, fan: Double(n) / 2)
        if BirdLooks.count >= 8000 { BirdLooks.seen = [:]; BirdLooks.count = 0 }
        BirdLooks.seen[kind, default: [:]][key] = p; BirdLooks.count += 1
        return p
    }
}
