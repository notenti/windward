// Room to move: nothing solid passes through anything else.
//
// Everything that lives in the water or walks the sand takes up space. Things that stay put or wander
// a little (moored boats, swimmers, turtles, seals) are given a spot where their whole reach is clear, and
// that spot is theirs. Things that travel the whole width (boats under way, whales, dolphins, beach walkers)
// each get a course of their own, worked out once for the place: it keeps to their depth where the
// water is clear and swings out around piers, villas, rocks, moored boats, swimmers and every course worked
// out before it. Courses never cross, so whatever their speeds, nothing ever sails through anything else.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

/// A box around a thing's centre, in art pixels: x0...x1 across, y0...y1 down.
struct Box {
    var x0, y0, x1, y1: Double
    /// grown by g on every side
    func grown(_ g: Double) -> Box { Box(x0: x0 - g, y0: y0 - g, x1: x1 + g, y1: y1 + g) }
    /// the box of something drawn facing dir (+1 right, -1 left), from its reach ahead, behind and to each side
    static func facing(_ dir: Double, fwd: Double, back: Double, side: Double) -> Box {
        dir >= 0 ? Box(x0: -back, y0: -side, x1: fwd, y1: side) : Box(x0: -fwd, y0: -side, x1: back, y1: side)
    }
    func union(_ b: Box) -> Box { Box(x0: min(x0, b.x0), y0: min(y0, b.y0), x1: max(x1, b.x1), y1: max(y1, b.y1)) }
    func shifted(_ dx: Double, _ dy: Double) -> Box { Box(x0: x0 + dx, y0: y0 + dy, x1: x1 + dx, y1: y1 + dy) }
    func overlaps(_ b: Box) -> Bool { x0 <= b.x1 && b.x0 <= x1 && y0 <= b.y1 && b.y0 <= y1 }
}

/// What's taken on a grid the size of the scene, with a summed-area table so a whole box is checked at once.
/// Outside the scene counts as free: nobody sees it.
final class SpaceGrid {
    let W: Int, H: Int
    private(set) var taken: [UInt8]
    private var sat: [Int32] = []
    private var stale = true

    init(W: Int, H: Int, taken: [UInt8]) { self.W = W; self.H = H; self.taken = taken }

