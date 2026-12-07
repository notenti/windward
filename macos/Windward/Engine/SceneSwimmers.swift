// Swimmers and snorkelers seen from above, worked out like the surfers and birds (see SceneSurfers, SceneBirds):
// in the swimmer's own frame (u toward the head, v to their right), each art pixel sampled 4×4 and drawn as the
// part most of it is. The head is at (0, 0), so a sprite sits where swimmerAt and snorkelerAt say they are.
// Most of a swimmer is under the surface: those parts are told apart so the caller can draw them faint.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

enum SwimPart: Int {
    case hair, skin, mask, tube, fin, board, suit
    /// just under the surface, and deeper down
    case wet, deep
}
/// treading water upright, swimming crawl, kicking along on a bodyboard, floating face down with a snorkel
enum SwimPose: Int { case tread, crawl, board, snorkel }

enum SwimSprite {
    /// The pixels of a swimmer with their head at (0, 0), facing `heading` (radians, screen axes, y down).
    /// `frame` is a step (0..3) through a stroke or a kick.
    static func pixels(_ pose: SwimPose, heading: Double, frame: Int) -> [(Int, Int, SwimPart)] {
        let c = cos(heading), sn = sin(heading), n = 7
        var out: [(Int, Int, SwimPart)] = []
        var votes = [Int](repeating: 0, count: 9)
        for dy in -n...n {
            for dx in -n...n {
                for k in 0..<9 { votes[k] = 0 }
                var hit = 0
                for sy in 0..<4 {
                    for sx in 0..<4 {
                        let X = Double(dx) + (Double(sx) - 1.5) / 4, Y = Double(dy) + (Double(sy) - 1.5) / 4
                        let u = X * c + Y * sn, v = -X * sn + Y * c
                        if let p = part(pose, u, v, frame & 3) { votes[p.rawValue] += 1; hit += 1 }
                    }
                }
                if hit < 6 { continue }
                func has(_ p: SwimPart, _ k: Int) -> Bool { votes[p.rawValue] >= k }
                // the head and what's on it win any pixel they're much of, then whatever's above the water
                let p: SwimPart = has(.hair, 6) ? .hair : has(.mask, 6) ? .mask : has(.tube, 4) ? .tube
                    : has(.skin, 5) ? .skin : has(.fin, 5) ? .fin
                    : SwimPart(rawValue: votes.indices.max(by: { votes[$0] < votes[$1] })!)!
                out.append((dx, dy, p))
            }
        }
        return out
    }

    private static func part(_ pose: SwimPose, _ u: Double, _ v: Double, _ f: Int) -> SwimPart? {
        switch pose {
        case .tread:
            // upright in the water: the head above it, shoulders just under, hands sculling out to either side
            if hypot(u, v) < 0.6 { return .hair }
            let sweep = [0.0, 0.5, 0.0, -0.5][f]
            for s in [-1.0, 1.0] {
                if seg(u, v, (0, s * 0.6), (sweep, s * 2.0)) < 0.42 { return .wet }
            }
            if hypot(u, v) < 1.1 { return .wet }
        case .crawl:
            // face down, one arm out of the water reaching forward while the other pulls back under it, legs
            // trailing deep with a flutter kick
            if hypot(u, v) < 0.6 { return .hair }
            let s: Double = f < 2 ? 1 : -1, reach = f & 1 == 0
            if reach {
                if seg(u, v, (-0.5, s * 0.75), (1.7, s * 0.55)) < 0.42 { return .skin }
                if seg(u, v, (-0.5, -s * 0.75), (-2.3, -s * 0.9)) < 0.42 { return .wet }
            } else {
                if seg(u, v, (-0.5, s * 0.75), (-0.6, s * 1.7)) < 0.42 { return .wet }
                if seg(u, v, (-0.5, -s * 0.75), (-1.2, -s * 1.9)) < 0.42 { return .skin }
            }
            if seg(u, v, (-0.6, 0), (-2.2, 0)) < 0.6 { return .wet }
            if seg(u, v, (-2.2, 0), (-3.3, (f & 1 == 0 ? 0.3 : -0.3))) < 0.45 { return .deep }
        case .board:
            // lying on a bodyboard, forearms on the nose, legs off the tail kicking
            if hypot(u - 0.1, v) < 0.6 { return .hair }
            for s in [-1.0, 1.0] { if seg(u, v, (-0.5, s * 0.75), (0.7, s * 0.85)) < 0.4 { return .skin } }
            if seg(u, v, (-0.6, 0), (-2.0, 0)) < 0.62 { return .skin }
            let kick = f & 1 == 0 ? 0.35 : -0.35
            for s in [-1.0, 1.0] { if seg(u, v, (-2.6, s * 0.4), (-3.4, s * 0.5 + kick * s)) < 0.42 { return .wet } }
            if u > -2.6 && u < 1.0 && abs(v) < 1.35 - max(0, u - 0.3) * 0.8 { return .board }
        case .snorkel:
            // floating face down at the surface: mask, the snorkel standing up beside the head, arms at the sides,
            // and fins kicking in turn
            if hypot(u, v) < 0.6 { return .mask }
            if hypot(u + 0.1, v - 0.95) < 0.42 { return .tube }
            if seg(u, v, (-0.8, 0), (-2.6, 0)) < 0.68 { return .suit }
            for s in [-1.0, 1.0] { if seg(u, v, (-0.8, s * 0.95), (-2.3, s * 1.1)) < 0.4 { return .wet } }
            let kick = [0.0, 0.5, 0.0, -0.5][f]
            for s in [-1.0, 1.0] {
                let k = kick * s
                if seg(u, v, (-2.8, s * 0.4), (-3.9, s * 0.55)) < 0.4 { return .wet }
                if seg(u, v, (-4.0, s * 0.6), (-4.9 + k, s * 0.85)) < 0.4 { return .fin }
            }
        }
        return nil
    }

    private static func seg(_ u: Double, _ v: Double, _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let ex = b.0 - a.0, ey = b.1 - a.1, l2 = ex * ex + ey * ey
        let t = l2 > 0 ? max(0, min(1, ((u - a.0) * ex + (v - a.1) * ey) / l2)) : 0
        return hypot(u - a.0 - ex * t, v - a.1 - ey * t)
    }
}

/// Each scene's swimmers, worked out once per pose, heading (to 32nds of a turn) and step, and kept.
final class SwimLooks {
    private var seen: [Int: [(Int, Int, SwimPart)]] = [:]

    func pixels(_ pose: SwimPose, heading: Double, frame: Int) -> [(Int, Int, SwimPart)] {
        let dir = Int((heading / (2 * .pi) * 32).rounded()) & 31
        let key = (pose.rawValue * 32 + dir) * 4 + (frame & 3)
        if let p = seen[key] { return p }
        let p = SwimSprite.pixels(pose, heading: Double(dir) * .pi / 16, frame: frame & 3)
        seen[key] = p
        return p
    }
}

extension SwimSprite {
    /// what colour each part of a swimmer is, and how much of it shows (the parts under the water are faint)
    static func colour(_ p: SwimPart, skin: RGB, hair: RGB, suit: RGB, board: RGB) -> (RGB, Double) {
        switch p {
        case .hair: return (hair, 1)
        case .skin: return (skin, 1)
        case .mask: return (RGB(52, 120, 200), 1)
        case .tube: return (RGB(250, 210, 40), 1)
        case .fin: return (RGB(20, 22, 30), 0.85)
        case .board: return (board, 1)
        case .suit: return (suit, 0.8)
        case .wet: return (skin, 0.5)
        case .deep: return (skin, 0.25)
        }
    }
}
