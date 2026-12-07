// The small life of each beach: the birds on the lawns and the sand, the crabs on the rocks, a mongoose
// darting across the grass, horses at pasture and deer at the edge of the kiawe, a heron by the stream.
//
// Each beach lists what lives there under "fauna" in coasts.json, how many of each (a density, as for props).
// Where each kind lives, how it moves and what it looks like is worked out here:
//
//   kolea      Pacific golden plover: alone on a lawn or the upper sand, runs, stops, pecks (August to April)
//   myna       common myna: hops about in pairs wherever people are
//   dove       zebra dove: little groups pecking over the grass
//   pigeon     rock dove: a flock on the lawns and walks
//   cardinal   red-crested cardinal: a pair on a lawn
//   egret      cattle egret: a few stalking a lawn or a golf course
//   francolin  black francolin: a covey at the edge of the dry scrub
//   heron      ʻaukuʻu (black-crowned night heron): stock-still at the edge of a stream, day and night
//   gallinule  ʻalae ʻula (Hawaiian gallinule): paddling on a stream or a pond
//   aama       ʻaʻama crabs: dark red-brown, scuttling over the wet rock at the water's edge (aamaRed: the bright red ones)
//   horse      horses grazing a pasture
//   deer       axis deer at the edge of the trees, out at dawn and dusk only
//   mongoose   now and then one dashes across the grass
//
// Everything that stays about one place claims its patch (the land's occupancy, the sand's or the rock's
// space grid) so nothing else is put there and nobody walks through it.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

struct Beast {
    var kind: String
    var x, y, ph: Double
    /// how far it wanders from (x, y)
    var r: Double
    var id: Double
    /// a dasher's run, from (x, y)
    var dx = 0.0, dy = 0.0
    var c = RGB(0, 0, 0)
    /// 0 land, 1 sand, 2 rock, 3 water
    var on = 0
    var small = false
}

/// how each kind moves: seconds between moves, the part of that it's moving, and the drawn box it can reach
private let BEAST_MOVES: [String: (period: Double, move: Double)] = [
    "kolea": (4.5, 0.32), "myna": (2.2, 0.3), "dove": (5, 0.4), "pigeon": (3, 0.45), "cardinal": (3.4, 0.25),
    "egret": (9, 0.6), "francolin": (5, 0.45), "heron": (34, 0.08), "gallinule": (8, 0.7), "aama": (3, 0.25),
    "horse": (26, 0.3), "deer": (14, 0.35)]

extension Scene {
    /// the months (1–12) a kind is here, if it's only here part of the year
    static func inSeason(_ kind: String, _ month: Int) -> Bool {
        if month == 0 { return true }
        switch kind {
        case "kolea": return month >= 8 || month <= 4            // they winter here from Alaska, August to April
        case "albatross": return month >= 11 || month <= 7       // the mōlī come back in November and fledge in July
        case "shearwater": return month >= 3 && month <= 11      // ʻuaʻu kani nest March to November
        case "sootytern": return month >= 2 && month <= 9
        default: return true
        }
    }

