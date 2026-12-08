// The scene builder, continued: everything that moves, the caustic grid and
// the wave noise, palm sprites, the cloud and fog fields, and the GPU's fixed data for the place.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

struct WhaleKind { var L, B: Double; var c, hi: RGB; var fin: Double; var finC: RGB; var fluke: Bool; var period: (Double, Double); var blow: String; var mottle = false, callus = false, orca = false }
/// A whale travels with its group (a mother and calf, an orca pod): ox, oy is its place in the group's formation,
/// and the group shares one course and one gentle rise and fall (bob).
struct Whale { var K: WhaleKind; var kind: String; var x0, vx, d, size, period, ph: Double; var breacher: Bool; var still: Double; var calf = false
    var ox = 0.0, oy = 0.0, bob = 0.0, course = -1 }
struct Pod { var x0, vx, d: Double; var n: Int; var ph: Double; var offs: [P2] = []; var course = -1 }
struct Critter { var kind: String; var x, y, r, w, ph: Double; var n = 0 }
struct Pinniped { var kind: String; var x, y: Double; var on: String; var ph, dir: Double }
struct Penguin { var x, y, ph, vx: Double; var swim: Bool }
struct Tortoise { var x, y, vx, ph: Double }
struct Crab { var x, off, ph: Double; var c: RGB }
struct Swimmer { var x, y, ph: Double; var hair, skin: RGB; var board: RGB?; var vis: Double }
struct Snorkeler { var x, y, ph, drift: Double; var suit, skin: RGB; var vis: Double }
struct Surfer {
    var x0, ph: Double; var board, suit, skin, hair: RGB; var ride: Bool; var speed, vis: Double
    /// waiting for a wave: how far out from the shore their spot in the line-up is (whole pixels; see Lineup)
    var lineup = 0.0
    /// riding: how many waves sooner than the first rider they go for theirs (see Scene.rider)
    var go = 0
}
/// the black wetsuit most surfers wear (in cold water: see drawSurfer)
let WETSUIT = RGB(24, 26, 32)
extension Surfer {
    /// about a third ride a longboard (fixed by where they start, so it stays theirs)
    var long: Bool { Noise.hash2(x0.rounded(.down), (ph * 10).rounded(.down), 11) < 0.3 }
}
struct Walker { var path: Bool; var x0, vx, y, off: Double; var shirt, skin, hair: RGB; var dog: RGB?; var vis: Double; var course = -1 }
struct Car { var lane: Int; var s0, v: Double; var c: RGB; var vis: Double }
struct Stroller { var way: Int; var s0, v: Double; var shirt, skin, hair: RGB; var vis: Double }
struct Kite { var x, y: Double; var c: [RGB]; var ph, len: Double }
struct Volley { var x, y: Double; var cols: [RGB] }
struct Bird { var kind: String; var x0, y0, vx, vy, ph: Double; var circle: Bool; var r: Double; var dusk = false }
struct PoolSwimmer { var lane: Int; var speed, ph: Double; var cap: RGB }
/// A tileable noise field the clouds or fog scroll across
struct NoiseTex { var a: [Float]; var TW: Double; var tw, th: Int; var pad: Double }

extension Scene {
    static let MOVING: [String: (Double, (Double, Double), (Double, Double))] = [
        "canoe": (1, (6, 10), (24, 40)), "catamaran": (0.85, (4, 7), (40, 70)), "sup": (1, (1.5, 3.5), (10, 30)), "kayak": (1, (2, 4), (8, 30)),
        "yacht": (0.3, (5, 8), (30, 70)), "sailboat": (0.5, (3, 6), (24, 70)), "rowboat": (0.4, (1.5, 2.5), (8, 26)), "jetski": (1, (16, 24), (16, 50)),
        "longtail": (0.8, (6, 10), (14, 50)), "seaplane": (0.4, (6, 9), (30, 60)), "dhoni": (0.7, (4, 7), (24, 60)), "trawler": (0.8, (3, 5), (40, 80)),
        "rib": (1, (8, 12), (10, 30)), "panga": (0.7, (6, 10), (14, 50)), "caique": (0.6, (3, 6), (14, 50)), "ship": (0.6, (2.5, 4), (50, 90)),
        "zodiac": (1, (7, 11), (10, 40)), "windsurf": (1, (9, 15), (6, 34)), "kitesurf": (1, (11, 17), (6, 30))]
    static let WHALE_KINDS: [String: WhaleKind] = [
        "humpback": WhaleKind(L: 22, B: 6.5, c: RGB(38, 49, 59), hi: RGB(70, 84, 96), fin: 9, finC: RGB(205, 214, 216), fluke: true, period: (15, 23), blow: "bush"),
        "gray": WhaleKind(L: 20, B: 6, c: RGB(112, 118, 122), hi: RGB(150, 156, 160), fin: 3, finC: RGB(112, 118, 122), fluke: true, period: (12, 18), blow: "heart", mottle: true),
        "right": WhaleKind(L: 22, B: 8, c: RGB(26, 28, 34), hi: RGB(52, 56, 64), fin: 4, finC: RGB(26, 28, 34), fluke: true, period: (16, 24), blow: "v", callus: true),
        "orca": WhaleKind(L: 14, B: 4.5, c: RGB(18, 20, 26), hi: RGB(40, 44, 52), fin: 3, finC: RGB(18, 20, 26), fluke: false, period: (6, 9), blow: "small", orca: true)]

    /// The space a whale's body, fins, flukes, blow and breach can reach, facing dir.
    func whaleBox(_ w: Whale, _ dir: Double) -> Box {
        let K = w.K, s = w.size, L = K.L * s, Bw = K.B * s
        let two = K.blow == "v" || K.blow == "heart", rr = (1 + (K.blow == "small" ? 2 : 4)) * s * (two ? 0.7 : 1)
        var fwd = max(L / 2 + 1, L * 0.3 + 5 + rr), back = L / 2 + s + 1
        var side = max(Bw / 2 + 2.5, Bw * 0.4 + K.fin * s * 0.75 + 1, 4 * s + 1, 3 + 1.9 * rr)
        if K.fluke { let splash = 2 + 7 * s * 0.9; side = max(side, 7 * s + 1, splash + 1); back = max(back, L * 0.2 + splash + 1); fwd = max(fwd, splash + 1 - L * 0.2) }
        if w.breacher { fwd = max(fwd, L * 0.6 + 18); side = max(side, 14.6) }
        return Box.facing(dir, fwd: fwd, back: back, side: side)
    }

    /// how wide the band of breaking waves is
    var surfZone: Double { (18 + (B["surf"].num ?? 0) * (WX["surf"].num ?? 1) * 16) * FS }

