// The scene builder, continued: drawing helpers, a real place's roads and buildings, structures
// (piers, villas, lighthouses, bars, wrecks).

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

typealias P2 = SIMD2<Double>

let SKIN = ["#f1cdb0", "#e3b08c", "#c68c66", "#9a6343", "#6b4430"].map(Colour.hex)
let HAIR = ["#1c1510", "#3b2416", "#6b4a2a", "#d9b56a", "#2a2a2a", "#a8432a"].map(Colour.hex)
let CLOTH = ["#e2574c", "#f3c43f", "#3fa37a", "#283a6b", "#ef8fb4", "#2fa3c8", "#f4f1ec", "#8a5bd1", "#ff8a3d", "#1c1f2b"].map(Colour.hex)
let FABRIC: [[RGB]] = [["#e2574c", "#f4efe6"], ["#2f86c8", "#f4efe6"], ["#f3c43f", "#e98a3b"], ["#3fa37a", "#f4efe6"],
                       ["#ef8fb4", "#ffffff"], ["#283a6b", "#f3c43f"], ["#ff8a3d", "#2fa3c8"], ["#8a5bd1", "#f4efe6"]].map { $0.map(Colour.hex) }
let CARC: [RGB] = [RGB(236, 236, 232), RGB(30, 32, 38), RGB(170, 176, 184), RGB(196, 40, 40), RGB(40, 80, 150), RGB(226, 226, 220),
                   RGB(120, 124, 130), RGB(214, 170, 60), RGB(60, 120, 90), RGB(250, 250, 246)]

/// A light that comes on at dusk: a lamp, a window (which may stay dark) or a string of party lights.
struct SceneLight { var x, y: Double; var window = false; var on = true; var string = false }
/// A road lane or a footpath as a polyline with its running length.
struct PathLine {
    var pts: [P2]; var cum: [Double]; var L: Double; var kind = ""
    /// a road lane's share of the traffic going its way (a road with two lanes each way gives each half), and
    /// whether it's the lane beside the kerb
    var share = 1.0, kerb = true
}
/// A beach umbrella someone brought: where its pole goes in, how big it opens, its fabric and how it's turned.
struct Umbrella { var cx, cy, r: Double; var fab: [RGB]; var off: Double }
/// A folding beach chair someone brought, set up beside their towel.
struct Chair { var x, y: Double; var fab: [RGB] }
/// A surfboard someone brought, laid on the sand beside their towel.
struct Board { var x, y: Double; var c: RGB }
/// A towel, and whatever its people bring with them (an umbrella, a chair): nothing on the sand but the
/// fixtures is just there; it comes with someone, goes up when they've set out the towel, and goes home with them.
struct Towel { var x, y: Double; var fab: [RGB]; var r: [Double]; var vis: Double; var umb: Umbrella? = nil; var chair: Chair? = nil; var board: Board? = nil }
struct Basker { var x, y, ang, ph: Double; var fans: (RGB, RGB, RGB, RGB, RGB, Double)?; var rope = false }
/// A family's pop-up tent: where it's pitched, its canvas, the family and their cooler. It's up only while
/// they're there (see Happenings.pitch).
struct Camp { var x, y: Double; var ppl: [(RGB, RGB, RGB, Double)]; var cooler: RGB; var c: RGB }
/// A sun lounger and whoever comes to lie on it: where it is, the ground that's theirs to walk on (the
/// lounger itself: they step on from its ends, not across their neighbour's), how they look and how busy the
/// beach must be for them to be there.
struct Seat { var x, y: Double; var ground: Rect; var look: Beachgoer; var vis: Double }
struct Truck { var x, y: Double; var q: [(RGB, RGB, RGB, Double)] }
struct Chicken { var x, y, ph: Double; var c: RGB }
struct Chute { var x0, ph, per: Double; var c: [RGB]; var drift: Double }
struct Rect { var x, y, w, h: Double }

/// A boat (or seaplane) and everything the live wallpaper keeps about it; the fields are filled in by the
/// stage of the build that knows them.
final class Boat {
    var type: String
    var x, y, ang: Double
    var anchored = false, beached = false, skip = false
    var ph = 0.0
    // a sailing boat's course (moving), depth from the shore, start and speed; its crew's colours
    var moving = false, d = 0.0, x0 = 0.0, vx = 0.0, course = -1
    var coloured = false, c1 = RGB(), c2 = RGB(), c3 = RGB(), people: [RGB] = [], skin = RGB()
    /// on its daily schedule right now (decided while it's off screen)
    var on: Bool? = nil
    init(type: String, x: Double, y: Double, ang: Double) { self.type = type; self.x = x; self.y = y; self.ang = ang }
}

extension Scene {
    // MARK: - drawing helpers