    private func rebuild() {
        let W1 = W + 1, W = self.W, H = self.H
        if sat.count != W1 * (H + 1) { sat = [Int32](repeating: 0, count: W1 * (H + 1)) }
        taken.withUnsafeBufferPointer { tk in
            sat.withUnsafeMutableBufferPointer { st in
                for y in 0..<H {
                    var row: Int32 = 0
                    let o = y * W, up = y * W1 + 1, here = (y + 1) * W1 + 1
                    for x in 0..<W {
                        row &+= tk[o + x] != 0 ? 1 : 0
                        st[here + x] = st[up + x] &+ row
                    }
                }
            }
        }
        stale = false
    }
    /// is every cell from (x0, y0) to (x1, y1), inclusive, free?
    func freeCells(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Bool {
        let a = max(0, x0), b = max(0, y0), c = min(W - 1, x1), d = min(H - 1, y1)
        if a > c || b > d { return true }
        // a small box is quicker to look over than to bring the table up to date for
        if stale && (c - a + 1) * (d - b + 1) <= 4096 {
            for y in b...d { let o = y * W; for x in a...c where taken[o + x] != 0 { return false } }
            return true
        }
        if stale { rebuild() }
        let W1 = W + 1
        return sat[(d + 1) * W1 + c + 1] - sat[b * W1 + c + 1] - sat[(d + 1) * W1 + a] + sat[b * W1 + a] == 0
    }
    /// bring the table up to date before many checks in a row
    func prepare() { if stale { rebuild() } }
    private func count(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> Int32 {
        let W1 = W + 1
        return sat[(d + 1) * W1 + c + 1] - sat[b * W1 + c + 1] - sat[(d + 1) * W1 + a] + sat[b * W1 + a]
    }
    /// the topmost (or bottommost) row of the box with anything taken in it
    func takenRow(_ bx: Box, fromTop: Bool) -> Int? {
        let a = max(0, Int(bx.x0.rounded(.down))), b = max(0, Int(bx.y0.rounded(.down))), c = min(W - 1, Int(bx.x1.rounded(.up))), d = min(H - 1, Int(bx.y1.rounded(.up)))
        if a > c || b > d { return nil }
        prepare()
        if count(a, b, c, d) == 0 { return nil }
        var lo = b, hi = d
        while lo < hi {
            let m = (lo + hi) / 2
            if fromTop { if count(a, b, c, m) > 0 { hi = m } else { lo = m + 1 } }
            else { if count(a, m + 1, c, d) > 0 { lo = m + 1 } else { hi = m } }
        }
        return lo
    }
    /// is the box (in scene coordinates) clear, counting every pixel anything inside it could round to?
    func free(_ b: Box) -> Bool {
        freeCells(Int(b.x0.rounded(.down)), Int(b.y0.rounded(.down)), Int(b.x1.rounded(.up)), Int(b.y1.rounded(.up)))
    }
    func markCells(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
        let a = max(0, x0), b = max(0, y0), c = min(W - 1, x1), d = min(H - 1, y1)
        if a > c || b > d { return }
        for y in b...d { for x in a...c { taken[y * W + x] = 1 } }
        stale = true
    }
    func mark(_ b: Box) {
        markCells(Int(b.x0.rounded(.down)), Int(b.y0.rounded(.down)), Int(b.x1.rounded(.up)), Int(b.y1.rounded(.up)))
    }
    func markPixel(_ x: Int, _ y: Int) {
        if x < 0 || y < 0 || x >= W || y >= H { return }
        taken[y * W + x] = 1; stale = true
    }
}

/// How far each boat reaches from its centre: ahead, behind and to each side, sails, oars, outriggers,
/// bowsprits, motors and wings included (from the shapes Scene.draw gives them).
let BOATREACH: [String: (fwd: Double, back: Double, side: Double)] = [
    "sailboat": (9.5, 9.5, 6.4), "yacht": (15.5, 15.5, 4.5), "catamaran": (16.5, 18, 9.4), "canoe": (14.5, 14.5, 6.7),
    "longtail": (14.5, 18.5, 2.1), "panga": (8.5, 10.5, 2.6), "caique": (7.5, 7.5, 2.6), "dhoni": (17.5, 13.5, 3.1),
    "rowboat": (5, 5, 6.1), "kayak": (5, 5, 4.1), "sup": (6.5, 6.5, 4.1), "jetski": (3.5, 3.5, 1.6), "rib": (4.5, 4.5, 2.1),
    "trawler": (11.5, 11.5, 10.1), "ship": (30.5, 30.5, 6.6), "zodiac": (4.5, 4.5, 2.1), "seaplane": (12, 10.5, 13.1),
    "seaplaneDock": (12, 10.5, 13.1), "windsurf": (4.5, 4.5, 6.6), "kitesurf": (3, 3, 1.6)]

/// A course across the scene: where the centre of a traveller's box is at each column (NaN where it can't go).
struct Course {
    static let E = 48                  // columns kept beyond each edge; wrapX keeps travellers within 45 of the screen
    var y: [Float]
    /// the centre's row at column x, between columns as the traveller moves between them
    func at(_ x: Double) -> Double {
        let c = x + Double(Course.E), n = y.count
        let i = Int(Colour.clamp(c.rounded(.down), 0, Double(n - 1))), j = min(n - 1, i + 1), f = Colour.clamp(c - Double(i), 0, 1)
        let a = Double(y[i]), b = Double(y[j])
        if a.isNaN || b.isNaN { return .nan }
        return a + (b - a) * f
    }
}

extension Scene {
    /// The gap kept between any two things.
    static let GAP = 1.0

    /// Where a traveller whose box is `box` keeps to row y0(x) where it can, moving off it in direction `away`
    /// (-1 up the screen, out to sea; +1 down, up the beach) as far as `maxShift` to stay clear of everything
    /// `g` holds; its course never turns more steeply than `slope`. Columns it can't reach are NaN, so it isn't
    /// there. The course's whole sweep is then taken in g, so later courses keep clear of it.
    func route(_ g: SpaceGrid, _ y0: (Double) -> Double, _ box: Box, away: Double, maxShift: Double, slope: Double = 0.4) -> Course {
        let E = Course.E, n = W + 2 * E, chk = box.grown(Scene.GAP)
        g.prepare()
        var Y = [Double](repeating: 0, count: n), want = [Double](repeating: 0, count: n), ok = [Bool](repeating: true, count: n)
        // everything it could draw while between columns c and c+1
        func sweep(_ c: Int, _ b: Box) -> Box {
            let x = Double(c - E), a = Y[c], z = c + 1 < n && ok[c + 1] ? Y[c + 1] : Y[c]
            return Box(x0: x + b.x0, y0: min(a, z) + b.y0, x1: x + 1 + b.x1, y1: max(a, z) + b.y1)
        }
        func limit(_ c: Int) -> Double { want[c] + away * maxShift }
        func past(_ c: Int) -> Bool { away < 0 ? Y[c] < limit(c) : Y[c] > limit(c) }
        for c in 0..<n { want[c] = y0(Double(c - E)); Y[c] = want[c] }
        // move each column off its row until the box there is clear
        func settle() -> Bool {
            var moved = false
            for _ in 0..<64 {
                var any = false
                for c in 0..<n where ok[c] {
                    while ok[c] {
                        let sw = sweep(c, chk)
                        guard let r = g.takenRow(sw, fromTop: away < 0) else { break }
                        // move whichever end of the span is nearer its row clear past what's in the way
                        var k = c
                        if c + 1 < n && ok[c + 1] && (Y[c + 1] - Y[c]) * away < 0 { k = c + 1 }
                        Y[k] = away < 0 ? min(Y[k] - 1, Double(r) - chk.y1 - 1) : max(Y[k] + 1, Double(r) - chk.y0 + 1)
                        any = true; moved = true
                        if past(k) { ok[k] = false }
                    }
                }
                if !any { break }
            }
            return moved
        }
        // ease the course so it turns no more steeply than slope, moving columns further away, never back
        func ease() {
            var c = 1
            while c < n {
                if ok[c] && ok[c - 1] { let v = Y[c - 1] + away * -slope; Y[c] = away < 0 ? min(Y[c], v + 0) : max(Y[c], v) }
                c += 1
            }
            c = n - 2
            while c >= 0 {
                if ok[c] && ok[c + 1] { let v = Y[c + 1] + away * -slope; Y[c] = away < 0 ? min(Y[c], v) : max(Y[c], v) }
                c -= 1
            }
            for c in 0..<n where ok[c] && past(c) { ok[c] = false }
        }
        _ = settle()
        for _ in 0..<12 { ease(); if !settle() { break } }
        _ = settle()
        var out = [Float](repeating: .nan, count: n)
        for c in 0..<n where ok[c] { out[c] = Float(Y[c]) }
        // take its whole sweep: at each column, from the highest to the lowest the box reaches there from any
        // centre within its width (all one span, since the course never jumps by more than the box is tall)
        let lo = Int(box.x0.rounded(.down)), hi = Int(box.x1.rounded(.up)) + 1
        for gx in 0..<W {
            var top = Double.infinity, bottom = -Double.infinity
            for c in max(0, gx - hi + E)...min(n - 1, gx - lo + E) where ok[c] { top = min(top, Y[c]); bottom = max(bottom, Y[c]) }
            if top > bottom { continue }
            g.markCells(gx, Int((top + box.y0).rounded(.down)), gx, Int((bottom + box.y1).rounded(.up)))
        }
        return Course(y: out)
    }

    /// A spot from `candidate` (nil when it has none to offer) where `box` around it is clear in g, taken for it.
    func claim(_ g: SpaceGrid, _ box: Box, tries: Int, _ candidate: () -> P2?) -> P2? {
        for _ in 0..<tries {
            guard let p = candidate() else { continue }
            if g.free(box.grown(Scene.GAP).shifted(p.x, p.y)) { g.mark(box.shifted(p.x, p.y)); return p }
        }
        return nil
    }
    /// one try at a water pixel at a distance from the shore in dmin...dmax (near a point, if given)
    func waterCandidate(_ dmin: Double, _ dmax: Double, _ near: (Double, Double, Double)? = nil) -> P2? {
        var x: Double, y: Double
        if let n = near { x = n.0 + (R() - 0.5) * n.2 * 2; y = n.1 + (R() - 0.5) * n.2 * 1.6 } else { x = R() * Double(W); y = R() * Double(H) }
        x = x.rounded(.down); y = y.rounded(.down)
        if x < 2 || y < 2 || x >= Double(W) - 2 || y >= Double(H) - 2 { return nil }
        let i = Int(y) * W + Int(x)
        if T[i] != 0 { return nil }
        return Double(dist[i]) >= dmin && Double(dist[i]) <= dmax ? P2(x, y) : nil
    }
    /// a free spot in the water for something whose reach is box
    func claimWater(_ g: SpaceGrid, _ box: Box, _ dmin: Double, _ dmax: Double, _ near: (Double, Double, Double)? = nil, tries: Int = 300) -> P2? {
        claim(g, box, tries: tries) { waterCandidate(dmin, dmax, near) }
    }

    /// The pixels a boat at rest at (x, y) and angle ang can cover as it bobs and swings at anchor: the shape
    /// is drawn at each pixel whose centre falls within the hull's reach.
    func boatCells(_ type: String, _ x: Double, _ y: Double, _ ang: Double) -> [(Int, Int)] {
        let r = BOATREACH[type] ?? (6, 6, 3)
        let fwd = r.fwd + 0.35, back = r.back + 0.35, side = r.side + 0.35 + 0.05 * max(r.fwd, r.back)
        let ca = cos(ang), sa = sin(ang), rad = max(fwd, back) + side + 2
        var cells: [(Int, Int)] = []
        var Y = (y - rad).rounded(.down)
        while Y <= y + rad {
            var X = (x - rad).rounded(.down)
            while X <= x + rad {
                let dx = X - x, dy = Y - y, u = dx * ca + dy * sa, v = -dx * sa + dy * ca
                if u >= -back && u <= fwd && abs(v) <= side { cells.append((Int(X), Int(Y))) }
                X += 1
            }
            Y += 1
        }
        return cells
    }
    /// Take the pixels of a boat at rest, if they and gap pixels around them are clear (gap < 0: no check).
    func markBoat(_ g: SpaceGrid, _ type: String, _ x: Double, _ y: Double, _ ang: Double, gap: Int) -> Bool {
        let cells = boatCells(type, x, y, ang)
        if gap >= 0 { for (cx, cy) in cells where !g.freeCells(cx - gap, cy - gap, cx + gap, cy + gap) { return false } }
        for (cx, cy) in cells { g.markPixel(cx, cy) }
        return true
    }
}

extension Scene {
    /// is the box clear in g wherever it's over water (on rock or sand, something else decides)?
    func waterClear(_ g: SpaceGrid, _ b: Box) -> Bool {
        let x0 = max(0, Int(b.x0.rounded(.down))), y0 = max(0, Int(b.y0.rounded(.down))), x1 = min(W - 1, Int(b.x1.rounded(.up))), y1 = min(H - 1, Int(b.y1.rounded(.up)))
        if x0 > x1 || y0 > y1 { return true }
        for y in y0...y1 { for x in x0...x1 where T[y * W + x] == 0 && g.taken[y * W + x] != 0 { return false } }
        return true
    }
    /// take the water under the box in g
    func markWater(_ g: SpaceGrid, _ b: Box) {
        let x0 = max(0, Int(b.x0.rounded(.down))), y0 = max(0, Int(b.y0.rounded(.down))), x1 = min(W - 1, Int(b.x1.rounded(.up))), y1 = min(H - 1, Int(b.y1.rounded(.up)))
        if x0 > x1 || y0 > y1 { return }
        for y in y0...y1 { for x in x0...x1 where T[y * W + x] == 0 { g.markPixel(x, y) } }
    }
}