    /// the cliff diver's rock (it needs no randomness, so it's found before anything takes the water below it)
    func findDiver() {
        let Wd = Double(W)
        // "diver": [x, y] puts the diver's rock near that place in the view (fractions of its width and height):
        // the edge of the land there with deep water straight off it, whichever way it faces
        if site != nil, let fx = B["diver"][0].num, let fy = B["diver"][1].num {
            let hint = P2(fx * Wd, fy * Double(H))
            var best: (P2, P2, Double)? = nil
            let dirs = [P2(-1, 0), P2(1, 0), P2(0, -1), P2(0, 1)]
            func t(_ p: P2) -> UInt8? { let x = Int(p.x), y = Int(p.y); return x >= 0 && y >= 0 && x < W && y < H ? T[y * W + x] : nil }
            for y in max(2, Int(hint.y) - 60)...min(H - 3, Int(hint.y) + 60) { for x in max(2, Int(hint.x) - 60)...min(W - 3, Int(hint.x) + 60) {
                let p = P2(Double(x), Double(y)), here = T[y * W + x]
                guard here == 2 || here == 3 || here == 4 else { continue }
                let d = Num.hypot(p.x - hint.x, p.y - hint.y)
                if let b = best, b.2 <= d { continue }
                for dir in dirs where [1.0, 3, 6, 10, 13].allSatisfy({ t(p + dir * $0) == 0 }) && [1.0, 3].allSatisfy({ t(p - dir * $0).map { $0 >= 2 && $0 <= 4 } ?? false }) {
                    best = (p, dir, d); break
                }
            } }
            if let b = best { diver = b.0; diverDir = b.1 }
            return
        }
        if site != nil && B["diver"].truthy {
            var best: P2? = nil
            var y = 12
            while y < H && best == nil {
                var x = Int(Num.round(Wd * 0.08))
                while Double(x) < Wd * 0.92 {
                    if T[y * W + x] == 2 && T[(y - 10) * W + x] == 0 && T[(y - 5) * W + x] == 0 { best = P2(Double(x), Double(y)); break }
                    x += 1
                }
                y += 1
            }
            if let b = best { diver = P2(b.x, b.y + 1) }
        }
    }