    func buildFauna(sand: SpaceGrid, perch: SpaceGrid, sea: SpaceGrid) {
        let F = B["fauna"], Wd = Double(W), Hd = Double(H)
        guard F.truthy else { return }
        // the ground each kind lives on, as a test of a pixel (the land: never paved, and never under a tree's crown)
        func land(_ i: Int) -> Bool { T[i] == 4 && sub[i] != 4 && canopy[i] == 0 }
        func nearStream(_ i: Int, _ r: Int) -> Bool {
            let x = i % W, y = i / W
            for dy in -r...r { for dx in -r...r {
                let X = x + dx, Y = y + dy
                if X >= 0 && Y >= 0 && X < W && Y < H && isRiv[Y * W + X] != 0 { return true }
            } }
            return false
        }
        func nearCanopy(_ i: Int, _ r: Int) -> Bool {
            let x = i % W, y = i / W
            var k = -r
            while k <= r {
                for (X, Y) in [(x + k, y - r), (x + k, y + r), (x - r, y + k), (x + r, y + k)] where X >= 0 && Y >= 0 && X < W && Y < H && canopy[Y * W + X] != 0 { return true }
                k += 2
            }
            return false
        }
        let habitat: [String: (Int) -> Bool] = [
            "kolea": { land($0) },
            "myna": { land($0) || (self.T[$0] == 3 && self.canopy[$0] == 0) },
            "dove": { land($0) }, "pigeon": { land($0) }, "cardinal": { land($0) && self.sub[$0] != 3 },
            "egret": { land($0) },
            "francolin": { (self.T[$0] == 3 || land($0) && self.sub[$0] == 2) && self.canopy[$0] == 0 },
            "horse": { land($0) },
            "deer": { (self.T[$0] == 3 || land($0) && self.sub[$0] == 2) && self.canopy[$0] == 0 && nearCanopy($0, 6) },
            "heron": { (self.T[$0] == 2 || self.T[$0] == 3 || self.T[$0] == 4) && self.canopy[$0] == 0 && self.occ[$0] == 0 && nearStream($0, 3) }]
        // how far each wanders, and how big a group comes together
        let spread: [String: (r: Double, group: (Int, Int))] = [
            "kolea": (5, (1, 1)), "myna": (4, (2, 2)), "dove": (4, (2, 3)), "pigeon": (5, (4, 7)), "cardinal": (4, (2, 2)),
            "egret": (4, (2, 4)), "francolin": (4, (2, 4)), "heron": (1, (1, 1)), "horse": (5, (2, 3)), "deer": (5, (2, 4))]
        let looks: [String: [RGB]] = [
            "horse": [RGB(140, 76, 40), RGB(108, 62, 38), RGB(196, 190, 180), RGB(84, 58, 40), RGB(150, 96, 56)]]

        // the rare ground some live on, listed once so they can be picked from directly: the wet rock at the
        // water's edge, and the banks of a stream
        func nearSea(_ i: Int, _ r: Int) -> Bool {
            let x = i % W, y = i / W
            for dy in -r...r { for dx in -r...r {
                let X = x + dx, Y = y + dy
                if X >= 0 && Y >= 0 && X < W && Y < H && T[Y * W + X] == 0 && isRiv[Y * W + X] == 0 { return true }
            } }
            return false
        }
        lazy var wetRock: [Int] = (0..<N).filter { T[$0] == 2 && over[$0] == 0 && nearSea($0, 2) }
        // (a heron on the bank stays off the sand: the beach walkers' way along the shore is theirs)
        lazy var bank: [Int] = (0..<N).filter { (T[$0] == 2 || T[$0] == 3 || T[$0] == 4) && canopy[$0] == 0 && occ[$0] == 0 && nearStream($0, 3) }
        for kind in F.keys {
            let dens = F[kind].num ?? 0
            switch kind {
            case "aama", "aamaRed":
                // on the wet rock at the water's edge
                for _ in 0..<cnt(dens) {
                    // (the rock's often only a narrow ledge: the patch is small, and only the rock and the water
                    // round it need be clear)
                    let box = Box(x0: -2.5, y0: -0.5, x1: 3.5, y1: 0.5)
                    let edge = wetRock
                    if edge.isEmpty { break }
                    var spot: P2? = nil
                    for _ in 0..<60 where spot == nil {
                        let i = edge[pickI(edge.count)], p = P2(Double(i % W), Double(i / W)), b = box.shifted(p.x, p.y)
                        var ok = true
                        var y = Int(b.y0.rounded(.down))
                        while y <= Int(b.y1.rounded(.up)) && ok {
                            var x = Int(b.x0.rounded(.down))
                            while x <= Int(b.x1.rounded(.up)) && ok {
                                if x < 0 || y < 0 || x >= W || y >= H || (T[y * W + x] != 2 && T[y * W + x] != 0) || perch.taken[y * W + x] != 0 { ok = false }
                                x += 1
                            }
                            y += 1
                        }
                        if ok { perch.mark(b); spot = p }
                    }
                    if let p = spot {
                        let red = kind == "aamaRed"
                        let c = red ? pick([RGB(204, 62, 38), RGB(186, 48, 32), RGB(220, 92, 48)]) : pick([RGB(128, 50, 38), RGB(110, 42, 40), RGB(146, 66, 42)])
                        beasts.append(Beast(kind: "aama", x: p.x, y: p.y, ph: R() * 6.28, r: 2, id: Double(beasts.count), c: c, on: 2))
                    }
                }
            case "gallinule":
                for _ in 0..<cnt(dens) {
                    let box = Box(x0: -5, y0: -3, x1: 5, y1: 3)
                    if let p = claim(sea, box, tries: 300, {
                        let x = (self.R() * Wd).rounded(.down), y = (self.R() * Hd).rounded(.down), i = Int(y) * self.W + Int(x)
                        return self.isRiv[i] != 0 && self.T[i] == 0 && self.over[i] == 0 && self.dist[i] > 2 ? P2(x, y) : nil
                    }) { beasts.append(Beast(kind: "gallinule", x: p.x, y: p.y, ph: R() * 6.28, r: 3, id: Double(beasts.count), on: 3)) }
                }
            case "mongoose":
                // a run across the grass or the scrub: every pixel of it on open ground (it's quick, and gone)
                for _ in 0..<cnt(dens) {
                    for _ in 0..<80 {
                        let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), a = (R() < 0.5 ? 0 : Double.pi) + range(-0.5, 0.5), L = range(30, 70)
                        let dx = cos(a) * L, dy = sin(a) * L * 0.6
                        var ok = true
                        var s = 0.0
                        while s <= 1 && ok {
                            let X = Num.round(x + dx * s), Y = Num.round(y + dy * s)
                            if !inB(X, Y) { ok = false; break }
                            let i = Int(Y) * W + Int(X)
                            if !(T[i] == 3 || T[i] == 4 && sub[i] != 4) || occ[i] != 0 { ok = false }
                            s += 1 / L
                        }
                        if !ok { continue }
                        beasts.append(Beast(kind: "mongoose", x: x, y: y, ph: R() * 200, r: range(70, 130), id: Double(beasts.count), dx: dx, dy: dy))
                        break
                    }
                }
            default:
                guard let test = habitat[kind], let sp = spread[kind] else { continue }
                for _ in 0..<cnt(dens) {
                    let n = sp.group.0 + pickI(sp.group.1 - sp.group.0 + 1)
                    let big = kind == "horse" || kind == "deer"
                    // each claims the patch it wanders over (and the size of it: a horse is longer than a plover)
                    let hw = sp.r + (big ? 4 : 2.5), hh = sp.r * 0.6 + (big ? 2.5 : 1.5)
                    // the kōlea and a few others will stand on the upper sand too
                    let onSand = (kind == "kolea" && R() < 0.35) || (kind == "myna" && R() < 0.25)
                    var home: P2? = nil
                    if onSand {
                        let box = Box(x0: -hw, y0: -hh, x1: hw, y1: hh)
                        home = claim(sand, box, tries: 40) {
                            let x = self.range(Wd * 0.05, Wd * 0.95), xi = Int(Colour.clamp(Num.round(x), 0, Wd - 1))
                            let top = Double(self.shore[xi]) + 10, bot = Double(self.sandEnd[xi]) - 3
                            return bot > top ? P2(Num.round(x), Num.round(self.range(top, bot))) : nil
                        }
                    }
                    var placed = 0
                    for g in 0..<n {
                        var spot: P2? = nil
                        if onSand {
                            if g == 0 { spot = home } else if let h = home {
                                spot = claim(sand, Box(x0: -hw, y0: -hh, x1: hw, y1: hh), tries: 12) { P2(Num.round(h.x + self.range(-10, 10)), Num.round(h.y + self.range(-4, 4))) }
                            }
                        } else {
                            let banks = kind == "heron" ? bank : []
                            if kind == "heron" && banks.isEmpty { break }
                            for _ in 0..<(g == 0 ? 160 : 24) {
                                var x: Double, y: Double
                                if g == 0 || home == nil { x = (R() * Wd).rounded(.down); y = (R() * Hd).rounded(.down) }
                                else { x = Num.round(home!.x + range(-hw * 2.5, hw * 2.5)); y = Num.round(home!.y + range(-hh * 2.5, hh * 2.5)) }
                                if !banks.isEmpty { let i = banks[pickI(banks.count)]; x = Double(i % W); y = Double(i / W) }
                                guard inB(x, y), test(Int(y) * W + Int(x)) else { continue }
                                let x0 = x - hw, y0 = y - hh, w = 2 * hw + 1, h = 2 * hh + 1
                                let types: [UInt8] = kind == "heron" ? [0, 2, 3, 4] : [3, 4]
                                if !freeRect(x0, y0, w, h, types, 0) { continue }
                                mark(x0, y0, w, h)
                                // (a heron's patch can take in the edge of the stream it's fishing: that water's its own)
                                if kind == "heron" { markWater(sea, Box(x0: x0, y0: y0, x1: x0 + w, y1: y0 + h)) }
                                spot = P2(x, y)
                                break
                            }
                        }
                        guard let p = spot else { continue }
                        if home == nil { home = p }
                        let c = looks[kind].map { pick($0) } ?? RGB(0, 0, 0)
                        // in a group of deer, the last is a fawn
                        let small = kind == "deer" && g == n - 1 && n > 1
                        beasts.append(Beast(kind: kind, x: p.x, y: p.y, ph: R() * 6.28, r: sp.r, id: Double(beasts.count), c: c, on: onSand ? 1 : 0, small: small))
                        placed += 1
                    }
                    _ = placed
                }
            }
        }
    }

    /// where a wanderer is at time t: it moves from one spot of its patch to the next, then stands a while
    func beastAt(_ b: Beast, _ t: Double) -> (p: P2, moving: Bool, dir: Double, f: Double) {
        let mv = BEAST_MOVES[b.kind] ?? (5, 0.4)
        let s = t / mv.period + b.ph * 7, k = s.rounded(.down), f = s - k
        func spot(_ k: Double) -> P2 {
            let a = Noise.hash2(k, b.id, 31) * 2 * .pi, r = Noise.hash2(k, b.id, 32).squareRoot() * b.r
            return P2(b.x + cos(a) * r, b.y + sin(a) * r * 0.6)
        }
        let a = spot(k), c = spot(k + 1)
        let m = min(1, f / mv.move), e = m * m * (3 - 2 * m)
        let dir: Double = c.x >= a.x ? 1 : -1
        return (P2(a.x + (c.x - a.x) * e, a.y + (c.y - a.y) * e), f < mv.move, dir, f)
    }

    /// Draw the beasts. plot draws on the land, the sand or the rock; plotW on the water; own says who's drawing
    /// (mode as in draw: 0 on land or rock, 1 on the water, 2 on the sand) and free that it's no one solid.
    func drawFauna(_ t: Double, _ live: LiveInputs, plot: (Double, Double, RGB, Double) -> Void, plotW: (Double, Double, RGB, Double) -> Void,
                   own: (String, Int) -> Void, free: () -> Void) {
        let night = live.lights > 0.8, h = live.hour
        for b in beasts {
            if !Scene.inSeason(b.kind, live.month) { continue }
            switch b.kind {
            case "mongoose":
                // a dash across every minute or two, by day
                if night { continue }
                let per = b.r, run = 4.5, f = Num.mod(t + b.ph, per)
                if f > run { continue }
                let s = f / run, back = Noise.hash2((((t + b.ph) / per).rounded(.down)), b.id, 33) < 0.5
                let u = back ? 1 - s : s, x = b.x + b.dx * u, y = b.y + b.dy * u, dir: Double = (b.dx >= 0) != back ? 1 : -1
                let bound: Double = Num.mod((t * 8).rounded(.down), 2) == 0 ? 0 : -0.4
                // (it's gone in a moment: not something anyone needs to step round)
                free()
                let fur = RGB(132, 114, 88), dark = RGB(104, 88, 68)
                for (dx, c, a) in [(-3.0, dark, 0.8), (-2, fur, 1), (-1, fur, 1), (0, fur, 1), (1, RGB(120, 102, 78), 1), (2, RGB(88, 74, 58), 0.7)] {
                    plot(x + dx * dir, y + (dx == -3 ? 0 : bound), c, a)
                }
            case "aama":
                // scuttling sideways over the wet rock, now and then ducking into a crack; out day and night
                if sin(t * 0.13 + b.ph) < -0.6 { continue }
                let w = beastAt(b, t), x = Num.round(w.p.x), y = Num.round(w.p.y)
                own("ʻaʻama crab", 0)
                plot(x, y, b.c, 1); plot(x + 1, y, Colour.mix(b.c, Colour.BLACK, 0.25), 1)
                if w.moving && Num.mod((t * 10).rounded(.down), 2) == 0 { plot(x - 1, y, Colour.mix(b.c, Colour.BLACK, 0.4), 0.6) }
            case "gallinule":
                if night { continue }
                let w = beastAt(b, t), x = Num.round(w.p.x), y = Num.round(w.p.y), d = w.dir
                own("gallinule", 1)
                plotW(x, y, RGB(32, 32, 38), 1); plotW(x - d, y, RGB(70, 70, 78), 1); plotW(x + d, y, RGB(214, 44, 36), 1)
                if w.moving { plotW(x - 2 * d, y, Colour.WHITE, 0.35) }
            default:
                drawWanderer(b, t, night: night, hour: h, plot: plot, own: own)
            }
        }
    }

    private func drawWanderer(_ b: Beast, _ t: Double, night: Bool, hour h: Double, plot: (Double, Double, RGB, Double) -> Void, own: (String, Int) -> Void) {
        // the night heron is out at dusk and after dark too; the deer only at dawn and dusk; the rest by day
        if b.kind == "deer" {
            if !((h > 5.5 && h < 8.6) || (h > 16.6 && h < 19.6)) { return }
        } else if night && b.kind != "heron" { return }
        let w = beastAt(b, t), x = Num.round(w.p.x), y = Num.round(w.p.y), d = w.dir
        // standing still, some peck or graze, their heads dropping now and then
        let peck = !w.moving && sin(t * 3 + b.ph * 5) > 0.55
        own(b.kind, b.on == 1 ? 2 : 0)
        var px: [(Double, Double, RGB, Double)] = []
        func p(_ dx: Double, _ dy: Double, _ c: RGB, _ a: Double = 1) { px.append((dx, dy, c, a)) }
        switch b.kind {
        case "kolea":
            // gold-spangled brown in winter plumage
            p(-1, 0, RGB(116, 96, 54)); p(0, 0, Num.mod(b.id, 2) == 0 ? RGB(182, 150, 74) : RGB(166, 136, 66)); p(1, peck ? 1 : 0, RGB(146, 124, 80))
        case "myna":
            p(-1, 0, RGB(70, 50, 38)); p(0, 0, RGB(110, 76, 52)); p(1, peck ? 1 : 0, RGB(30, 26, 26)); if !peck { p(2, 0, RGB(240, 200, 60), 0.55) }
        case "dove":
            p(-1, 0, RGB(120, 110, 98)); p(0, 0, Num.mod((t * 0.5 + b.id).rounded(.down), 3) == 0 ? RGB(132, 122, 110) : RGB(152, 140, 126)); p(1, peck ? 1 : 0, RGB(150, 158, 178))
        case "pigeon":
            p(-1, 0, RGB(96, 100, 112)); p(0, 0, Num.mod(b.id, 3) == 0 ? RGB(176, 172, 168) : RGB(140, 144, 156)); p(1, peck ? 1 : 0, RGB(78, 98, 100))
        case "cardinal":
            p(-1, 0, RGB(110, 110, 116)); p(0, 0, RGB(150, 150, 158)); p(1, peck ? 1 : 0, RGB(218, 38, 40))
        case "egret":
            p(-1, 0, RGB(232, 230, 222)); p(0, 0, RGB(250, 248, 242)); p(1, peck ? 1 : 0, RGB(252, 250, 244)); if !peck { p(2, 0, RGB(236, 180, 60), 0.6) }
        case "francolin":
            p(-1, 0, RGB(98, 76, 50)); p(0, 0, Num.mod(b.id, 2) == 0 ? RGB(128, 98, 64) : RGB(146, 116, 78)); p(1, peck ? 1 : 0, RGB(36, 30, 28))
        case "heron":
            // hunched, grey wings, black back and cap; it strikes at the water once in a long while
            let strike = !w.moving && sin(t * 0.21 + b.ph) > 0.93
            p(-1, 0, RGB(150, 156, 162)); p(0, 0, RGB(40, 46, 58)); p(0, 1, RGB(196, 200, 204)); p(strike ? 2 : 1, 0, RGB(34, 38, 48))
        case "horse":
            // grazing, head down, swishing its tail
            let mane = Colour.mix(b.c, Colour.BLACK, 0.45), swish: Double = sin(t * 1.7 + b.ph) > 0.3 ? 1 : 0
            for dx in -2...2 { for dy in 0...1 { p(Double(dx), Double(dy), dy == 0 && dx >= 1 ? Colour.mix(b.c, Colour.WHITE, 0.08) : b.c) } }
            p(1, 0, mane); p(-3, swish, mane)
            if w.moving || sin(t * 0.17 + b.ph) > 0.6 { p(3, 0, b.c); p(4, 0, Colour.mix(b.c, Colour.BLACK, 0.15)) } else { p(3, 1, b.c); p(4, 2, Colour.mix(b.c, Colour.BLACK, 0.15)) }
        case "deer":
            // rufous with white spots; every so often one lifts its head and looks round
            let coat = RGB(176, 108, 56), spot = RGB(234, 218, 186), alert = !w.moving && sin(t * 0.4 + b.ph) > 0.5
            if b.small {
                p(-1, 0, coat); p(0, 0, spot); p(1, 0, coat); p(2, alert ? -1 : 0, RGB(156, 96, 50))
            } else {
                for dx in -2...1 { for dy in 0...1 { p(Double(dx), Double(dy), (dx + dy + Int(b.id)) % 3 == 0 && dy == 0 ? spot : coat) } }
                p(-3, 0, RGB(236, 228, 210)); p(2, alert ? -1 : 0, RGB(154, 94, 48)); if alert { p(2, 0, RGB(154, 94, 48)) } else { p(3, 1, RGB(154, 94, 48)) }
            }
        default: break
        }
        for (dx, dy, c, a) in px { plot(x + dx * d, y + dy, c, a) }
    }

    // MARK: - in the air: bats at dusk, hang gliders off the cliffs

    func buildAir() {
        let A = B["animals"], Pr = B["props"], Wd = Double(W), Hd = Double(H)
        // ʻōpeʻapeʻa (Hawaiian hoary bats) hawking for moths over the trees at dusk
        for _ in 0..<cnt(A["bats"].num ?? 0) {
            for _ in 0..<40 {
                let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), i = Int(y) * W + Int(x)
                if T[i] == 3 || T[i] == 4 { bats.append(Glider(x: x, y: y, rx: range(8, 20), ry: range(5, 12), ph: R() * 50, c: RGB(56, 44, 38))); break }
            }
        }
        // hang gliders soaring the ridge lift along the cliffs
        for _ in 0..<cnt(Pr["hanggliders"].num ?? 0) {
            for _ in 0..<80 {
                let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), i = Int(y) * W + Int(x)
                if T[i] == 2 || (T[i] == 4 && sub[i] == 2) {
                    gliders.append(Glider(x: x, y: y, rx: range(30, 60), ry: range(10, 20), ph: R() * 90, c: pick(FABRIC)[0]))
                    break
                }
            }
        }
    }

    func drawAir(_ t: Double, _ live: LiveInputs, plot: (Double, Double, RGB, Double) -> Void) {
        let Wd = Double(W), Hd = Double(H)
        // bats: from just after sunset into the night, flitting fast and erratically
        if live.lights > 0.3 && live.lights < 0.99 {
            for bt in bats {
                let x = bt.x + sin(t * 1.3 + bt.ph) * bt.rx + sin(t * 3.7 + bt.ph * 2) * bt.rx * 0.3
                let y = bt.y + cos(t * 1.1 + bt.ph) * bt.ry + sin(t * 4.3 + bt.ph) * 2
                if x < 0 || y < 0 || x >= Wd || y >= Hd { continue }
                let up = Num.mod((t * 12 + bt.ph).rounded(.down), 2) == 0
                plot(Num.round(x), Num.round(y), bt.c, 1)
                plot(Num.round(x) - 1, Num.round(y) - (up ? 1 : 0), bt.c, 0.9); plot(Num.round(x) + 1, Num.round(y) - (up ? 1 : 0), bt.c, 0.9)
            }
        }
        // hang gliders: by day, slow loops in the lift
        if live.lights < 0.4 && live.hour > 9 && live.hour < 17.5 {
            for g in gliders {
                let a = t * 0.07 + g.ph, x = g.x + cos(a) * g.rx, y = g.y + sin(a * 2) * g.ry * 0.5
                let hx = -sin(a) * g.rx, hy = cos(a * 2) * g.ry, l = max(0.01, Num.hypot(hx, hy)), c = hx / l, s = hy / l
                if x < -8 || y < -8 || x >= Wd + 8 || y >= Hd + 8 { continue }
                let alt = 22.0, sa = Scene.airShade(alt), sv = liveSV, sxo = Num.round(sv.x * alt), syo = Num.round(sv.y * alt)
                var px: [(Double, Double, Bool)] = []
                for dy in -5...5 { for dx in -5...5 {
                    let u = Double(dx) * c + Double(dy) * s, v = -Double(dx) * s + Double(dy) * c
                    if u <= 2 && u >= -1.2 && abs(v) <= (2 - u) * 1.4 { px.append((Double(dx), Double(dy), abs(v) < 1)) }
                } }
                let X = Num.round(x), Y = Num.round(y)
                for (dx, dy, _) in px { plot(X + dx + sxo, Y + dy + syo, Colour.SHADOW, sa) }
                for (dx, dy, mid) in px { plot(X + dx, Y + dy, mid ? Colour.mix(g.c, Colour.WHITE, 0.35) : g.c, 1) }
                plot(X, Y, RGB(30, 30, 36), 1)
            }
        }
    }
}

/// something going round in the air over one place: a bat, a hang glider
struct Glider { var x, y, rx, ry, ph: Double; var c: RGB }
