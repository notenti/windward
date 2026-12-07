// People on foot and their dogs, seen from above and turned to face the way they're going, worked out like the
// birds, surfers and swimmers: in the walker's own frame (u ahead, v to their right), each art pixel sampled
// 4×4 and drawn as the part most of it is. Someone walking is their head over their shoulders, with arms and
// feet swinging ahead and behind; the whole of them stays within a pixel of where they are, as it always has
// (everyone keeps out of each other's way by that much).

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

enum WalkPart: Int { case hair, skin, shirt, carry }
enum DogPart: Int { case body, head, tail }

enum Sprite {
    /// The art pixels within n of (0, 0) for a shape given in its own frame and turned to `heading`: each sampled
    /// 4×4, kept if `need` of the 16 samples fall in the shape, and given the part `choose` picks from the votes.
    static func sample(n: Int, heading: Double, parts: Int, need: Int = 6, part: (Double, Double) -> Int?, choose: ([Int]) -> Int) -> [(Int, Int, Int)] {
        let c = cos(heading), sn = sin(heading)
        var out: [(Int, Int, Int)] = []
        var votes = [Int](repeating: 0, count: parts)
        for dy in -n...n {
            for dx in -n...n {
                for k in 0..<parts { votes[k] = 0 }
                var hit = 0
                for sy in 0..<4 {
                    for sx in 0..<4 {
                        let X = Double(dx) + (Double(sx) - 1.5) / 4, Y = Double(dy) + (Double(sy) - 1.5) / 4
                        if let p = part(X * c + Y * sn, -X * sn + Y * c) { votes[p] += 1; hit += 1 }
                    }
                }
                if hit >= need { out.append((dx, dy, choose(votes))) }
            }
        }
        return out
    }
    static func majority(_ votes: [Int]) -> Int { votes.indices.max(by: { votes[$0] < votes[$1] })! }

    static func seg(_ u: Double, _ v: Double, _ a: (Double, Double), _ b: (Double, Double)) -> Double {
        let ex = b.0 - a.0, ey = b.1 - a.1, l2 = ex * ex + ey * ey
        let t = l2 > 0 ? max(0, min(1, ((u - a.0) * ex + (v - a.1) * ey) / l2)) : 0
        return hypot(u - a.0 - ex * t, v - a.1 - ey * t)
    }
}

enum WalkSprite {
    /// Someone on foot centred on (0, 0), facing `heading`. `frame` (0..3) is their step: a foot forward, feet
    /// together, the other foot forward, together; standing still is frame 1. A child is smaller and doesn't
    /// show their arms. `carrying` puts something in their right hand, held still.
    static func pixels(heading: Double, frame: Int, small: Bool, carrying: Bool) -> [(Int, Int, WalkPart)] {
        // (they keep to a cross, as they always have: the head, a shoulder either side and a foot ahead or behind)
        let k = small ? 0.75 : 1.0, step = [1.0, 0.0, -1.0, 0.0][frame & 3]
        return Sprite.sample(n: 1, heading: heading, parts: 4, part: { u, v in
            if hypot(u, v) < 0.55 * k { return WalkPart.hair.rawValue }
            if carrying && hypot(u, v - 1) < 0.5 { return WalkPart.carry.rawValue }
            if abs(u) < 0.5 && abs(v) < 0.5 + 0.9 * k { return WalkPart.shirt.rawValue }
            // mid-step, a foot out from under them
            if step != 0 && abs(v) < 0.45 && abs(u - step) < 0.45 { return WalkPart.skin.rawValue }
            return nil
        }, choose: { v in
            v[WalkPart.hair.rawValue] >= 5 ? WalkPart.hair.rawValue : v[WalkPart.carry.rawValue] >= 5 ? WalkPart.carry.rawValue
                : v[WalkPart.shirt.rawValue] >= 6 ? WalkPart.shirt.rawValue : v[WalkPart.skin.rawValue] >= 4 ? WalkPart.skin.rawValue : Sprite.majority(v)
        }).map { ($0.0, $0.1, WalkPart(rawValue: $0.2)!) }
    }
}

enum DogSprite {
    /// A dog centred on (0, 0), facing `heading`, its tail at `wag` (-1..1).
    static func pixels(heading: Double, wag: Double) -> [(Int, Int, DogPart)] {
        Sprite.sample(n: 3, heading: heading, parts: 3, part: { u, v in
            if hypot(u - 1.25, v) < 0.58 { return DogPart.head.rawValue }
            if Sprite.seg(u, v, (-0.8, 0), (0.6, 0)) < 0.58 { return DogPart.body.rawValue }
            if Sprite.seg(u, v, (-1.0, 0), (-1.8, wag * 0.9)) < 0.4 { return DogPart.tail.rawValue }
            return nil
        }, choose: { v in v[DogPart.head.rawValue] >= 5 ? DogPart.head.rawValue : Sprite.majority(v) })
            .map { ($0.0, $0.1, DogPart(rawValue: $0.2)!) }
    }
}

/// Each scene's walkers (facing four ways) and dogs (sixteen), worked out once per heading and step, and kept.
final class WalkLooks {
    private var people: [Int: [(Int, Int, WalkPart)]] = [:], dogs: [Int: [(Int, Int, DogPart)]] = [:]

    func person(heading: Double, frame: Int, small: Bool, carrying: Bool) -> [(Int, Int, WalkPart)] {
        // people face one of four ways: turned any finer, they'd spill out of the cross they keep to
        let dir = (Int((heading / (2 * .pi) * 4).rounded()) & 3) * 4
        let key = ((dir * 4 + (frame & 3)) * 2 + (small ? 1 : 0)) * 2 + (carrying ? 1 : 0)
        if let p = people[key] { return p }
        let p = WalkSprite.pixels(heading: Double(dir) * .pi / 8, frame: frame & 3, small: small, carrying: carrying)
        people[key] = p
        return p
    }

    func dog(heading: Double, wag: Double) -> [(Int, Int, DogPart)] {
        let dir = Int((heading / (2 * .pi) * 16).rounded()) & 15, w = Int((max(-1, min(1, wag)) * 1).rounded()) + 1
        let key = dir * 3 + w
        if let p = dogs[key] { return p }
        let p = DogSprite.pixels(heading: Double(dir) * .pi / 8, wag: Double(w - 1))
        dogs[key] = p
        return p
    }
}

enum Shadows {
    /// The shadow someone standing at (x, y) casts on the sand: a short streak from their feet away from the sun
    /// (`sv`, the scene's shadow vector), longer as it gets low, as faint as the other shadows (`amt`). `tall` is
    /// how tall they are, 1 for a grown-up.
    static func standing(_ x: Double, _ y: Double, sv: P2, amt: Double, tall: Double = 1, _ put: (Double, Double, RGB, Double) -> Void) {
        let len = (sv.x * sv.x + sv.y * sv.y).squareRoot()
        if len < 0.01 { return }
        let reach = min(7, max(1 + 1.5 * tall, len * 0.55 * tall)), ux = sv.x / len, uy = sv.y / len, a = 0.3 * amt / 0.4
        var k = 1.0
        while k <= reach + 0.01 { put(x + ux * k, y + uy * k, Colour.SHADOW, a * (1 - 0.4 * k / reach)); k += 1 }
    }
}