    func buildMoving() {
        let Wd = Double(W), Hd = Double(H), A = B["animals"], Bo = B["boats"], Pe = B["people"], Pr = B["props"], ST = B["siteLife"]
        let rockNear: (Double, Double, Double)? = shapes.isEmpty ? nil : { let sh = shapes[pickI(shapes.count)]; return (sh.cx, sh.cy, sh.rx * 1.6 + 6) }()
        let GAP = Scene.GAP
        findDiver()

        // --- the water: rock, sand and structures are solid; boats already moored, the diver's splash and the
        // surf where surfers ride are taken before anything else finds its place
        let sea = SpaceGrid(W: W, H: H, taken: (0..<N).map { T[$0] != 0 || over[$0] != 0 ? 1 : 0 })
        for b in boats where b.anchored && !b.skip {
            if b.beached { _ = markBoat(sea, b.type, b.x, b.y, b.ang, gap: -1) }
            else if b.type == "seaplaneDock" {
                // tied up off the end of the boardwalk, clear of it and the villas, or not there at all
                let out: Double = cos(b.ang) >= 0 ? 1 : -1
                var ok = false
                for k in 0..<10 where !ok { if markBoat(sea, b.type, b.x + Double(k) * 2 * out, b.y, b.ang, gap: 1) { b.x += Double(k) * 2 * out; ok = true } }
                if !ok { b.skip = true }
            }
            // moored at the pier: touching it, never through it or another boat
            else if !markBoat(sea, b.type, b.x, b.y, b.ang, gap: 0) { b.skip = true }
        }
        if let dv = diver {
            if diverDir == P2(0, -1) { sea.mark(Box(x0: dv.x - 8, y0: dv.y - 17, x1: dv.x + 8, y1: dv.y - 3)) }
            else { let w = dv + diverDir * 10; sea.mark(Box(x0: w.x - 7, y0: w.y - 7, x1: w.x + 7, y1: w.y + 7)) }
        }
        let sz = surfZone
        rideOK = [Bool](repeating: false, count: W)
        if (Pe["surfers"].num ?? 0) > 0 {
            // the rows a surfer riding a wave centred at column x can reach
            func band(_ x: Int) -> (Int, Int) {
                var lo = Double.infinity, hi = -Double.infinity
                for k in max(0, x - 9)...min(W - 1, x + 9) { lo = min(lo, Double(shore[k])); hi = max(hi, Double(shore[k])) }
                return (Int((lo - (sz - 7) - 2.5).rounded(.down)), Int((hi - 0.45 * sz + 2.5).rounded(.up)))
            }
            for x in 0..<W { let (a, b) = band(x); rideOK[x] = sea.freeCells(x - 10, a - 1, x + 10, b + 1) }
            for x in 0..<W { let (a, b) = band(x); sea.markCells(x, a, x, b) }
        }
        // --- the sand: only open sand is walkable; palm trunks, flags and everything put down on it are in the way
        let sand = SpaceGrid(W: W, H: H, taken: (0..<N).map { T[$0] != 1 || occ[$0] != 0 ? 1 : 0 })
        for pl in palms { let x = Int(Num.round(pl.x)), y = Int(Num.round(pl.y)); sand.markCells(x, y, x + 1, y) }
        for f in flags { sand.mark(Box(x0: f.x + 1, y0: f.y - 1, x1: f.x + 3, y1: f.y)) }
        for b in boats where b.beached { _ = markBoat(sand, b.type, b.x, b.y, b.ang, gap: -1) }
        // --- bare rock, for seals hauled out
        let perch = SpaceGrid(W: W, H: H, taken: (0..<N).map { T[$0] != 2 && T[$0] != 0 ? 1 : 0 })

        // everything that crosses the whole scene on the water; each gets its course once the rest have their places
        var travellers: [(d: Double, box: Box, take: (Int) -> Void)] = []

        // boats
        for ty in Bo.keys {
            let n = cnt(Bo[ty].num ?? 0)
            for _ in 0..<n {
                guard let spec = Scene.MOVING[ty] else { continue }
                let moving = R() < spec.0
                let d = min(deepCap, range(spec.2.0, spec.2.1) * FS)
                let dir: Double = R() < 0.5 ? -1 : 1, x0 = R() * Wd
                let b = Boat(type: ty, x: 0, y: 0, ang: 0)
                b.d = d; b.ph = R() * 6.28; b.coloured = true
                b.c1 = pick(CLOTH); b.c2 = pick(CLOTH); b.c3 = pick(CLOTH)
                b.people = (0..<6).map { _ in pick(CLOTH) }
                b.skin = pick(SKIN)
                if moving {
                    b.moving = true; b.x0 = x0; b.vx = dir * range(spec.1.0, spec.1.1); b.ang = dir > 0 ? 0 : Double.pi
                    let r = BOATREACH[ty] ?? (6, 6, 3)
                    travellers.append((d, Box.facing(dir, fwd: r.fwd, back: r.back, side: r.side), { b.course = $0 }))
                } else {
                    let ang = range(-0.4, 0.4) + (R() < 0.5 ? 0 : Double.pi)
                    var spot: P2? = nil
                    for _ in 0..<300 where spot == nil {
                        if let p = waterCandidate(spec.2.0 * FS, min(deepCap, spec.2.1 * FS)), markBoat(sea, ty, p.x, p.y, ang, gap: 1) { spot = p }
                    }
                    guard let pt = spot else { continue }
                    b.x = pt.x; b.y = pt.y; b.anchored = true; b.ang = ang
                }
                boats.append(b)
            }
        }
        for b in boats where !b.coloured {
            b.coloured = true; b.c1 = pick(CLOTH); b.c2 = pick(CLOTH); b.c3 = pick(CLOTH)
            b.people = [pick(CLOTH), pick(CLOTH), pick(CLOTH)]; b.skin = pick(SKIN)
        }
        // whales, in groups that keep their formation: a mother and calf, an orca pod
        func addWhale(_ kind: String, _ n: Int, _ calfP: Double = 0.4) {
            let K = Scene.WHALE_KINDS[kind]!
            for _ in 0..<n {
                let d = min(deepCap, range(kind == "orca" ? 28 : 40, kind == "orca" ? 60 : 78) * FS)
                let x0 = R() * Wd * 2
                let vx = (R() < 0.5 ? -1.0 : 1.0) * range(2, 4.5) * (kind == "orca" ? 2 : 1)
                let size = range(0.9, 1.2), period = range(K.period.0, K.period.1), ph = R() * 20
                let breacher = kind == "humpback" && R() < 0.35
                let still = pick([0.1, 0.2, 0.45, 0.45])
                var w = Whale(K: K, kind: kind, x0: x0, vx: vx, d: d, size: size, period: period, ph: ph, breacher: breacher, still: still)
                w.bob = ph
                let dir: Double = vx > 0 ? 1 : -1
                var group = [w], boxes = [whaleBox(w, dir)]
                // a place in the formation clear of the others, keeping the group within 44 of its middle
                func join(_ o: Whale, _ at: () -> (Double, Double)) {
                    let ob = whaleBox(o, dir)
                    for _ in 0..<40 {
                        let (ox, oy) = at(), b = ob.shifted(ox, oy)
                        let all = boxes.reduce(b) { $0.union($1) }
                        if all.x1 - all.x0 > 88 || boxes.contains(where: { $0.grown(GAP).overlaps(b) }) { continue }
                        var m = o; m.ox = ox; m.oy = oy
                        group.append(m); boxes.append(b)
                        return
                    }
                }
                if kind == "orca" {
                    let pod = 2 + pickI(3)
                    for _ in 0..<pod {
                        var o = w
                        o.size = range(0.6, 1.1); o.ph = w.ph + range(0, 1.5); o.still = pick([0.1, 0.2, 0.25])
                        join(o) { (range(-30, 30), range(-12, 12)) }
                    }
                } else if R() < calfP {
                    var c = w
                    c.size = w.size * 0.55; c.ph = w.ph + 1.2; c.breacher = false; c.calf = true; c.still = 0.15
                    join(c) { (-dir * range(12, 30), range(4, 12)) }
                }
                // centre the formation on its box
                let gb = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }, cx = (gb.x0 + gb.x1) / 2, cy = (gb.y0 + gb.y1) / 2
                let first = whales.count
                for var m in group { m.ox -= cx; m.oy -= cy; whales.append(m) }
                let box = Box(x0: gb.x0 - cx, y0: gb.y0 - cy - 2, x1: gb.x1 - cx, y1: gb.y1 - cy + 2)   // the group rises and falls 2
                travellers.append((d, box, { k in for i in first..<(first + group.count) { self.whales[i].course = k } }))
            }
        }
        if opts.whales {
            if A["whale"].truthy { let kind = A["whale"][0].str ?? "humpback", lo = A["whale"][1].num ?? 0, hi = A["whale"][2].num ?? 0; addWhale(kind, Int(lo + (R() * (hi - lo + 1)).rounded(.down))) }
            if A["grayWhale"].truthy && R() < A["grayWhale"].or(0) { addWhale("gray", 1 + pickI(2), 0.7) }
        } else { _ = R(); _ = R() }
        if R() < A["dolphins"].or(0) {
            let x0 = R() * Wd, vx = (R() < 0.5 ? -1.0 : 1.0) * range(9, 14), d = min(deepCap, range(30, 50) * FS), n = 3 + pickI(4), ph = R() * 5
            let dir: Double = vx > 0 ? 1 : -1, mb = Box.facing(dir, fwd: 3, back: 5, side: 1.5)
            var offs: [P2] = [], boxes: [Box] = []
            for _ in 0..<n {
                for _ in 0..<30 {
                    let ox = (R() - 0.5) * 22, oy = (R() - 0.5) * 10, b = mb.shifted(ox, oy)
                    if !boxes.contains(where: { $0.grown(GAP).overlaps(b) }) { offs.append(P2(ox, oy)); boxes.append(b); break }
                }
            }
            let gb = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }, cx = (gb.x0 + gb.x1) / 2, cy = (gb.y0 + gb.y1) / 2
            dolphinPod = Pod(x0: x0, vx: vx, d: d, n: offs.count, ph: ph, offs: offs.map { P2($0.x - cx, $0.y - cy) })
            travellers.append((d, gb.shifted(-cx, -cy), { self.dolphinPod?.course = $0 }))
        }
        func addCritter(_ kind: String, _ n: Int, _ dmin: Double, _ dmax: Double, _ near: (Double, Double, Double)? = nil) {
            for _ in 0..<max(0, n) {
                let r = range(3, 9), rr: Double = kind == "manta" ? 9 : kind == "shark" ? 7 : 5
                let box = Box(x0: -r - rr - 0.5, y0: -0.6 * r - rr - 0.5, x1: r + rr + 0.5, y1: 0.6 * r + rr + 0.5)
                let pt = (near != nil ? claimWater(sea, box, dmin, dmax, near) : nil) ?? claimWater(sea, box, dmin, dmax)
                if let pt { let w = (R() < 0.5 ? -1.0 : 1.0) * range(0.12, 0.3), ph = R() * 6.28; critters.append(Critter(kind: kind, x: pt.x, y: pt.y, r: r, w: w, ph: ph)) }
            }
        }
        addCritter("turtle", between(A["turtles"]), 5, 26 * FS, rockNear)
        addCritter("manta", between(A["mantas"]), 12 * FS, 60 * FS)
        addCritter("shark", between(A["sharks"]), 4, 22 * FS)
        addCritter("ray", between(A["rays"]), 3, 14 * FQ)
        let nc = between(A["crocs"])
        var k = 0
        while k < nc && river != nil {
            let r = range(2, 5), box = Box(x0: -r - 7.5, y0: -0.6 * r - 7.5, x1: r + 7.5, y1: 0.6 * r + 7.5)
            if let pt = claim(sea, box, tries: 400, {
                let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), i = Int(y) * W + Int(x)
                return isRiv[i] != 0 && dist[i] > 2 ? P2(x, y) : nil
            }) { let w = (R() < 0.5 ? -1.0 : 1.0) * range(0.05, 0.12), ph = R() * 6.28; critters.append(Critter(kind: "croc", x: pt.x, y: pt.y, r: r, w: w, ph: ph)) }
            k += 1
        }
        for (key, kind) in [("fish", "school"), ("reef", "reef")] {
            for _ in 0..<cnt(A[key].num ?? 0) {
                let r = range(4, 10)
                if let pt = claimWater(sea, Box(x0: -r - 1, y0: -0.6 * r - 1, x1: r + 1, y1: 0.6 * r + 1), kind == "reef" ? 3 : 6, 40, rockNear) {
                    let w = range(0.3, 0.6) * (R() < 0.5 ? -1 : 1), ph = R() * 6.28, n = 10 + pickI(12)
                    critters.append(Critter(kind: kind, x: pt.x, y: pt.y, r: r, w: w, ph: ph, n: n))
                }
            }
        }
        // seals and sea lions hauled out on the sand or the rocks, or out in the water
        let sealBox = Box(x0: -5, y0: -2, x1: 5, y1: 2)
        for (key, kind) in [("seals", "seal"), ("sealions", "sealion")] {
            for _ in 0..<max(0, between(A[key])) {
                let swim = R() < 0.3
                var spot: (Double, Double, String)? = nil
                if !swim && B["sealBeach"].truthy && R() < 0.85 {
                    if let p = claim(sand, sealBox, tries: 20, {
                        let x = range(Wd * 0.05, Wd * 0.95)
                        return P2(Num.round(x), Num.round(shoreAt(x) + range(2, Hd * (B["sandFrac"].num ?? 0) * 0.5)))
                    }) { spot = (p.x, p.y, "sand") }
                }
                var j = 0
                while !swim && j < 200 && spot == nil {
                    let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), i = Int(y) * W + Int(x)
                    // on the rock, hanging out over the water only where that's clear
                    if T[i] == 2 && rd[i] > 1.5 && rd[i] < 6 {
                        let b = sealBox.shifted(x, y)
                        if perch.free(b.grown(GAP)) && waterClear(sea, b.grown(GAP)) { perch.mark(b); markWater(sea, b); spot = (x, y, "rock") }
                    }
                    j += 1
                }
                if spot == nil, let pt = claimWater(sea, Box(x0: -6, y0: -3, x1: 6, y1: 4), 4, 30) { spot = (pt.x, pt.y, "water") }
                if let s = spot { let ph = R() * 6.28, dir: Double = R() < 0.5 ? -1 : 1; pinnipeds.append(Pinniped(kind: kind, x: s.0, y: s.1, on: s.2, ph: ph, dir: dir)) }
            }
        }
        // penguins on the sand, some swimming
        for _ in 0..<cnt(Pr["penguins"].num ?? 0) {
            let g = R()
            var spot: P2?
            if g < 0.75 { spot = claim(sand, Box(x0: -2.5, y0: 0, x1: 3.5, y1: 2), tries: 30) { let x = range(Wd * 0.1, Wd * 0.9); return P2(x, shoreAt(x) + range(-1, Hd * 0.12)) } }
            else { spot = claimWater(sea, Box(x0: -13, y0: -3, x1: 12, y1: 3), 3, 25) }
            guard let p = spot else { continue }
            let ph = R() * 6.28, vx = (R() - 0.5) * 1.2
            penguins.append(Penguin(x: p.x, y: p.y, ph: ph, vx: vx, swim: g >= 0.75))
        }
        for _ in 0..<cnt(Pr["tortoises"].num ?? 0) {
            guard let p = claim(sand, Box(x0: -9.5, y0: -2.5, x1: 10.5, y1: 2.5), tries: 30, {
                let x = range(Wd * 0.1, Wd * 0.9); return P2(x, Double(sandEnd[Int(Colour.clamp(Num.round(x), 0, Wd - 1))]) - range(3, 12))
            }) else { continue }
            let vx = (R() - 0.5) * 0.4, ph = R() * 6
            tortoises.append(Tortoise(x: p.x, y: p.y, vx: vx, ph: ph))
        }
        for _ in 0..<cnt(A["ghostCrabs"].or(3)) {
            for _ in 0..<30 {
                let x = range(5, Wd - 5), off = range(4, 10)
                var lo = Double.infinity, hi = -Double.infinity
                for j in -4...5 { let s = shoreAt(x + Double(j)); lo = min(lo, s); hi = max(hi, s) }
                let b = Box(x0: x - 3.5, y0: lo + off - 0.5, x1: x + 4.5, y1: hi + off + 0.5)
                if !sand.free(b.grown(GAP)) { continue }
                sand.mark(b)
                let ph = R() * 6.28, c = Colour.mix(colSandLight, RGB(200, 190, 170), R() < 0.5 ? 0.35 : 0.6)
                crabs.append(Crab(x: x, off: off, ph: ph, c: c))
                break
            }
        }
        buildFauna(sand: sand, perch: perch, sea: sea)
        buildAir()
        // people in the water, each in a spot of their own
        for _ in 0..<cnt(Pe["swimmers"].num ?? 0) {
            if let pt = claimWater(sea, Box(x0: -6, y0: -3, x1: 6, y1: 5), 2, 16 * FQ) {
                let ph = R() * 6.28, hair = pick(HAIR), skin = pick(SKIN), board: RGB? = R() < 0.3 ? pick(CLOTH) : nil, vis = R()
                swimmers.append(Swimmer(x: pt.x, y: pt.y, ph: ph, hair: hair, skin: skin, board: board, vis: vis))
            }
        }
        let snorkBox = Box(x0: -9.5, y0: -3.5, x1: 9.5, y1: 7.5)
        for _ in 0..<cnt(Pe["snorkelers"].num ?? 0) {
            if let pt = (rockNear != nil ? claimWater(sea, snorkBox, 4, 22, rockNear) : claimWater(sea, snorkBox, 4, 22)) ?? claimWater(sea, snorkBox, 6, 20) {
                let ph = R() * 6.28, drift = (R() - 0.5) * 0.8, suit = pick(CLOTH), skin = pick(SKIN), vis = R()
                snorkelers.append(Snorkeler(x: pt.x, y: pt.y, ph: ph, drift: drift, suit: suit, skin: skin, vis: vis))
            }
        }
        // surfers: riders share the break (see below); the rest wait for a wave just beyond it, each in a spot of their own
        var riders: [Int] = []
        for _ in 0..<cnt(Pe["surfers"].num ?? 0) {
            let x0 = R() * Wd, ph = R() * 30, board = pick(CLOTH), suit = R() < 0.7 ? WETSUIT : pick(CLOTH)
            let skin = pick(SKIN), hair = pick(HAIR), ride = R() < 0.55, speed = range(6, 11) * (R() < 0.5 ? -1 : 1), vis = R()
            if ride { riders.append(surfers.count); surfers.append(Surfer(x0: x0, ph: ph, board: board, suit: suit, skin: skin, hair: hair, ride: true, speed: speed, vis: vis)); continue }
            // a spot just beyond the break where all the water they drift, turn and paddle about in is clear (of the
            // surf the riders use, above all): further out if need be, where the shore runs slantwise to the waves
            var placed: Surfer? = nil
            sea.prepare()
            for k in 0..<40 where placed == nil {
                let x = (k == 0 ? x0 : R() * Wd).rounded(.down)
                var sf = Surfer(x0: x, ph: ph, board: board, suit: suit, skin: skin, hair: hair, ride: false, speed: speed, vis: vis)
                for out in [8.0, 11, 14, 18, 23] where placed == nil {
                    sf.lineup = (sz + out).rounded(.up)
                    if lineupFits(sea, sf) { lineupMark(sea, sf); placed = sf }
                }
            }
            if let sf = placed { surfers.append(sf) }
        }
        // the waves peel one way, so everyone riding goes that way at one speed, spaced out along the break. Each
        // goes for waves of their own: counting along the way they go, each one is a wave further on than the one
        // behind them (see Scene.rider), so the gap ahead of them only opens up as they go, and back. Where the
        // count starts over the gap closes instead, by as far as a go takes them, so it's left that much more.
        if let r0 = riders.first {
            let span = Wd + 90, sp = surfers[r0].speed, rt = rideTiming, extra = abs(sp) * rt.perGo
            func need(_ n: Int) -> Double {
                (0..<n).reduce(0.0) { s, k in s + 24 + ((k + 1) % n % rt.K < k % rt.K ? extra : 0) }
            }
            var n = riders.count
            while n > 0 && need(n) > span { n -= 1 }
            // the room left over, shared out unevenly between the gaps
            let wts = (0..<n).map { _ in 0.5 + R() }, wsum = wts.reduce(0, +), spare = span - need(n)
            var at = R() * span
            for (k, i) in riders.enumerated() {
                if k >= n { surfers[i].vis = 2; continue }
                surfers[i].speed = sp; surfers[i].ph = 0; surfers[i].go = k % rt.K
                surfers[i].x0 = sp < 0 ? -at : at
                at += 24 + ((k + 1) % n % rt.K < k % rt.K ? extra : 0) + spare * wts[k] / wsum
            }
            surfers.removeAll { $0.vis > 1 }
        }
        for _ in 0..<cnt(Pe["walkers"].num ?? 0) {
            let onPath = B["path"].truthy && R() < 0.5
            let x0 = R() * Wd, vx = (R() < 0.5 ? -1.0 : 1.0) * range(2.5, 6)
            let y = onPath ? pathY + 1 + Double(pickI(3)) : 0
            let off = range(3, 7), shirt = pick(CLOTH), skin = pick(SKIN), hair = pick(HAIR)
            let dog: RGB? = R() < Pe["dogs"].or(0) ? pick([RGB(150, 100, 60), RGB(230, 220, 200), RGB(40, 36, 32), RGB(200, 150, 80)]) : nil
            let vis = R()
            walkers.append(Walker(path: onPath, x0: x0, vx: vx, y: y, off: off, shirt: shirt, skin: skin, hair: hair, dog: dog, vis: vis))
        }
        // on the path, everyone going the same way keeps one pace, spread out, each way on its own side
        for dir in [-1.0, 1.0] {
            let idx = walkers.indices.filter { walkers[$0].path && (walkers[$0].vx > 0) == (dir > 0) }
            guard let f = idx.first else { continue }
            let v = walkers[f].vx, span = Wd + 90, n = min(idx.count, Int(span / 12)), slot = span / Double(n)
            for (k, i) in idx.enumerated() {
                walkers[i].vx = v; walkers[i].y = pathY + (dir > 0 ? 3 : 0)
                walkers[i].x0 = k < n ? Double(k) * slot + R() * (slot - 12) : .nan
            }
        }
        walkers.removeAll { $0.x0.isNaN }
        // traffic on the real roads; every car on a lane keeps the same speed so none overtake through each other
        for (li, ln) in lanes.enumerated() {
            func outside(_ q: P2) -> Bool { q.x < 2 || q.y < 2 || q.x > Wd - 3 || q.y > Hd - 3 }
            if ln.kind == "service" || ln.L < 30 || !outside(ln.pts[0]) || !outside(ln.pts[ln.pts.count - 1]) { continue }
            let v = (ln.kind == "minor" ? range(4.5, 7) : range(8, 12)) / mpp * 0.8
            let n = Int(Num.round(ln.L / (ln.kind == "minor" ? 150 : 50) * ln.share * (ST["traffic"].num ?? 1) * (0.7 + R() * 0.6)))
            for k in 0..<max(0, n) {
                let s0 = (Double(k) + R() * 0.6) / Double(max(1, n)) * ln.L, c = CARC[pickI(CARC.count)], vis = R()
                cars.append(Car(lane: li, s0: s0, v: v, c: c, vis: vis))
            }
        }
        // people strolling the footpaths, out and back at one pace per path, never in step with each other
        for (wi, wy) in walkways.enumerated() {
            let n = Int(Num.round(wy.L / 80 * (ST["strollers"].num ?? 1) * (0.5 + R())))
            let v = range(2.5, 5), L2 = 2 * wy.L
            var at: [Double] = []
            for _ in 0..<max(0, n) {
                let s0 = R() * L2, shirt = pick(CLOTH), skin = pick(SKIN), hair = pick(HAIR), vis = R()
                if !at.allSatisfy({ let dd = Num.modP(s0 - $0, L2); return dd >= 8 && dd <= L2 - 8 }) { continue }
                at.append(s0)
                strollers.append(Stroller(way: wi, s0: s0, v: v, shirt: shirt, skin: skin, hair: hair, vis: vis))
            }
        }
        for _ in 0..<cnt(Pr["kites"].num ?? 0) {
            let c = pick(FABRIC), ph = R() * 6, len = range(18, 30)
            guard let p = claim(sand, Box(x0: -1, y0: -1, x1: 1, y1: 2), tries: 30, { let x = range(Wd * 0.1, Wd * 0.9); return P2(Num.round(x), Num.round(shoreAt(x) + range(10, 22))) }) else { continue }
            kites.append(Kite(x: p.x, y: p.y, c: c, ph: ph, len: len))
        }
        if R() < Pr["volleyball"].or(0) {
            if let s = placeOnSand(26, 12, 12, 3) {
                let a = pick(CLOTH), b = pick(CLOTH); volley = Volley(x: s.x, y: s.y, cols: [a, b])
                sand.mark(Box(x0: s.x, y0: s.y - 2, x1: s.x + 26, y1: s.y + 12))
            }
        }
        // each list: [kind, density, options]; options "sea" keeps them over the water, "swirl" sends them all
        // wheeling round one spot, "flock" n flies them n together, "dusk" has them out at dusk and dawn only
        for bs in [A["birds"], A["birds2"], A["birds3"], A["birds4"]] where bs.truthy {
            let kind = bs[0].str ?? "gull", dens = bs[1].num ?? 0, o = bs[2]
            let overSea = o["sea"].truthy, dusk = o["dusk"].truthy, flock = max(1, Int(o["flock"].or(1)))
            func seaY(_ x: Double) -> Double { range(Hd * 0.03, max(Hd * 0.05, shoreAt(x) - 14 * FS)) }
            var swirl: P2? = nil
            if o["swirl"].truthy { let cx = range(Wd * 0.15, Wd * 0.85); swirl = P2(cx, seaY(cx)) }
            for _ in 0..<cnt(dens) {
                let x0 = R() * Wd, y0 = overSea ? seaY(x0) : range(Hd * 0.05, Hd * 0.7), vx = (R() < 0.5 ? -1.0 : 1.0) * range(8, 16), vy = range(-2, 2)
                let ph = R() * 6.28, circle = R() < 0.4, r = range(10, 24)
                for k in 0..<flock {
                    if let sw = swirl {
                        birds.append(Bird(kind: kind, x0: sw.x + range(-6, 6), y0: sw.y + range(-4, 4), vx: vx, vy: vy, ph: R() * 6.28, circle: true, r: range(8, 46), dusk: dusk))
                    } else {
                        let ox = k == 0 ? 0 : range(-14, 14), oy = k == 0 ? 0 : range(-7, 7)
                        birds.append(Bird(kind: kind, x0: x0 + ox, y0: y0 + oy, vx: vx, vy: vy, ph: ph + Double(k) * 0.7, circle: flock > 1 ? false : circle, r: r, dusk: dusk))
                    }
                }
            }
        }
        if oceanPool != nil { for k in 0..<3 { let s = range(3, 6), ph = R() * 20, cap = pick(CLOTH); poolSwimmers.append(PoolSwimmer(lane: k, speed: s, ph: ph, cap: cap)) } }

        // --- courses: shallowest first, each keeping clear of everything placed and every course before it
        for t in travellers.sorted(by: { $0.d < $1.d }) {
            let d = t.d
            courses.append(route(sea, { self.shoreAt($0) - d }, t.box, away: -1, maxShift: .infinity))
            t.take(courses.count - 1)
        }
        // the footpaths strollers walk (either side) are no place for beach walkers
        for wi in Set(strollers.map { $0.way }) {
            let r = Traffic.KEEP_RIGHT + 2
            for p in smoothed(walkways[wi]).pts { sand.mark(Box(x0: p.x - r, y0: p.y - r, x1: p.x + r, y1: p.y + r)) }
        }
        // beach walkers keep to the wet sand where they can, stepping up the beach around what's in the way
        for i in walkers.indices.filter({ !walkers[$0].path }).sorted(by: { walkers[$0].off < walkers[$1].off }) {
            let wk = walkers[i], right = wk.vx > 0
            let box = wk.dog == nil ? Box(x0: -1.5, y0: 0, x1: 1.5, y1: 2) : right ? Box(x0: -7.5, y0: 0, x1: 1.5, y1: 2) : Box(x0: -1.5, y0: 0, x1: 7.5, y1: 2)
            courses.append(route(sand, { self.shoreAt($0) + wk.off }, box, away: 1, maxShift: 24 * FQ))
            walkers[i].course = courses.count - 1
        }
        if let dv = diver, site != nil, diverDir != P2(0, -1) {
            // (a diver put somewhere in particular: the torches back from the edge along the top of their rock,
            // chosen without drawing on the beach's random numbers)
            let back = diverDir * -1, side = P2(-diverDir.y, diverDir.x)
            var k = 0.0
            while k < 300 && rockTorches.count < 5 {
                let u = Noise.hash2(k, 1, sd + 71), v = Noise.hash2(k, 2, sd + 71)
                let p = P2(Num.round(dv.x + back.x * (3 + u * 22) + side.x * (v - 0.5) * 30), Num.round(dv.y + back.y * (3 + u * 22) + side.y * (v - 0.5) * 30))
                k += 1
                guard inB(p.x, p.y) else { continue }
                let i = Int(p.y) * W + Int(p.x), t = T[i]
                if (t == 2 || t == 3 || t == 4) && occ[i] == 0 && over[i] == 0 && !rockTorches.contains(where: { Num.hypot($0.x - p.x, $0.y - p.y) < 6 }) { rockTorches.append(p) }
            }
        } else if let dv = diver, site != nil {
            var k = 0
            while k < 200 && rockTorches.count < 3 {
                let x = Num.round(dv.x + range(-14, 14)), y = Num.round(dv.y + range(2, 16))
                if inB(x, y) { let t = T[Int(y) * W + Int(x)]; if (t == 2 || t == 4) && occ[Int(y) * W + Int(x)] == 0 { rockTorches.append(P2(x, y)) } }
                k += 1
            }
        }
        if diver != nil && !shapes.isEmpty && diverDir == P2(0, -1) {
            var k = 0
            while k < 60 && rockTorches.count < 4 {
                let sh = shapes[0]
                let x = (sh.cx + (R() - 0.5) * sh.rx).rounded(.down), y = (sh.cy + (R() - 0.5) * sh.ry).rounded(.down)
                if inB(x, y) && T[Int(y) * W + Int(x)] == 2 && rd[Int(y) * W + Int(x)] > 3 { rockTorches.append(P2(x, y)) }
                k += 1
            }
        }
        // caustics: a jittered grid of cell centres that drift in small circles
        cg = 9; cgw = Int((Wd / cg).rounded(.up)) + 2; cgh = Int((Hd / cg).rounded(.up)) + 2
        cox = [Float](repeating: 0, count: cgw * cgh); coy = cox; cph = cox
        for i in 0..<(cgw * cgh) { cox[i] = Float(R() * cg); coy[i] = Float(R() * cg); cph[i] = Float(R() * 6.28) }
        // the line the swell runs in to: the shore smoothed over nine columns each side, so the waves follow the
        // coast's broad shape rather than every notch of the sand (which made each crest a copy of the beach's
        // stair steps). It stays within the shore's own highs and lows over that span, which the surfers' band
        // (above) is reserved for.
        swellShore = (0..<W).map { x in
            var s = 0.0, wsum = 0.0
            for k in max(0, x - 9)...min(W - 1, x + 9) { let w = Double(10 - abs(k - x)); s += Double(shore[k]) * w; wsum += w }
            return Float(s / wsum)
        }
    }

    // MARK: - palm sprites

    func palmSprite(_ pl: Palm, _ st: Int) -> ([Int], [UInt32]) {
        if let c = pl.cache[st] { return c }
        var ids: [Int] = [], cols: [UInt32] = []
        palmPixels(pl, Double(st - 3) / 3 * 0.045) { x, y, r, q, dead, rr in
            if x < 0 || y < 0 || x >= Double(W) || y >= Double(H) { return }
            let c: RGB
            if dead { c = r > 0.7 ? RGB(168, 132, 72) : RGB(140, 108, 60) }
            else if abs(q) < 0.55 { c = RGB(170, 190, 90) }
            else if r > 0.86 { c = RGB(148, 176, 70) }
            else { c = Num.mod((rr * 1.6).rounded(.down) + (q > 0 ? 0 : 1), 2) != 0 ? RGB(46, 112, 52) : RGB(62, 140, 62) }
            ids.append(Int(y) * W + Int(x)); cols.append(Colour.pack(c))
        }
        pl.cache[st] = (ids, cols)
        return (ids, cols)
    }

    /// The shadow of a palm's crown in pose st for the sun's shadow vector sv: the pixels it falls on and how
    /// deep, worked out as shadowMask does (on the first thing in the way, as deep however far it falls,
    /// softer at its edge), and kept until the sun moves.
    func palmShadow(_ pl: Palm, _ st: Int, _ sv: RGB) -> [(Int32, Float)] {
        let key = "\(Int(Num.round(sv.x * 16))),\(Int(Num.round(sv.y * 16)))"
        if pl.shadeFor != key { pl.shadeFor = key; pl.shades.removeAll(keepingCapacity: true) }
        if let s = pl.shades[st] { return s }
        let k = Float(pl.h * 2.2 * 0.96), sx = Float(sv.x), sy = Float(sv.y), len = (sx * sx + sy * sy).squareRoot()
        var deep: [Int32: Float] = [:]
        let steps = max(1, Int((len * k).rounded(.up))), dx = sx * k / Float(steps), dy = sy * k / Float(steps)
        let own = Set(palmSprite(pl, st).0)
        for id in own {
            let cx = Float(id % W), cy = Float(id / W)
            var t = 1
            while t <= steps {
                let X = (cx + dx * Float(t)).rounded(), Y = (cy + dy * Float(t)).rounded()
                if X < 0 || Y < 0 || X >= Float(W) || Y >= Float(H) { break }
                let i = Int(Y) * W + Int(X), z = k * (1 - Float(t) / Float(steps))
                let fl = max(floatH[i], crownH[i])
                if !own.contains(i) && fl > 0 && fl >= z && fl < k - 0.3 { deep[Int32(i)] = 1; break }
                if !own.contains(i) && topH[i] >= z { if topH[i] < k - 0.02 && fl <= topH[i] { deep[Int32(i)] = 1 }; break }
                t += 1
            }
        }
        // three-quarters strength, half that along the edge (as the fixed shadows are)
        let out = deep.map { (i, s) -> (Int32, Float) in
            let x = Int(i) % W, y = Int(i) / W
            let edge = x == 0 || y == 0 || x == W - 1 || y == H - 1 || deep[i - 1] == nil || deep[i + 1] == nil || deep[i - Int32(W)] == nil || deep[i + Int32(W)] == nil
            return (i, s * (edge ? 0.375 : 0.75))
        }
        pl.shades[st] = out
        return out
    }

    // MARK: - cloud and fog fields

    /// how big this coast's clouds are (1 is the usual size)
    var skySize: Double { min(1.8, max(0.5, B["sky"]["size"].num ?? 1)) }
    /// how drawn out along the wind they are (how much faster the noise changes across the wind than along it)
    var skyStretch: Double { min(3, max(0.7, B["sky"]["stretch"].num ?? 1.5)) }
    /// more or less cloud than the weather alone gives
    var skyCover: Double { min(1.6, max(0.4, B["sky"]["cover"].num ?? 1)) }
    /// how fast the clouds cross
    var skyDrift: Double { min(2.5, max(0.3, B["sky"]["drift"].num ?? 1)) }

    nonisolated(unsafe) static var texCache: [String: NoiseTex] = [:]

    func makeTex(_ scaleX: Double, _ scaleY: Double, _ seedOff: Double) -> NoiseTex {
        let key = "\(sd):\(W):\(H):\(seedOff):\(scaleX):\(scaleY)"
        if let t = Scene.texCache[key] { return t }
        let TEXP = 16.0, TSTEP = 2.0
        let TW = Num.round(TEXP / scaleX), tw = Int((TW / TSTEP).rounded(.up)), pad = (40 * FQ).rounded(.up)
        let th = Int(((Double(H) + 2 * pad) / TSTEP).rounded(.up)), sx = TEXP / TW
        var a = [Float](repeating: 0, count: tw * th)
        for ty in 0..<th { for tx in 0..<tw { a[ty * tw + tx] = Float(Noise.fbmP(Double(tx) * TSTEP * sx, (Double(ty) * TSTEP - pad) * scaleY, sd + seedOff, TEXP)) } }
        let t = NoiseTex(a: a, TW: TW, tw: tw, th: th, pad: pad)
        if Scene.texCache.count > 12 { Scene.texCache.removeAll() }
        Scene.texCache[key] = t
        return t
    }

    func buildLiveExtras() {
        // the GPU draws the palm crowns from their seven poses
        for pl in palms { for st in 0..<7 { _ = palmSprite(pl, st) } }
        // live wallpapers can turn on cloud or fog at any hour
        let cs = 0.010 / FQ
        // each coast has its own sky: small trade-wind puffs drawn out in streets on the windward side,
        // fewer, bigger clouds in the lee (see sky in coasts.json)
        cloudTex = makeTex(cs / skySize, cs * skyStretch / skySize, 90)
        fogTex = makeTex(cs * 1.3, cs * 2.2, 92)
    }

    // MARK: - what the GPU needs that never changes for this place

    struct GPUStatic {
        var T: [UInt8], dn: [Float], flags: [UInt8], shore: [Float], swellShore: [Float], cox: [Float], coy: [Float], cph: [Float]
        var over: [UInt32], canopy: [UInt32]
        var palmStart: [UInt32], palmList: [UInt32], palmInfo: [UInt32], palmAtlas: [UInt32]
        /// the light the lamps, windows and fires throw on what's around them after dark (see lightMap)
        var lmap: [UInt32]
    }

    /// Street lamps every so often along the roads (one side of each, the kerb nearest the sea) and the promenade.
    func buildStreetLamps() {
        let gap = 26 * FQ
        var taken = Set<Int>()
        func lamp(_ x: Double, _ y: Double) {
            let X = Num.round(x), Y = Num.round(y)
            guard inB(X, Y) else { return }
            let i = Int(Y) * W + Int(X), cell = Int(Y / (gap * 0.6)) * 10_000 + Int(X / (gap * 0.6))
            if T[i] == 0 || T[i] == 7 || over[i] != 0 || taken.contains(cell) { return }
            taken.insert(cell); streetLamps.append(P2(X, Y))
        }
        for ln in lanes where ln.L > gap && ln.kerb {
            var d = gap * 0.5
            while d < ln.L {
                var k = 1
                while k < ln.cum.count - 1 && ln.cum[k] < d { k += 1 }
                let a = ln.pts[k - 1], b = ln.pts[k], seg = max(0.001, ln.cum[k] - ln.cum[k - 1]), f = (d - ln.cum[k - 1]) / seg
                let ux = (b.x - a.x) / seg, uy = (b.y - a.y) / seg
                // to the side of the lane that faces up the screen, toward the sea
                let s: Double = -ux < 0 ? 1 : -1
                lamp(a.x + (b.x - a.x) * f + uy * 4 * s, a.y + (b.y - a.y) * f - ux * 4 * s)
                d += gap
            }
        }
        if B["path"].truthy && site == nil && torches.isEmpty {
            var x = gap * 0.5
            while x < Double(W) { lamp(x, pathY - 1); x += gap * 1.2 }
        }
    }

    /// The light thrown around by everything that's lit after dark, as each pixel's red, green and blue
    /// (128 is full light) and, in the top byte, how much of it is firelight, which flickers.
    func lightMap() -> [UInt32] {
        var R = [Float](repeating: 0, count: N), G = R, B = R, F = R
        func add(_ x0: Double, _ y0: Double, _ c: RGB, _ k: Double, _ r0: Double, fire: Bool = false) {
            let r = r0 * FQ, ri = Int(r.rounded(.up)), cx = Int(Num.round(x0)), cy = Int(Num.round(y0))
            for dy in -ri...ri { for dx in -ri...ri {
                let x = cx + dx, y = cy + dy
                if x < 0 || y < 0 || x >= W || y >= H { continue }
                let d = (Double(dx * dx + dy * dy)).squareRoot() / r
                if d >= 1 { continue }
                let a = Float(k * (1 - d) * (1 - d)), i = y * W + x
                R[i] += a * Float(c.x) / 255; G[i] += a * Float(c.y) / 255; B[i] += a * Float(c.z) / 255
                if fire { F[i] += a }
            } }
        }
        for l in villaLights where !l.window || l.on {
            if l.string { add(l.x, l.y, RGB(255, 196, 130), 0.35, 4) }
            else if l.window { add(l.x, l.y + 1, RGB(255, 190, 110), 0.6, 8) }
            else { add(l.x, l.y, RGB(255, 204, 130), 0.85, 10) }
        }
        // (the rock's torches are lit one by one at the torch dive: their light is drawn as they are)
        for p in torches + (torchCeremony ? [] : rockTorches) { add(p.x, p.y - 1, RGB(255, 156, 70), 1, 11, fire: true) }
        for p in firepits { add(p.x, p.y - 1, RGB(255, 146, 60), 1.5, 18, fire: true) }
        if let lh = lighthouse { add(lh.x, lh.y, RGB(255, 240, 200), 1.1, 14) }
        for p in streetLamps { add(p.x, p.y, RGB(255, 210, 150), 0.75, 14) }
        var m = [UInt32](repeating: 0, count: N)
        for i in 0..<N where R[i] > 0.004 || G[i] > 0.004 || B[i] > 0.004 {
            func ch(_ v: Float) -> UInt32 { UInt32(min(255, (v * 128).rounded())) }
            let f = UInt32(min(255, (F[i] / max(0.001, max(R[i], G[i])) * 255).rounded()))
            m[i] = f << 24 | ch(B[i]) << 16 | ch(G[i]) << 8 | ch(R[i])
        }
        return m
    }

    static let GPU_PALMS = 65536

    func gpuStatic() -> GPUStatic {
        var dn = [Float](repeating: -1, count: N), flags = [UInt8](repeating: 0, count: N)
        for n in 0..<waterIdx.count { dn[Int(waterIdx[n])] = waterDn[n] }
        for i in 0..<N { flags[i] = (isRiv[i] != 0 ? 1 : 0) | (nearRock[i] != 0 ? 2 : 0) | (extraFoam[i] != 0 ? 4 : 0) | (over[i] != 0 ? 8 : 0) }
        // palm crowns sway between seven poses: each palm's poses (with its trunk, drawn after the crown) go
        // into an atlas, with each pixel's list of the palms that can reach it
        let P = min(palms.count, Scene.GPU_PALMS)
        var info = [UInt32](repeating: 0, count: P * 5), counts = [UInt32](repeating: 0, count: N + 1)
        func trunk(_ pl: Palm) -> [(Int, Int, UInt32)] {
            [(Int(Num.round(pl.x)), Int(Num.round(pl.y)), Colour.pack(RGB(120, 86, 46))), (Int(Num.round(pl.x + 1)), Int(Num.round(pl.y)), Colour.pack(RGB(96, 70, 40)))]
        }
        var len = 0
        for p in 0..<P {
            var x0 = W, y0 = H, x1 = -1, y1 = -1
            func grow(_ x: Int, _ y: Int) { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) }
            for st in 0..<7 { for i in palmSprite(palms[p], st).0 { grow(i % W, i / W) } }
            for (x, y, _) in trunk(palms[p]) where x >= 0 && y >= 0 && x < W && y < H { grow(x, y) }
            if x1 < 0 { x0 = 0; y0 = 0; x1 = -1; y1 = -1 }
            let bw = x1 - x0 + 1, bh = y1 - y0 + 1
            info[p * 5] = UInt32(x0); info[p * 5 + 1] = UInt32(y0); info[p * 5 + 2] = UInt32(bw); info[p * 5 + 3] = UInt32(bh); info[p * 5 + 4] = UInt32(len)
            len += 7 * bw * bh
            if bw > 0 && bh > 0 { for y in y0...y1 { for x in x0...x1 { counts[y * W + x + 1] += 1 } } }
        }
        var atlas = [UInt32](repeating: 0, count: len)
        for p in 0..<P {
            let x0 = Int(info[p * 5]), y0 = Int(info[p * 5 + 1]), bw = Int(info[p * 5 + 2]), bh = Int(info[p * 5 + 3]), off = Int(info[p * 5 + 4])
            for st in 0..<7 {
                let (ids, cols) = palmSprite(palms[p], st), o = off + st * bw * bh
                for k in 0..<ids.count { atlas[o + (ids[k] / W - y0) * bw + (ids[k] % W) - x0] = cols[k] }
                for (x, y, c) in trunk(palms[p]) where x >= 0 && y >= 0 && x < W && y < H { atlas[o + (y - y0) * bw + x - x0] = c }
            }
            _ = bh
        }
        for i in 0..<N { counts[i + 1] += counts[i] }
        var list = [UInt32](repeating: 0, count: Int(counts[N]))
        var fill = Array(counts[0..<N])
        for p in 0..<P {
            let x0 = Int(info[p * 5]), y0 = Int(info[p * 5 + 1]), bw = Int(info[p * 5 + 2]), bh = Int(info[p * 5 + 3])
            if bw > 0 && bh > 0 { for y in y0..<(y0 + bh) { for x in x0..<(x0 + bw) { list[Int(fill[y * W + x])] = UInt32(p); fill[y * W + x] += 1 } } }
        }
        return GPUStatic(T: T, dn: dn, flags: flags, shore: shore, swellShore: swellShore, cox: cox, coy: coy, cph: cph, over: over, canopy: canopy,
                         palmStart: counts, palmList: list, palmInfo: info, palmAtlas: atlas, lmap: lightMap())
    }
}