    @inline(__always) func inB(_ x: Double, _ y: Double) -> Bool { x >= 0 && y >= 0 && x < Double(W) && y < Double(H) }
    @inline(__always) func bset(_ x: Double, _ y: Double, _ c: RGB) {
        let X = Num.round(x), Y = Num.round(y); if inB(X, Y) { base[Int(Y) * W + Int(X)] = Colour.pack(c) }
    }
    @inline(__always) func oset(_ x: Double, _ y: Double, _ c: RGB) {
        let X = Num.round(x), Y = Num.round(y); if inB(X, Y) { over[Int(Y) * W + Int(X)] = Colour.pack(c) }
    }
    func cset(_ x: Double, _ y: Double, _ c0: RGB) {
        var c = c0
        let sc = WX["snowCover"].num ?? 0
        if sc != 0 { c = Colour.mix(c, RGB(236, 240, 244), 0.45 * sc) }
        let X = Num.round(x), Y = Num.round(y); if inB(X, Y) { canopy[Int(Y) * W + Int(X)] = Colour.pack(c) }
    }
    /// Something standing at (x, y) from height k0 to k1 (in units of the sun's shadow vector SV: a point at
    /// height k casts its shadow k·SV away), with a shadow `strength` relative to a time of day's shadows.
    /// The shadows themselves are drawn by shadowMask for wherever the sun is, so they move with it.
    @inline(__always) func cast(_ x: Double, _ y: Double, _ k0: Double, _ k1: Double, _ strength: Double) {
        let X = Num.round(x), Y = Num.round(y)
        casters.append(Caster(x: Float(X), y: Float(Y), k0: Float(k0), k1: Float(k1), s: UInt8(min(255, Num.round(strength * 255)))))
        // what stands on the ground (a wall, a trunk) fills the pixel up to its top; a crown or a canopy floats there
        if inB(X, Y) {
            let i = Int(Y) * W + Int(X)
            if k0 == 0 { if Float(k1) > topH[i] { topH[i] = Float(k1) } } else if Float(k1) > floatH[i] { floatH[i] = Float(k1) }
        }
    }
    /// The shadows for the sun's shadow vector sv: how deep in shadow each pixel is (0–255). Each part of a
    /// caster sends a ray down toward the ground k·sv away, and the shadow falls on the first thing the ray
    /// meets: on a roof h high it lands only (k − h)·sv away, so a tree's shadow steps back toward the tree where
    /// it climbs onto a house; on anything as tall as the part casting it (a wall, or the caster itself) it's
    /// out of sight. A crown or a canopy catches the shadows of taller things only; its own and lower ones pass
    /// beneath it.
    func shadowMask(_ sv: RGB, into m: inout [UInt8]) {
        // shadows are gentle: three-quarters strength, and the pixel along each one's edge half that, so it
        // softens into the ground rather than being cut out of it
        defer {
            // close the pinholes the rays leave between them: where a rotated wall's pixels step in a staircase,
            // neighbouring rays land a pixel apart, and the gaps line up into a grid of light dots
            let raw = m
            for y in 1..<(H - 1) { for x in 1..<(W - 1) {
                let i = y * W + x
                if raw[i] != 0 { continue }
                let h = min(raw[i - 1], raw[i + 1]), v = min(raw[i - W], raw[i + W])
                if h > 0 || v > 0 { m[i] = max(h, v) }
            } }
            let src = m
            for i in 0..<N where src[i] > 0 {
                let x = i % W, y = i / W
                let edge = x == 0 || y == 0 || x == W - 1 || y == H - 1 || src[i - 1] == 0 || src[i + 1] == 0 || src[i - W] == 0 || src[i + W] == 0
                m[i] = UInt8(Float(src[i]) * (edge ? 0.375 : 0.75))
            }
        }
        if m.count != N { m = [UInt8](repeating: 0, count: N) } else { for i in 0..<N { m[i] = 0 } }
        let sx = Float(sv.x), sy = Float(sv.y), len = (sx * sx + sy * sy).squareRoot(), Wf = Float(W), Hf = Float(H)
        casters.withUnsafeBufferPointer { cs in
            topH.withUnsafeBufferPointer { top in floatH.withUnsafeBufferPointer { fl in
                m.withUnsafeMutableBufferPointer { M in
                    for c in cs {
                        let span = c.k1 - c.k0, n = span > 0 ? max(1, Int((len * span / 0.7).rounded(.up))) : 0
                        let own = c.x >= 0 && c.y >= 0 && c.x < Wf && c.y < Hf ? Int(c.y) * W + Int(c.x) : -1
                        // a wall with as tall a wall right behind it (inside a building) casts nothing that shows
                        if c.k0 == 0 && len > 0.01 {
                            let nx = (c.x + sx / len).rounded(), ny = (c.y + sy / len).rounded()
                            if nx >= 0 && ny >= 0 && nx < Wf && ny < Hf { let j = Int(ny) * W + Int(nx); if j != own && top[j] >= c.k1 - 0.02 { continue } }
                        }
                        for j in 0...n {
                            let k = n == 0 ? c.k0 : c.k0 + span * Float(j) / Float(n)
                            // march down the ray a pixel at a time, from the caster to the ground
                            let steps = max(1, Int((len * k).rounded(.up))), dx = sx * k / Float(steps), dy = sy * k / Float(steps)
                            var t = 1
                            while t <= steps {
                                let X = (c.x + dx * Float(t)).rounded(), Y = (c.y + dy * Float(t)).rounded()
                                if X < 0 || Y < 0 || X >= Wf || Y >= Hf { break }
                                let i = Int(Y) * W + Int(X), z = k * (1 - Float(t) / Float(steps))
                                // as deep however far it falls: a shadow is just where the sun doesn't reach, so
                                // one inside another (a palm's in a tower's) doesn't show
                                let s = c.s
                                if i != own && fl[i] > 0 && fl[i] >= z && fl[i] < k - 0.02 {
                                    if M[i] < s { M[i] = s }   // a lower canopy catches it
                                    break
                                }
                                if i != own && top[i] >= z {
                                    // on whatever stands here, unless that's out of sight under a canopy over it
                                    if top[i] < k - 0.02 && fl[i] <= top[i] && M[i] < s { M[i] = s }
                                    break
                                }
                                t += 1
                            }
                        }
                    }
                }
            } }
        }
    }
    func stamp(_ grid: [String], _ x0: Double, _ y0: Double, _ colors: [Character: RGB], _ setter: ((Double, Double, RGB) -> Void)? = nil) {
        for (r, row) in grid.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." {
                if let cc = colors[ch] { if let s = setter { s(x0 + Double(c), y0 + Double(r), cc) } else { bset(x0 + Double(c), y0 + Double(r), cc) } }
            }
        }
    }
    func freeRect(_ x0d: Double, _ y0d: Double, _ w: Double, _ h: Double, _ types: [UInt8], _ pad: Double = 1) -> Bool {
        let x0 = Num.round(x0d), y0 = Num.round(y0d)
        if x0 < 1 || y0 < 1 || x0 + w >= Double(W) - 1 || y0 + h >= Double(H) - 1 { return false }
        var y = y0 - pad
        while y < y0 + h + pad {
            var x = x0 - pad
            while x < x0 + w + pad {
                if !inB(x, y) { return false }
                let i = Int(y) * W + Int(x)
                if occ[i] != 0 || !types.contains(T[i]) { return false }
                x += 1
            }
            y += 1
        }
        return true
    }
    func mark(_ x0: Double, _ y0: Double, _ w: Double, _ h: Double) {
        let ry = Num.round(y0), rx = Num.round(x0)
        var y = ry
        while y < ry + h { var x = rx; while x < rx + w { if inB(x, y) { occ[Int(y) * W + Int(x)] = 1 }; x += 1 }; y += 1 }
    }
    func placeOnSand(_ w: Double, _ h: Double, _ minLd: Double, _ maxFromEnd: Double, tries: Int = 60) -> P2? {
        for _ in 0..<tries {
            let x = (R() * (Double(W) - w)).rounded(.down)
            let top = Double(shore[Int(x)]) + minLd, bot = Double(sandEnd[Int(x)]) - maxFromEnd - h
            if bot <= top { continue }
            let y = (top + R() * (bot - top)).rounded(.down)
            if freeRect(x, y, w, h, [1]) { mark(x, y, w, h); return P2(x, y) }
        }
        return nil
    }
    func shadowRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: Double = 1) {
        for yy in 0..<Int(h) { for xx in 0..<Int(w) { cast(x + Double(xx), y + Double(yy), 0, k, 0.8) } }
    }
    /// pre-roll so time of day never changes the random sequence
    func roll() -> [Double] { let a = R(), b = R(), c = R(), d = R(); return [a, b, c, d] }
    func toPx(_ xm: Double, _ ym: Double) -> P2 { P2((xm - oxM) / mpp, (ym - oyM) / mpp) }
    func pickI(_ n: Int) -> Int { Int((R() * Double(n)).rounded(.down)) }

    // MARK: - people on towels

    static let LYING = [".HHH.", ".KKK.", "KUUUK", "KKKKK", ".BBB.", ".K.K.", ".K.K.", ".K.K.", ".K.K."]
    /// LYING's cells in the order stamp() visits them, each with its part: 0 hair, 1 skin, 2 top, 3 bottoms
    static let LYING_CELLS: [(c: Double, r: Double, part: Int)] = LYING.enumerated().flatMap { r, row in
        row.enumerated().compactMap { c, ch in "HKUB".firstIndex(of: ch).map { (Double(c), Double(r), "HKUB".distance(from: "HKUB".startIndex, to: $0)) } }
    }

    func towel(_ x: Double, _ y: Double, _ fab: [RGB]) {
        let r = roll()
        // the live wallpaper draws towels each frame, by how busy the beach is
        towelsLive.append(Towel(x: x, y: y, fab: fab, r: r, vis: Noise.hash2(x, y, sd + 123)))
    }

    func umbrella(_ cx: Double, _ cy: Double, _ r: Double, _ fab: [RGB]?, _ style: String) {
        let off = R() * 6.28
        let BLACK = Colour.BLACK
        if night || WX["rain"].truthy || WX["snow"].truthy {
            let nc = fab != nil ? Colour.mix(fab![0], BLACK, 0.2) : RGB(150, 116, 66)
            if style == "straw" {
                var y = -r
                while y <= r { var x = -r; while x <= r { if x * x + y * y <= r * r { bset(cx + x, cy + y, Num.mod((Num.hypot(x, y) * 1.2).rounded(.down), 2) != 0 ? RGB(206, 170, 104) : RGB(182, 144, 82)) }; x += 1 }; y += 1 }
                return
            }
            for y in -1...1 { for x in -1...1 { bset(cx + Double(x), cy + Double(y), nc) } }
            return
        }
        var y = -r
        while y <= r { var x = -r; while x <= r { if x * x + y * y <= r * r { cast(cx + x, cy + y, 0.8, 0.8, 1) }; x += 1 }; y += 1 }
        y = -r
        while y <= r {
            var x = -r
            while x <= r {
                defer { x += 1 }
                let d2 = x * x + y * y; if d2 > r * r { continue }
                var c: RGB
                if style == "straw" {
                    let d = d2.squareRoot()
                    c = Num.mod((d * 1.2).rounded(.down), 2) != 0 ? RGB(206, 170, 104) : RGB(182, 144, 82)
                    if Num.mod(((atan2(y, x) + 3.2) * r * 0.9).rounded(.down), 3) == 0 { c = Colour.mix(c, BLACK, 0.12) }
                    if d < 1.2 { c = RGB(130, 96, 56) }
                } else if style == "solid" {
                    c = fab![0]
                    if Num.mod((Num.mod(atan2(y, x) + off + 12.56, 6.283) / 6.283 * 8).rounded(.down), 2) != 0 { c = Colour.mix(fab![0], BLACK, 0.1) }
                } else {
                    let k = (Num.mod(atan2(y, x) + off + 12.56, 6.283) / 6.283 * 8).rounded(.down)
                    c = Num.mod(k, 2) != 0 ? fab![0] : fab![1]
                }
                if d2 > (r - 1) * (r - 1) { c = Colour.mix(c, BLACK, 0.18) } else if x + y > r * 0.3 { c = Colour.mix(c, BLACK, 0.08) }
                bset(cx + x, cy + y, c)
            }
            y += 1
        }
        if style != "straw" { bset(cx, cy, RGB(90, 70, 50)) }
    }

    /// A sun lounger (the beach's own, so it stays put). Whoever lies on it comes and goes with the crowd (see
    /// SceneVisitors).
    func lounger(_ x: Double, _ y: Double, _ c: RGB) {
        let r = roll()
        for yy in 0..<7 { for xx in 0..<3 { cast(x + Double(xx), y + Double(yy), 0.4, 0.4, 0.7) } }
        for yy in 0..<7 { for xx in 0..<3 {
            bset(x + Double(xx), y + Double(yy), (xx == 0 || xx == 2) ? RGB(236, 236, 232) : (yy < 2 ? Colour.mix(c, Colour.WHITE, 0.3) : c))
        } }
        let look = Beachgoer(hair: HAIR[Int((r[2] * Double(HAIR.count)).rounded(.down))], skin: SKIN[Int((r[1] * Double(SKIN.count)).rounded(.down))],
                             shirt: CLOTH[Int((r[3] * Double(CLOTH.count)).rounded(.down))])
        seats.append(Seat(x: x, y: y, ground: Rect(x: x, y: y, w: 3, h: 7), look: look, vis: Noise.hash2(x, y, sd + 321)))
    }

    /// A pop-up tent at (x, y) (8 × 8 when it's up), `up` of the way up: it opens out from the middle as
    /// its legs go out, and casts its shadow as it rises.
    static func tent(_ x: Double, _ y: Double, _ c: RGB, _ up: Double, _ sv: P2, _ amt: Double, _ put: (Double, Double, RGB, Double) -> Void) {
        let n = max(2, Int((8 * Colour.clamp(up, 0, 1)).rounded())), o = Double(8 - n) / 2, WHITE = Colour.WHITE, BLACK = Colour.BLACK
        let rise = 0.9 * up, sh = 0.2 * amt / 0.4
        for yy in 0..<n { for xx in 0..<n { put((x + o + Double(xx) + sv.x * rise).rounded(), (y + o + Double(yy) + sv.y * rise).rounded(), Colour.SHADOW, sh) } }
        let m = n - 1
        for yy in 0..<n { for xx in 0..<n {
            let col = (xx == yy || xx == m - yy) ? Colour.mix(c, WHITE, 0.28) : (xx == 0 || yy == 0) ? Colour.mix(c, WHITE, 0.12) : (xx == m || yy == m) ? Colour.mix(c, BLACK, 0.25) : c
            put((x + o + Double(xx)).rounded(), (y + o + Double(yy)).rounded(), col, 1)
        } }
    }

    // MARK: - polylines

    /// walk a polyline in pixel space: fn(x, y, nx, ny, along) every half pixel
    func walkLine(_ pts: [P2], _ fn: (Double, Double, Double, Double, Double) -> Void) {
        var acc = 0.0
        if pts.count < 2 { return }
        for k in 0..<(pts.count - 1) {
            let a = pts[k], b = pts[k + 1], L = Num.hypot(b.x - a.x, b.y - a.y)
            if L < 1e-6 { continue }
            let ux = (b.x - a.x) / L, uy = (b.y - a.y) / L
            var u = 0.0
            while u < L { fn(a.x + ux * u, a.y + uy * u, -uy, ux, acc + u); u += 0.5 }
            acc += L
        }
    }
    /// every pixel within w/2 of a polyline
    func strokeLine(_ pts: [P2], _ w: Double, _ fn: (Int, Int) -> Void) {
        let r = w / 2
        if pts.count < 2 { return }
        for k in 0..<(pts.count - 1) {
            let a = pts[k], b = pts[k + 1], dx = b.x - a.x, dy = b.y - a.y
            let L2 = dx * dx + dy * dy == 0 ? 1e-6 : dx * dx + dy * dy
            let x0 = max(0, Int((min(a.x, b.x) - r).rounded(.down))), x1 = min(W - 1, Int((max(a.x, b.x) + r).rounded(.up)))
            let y0 = max(0, Int((min(a.y, b.y) - r).rounded(.down))), y1 = min(H - 1, Int((max(a.y, b.y) + r).rounded(.up)))
            if y0 > y1 || x0 > x1 { continue }
            for y in y0...y1 { for x in x0...x1 {
                var t = ((Double(x) + 0.5 - a.x) * dx + (Double(y) + 0.5 - a.y) * dy) / L2
                t = t < 0 ? 0 : t > 1 ? 1 : t
                let qx = a.x + dx * t - Double(x) - 0.5, qy = a.y + dy * t - Double(y) - 0.5
                if qx * qx + qy * qy <= r * r { fn(x, y) }
            } }
        }
    }
    func polyPixels(_ pts: [P2]) -> [Int] {
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        for p in pts { x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
        var out: [Int] = []
        let X0 = max(0, (x0).rounded(.down)), Y0 = max(0, (y0).rounded(.down)), X1 = min(Double(W - 1), x1.rounded(.up)), Y1 = min(Double(H - 1), y1.rounded(.up))
        if Y0 > Y1 { return out }
        for y in Int(Y0)...Int(Y1) {
            let py = Double(y) + 0.5
            var xs: [Double] = []
            var j = pts.count - 1
            for i in 0..<pts.count {
                let pi = pts[i], pj = pts[j]
                if (pi.y > py) != (pj.y > py) { xs.append((pj.x - pi.x) * (py - pi.y) / (pj.y - pi.y) + pi.x) }
                j = i
            }
            xs.sort()
            var k = 0
            while k + 1 < xs.count {
                let a = max(X0, (xs[k] - 0.5).rounded(.up)), b = min(X1, (xs[k + 1] - 0.5).rounded(.down))
                if a <= b { for x in Int(a)...Int(b) { out.append(y * W + x) } }
                k += 2
            }
        }
        return out
    }
    func cumulative(_ pts: [P2]) -> [Double] {
        var cum = [0.0]
        if pts.count > 1 { for k in 1..<pts.count { cum.append(cum[k - 1] + Num.hypot(pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y)) } }
        return cum
    }

    // MARK: - real place: roads, buildings, pools, parking

    func buildSitePlaces() {
        guard let S = site else { return }
        let data = S.data, BLACK = Colour.BLACK, WHITE = Colour.WHITE
        func P(_ f: ArraySlice<JValue>) -> [P2] {
            var pts: [P2] = [], k = f.startIndex
            while k + 1 < f.endIndex { pts.append(toPx(f[k].num ?? 0, f[k + 1].num ?? 0)); k += 2 }
            return pts
        }
        let px = { (m: Double) in m / self.mpp }
        // roads: sidewalks first, then asphalt, then paint
        struct Road { var kind: String; var pts: [P2]; var w: Double; var nl: Int }
        let roads: [Road] = data["roads"].array.map { r in
            let a = r.array, kind = a[0].str ?? "", nl = a[1].num ?? 0
            return Road(kind: kind, pts: P(a[2...]), w: px(kind.hasPrefix("major") ? max(2, nl) * 3.4 + 1 : kind == "minor" ? 6.4 : 4.2), nl: max(1, Int(nl)))
        }
        for rd in roads where rd.kind != "service" && rd.kind != "aisle" {
            strokeLine(rd.pts, rd.w + px(3.4)) { x, y in
                let i = y * W + x
                if T[i] == 0 || T[i] == 1 || T[i] == 6 { return }
                T[i] = 5; base[i] = Colour.pack(Noise.hash2(Double(x), Double(y), sd + 150) < 0.08 ? RGB(194, 190, 182) : RGB(214, 210, 202)); occ[i] = 1
            }
        }
        for rd in roads {
            strokeLine(rd.pts, rd.w) { x, y in
                let i = y * W + x
                if T[i] == 0 { return }
                T[i] = 6; base[i] = Colour.pack(Noise.hash2(Double(x), Double(y), sd + 151) < 0.06 ? RGB(88, 90, 94) : RGB(70, 72, 77)); occ[i] = 1
            }
        }
        func paint(_ x: Double, _ y: Double, _ c: RGB) {
            let X = Num.round(x), Y = Num.round(y)
            if inB(X, Y) && T[Int(Y) * W + Int(X)] == 6 { base[Int(Y) * W + Int(X)] = Colour.pack(c) }
        }
        for rd in roads {
            if rd.kind == "aisle" { continue }
            // drive on the right. A major road has its lanes (as many as fit, no narrower than a car and a gap
            // between them): a one-way road's spread across all of it, a two-way road's split either side of
            // the middle; any other road has one lane each way (at least 2 out from the middle, so two cars pass
            // each other even where the road is drawn narrow)
            let major = rd.kind.hasPrefix("major"), oneWay = rd.kind == "major1", usable = rd.w - px(1)
            var offs: [Double], laneW = 0.0
            if oneWay {
                let n = max(1, min(rd.nl, Int((usable / 4).rounded(.down))))
                laneW = usable / Double(max(2, n))
                offs = (0..<n).map { (Double($0) - Double(n - 1) / 2) * laneW }
            } else if major {
                let m = max(1, min(max(1, rd.nl / 2), Int((usable / 2 / 4).rounded(.down))))
                laneW = usable / 2 / Double(m)
                offs = (0..<m).map { max(2, (Double($0) + 0.5) * laneW) }
            } else {
                offs = [max(rd.w / 4, 2)]
            }
            // the paint: lines between lanes going the same way, a double yellow down the middle of a two-way road
            if major {
                // spelled out with types: as one ternary the compiler gave up type-checking it
                let gaps: Range<Int> = 1..<max(1, offs.count), half = Double(offs.count) / 2
                var dashes: [Double] = []
                for i in gaps {
                    let g = Double(i)
                    if oneWay { dashes.append((g - half) * laneW) } else { dashes.append(g * laneW); dashes.append(-g * laneW) }
                }
                walkLine(rd.pts) { x, y, nx, ny, a in
                    if !oneWay { paint(x + nx * 0.6, y + ny * 0.6, RGB(236, 196, 64)); paint(x - nx * 0.6, y - ny * 0.6, RGB(236, 196, 64)) }
                    for sg in [-1.0, 1.0] { paint(x + nx * sg * (rd.w / 2 - 1.2), y + ny * sg * (rd.w / 2 - 1.2), RGB(226, 226, 220)) }
                    if Num.mod((a / 4).rounded(.down), 2) == 0 { for d in dashes { paint(x + nx * d, y + ny * d, RGB(226, 226, 220)) } }
                }
            }
            func ln(_ pts: [P2], _ off: Double, kerb: Bool) -> PathLine {
                var q: [P2] = []
                for k in 0..<pts.count {
                    let a = pts[max(0, k - 1)], b = pts[min(pts.count - 1, k + 1)]
                    let h = Num.hypot(b.x - a.x, b.y - a.y), L = h == 0 ? 1 : h
                    q.append(P2(pts[k].x - (b.y - a.y) / L * off, pts[k].y + (b.x - a.x) / L * off))
                }
                let cum = cumulative(q)
                return PathLine(pts: q, cum: cum, L: cum[cum.count - 1], kind: rd.kind, share: 1 / Double(offs.count), kerb: kerb)
            }
            for (k, off) in offs.enumerated() {
                let kerb = k == offs.count - 1 || (oneWay && k == 0)
                lanes.append(ln(rd.pts, off, kerb: kerb))
                if !oneWay { lanes.append(ln(rd.pts.reversed(), off, kerb: kerb)) }
            }
        }
        // footpaths and beach walks (never across the sand or the sea)
        for pa in data["paths"].array {
            let a = pa.array, pts = P(a[1...]), track = a[0].str == "track"
            strokeLine(pts, max(2, px(2.4))) { x, y in
                let i = y * W + x
                if T[i] != 3 && T[i] != 4 { return }
                T[i] = 5
                let h = Noise.hash2(Double(x), Double(y), sd + 152)
                base[i] = Colour.pack(track ? (h < 0.3 ? RGB(190, 170, 130) : RGB(176, 156, 118)) : (h < 0.1 ? RGB(200, 196, 186) : RGB(222, 218, 208)))
            }
            var L = 0.0
            if pts.count > 1 { for k in 1..<pts.count { L += Num.hypot(pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y) } }
            if L > 20 { walkways.append(PathLine(pts: pts, cum: cumulative(pts), L: L)) }
        }
        // whoever strolls a footpath walks its right-hand side: nothing gets put down there
        let r = Traffic.KEEP_RIGHT + 2
        for wy in walkways { for p in smoothed(wy).pts { mark(p.x - r, p.y - r, 2 * r + 1, 2 * r + 1) } }
        // pools
        for f in data["pools"].array {
            let pix = polyPixels(P(f.array[...])), set = Set(pix)
            for i in pix {
                if T[i] == 0 { continue }
                let x = i % W, y = i / W
                let edge = !set.contains(i - 1) || !set.contains(i + 1) || !set.contains(i - W) || !set.contains(i + W)
                T[i] = 8; occ[i] = 1
                base[i] = Colour.pack(edge ? RGB(238, 236, 228) : (Noise.hash2(Double(x), Double(y), sd + 153) < 0.12 ? RGB(130, 222, 238) : (y + x) % 7 == 0 ? RGB(96, 206, 230) : RGB(80, 196, 226)))
            }
        }
        // parking: painted bays, most of them full in the day
        let ST = B["siteLife"]
        let fill = ST["parked"].num ?? 0.75
        var py = 2
        while py < H - 8 {
            var px2 = 2
            while px2 < W - 4 {
                defer { px2 += 4 }
                var ok = true
                for yy in 0..<8 where ok { for xx in 0..<4 { let i = (py + yy) * W + px2 + xx; if T[i] != 4 || sub[i] != 3 || occ[i] != 0 { ok = false; break } } }
                if !ok { continue }
                for yy in 0..<8 { bset(Double(px2), Double(py + yy), RGB(196, 196, 190)) }
                mark(Double(px2), Double(py), 4, 8)
                if R() < fill { let c = CARC[pickI(CARC.count)]; parkSpots.append((Double(px2 + 2), Double(py + 4), c, R())) }
            }
            py += 9
        }
        // buildings: roofs, then the shadows they throw
        let roofCols: [String: [RGB]] = [
            "house": [RGB(150, 72, 56), RGB(112, 114, 120), RGB(84, 118, 94), RGB(178, 150, 118), RGB(214, 212, 204), RGB(74, 92, 120), RGB(132, 96, 70)],
            "shop": [RGB(214, 206, 190), RGB(196, 192, 184), RGB(226, 222, 212), RGB(180, 170, 150)],
            "tower": [RGB(236, 238, 240), RGB(218, 222, 226), RGB(244, 242, 236), RGB(206, 210, 214)],
            "church": [RGB(140, 60, 48)], "roof": [RGB(96, 120, 80), RGB(150, 110, 70), RGB(112, 114, 120)], "shed": [RGB(150, 150, 146), RGB(120, 126, 120)]]
        var bOwner = [Int32](repeating: -1, count: N)
        struct Bld { var kind: String; var lev: Double; var pts: [P2]; var pix: [Int]; var bi: Int }
        var blds: [Bld] = []
        let lx = -SV.x, ly = -SV.y, llh = Num.hypot(lx, ly), ll = llh == 0 ? 1 : llh
        for (bi, bv) in data["bldg"].array.enumerated() {
            let b = bv.array, kind = b[0].str ?? "", lev = b[1].num ?? 0, pts = P(b[2...])
            let pix = polyPixels(pts).filter { T[$0] != 0 && T[$0] != 6 && T[$0] != 8 }
            if pix.count < 2 { continue }
            let cols = roofCols[kind] ?? roofCols["house"]!, rc = cols[Int((Noise.hash2(Double(bi), 7, sd + 154) * Double(cols.count)).rounded(.down))]
            for i in pix { T[i] = 7; occ[i] = 1; bOwner[i] = Int32(bi) }
            blds.append(Bld(kind: kind, lev: lev, pts: pts, pix: pix, bi: bi))
            let flat = kind == "tower" || kind == "shop" || kind == "shed"
            for i in pix {
                let x = i % W, y = i / W, cx = Double(x) + 0.5, cy = Double(y) + 0.5
                // nearest wall and which way it faces
                var bd = 1e9, nx = 0.0, ny = 0.0, bd2 = 1e9
                for k in 0..<(pts.count - 1) {
                    let a = pts[k], q = pts[k + 1], dx = q.x - a.x, dy = q.y - a.y
                    let L2 = dx * dx + dy * dy == 0 ? 1e-6 : dx * dx + dy * dy
                    var t = ((cx - a.x) * dx + (cy - a.y) * dy) / L2
                    t = t < 0 ? 0 : t > 1 ? 1 : t
                    let d = Num.hypot(a.x + dx * t - cx, a.y + dy * t - cy)
                    if d < bd { bd2 = bd; bd = d; let L = L2.squareRoot(); nx = dy / L; ny = -dx / L } else if d < bd2 { bd2 = d }
                }
                var c: RGB
                if flat {
                    c = bd < 1.2 ? Colour.mix(rc, BLACK, 0.32) : bd < 2.2 && kind == "tower" ? Colour.mix(rc, WHITE, 0.35) : rc
                    if bd >= 1.2 && Noise.hash2(Double(x >> 1), Double(y >> 1), sd + 155 + Double(bi)) < (kind == "tower" ? 0.05 : 0.03) { c = Colour.mix(rc, BLACK, 0.3) }
                    if bd >= 2 && Noise.hash2(Double(x), Double(y), sd + 156 + Double(bi)) < 0.02 { c = RGB(150, 154, 158) }
                } else {
                    let face = (nx * lx + ny * ly) / ll
                    c = Colour.mix(rc, face > 0.2 ? WHITE : BLACK, face > 0.2 ? 0.14 : face < -0.2 ? 0.22 : 0.06)
                    if abs(bd2 - bd) < 0.7 && bd > 1.5 { c = Colour.mix(rc, WHITE, 0.25) }
                    if bd < 0.8 { c = Colour.mix(c, BLACK, 0.12) }
                }
                base[i] = Colour.pack(c)
            }
            // a lift tower on tall roofs
            if kind == "tower" && pix.count > 120 {
                var sx = 0.0, sy = 0.0
                for i in pix { sx += Double(i % W); sy += Double(i / W) }
                sx = Num.round(sx / Double(pix.count)); sy = Num.round(sy / Double(pix.count))
                for yy in -2...2 { for xx in -3...3 {
                    let X = sx + Double(xx), Y = sy + Double(yy)
                    let i = Int(Y) * W + Int(X)
                    if inB(X, Y) && bOwner[i] == Int32(bi) { base[i] = Colour.pack(yy == -2 || xx == -3 ? RGB(244, 242, 236) : RGB(176, 178, 180)) }
                } }
            }
            // windows that light up at dusk
            let nl = kind == "tower" ? min(14, 2 + pix.count / 90) : kind == "shop" ? 2 : 1
            for _ in 0..<nl {
                let i = pix[pickI(pix.count)]
                let on = R() < (kind == "house" ? 0.6 : 0.8)
                villaLights.append(SceneLight(x: Double(i % W), y: Double(i / W), window: true, on: on))
            }
        }
        // each building stands as a solid block up to its roof
        for bd in blds {
            let k = (min(bd.lev, 18) * 3.3 + 1.5) / (4.2 * mpp) * 0.7
            for i in bd.pix { cast(Double(i % W), Double(i / W), 0, k, 0.9) }
        }
        // parked cars (static)
        for (x, y, c, _) in parkSpots {
            shadowRect(x - 1, y - 3, 3, 6, 0.4)
            for yy in -3..<3 { for xx in -1...1 {
                bset(x + Double(xx), y + Double(yy), (yy == -2 || yy == 1) && xx == 0 ? RGB(46, 56, 70) : (yy == -2 || yy == 1) ? Colour.mix(c, BLACK, 0.4) : xx == 0 ? Colour.mix(c, WHITE, 0.12) : c)
            } }
        }
    }

    // MARK: - structures

    func buildStructures() {
        let S = B["structs"], Wd = Double(W), Hd = Double(H), BLACK = Colour.BLACK, WHITE = Colour.WHITE
        // pier
        if R() < S["pier"].or(0) {
            let x0 = Num.round(range(Wd * 0.3, Wd * 0.7)), w = 5.0
            let len = min(Num.round(range(34, 60) * FS), max(10, shoreAt(x0) - 8))
            let y1 = Num.round(shoreAt(x0) + 4), y0 = Num.round(shoreAt(x0) - len)
            var y = y0
            while y < y1 { var x = x0; while x < x0 + w { cast(x + 1, y + 2, 0.5, 0.5, 1); x += 1 }; y += 1 }
            y = y0
            while y < y1 { var x = x0; while x < x0 + w {
                let c = Num.mod(y, 2) != 0 ? RGB(168, 124, 82) : RGB(150, 108, 70)
                oset(x, y, (x == x0 || x == x0 + w - 1) ? RGB(118, 84, 54) : c); mark(x, y, 1, 1); x += 1 }; y += 1 }
            y = y0 - 6
            while y < y0 { var x = x0 - 5; while x < x0 + w + 5 { cast(x + 1, y + 2, 0.5, 0.5, 1); x += 1 }; y += 1 }
            y = y0 - 6
            while y < y0 { var x = x0 - 5; while x < x0 + w + 5 {
                oset(x, y, (y == y0 - 6 || x == x0 - 5 || x == x0 + w + 4) ? RGB(118, 84, 54) : (Num.mod(y, 2) != 0 ? RGB(168, 124, 82) : RGB(150, 108, 70))); x += 1 }; y += 1 }
            let types = ["rowboat", "panga"]
            for k in 0..<3 {
                let side: Double = k % 2 != 0 ? 1 : -1, ty = pick(types), yy = y0 + 6 + Double(k) * 12
                if yy < y1 - 10 {
                    let b = Boat(type: ty == "catamaranMoored" ? "catamaran" : ty, x: side < 0 ? x0 - 7 : x0 + w + 6, y: yy, ang: -Double.pi / 2)
                    b.anchored = true; b.ph = R() * 6
                    boats.append(b)
                }
            }
            villaLights.append(SceneLight(x: x0, y: y0 - 6)); villaLights.append(SceneLight(x: x0 + w, y: y0 - 6))
        }
        // overwater villas on a curving boardwalk
        if R() < S["villas"].or(0) {
            let x0 = range(Wd * 0.3, Wd * 0.7), dirX: Double = R() < 0.5 ? -1 : 1
            let len = min(shoreAt(x0) - 10, range(Hd * 0.35, Hd * 0.5))
            var pts: [P2] = []
            var t = 0.0
            while t <= 1 { pts.append(P2(x0 + dirX * sin(t * .pi * 0.6) * Wd * 0.22, shoreAt(x0) + 3 - t * len)); t += 1 / len }
            for p in pts { for a in -1...1 { for b in -1...1 { cast(p.x + Double(a) + 1, p.y + Double(b) + 1, 0.5, 0.5, 1) } } }
            for p in pts { for a in -1...1 { oset(p.x + Double(a), p.y, Num.mod(Num.round(p.y), 2) != 0 ? RGB(176, 132, 86) : RGB(156, 114, 72)) } }
            var side = 1.0
            var k = Int(Num.round(len * 0.25))
            while k < pts.count - 4 {
                defer { k += Int(Num.round(range(15, 19))) }
                let p = pts[k]
                let vx = Num.round(p.x + side * 9), vy = Num.round(p.y)
                side = -side
                let ii = Int(Colour.clamp(vy, 0, Hd - 1)) * W + Int(Colour.clamp(vx, 0, Wd - 1))
                if T[ii] != 0 { continue }
                for y in -5...5 { for x in -6...6 { cast(vx + Double(x) + 1, vy + Double(y) + 2, 0.6, 0.6, 1) } }
                var a = min(p.x, vx)
                while a <= max(p.x, vx) { oset(a, vy, RGB(156, 114, 72)); a += 1 }
                for y in -5...5 { for x in -6...6 { oset(vx + Double(x), vy + Double(y), (y + x) % 2 != 0 ? RGB(184, 140, 92) : RGB(168, 126, 82)) } }
                for y in 1...3 { for x in -4 ... -1 { oset(vx + Double(x) * (-side), vy + Double(y), RGB(80, 200, 220)) } }
                for y in -5...0 { for x in -3...5 {
                    let xx = side > 0 ? x : -x
                    let c = abs(Double(y) + 2.5) < 0.6 ? RGB(150, 110, 60) : (y + x) % 2 != 0 ? RGB(198, 160, 96) : RGB(180, 142, 82)
                    oset(vx + Double(xx), vy + Double(y), c)
                } }
                villaLights.append(SceneLight(x: vx, y: vy + 1)); villaLights.append(SceneLight(x: vx + side * 3, y: vy - 2))
            }
            let last = pts[pts.count - 1]
            let b = Boat(type: "seaplaneDock", x: last.x + dirX * 10, y: last.y - 2, ang: Double.pi * (dirX > 0 ? 0 : 1))
            b.anchored = true; b.ph = 0; b.skip = R() > 0.5
            boats.append(b)
        }
        // swim platform
        if R() < S["platform"].or(0) {
            for _ in 0..<30 {
                let x = Num.round(range(Wd * 0.2, Wd * 0.8)), y = Num.round(shoreAt(x) - range(14, 22))
                let i = Int(y) * W + Int(x)
                if !inB(x, y) || T[i] != 0 || nearRock[i] != 0 { continue }
                for yy in 0..<6 { for xx in 0..<6 { cast(x + Double(xx) + 1, y + Double(yy) + 1, 0.3, 0.3, 1) } }
                for yy in 0..<6 { for xx in 0..<6 { oset(x + Double(xx), y + Double(yy), (xx == 5 || yy == 5) ? RGB(190, 196, 200) : RGB(240, 240, 236)) } }
                if !night { oset(x + 1, y + 1, SKIN[1]); oset(x + 3, y + 2, SKIN[3]); oset(x + 3, y + 3, CLOTH[0]) }
                oset(x + 2, y + 6, RGB(160, 160, 160))
                break
            }
        }
        // ocean rock pool carved into a headland
        if R() < S["oceanPool"].or(0) && !shapes.isEmpty {
            let pw = 22.0, ph = 10.0
            var k = 0
            while k < 400 && oceanPool == nil {
                let x = (R() * (Wd - pw)).rounded(.down), y = (R() * (Hd - ph)).rounded(.down)
                var ok = true, nearW = false
                var yy = -1.0
                while yy <= ph && ok {
                    var xx = -1.0
                    while xx <= pw {
                        let i = Int(y + yy) * W + Int(x + xx)
                        if !inB(x + xx, y + yy) || T[i] != 2 { ok = false; break }
                        if dist[i] == 0 && rd[i] < 5 { nearW = true }
                        xx += 1
                    }
                    yy += 1
                }
                if ok && nearW { oceanPool = Rect(x: x, y: y, w: pw, h: ph) }
                k += 1
            }
            if let p = oceanPool {
                for yy in -1...Int(p.h) { for xx in -1...Int(p.w) { bset(p.x + Double(xx), p.y + Double(yy), RGB(222, 216, 204)) } }
                for yy in 0..<Int(p.h) { for xx in 0..<Int(p.w) {
                    bset(p.x + Double(xx), p.y + Double(yy), (yy == 3 || yy == 6) && xx > 1 && xx < Int(p.w) - 2 ? RGB(60, 140, 170) : (Noise.hash2(Double(xx), Double(yy), 3) < 0.08 ? RGB(150, 225, 235) : RGB(80, 190, 212)))
                } }
            }
        }
        // lighthouse on a headland
        if R() < S["lighthouse"].or(0) {
            let heads = shapes.filter { $0.kind == "head" || $0.kind == "stack" }
            if let h = heads.first {
                for _ in 0..<200 {
                    let x = Num.round(h.cx + (R() - 0.5) * h.rx), y = Num.round(h.cy + (R() - 0.5) * h.ry * 0.8)
                    if inB(x, y) && T[Int(y) * W + Int(x)] == 2 && rd[Int(y) * W + Int(x)] > 4 { lighthouse = P2(x, y); break }
                }
            }
            if let l = lighthouse {
                for a in -1...1 { cast(l.x + Double(a), l.y, 0, 13 / 3.5, 1) }
                for yy in -3...3 { for xx in -3...3 {
                    let d = xx * xx + yy * yy; if d > 10 { continue }
                    bset(l.x + Double(xx), l.y + Double(yy), d <= 2 ? RGB(196, 52, 44) : d <= 5 ? RGB(60, 60, 64) : RGB(244, 242, 236))
                } }
            }
        }
        // lifeguard tower + flags
        if R() < S["lifeguard"].or(0) {
            if let spot = placeOnSand(6, 6, 6, 4) {
                let x = spot.x, y = spot.y
                lifeguard = P2(x, y)
                shadowRect(x, y, 6, 6, 1.6)
                for yy in 0..<6 { for xx in 0..<6 { bset(x + Double(xx), y + Double(yy), yy < 3 ? RGB(214, 58, 48) : RGB(242, 200, 64)) } }
                bset(x + 2, y + 4, SKIN[2]); bset(x + 3, y + 4, RGB(214, 58, 48))
                let fx = x + 3
                let a = fx - Num.round(range(24, 40)), ay = Num.round(shoreAt(fx - 30) + 6)
                let b = fx + Num.round(range(24, 40)), by = Num.round(shoreAt(fx + 30) + 6)
                // each flag where the sand is clear
                flags = [P2(a, ay), P2(b, by)].filter { freeRect($0.x + 1, $0.y - 1, 3, 2, [1], 0) }
                for f in flags { mark(f.x + 1, f.y - 1, 3, 2) }
            }
        }
        // beach bar
        if R() < S["bar"].or(0) {
            if let spot = placeOnSand(18, 11, 12, 1) {
                let x = spot.x, y = spot.y
                shadowRect(x, y, 18, 11, 1.5)
                for yy in 0..<11 { for xx in 0..<18 {
                    let c = yy == 5 ? RGB(150, 110, 60) : (xx + (yy < 5 ? 0 : 1)) % 2 != 0 ? RGB(204, 166, 98) : RGB(184, 146, 84)
                    bset(x + Double(xx), y + Double(yy), c)
                } }
                var xx = 1
                while xx < 18 { bset(x + Double(xx), y + 12, RGB(120, 86, 54)); villaLights.append(SceneLight(x: x + Double(xx), y: y - 1, string: true)); xx += 3 }
            }
        }
        // research station on the snow
        if R() < S["station"].or(0) {
            let cx0 = range(Wd * 0.2, Wd * 0.8), n = 4 + pickI(4)
            for _ in 0..<n {
                let w = Num.round(range(8, 15) * FQ), h = Num.round(range(6, 9) * FQ)
                let c = pick([RGB(200, 62, 44), RGB(226, 140, 44), RGB(60, 92, 140), RGB(214, 206, 188)])
                let x = Num.round(cx0 + range(-40, 40) * FQ), xi = Colour.clamp(x, 0, Wd - 1), y = Num.round(Double(vegEnd[Int(xi)]) + range(6, 40) * FQ)
                if !freeRect(x, y, w, h, [4], 1) { continue }
                mark(x, y, w, h); shadowRect(x, y, w, h, 0.6)
                for yy in 0..<Int(h) { for xx in 0..<Int(w) {
                    bset(x + Double(xx), y + Double(yy), (yy == 0 || xx == 0) ? Colour.mix(c, WHITE, 0.2) : (yy == Int(h) - 1 || xx == Int(w) - 1) ? Colour.mix(c, BLACK, 0.25) : c)
                } }
                villaLights.append(SceneLight(x: x + Double(Int(w) >> 1), y: y + h, window: true, on: true))
            }
        }
        // shipwreck rusting in the surf
        if R() < S["wreck"].or(0) {
            let x0 = range(Wd * 0.25, Wd * 0.75), L = range(44, 60) * FQ, Bw = range(9, 12) * FQ
            let ang = range(-0.6, 0.6) + (R() < 0.5 ? 0 : Double.pi)
            let y0 = shoreAt(x0) - range(4, 12) * FS, ca = cos(ang), sa = sin(ang), rad = L / 2 + Bw + 4
            var yy = -rad
            while yy <= rad {
                var xx = -rad
                while xx <= rad {
                    defer { xx += 1 }
                    let u = xx * ca + yy * sa, v = -xx * sa + yy * ca, un = u / (L / 2)
                    let X = Num.round(x0 + xx), Y = Num.round(y0 + yy)
                    if !inB(X, Y) { continue }
                    let i = Int(Y) * W + Int(X)
                    let q = (un - 0.5) / 0.5
                    let hw = abs(un) > 1.05 ? -1 : Bw / 2 * (un > 0.5 ? max(0, 1 - q * q).squareRoot() : 1)
                    if abs(v) > hw {
                        if T[i] == 0 && abs(v) < max(hw, 0) + 3 && abs(un) < 1.15 { extraFoam[i] = 1 }
                        continue
                    }
                    var c: RGB
                    if abs(v) > hw - 1.3 { c = Noise.hash2(X, Y, sd + 96) < 0.3 ? RGB(168, 96, 56) : RGB(118, 64, 42) }
                    else if (un < -0.55 && Noise.hash2(X, Y, sd + 95) < 0.55) || Noise.vnoise(X * 0.25, Y * 0.25, sd + 97) > 0.68 { continue }
                    else if Num.mod(Num.round(u), max(3, Num.round(4 * FQ))) == 0 { c = RGB(96, 56, 38) }
                    else { c = Noise.hash2(X, Y, sd + 98) < 0.2 ? RGB(150, 90, 58) : RGB(132, 80, 52) }
                    over[i] = Colour.pack(c)
                }
                yy += 1
            }
        }
    }
}
