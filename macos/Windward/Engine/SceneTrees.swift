// The scene builder, continued: villages of little houses, and trees.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

/// A palm: its fronds, its sway phase and how tall it stands (for its shadow). The seven sway poses are
/// worked out once each (palmSprite).
final class Palm {
    struct Frond { var a, L: Double; var dead: Bool }
    var x, y: Double
    var fr: [Frond]
    var ph, h: Double
    var cache: [Int: ([Int], [UInt32])] = [:]
    /// each pose's shadow for a sun (see palmShadow), kept while the sun stays where it is
    var shadeFor = "", shades: [Int: [(Int32, Float)]] = [:]
    init(x: Double, y: Double, fr: [Frond], ph: Double, h: Double) { self.x = x; self.y = y; self.fr = fr; self.ph = ph; self.h = h }
}

extension Scene {
    // MARK: - villages

    func buildVillages() {
        guard B["back"]["style"].str == "village" else { return }
        let style = B["back"]["house"].str ?? "", Wd = Double(W), BLACK = Colour.BLACK
        let vx0 = R() < 0.5 ? -8 : Wd * 0.28, vx1 = vx0 + Wd * 0.8
        var houses: [(Double, Double, Double, Double)] = []
        for row in 0..<40 {
            var x = vx0 + range(0, 6), any = false
            while x < vx1 {
                let w = Num.round(range(6, 13) * FQ), h = Num.round(range(6, 9) * FQ)
                let hx = Num.round(x), xi = Colour.clamp(hx, 0, Wd - 1)
                let y = Num.round(Double(vegEnd[Int(xi)]) + 3 + Double(row) * 11 * FQ + range(-1, 1))
                x += w + range(1, 4) * FQ
                if y < Double(H) { any = true }
                if Noise.vnoise(xi * 0.025, y * 0.025, sd + 60) < 0.3 { continue }
                houses.append((hx, y, w, h))
            }
            if !any { break }
        }
        func pick2(_ v: Double) -> RGB { [RGB(240, 212, 150), RGB(236, 186, 160), RGB(250, 238, 214), RGB(214, 160, 120)][Int((v * 4).rounded(.down))] }
        for (x, y, w, h) in houses {
            if !freeRect(x, y, w, h, [4], 0) { continue }
            mark(x, y, w, h)
            shadowRect(x, y, w, h, 0.45)
            let r = roll()
            for yy in 0..<Int(h) { for xx in 0..<Int(w) {
                let Y = Double(yy), X = Double(xx)
                var c: RGB
                if style == "cyclades" {
                    c = (Y == h - 1 || X == w - 1) ? RGB(208, 204, 196) : RGB(248, 246, 240)
                    if (yy == 0 || xx == 0) && r[0] < 0.5 { c = RGB(232, 230, 224) }
                } else {
                    if r[0] < 0.65 {
                        let ridge = w >= h ? abs(Y - (h - 1) / 2) < 0.6 : abs(X - (w - 1) / 2) < 0.6
                        let half = w >= h ? Y < h / 2 : X < w / 2
                        let alt = (w >= h ? xx : yy) % 2 != 0
                        c = ridge ? RGB(226, 140, 96) : half ? (alt ? RGB(196, 98, 64) : RGB(182, 88, 58)) : (alt ? RGB(168, 80, 52) : RGB(156, 72, 48))
                    } else { c = (Y == h - 1 || X == w - 1) ? Colour.mix(pick2(r[1]), BLACK, 0.15) : pick2(r[1]) }
                }
                bset(x + X, y + Y, c)
            } }
            if style == "cyclades" && r[1] < 0.25 {
                let dr = min(w, h) / 2 - 0.5, dcx = x + w / 2 - 0.5, dcy = y + h / 2 - 0.5
                var yy = -dr
                while yy <= dr { var xx = -dr; while xx <= dr { let d = xx * xx + yy * yy; if d <= dr * dr { bset(dcx + xx, dcy + yy, (xx + yy < -dr * 0.4) ? RGB(96, 150, 224) : RGB(44, 96, 182)) }; xx += 1 }; yy += 1 }
            }
            if style == "cyclades" && r[2] < 0.4 { bset(x + (r[3] * w).rounded(.down), y + h, RGB(44, 96, 182)) }
            if r[2] > 0.7 { for j in 0..<3 { bset(x - 1 + Double(j), y + h + 1, RGB(214, 60, 140)) } }
            villaLights.append(SceneLight(x: x + (w / 2).rounded(.down), y: y + h, window: true, on: r[3] < 0.6))
        }
    }

    // MARK: - trees

    func treeShadow(_ pix: [P2], _ h: Double) {
        var seen = Set<Int>()
        for p in pix {
            let X = Num.round(p.x), Y = Num.round(p.y), k = Int(Y) * W + Int(X)
            if seen.contains(k) { continue }
            seen.insert(k); cast(X, Y, h * 0.55, h, 1)
        }
    }
    func broadTree(_ cx: Double, _ cy: Double, _ r: Double, _ cols: [RGB]) {
        var pix: [(Double, Double, Double, Double)] = []
        let ph = R() * 6.28
        var y = -r - 1
        while y <= r + 1 {
            var x = -r - 1
            while x <= r + 1 {
                let a = atan2(y, x), d = Num.hypot(x, y)
                if d < r * (0.82 + 0.22 * sin(a * 5 + ph) * cos(a * 3)) { pix.append((cx + x, cy + y, x, y)) }
                x += 1
            }
            y += 1
        }
        treeShadow(pix.map { P2($0.0, $0.1) }, 1.3 + r * 0.12)
        for (X, Y, x, y) in pix {
            let l = (x + y) / r
            var c = l < -0.5 ? cols[2] : l > 0.55 ? cols[0] : cols[1]
            if Noise.vnoise(X * 0.5, Y * 0.5, sd + 70) > 0.68 { c = Colour.mix(c, cols[2], 0.6) }
            if Noise.vnoise(X * 0.5, Y * 0.5, sd + 71) < 0.2 { c = Colour.mix(c, cols[0], 0.6) }
            cset(X, Y, c)
        }
    }
    func conifer(_ cx: Double, _ cy: Double, _ r: Double, _ cols: [RGB]) {
        var pix: [(Double, Double, Double, Double, Double)] = []
        let k = 9 + Double(pickI(4)), ph = R() * 6.28
        var y = -r - 1
        while y <= r + 1 {
            var x = -r - 1
            while x <= r + 1 {
                let a = atan2(y, x), d = Num.hypot(x, y)
                let spike = pow(abs(cos((a + ph) * k / 2)), 3)
                if d < r * (0.5 + 0.5 * spike) || d < 1.5 { pix.append((cx + x, cy + y, x, y, d)) }
                x += 1
            }
            y += 1
        }
        treeShadow(pix.map { P2($0.0, $0.1) }, 2 + r * 0.25)
        for (X, Y, x, y, d) in pix {
            let l = (x + y) / r
            var c = d < r * 0.3 ? cols[0] : l < -0.3 ? cols[2] : l > 0.4 ? cols[0] : cols[1]
            if Num.mod(Num.round(d), 3) == 0 && d > 1 { c = Colour.mix(c, cols[0], 0.5) }
            cset(X, Y, c)
        }
    }
    func upine(_ cx: Double, _ cy: Double, _ r: Double) {
        let cols = [RGB(38, 66, 40), RGB(54, 90, 52), RGB(78, 118, 66)]
        var pix: [(Double, Double, Double, Double)] = []
        var y = -r - 1
        while y <= r + 1 {
            var x = -r - 1
            while x <= r + 1 {
                let a = atan2(y, x), d = Num.hypot(x, y)
                if d < r * (0.88 + 0.12 * Noise.vnoise(a * 3 + cx, 0, sd + 72)) { pix.append((cx + x, cy + y, x, y)) }
                x += 1
            }
            y += 1
        }
        treeShadow(pix.map { P2($0.0, $0.1) }, 2.2)
        for (X, Y, x, y) in pix {
            let n = Noise.vnoise(X * 0.6, Y * 0.6, sd + 73)
            var c = n > 0.62 ? cols[2] : n < 0.3 ? cols[0] : cols[1]
            if (x + y) / r > 0.6 { c = Colour.mix(c, cols[0], 0.5) }
            cset(X, Y, c)
        }
    }
    func cypress(_ cx: Double, _ cy: Double) {
        var pix: [(Double, Double, Double, Double)] = []
        for y in -2...2 { for x in -2...2 where x * x + y * y <= 5 { pix.append((cx + Double(x), cy + Double(y), Double(x), Double(y))) } }
        treeShadow(pix.map { P2($0.0, $0.1) }, 4)
        for (X, Y, x, y) in pix { cset(X, Y, x + y < 0 ? RGB(60, 92, 52) : RGB(34, 60, 36)) }
    }
    func cactus(_ cx: Double, _ cy: Double) {
        let arms = 2 + pickI(3)
        var pix = [P2(cx, cy), P2(cx + 1, cy), P2(cx, cy + 1), P2(cx + 1, cy + 1)]
        for _ in 0..<arms {
            let a = R() * 6.28, l = 3 + pickI(3)
            for k in 1...l { pix.append(P2(Num.round(cx + cos(a) * Double(k)), Num.round(cy + sin(a) * Double(k)))) }
        }
        var sh: [P2] = []
        for p in pix { for a in -1...0 { sh.append(P2(p.x + Double(a), p.y)) } }
        treeShadow(sh, 3.5)
        for p in pix { cset(p.x, p.y, RGB(92, 132, 72)); cset(p.x - 1, p.y, RGB(70, 108, 60)) }
        cset(cx, cy, RGB(130, 170, 96))
    }
    /// A crown made of a few overlapping lobes: `lacy` leaves gaps of open sky through it (0 is solid), `flecks`
    /// dots it with flowers or odd leaves at rate `fleckP`, `smooth` keeps its edge round, h is its height.
    func lobedTree(_ cx: Double, _ cy: Double, _ r: Double, _ cols: [RGB], lobes: Int = 1, lacy: Double = 0, flecks: [RGB] = [],
                   fleckP: Double = 0, smooth: Double = 0, h: Double? = nil, flat: Double = 1) {
        var centres = [(0.0, 0.0, r)]
        for _ in 1..<max(1, lobes) { let a = R() * 6.28, d = r * range(0.45, 0.8); centres.append((cos(a) * d, sin(a) * d * 0.7, r * range(0.5, 0.75))) }
        let ph = R() * 6.28, seed = R() * 100
        var pix: [(Double, Double, Double, Double)] = [], seen = Set<Int>()
        let reach = Int((r * 1.9).rounded(.up))
        for yy in -reach...reach { for xx in -reach...reach {
            let x = Double(xx), y = Double(yy)
            var inside = false
            for (ox, oy, rr) in centres {
                let dx = x - ox, dy = (y - oy) / flat, a = atan2(dy, dx), d = Num.hypot(dx, dy)
                let wob = smooth > 0 ? 0.06 * sin(a * 7 + ph) : 0.22 * sin(a * 5 + ph) * cos(a * 3)
                if d < rr * (0.84 + wob * (1 - smooth)) { inside = true; break }
            }
            if !inside { continue }
            if lacy > 0 && Noise.vnoise((cx + x) * 0.8, (cy + y) * 0.8, sd + 74 + seed) < lacy { continue }
            let k = Int(cy + y) * 100_000 + Int(cx + x)
            if seen.insert(k).inserted { pix.append((cx + x, cy + y, x, y)) }
        } }
        treeShadow(pix.map { P2($0.0, $0.1) }, h ?? (1.3 + r * 0.12))
        for (X, Y, x, y) in pix {
            let l = (x + y) / max(1, r)
            var c = l < -0.5 ? cols[2] : l > 0.55 ? cols[0] : cols[1]
            if smooth == 0 {
                if Noise.vnoise(X * 0.5, Y * 0.5, sd + 70) > 0.68 { c = Colour.mix(c, cols[2], 0.6) }
                if Noise.vnoise(X * 0.5, Y * 0.5, sd + 71) < 0.2 { c = Colour.mix(c, cols[0], 0.6) }
            } else if Noise.vnoise(X * 0.35, Y * 0.35, sd + 75) > 0.72 { c = Colour.mix(c, cols[2], 0.35) }
            if !flecks.isEmpty && Noise.hash2(X, Y, sd + 76) < fleckP { c = flecks[Int(Noise.hash2(Y, X, sd + 77) * Double(flecks.count))] }
            cset(X, Y, c)
        }
    }
    /// hala (pandanus): a cluster of spiky rosettes of long, sword-like leaves on stilt-rooted branches
    func hala(_ cx: Double, _ cy: Double) {
        let heads = 2 + pickI(4), cols = [RGB(56, 92, 54), RGB(80, 124, 66), RGB(132, 160, 88)]
        var pix: [(Double, Double, RGB)] = []
        for _ in 0..<heads {
            let ox = range(-4, 4) * TS, oy = range(-3, 3) * TS, n = 9 + pickI(4), L = range(2.6, 4.2) * TS, rot = R() * 6.28
            for k in 0..<n {
                let a = rot + Double(k) / Double(n) * 6.28
                var r = 0.0
                while r <= L { pix.append((Num.round(cx + ox + cos(a) * r), Num.round(cy + oy + sin(a) * r * 0.9), r > L * 0.7 ? cols[2] : k % 2 == 0 ? cols[1] : cols[0])); r += 0.5 }
            }
            pix.append((Num.round(cx + ox), Num.round(cy + oy), RGB(46, 72, 44)))
            // now and then a ripening fruit, like a pineapple turning orange
            if R() < 0.3 { pix.append((Num.round(cx + ox + 1), Num.round(cy + oy), RGB(222, 140, 44))) }
        }
        treeShadow(pix.map { P2($0.0, $0.1) }, 2.6)
        for (x, y, c) in pix { cset(x, y, c) }
    }
    func addPalm(_ x: Double, _ y: Double, _ big: Double = 1) {
        let n = 7 + pickI(4), L = range(9, 14) * big * TS, rot = R() * 6.28
        var fr: [Palm.Frond] = []
        for f in 0..<n {
            let a = rot + Double(f) / Double(n) * 6.28 + (R() - 0.5) * 0.4
            let len = L * (0.8 + R() * 0.35)
            let dead = R() < 0.1
            fr.append(Palm.Frond(a: a, L: len, dead: dead))
        }
        let ph = R() * 6.28, h = 1.4 + R() * 0.8
        palms.append(Palm(x: x, y: y, fr: fr, ph: ph, h: h))
    }
    var TS: Double { min(1.5, FQ) }
    func treeCols(_ key: String, _ fallback: [String]) -> [RGB] {
        let v = B["trees"][key]
        return v.truthy ? v.colours : fallback.map(Colour.hex)
    }
    func plantTree(_ type: String, _ x: Double, _ y: Double) {
        let i = Int(Colour.clamp(Num.round(y), 0, Double(H - 1))) * W + Int(Colour.clamp(Num.round(x), 0, Double(W - 1)))
        if T[i] == 0 || T[i] == 5 || occ[i] != 0 { _ = R(); _ = R(); return }
        let X = Num.round(x), Y = Num.round(y)
        switch type {
        case "palm": addPalm(X, Y)
        case "broad": broadTree(X, Y, Num.round(range(4, 8) * TS), treeCols("broad", ["#2f6a3a", "#3f8a48", "#64a858"]))
        case "conifer": conifer(X, Y, Num.round(range(4, 8) * TS), treeCols("conifer", ["#1f3a28", "#2b4d32", "#3d6440"]))
        case "upine": upine(X, Y, Num.round(range(6, 10) * TS))
        case "cypress": cypress(X, Y)
        case "bush": broadTree(X, Y, Num.round(range(2, 3.6) * TS), treeCols("bush", ["#56603a", "#6c7848", "#8e9660"]))
        case "cactus": cactus(X, Y)
        // kiawe: a low, flat, spreading, lacy crown of tiny olive leaves
        case "kiawe": lobedTree(X, Y, Num.round(range(4, 7) * TS), [RGB(62, 80, 50), RGB(88, 106, 66), RGB(132, 146, 100)], lobes: 3, lacy: 0.12, h: 2.2, flat: 0.75)
        case "hala": hala(X, Y)
        // banyan: a huge, dense, dark dome
        case "banyan": lobedTree(X, Y, Num.round(range(10, 15) * TS), [RGB(30, 66, 38), RGB(42, 86, 46), RGB(70, 116, 62)], lobes: 4, h: 3.2)
        // monkeypod: a wide, smooth, rounded umbrella
        case "monkeypod": lobedTree(X, Y, Num.round(range(8, 12) * TS), [RGB(56, 112, 54), RGB(78, 140, 66), RGB(118, 172, 88)], smooth: 1, h: 2.8)
        // kukui: the pale, silvery green that picks it out on any hillside
        case "kukui": lobedTree(X, Y, Num.round(range(4, 7) * TS), [RGB(100, 134, 86), RGB(134, 166, 110), RGB(174, 198, 144)], lobes: 2, h: 2.2)
        // wiliwili: sparse and pale, dotted with coral-orange flowers
        case "wiliwili": lobedTree(X, Y, Num.round(range(3, 5) * TS), [RGB(116, 132, 80), RGB(146, 160, 100), RGB(182, 190, 132)], lobes: 2, lacy: 0.35,
                                   flecks: [RGB(234, 108, 58), RGB(242, 140, 70)], fleckP: 0.16, h: 1.8)
        // tree heliotrope: silver-grey-green rosettes leaning over the sand
        case "heliotrope": lobedTree(X, Y, Num.round(range(3, 5) * TS), [RGB(108, 140, 116), RGB(140, 170, 146), RGB(186, 208, 190)], lobes: 3, h: 1.4)
        // false kamani (tropical almond): tiered green with a few leaves turning red
        case "kamani": lobedTree(X, Y, Num.round(range(4, 7) * TS), [RGB(46, 96, 50), RGB(64, 122, 60), RGB(98, 152, 78)], lobes: 2,
                                 flecks: [RGB(196, 74, 46), RGB(222, 142, 60)], fleckP: 0.07, h: 2)
        // bougainvillea: a magenta hedge
        case "bougainvillea": lobedTree(X, Y, Num.round(range(2, 3.4) * TS), [RGB(170, 36, 106), RGB(200, 58, 134), RGB(226, 112, 176)], lobes: 2,
                                        flecks: [RGB(70, 120, 60)], fleckP: 0.15, h: 0.9)
        default: break
        }
    }
    /// sort by y, keeping equal ones in the order they came (so planting never depends on the sort)
    func stableSortByY(_ items: inout [(String, Double, Double)]) {
        items = items.enumerated().sorted { $0.element.2 != $1.element.2 ? $0.element.2 < $1.element.2 : $0.offset < $1.offset }.map(\.element)
    }

    func buildTrees() {
        let TB = B["trees"], Wd = Double(W), Hd = Double(H)
        if let rv = river {
            let n = Int(Num.round(Hd / 4))
            for _ in 0..<n {
                let ve = Double(vegEnd[Int(Colour.clamp(Num.round(rv.mouthX), 0, Wd - 1))])
                let y = ve + R() * (Hd - ve)
                let side: Double = R() < 0.5 ? -1 : 1, x = riverCxAt(y) + side * (riverWAt(y) / 2 + range(1, 5) * FQ)
                let i = Int(Colour.clamp(Num.round(y), 0, Hd - 1)) * W + Int(Colour.clamp(Num.round(x), 0, Wd - 1))
                if T[i] == 3 || T[i] == 4 { broadTree(Num.round(x), Num.round(y), Num.round(range(3, 6) * TS), ["#1f4a2a", "#2c6034", "#467a44"].map(Colour.hex)) }
                else { _ = R(); _ = R() }
            }
        }
        if TB["edge"].truthy {
            let type = TB["edge"][0].str ?? "", dens = TB["edge"][1].num ?? 0
            for _ in 0..<cnt(dens) {
                let x = R() * Wd
                plantTree(type, x, Double(sandEnd[Int(Colour.clamp(Num.round(x), 0, Wd - 1))]) + (R() - 0.6) * 14)
            }
        }
        if TB["back"].truthy {
            let area = Wd * Hd / (320 * 180)
            var items: [(String, Double, Double)] = []
            for e in TB["back"].array {
                let type = e[0].str ?? "", dens = e[1].num ?? 0
                let n = Int(Num.round(dens * area * (0.7 + R() * 0.6)))
                for _ in 0..<max(0, n) {
                    let x = R() * Wd, top = Double(vegEnd[Int(Colour.clamp(Num.round(x), 0, Wd - 1))])
                    items.append((type, x, top + R() * (Hd - top + 6)))
                }
            }
            stableSortByY(&items)
            for it in items { plantTree(it.0, it.1, it.2) }
        }
        // real sites: mapped trees, then planting by ground type (lawn, other land, scrub, back of the beach)
        if let S = site {
            let st = S.data["trees"].nums
            let mapped = B["siteTrees"]["mapped"].str ?? "palm"
            var k = 0
            while k + 1 < st.count { let p = toPx(st[k], st[k + 1]); plantTree(mapped, p.x, p.y); k += 2 }
            let area = Wd * Hd / (320 * 180), SG = B["siteTrees"]
            let ok: [String: (Int) -> Bool] = [
                "lawn": { self.T[$0] == 4 && self.sub[$0] == 1 }, "land": { self.T[$0] == 4 && self.sub[$0] == 2 },
                "veg": { self.T[$0] == 3 }, "rock": { self.T[$0] == 2 && self.rd[$0] > 3 }, "park": { self.T[$0] == 4 && self.sub[$0] == 3 }]
            var items: [(String, Double, Double)] = []
            for key in SG.keys {
                guard let test = ok[key] else { continue }
                for e in SG[key].array {
                    let type = e[0].str ?? "", n = Int(Num.round((e[1].num ?? 0) * area))
                    for _ in 0..<max(0, n) {
                        for _ in 0..<12 {
                            let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), i = Int(y) * W + Int(x)
                            if test(i) && occ[i] == 0 { items.append((type, x, y)); break }
                        }
                    }
                }
            }
            stableSortByY(&items)
            for it in items { plantTree(it.0, it.1, it.2) }
        }
        // palm shadows: the trunk's is fixed; the crown's sways with it, so it's drawn each frame (palmShadow).
        // The crown still stands up there, catching the shadows of taller palms. It doesn't catch the fixed
        // shadows (a building's): they'd stop on the crown, where it's drawn unshaded, and leave a hole in the
        // ground behind it that the crown's own swaying shadow only half fills, a ring of sunlit sand.
        for pl in palms {
            let K = pl.h * 2.2
            cast(pl.x, pl.y, 0, K, 1)
            palmPixels(pl, 0) { x, y, _, _, _, _ in
                if inB(x, y) { let i = Int(y) * W + Int(x); if Float(K) > crownH[i] { crownH[i] = Float(K) } }
            }
        }
    }

    func palmPixels(_ pl: Palm, _ sway: Double, _ fn: (Double, Double, Double, Double, Bool, Double) -> Void) {
        for f in pl.fr {
            let a = f.a + sway, ca = cos(a), sa = sin(a)
            var r = 0.0
            while r <= f.L {
                let w = sin(Double.pi * min(1, r / f.L)) * f.L * 0.17 + 0.4, bend = (r / f.L) * (r / f.L) * 1.5
                var q = -w
                while q <= w { fn(Num.round(pl.x + ca * r - sa * q), Num.round(pl.y + sa * r * 0.92 + ca * q + bend), r / f.L, q, f.dead, r); q += 0.7 }
                r += 0.5
            }
        }
    }
}
