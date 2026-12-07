// The scene builder, continued: everything on the sand and the lawns.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

extension Scene {
    func buildProps() {
        let Pr = B["props"], An = B["animals"], Wd = Double(W), Hd = Double(H), BLACK = Colour.BLACK, WHITE = Colour.WHITE
        // a Hawaiian monk seal asleep on the sand inside a volunteers' rope ring
        if An["monk"].truthy && R() < An["monk"].or(0) {
            for _ in 0..<120 {
                let x = Num.round(range(Wd * 0.1, Wd * 0.9)), xi = Int(Colour.clamp(x, 0, Wd - 1)), span = Double(sandEnd[xi]) - Double(shore[xi])
                if span < 10 { _ = R(); continue }
                let y = Num.round(Double(shore[xi]) + range(3, max(4, span * 0.5))), rr = 13.0
                if !freeRect(x - rr, y - rr, 2 * rr, 2 * rr, [0, 1], 0) { continue }
                for yy in -13...13 { for xx in -13...13 where xx * xx + yy * yy <= 169 && inB(x + Double(xx), y + Double(yy)) { occ[Int(y + Double(yy)) * W + Int(x + Double(xx))] = 1 } }
                var a = 0.0
                while a < 6.283 {
                    let X = Num.round(x + cos(a) * rr), Y = Num.round(y + sin(a) * rr * 0.8)
                    if inB(X, Y) && T[Int(Y) * W + Int(X)] == 1 { base[Int(Y) * W + Int(X)] = Colour.pack(Num.mod(Num.round(a * rr / 0.5), 14) == 0 ? RGB(110, 80, 50) : RGB(236, 226, 200)) }
                    a += 0.5 / rr
                }
                let sx = x - 4, sy = Num.round(y + rr * 0.8) + 1
                for xx in 0..<4 { for yy in 0..<2 { bset(sx + Double(xx), sy + Double(yy), yy == 0 ? RGB(214, 52, 48) : RGB(246, 244, 238)) } }
                monks.append(P2(x, y))
                break
            }
        }
        // green sea turtles (honu) hauled out to bask, roped off, with a few people watching
        var ropes = Int(An["turtleRope"].or(0))
        for _ in 0..<max(0, between(An["basking"])) {
            for _ in 0..<60 {
                let x = Num.round(range(Wd * 0.06, Wd * 0.94)), xi = Int(Colour.clamp(x, 0, Wd - 1))
                if Double(sandEnd[xi]) - Double(shore[xi]) < 8 { continue }
                let rope = ropes > 0
                let y = Num.round(Double(shore[xi]) + (rope ? range(5, 8) : range(2, 7)))
                // the turtle and the people watching it (to its right), clear of everything else; where volunteers
                // rope it off, the ring round it too, and the volunteer keeping watch below it
                if rope {
                    if !freeRect(x - 7, y - 6, 19, 15, [0, 1], 0) { continue }
                    mark(x - 7, y - 6, 19, 15)
                    var a = 0.0
                    while a < 6.283 {
                        let X = Num.round(x + cos(a) * 6), Y = Num.round(y + sin(a) * 4.8)
                        if inB(X, Y) && T[Int(Y) * W + Int(X)] == 1 { base[Int(Y) * W + Int(X)] = Colour.pack(Num.mod(Num.round(a * 6 / 0.5), 8) == 0 ? RGB(110, 80, 50) : RGB(236, 226, 200)) }
                        a += 0.5 / 6
                    }
                    bset(x + 5, y + 5, RGB(214, 52, 48)); bset(x + 6, y + 5, RGB(246, 244, 238))
                } else {
                    if !freeRect(x - 5, y - 5, 16, 12, [1], 0) { continue }
                    mark(x - 5, y - 5, 16, 12)
                }
                let ang = -Double.pi / 2 + range(-0.7, 0.7), ph = R() * 6.28
                var fans: (RGB, RGB, RGB, RGB, RGB, Double)? = nil
                if R() < 0.7 { let a = pick(CLOTH), b = pick(SKIN), c = pick(HAIR), d = pick(CLOTH), e = pick(SKIN), f = R(); fans = (a, b, c, d, e, f) }
                baskers.append(Basker(x: x, y: y, ang: ang, ph: ph, fans: fans, rope: rope))
                if rope { ropes -= 1 }
                break
            }
        }
        // beached catamaran
        if R() < Pr["beachedCat"].or(0) {
            let hl = 26.0, gap = 7.0, hw = 3.0
            for _ in 0..<40 {
                let x = (Wd * 0.15 + R() * Wd * 0.7).rounded(.down), y = Num.round(Double(shore[Int(x)]) + 1)
                if freeRect(x, y, gap + hw * 2, hl, [1]) {
                    mark(x, y, gap + hw * 2, hl)
                    for hx in [x, x + gap + hw] { shadowRect(hx, y + 2, hw, hl - 2, 0.5) }
                    for hx in [x, x + gap + hw] { for yy in 0..<26 { for xx in 0..<3 {
                        if yy < 2 && (xx == 0 || xx == 2) { continue }
                        bset(hx + Double(xx), y + Double(yy), xx == 2 ? RGB(200, 204, 210) : RGB(244, 244, 240))
                    } } }
                    for yy in 4..<14 { var xx = x + hw; while xx < x + hw + gap { bset(xx, y + Double(yy), Num.mod(xx + Double(yy), 2) != 0 ? RGB(70, 82, 92) : RGB(104, 118, 128)); xx += 1 } }
                    for yy in 14..<21 { var xx = x + hw; while xx < x + hw + gap { bset(xx, y + Double(yy), RGB(233, 230, 223)); xx += 1 } }
                    break
                }
            }
        }
        // beached boats (longtails / pangas), bows into the water
        for (key, ty) in [("longtailsBeached", "longtail"), ("pangasBeached", "panga")] {
            let n = cnt(Pr[key].num ?? 0)
            for _ in 0..<n {
                let x = Num.round(range(Wd * 0.08, Wd * 0.92)), y = Num.round(shoreAt(x) + 2), ang = -Double.pi / 2 + range(-0.25, 0.25)
                // the whole boat, stern to motor, clear of everything else on the sand
                let cells = boatCells(ty, x, y + 2, ang)
                if !cells.allSatisfy({ c in
                    let i = c.1 * W + c.0
                    return c.0 >= 0 && c.1 >= 0 && c.0 < W && c.1 < H && occ[i] == 0 && (T[i] == 0 || T[i] == 1)
                }) { continue }
                for c in cells { occ[c.1 * W + c.0] = 1 }
                let b = Boat(type: ty, x: x, y: y + 2, ang: ang)
                b.anchored = true; b.beached = true; b.ph = R() * 6
                boats.append(b)
            }
        }
        // board rack
        if R() < Pr["rack"].or(0) {
            let nb = 4 + pickI(4), bw = 3, bl = 15
            if let spot = placeOnSand(Double(nb * 4), Double(bl), 8, 2) {
                for b in 0..<nb {
                    let c = pick(CLOTH)
                    shadowRect(spot.x + Double(b * 4), spot.y, Double(bw), Double(bl), 0.3)
                    for yy in 0..<bl { for xx in 0..<bw {
                        if (yy == 0 || yy == bl - 1) && (xx == 0 || xx == bw - 1) { continue }
                        bset(spot.x + Double(b * 4 + xx), spot.y + Double(yy), xx == 0 ? Colour.mix(c, WHITE, 0.35) : c)
                    } }
                }
            }
        }
        // How many of the things people bring the beach gets: as many as it's known for, but never so many that
        // their places take more than a share of the sand (people are drawn bigger than life, so a beach with
        // little sand fills up long before it has a real crowd; this leaves room to walk between them, and for
        // what the day brings, a sandcastle or a game of catch). Each kind is cut back alike.
        var wanted: [String: Int] = [:], demand = 0.0, sandFree = 0.0
        // (each kind's place on the sand, in pixels: a tent's on the sand three times in five)
        let places: [(String, Double)] = [("umbrellas", 195), ("towels", 55), ("loungers", 64), ("chairs", 110), ("surfboards", 99), ("tents", 94)]
        for (key, area) in places {
            let n = cnt(Pr[key].num ?? 0)
            wanted[key] = n; demand += Double(n) * area
        }
        for i in 0..<(W * H) where T[i] == 1 && occ[i] == 0 { sandFree += 1 }
        let fit = demand > 0 ? min(1, Scene.SAND_SHARE * sandFree / demand) : 1
        func fitted(_ key: String) -> Int { Int((Double(wanted[key] ?? 0) * fit).rounded()) }

        // umbrellas (random colourful), each brought by the people of the towel beside it: their place on the
        // sand is kept for them, and the umbrella goes up when they come (see Outing)
        for _ in 0..<fitted("umbrellas") {
            let r = Num.round(range(5, 7))
            // (the umbrella and the towel half under it, kept clear together: an umbrella is always somebody's)
            guard let spot = placeOnSand(r * 2 + 3, max(r * 2 + 1, r + 9), 8, 2) else { continue }
            let cx = spot.x + r, cy = spot.y + r, f1 = pick(FABRIC), f2 = pick(FABRIC), off = R() * 6.28
            towel(cx + r - 2, cy - 2, f2)
            towelsLive[towelsLive.count - 1].umb = Umbrella(cx: cx, cy: cy, r: r, fab: f1, off: off)
        }
        // palapas (straw umbrellas) in a loose row with loungers
        if Pr["palapas"].truthy {
            let n = cnt(Pr["palapas"].num ?? 0), rowLd = range(10, 16)
            var x = range(10, 40)
            var k = 0
            while k < n * 2 && x < Wd - 12 {
                let r = 5.0, cy = Num.round(shoreAt(x) + rowLd + r + range(-2, 2)), cx = Num.round(x)
                if cy + 10 < Double(sandEnd[Int(Colour.clamp(cx, 0, Wd - 1))]) && freeRect(cx - r, cy - r, 2 * r + 1, 2 * r + 9, [1], 0) {
                    mark(cx - r, cy - r, 2 * r + 1, 2 * r + 9)
                    let lc = pick(CLOTH); lounger(cx - 4, cy + 2, lc); lounger(cx + 1, cy + 2, lc)
                    umbrella(cx, cy, r, nil, "straw")
                } else { _ = R() }
                x += range(16, 30)
                k += 1
            }
        }
        // lido: neat rows of matching umbrellas and loungers
        if Pr["lido"].truthy {
            var blocks: [(Double, Double, [RGB], String)] = []
            var x = range(6, 20)
            while x < Wd - 30 {
                let w = range(40, 90), fab = pick(FABRIC), style = pick(["solid", "stripe"])
                blocks.append((x, min(Wd - 6, x + w), fab, style))
                x += w + range(10, 30)
            }
            for (x0, x1, fab, style) in blocks {
                for row in 0..<4 {
                    var xx = x0
                    while xx < x1 {
                        defer { xx += 10 }
                        let cx = Num.round(xx), cy = Num.round(shoreAt(cx) + 9 + Double(row) * 11)
                        if cy + 10 >= Double(sandEnd[Int(Colour.clamp(cx, 0, Wd - 1))]) { continue }
                        if !freeRect(cx - 4, cy - 4, 9, 12, [1], 0) { continue }
                        mark(cx - 4, cy - 4, 9, 12)
                        lounger(cx - 3, cy + 1, fab[0]); lounger(cx + 1, cy + 1, fab[0])
                        umbrella(cx, cy, 4, fab, style)
                    }
                }
            }
        }
        for _ in 0..<fitted("towels") { if let s = placeOnSand(5, 11, 7, 1) { towel(s.x, s.y, pick(FABRIC)) } }
        for _ in 0..<fitted("loungers") {
            if let s = placeOnSand(8, 8, 8, 2) { let c = pick(CLOTH); lounger(s.x, s.y, c); lounger(s.x + 4, s.y, c) }
        }
        // beach chairs, each brought by the people of the towel beside it, and unfolded once it's out
        for _ in 0..<fitted("chairs") {
            guard let s = placeOnSand(10, 11, 8, 1) else { continue }
            let fab = pick(FABRIC)
            towel(s.x, s.y, pick(FABRIC))
            towelsLive[towelsLive.count - 1].chair = Chair(x: s.x + 6, y: s.y + 2, fab: fab)
        }
        // (sandcastles aren't put down here: a child builds each one, and a wave knocks it down; the beach's
        // "castles" are those already standing when the day's picked up, see Happenings.standingCastles)
        // surfboards, each brought by the people of the towel beside it, and laid down once it's out
        for _ in 0..<fitted("surfboards") {
            guard let s = placeOnSand(9, 11, 8, 2) else { continue }
            towel(s.x, s.y, pick(FABRIC))
            towelsLive[towelsLive.count - 1].board = Board(x: s.x + 6, y: s.y + 1, c: pick(CLOTH))
        }
        for _ in 0..<cnt(Pr["hammocks"].num ?? 0) {
            guard let s = placeOnSand(10, 4, 12, 1) else { continue }
            let c = pick(FABRIC)
            for xx in 0..<10 { for yy in 1..<3 { bset(s.x + Double(xx), s.y + Double(yy), xx < 2 || xx > 7 ? RGB(120, 90, 60) : (xx % 2 != 0 ? c[0] : c[1])) } }
        }
        // driftwood
        for _ in 0..<cnt(Pr["driftwood"].num ?? 0) {
            let len = range(6, 18), w = range(1.2, 2.4), a = range(-0.6, 0.6) + (R() < 0.5 ? 0 : Double.pi / 2 * 0.3)
            let x = range(10, Wd - 10), y = shoreAt(x) + range(Hd * 0.08, Hd * (B["sandFrac"].num ?? 0))
            let ca = cos(a), sa = sin(a)
            if !inB(Num.round(x), Num.round(y)) || T[Int(Num.round(y)) * W + Int(Num.round(x))] != 1 { continue }
            var u = -len / 2
            while u <= len / 2 { var v = -w / 2; while v <= w / 2 { cast(x + ca * u - sa * v, y + sa * u + ca * v, 0.3, 0.3, 0.8); v += 0.5 }; u += 0.5 }
            u = -len / 2
            while u <= len / 2 {
                var v = -w / 2
                while v <= w / 2 {
                    let end = abs(u) > len / 2 - 1
                    bset(x + ca * u - sa * v, y + sa * u + ca * v, end ? RGB(150, 140, 124) : v > 0 ? RGB(176, 168, 152) : RGB(214, 206, 190))
                    v += 0.5
                }
                u += 0.5
            }
        }
        // a row of beach huts along the back of the sand
        if Pr["huts"].truthy {
            let hw = Num.round(7 * FQ), hh = Num.round(8 * FQ)
            let cols = [RGB(214, 86, 80), RGB(90, 150, 200), RGB(240, 200, 80), RGB(120, 180, 130), RGB(236, 236, 230), RGB(230, 150, 170), RGB(80, 110, 170)]
            var x = range(8, 30)
            while x < Wd - hw {
                defer { x += hw + 2 }
                let X = Num.round(x), xi = Int(Colour.clamp(X, 0, Wd - 1)), y = Num.round(Double(sandEnd[xi]) - hh - 3), c = cols[pickI(cols.count)]
                if Noise.vnoise(x * 0.01, 3, sd + 99) < 0.3 || !freeRect(X, y, hw, hh, [1], 0) { continue }
                mark(X, y, hw, hh); shadowRect(X, y, hw, hh, 0.5)
                for yy in 0..<Int(hh) { for xx in 0..<Int(hw) {
                    bset(X + Double(xx), y + Double(yy), Double(yy) < hh / 2 ? Colour.mix(c, WHITE, 0.15) : (yy == Int(hh) - 1 ? Colour.mix(c, BLACK, 0.3) : Colour.mix(c, BLACK, 0.12)))
                } }
                for xx in 0..<Int(hw) { bset(X + Double(xx), y + (hh / 2).rounded(.down), RGB(240, 240, 236)) }
            }
        }
        // 4x4 tracks running along the beach
        if Pr["tracks"].truthy {
            let off = Hd * (B["sandFrac"].num ?? 0) * range(0.35, 0.6), ph = R() * 6.28
            for x in 0..<W {
                let y = Double(shore[x]) + off + sin(Double(x) * 0.012 / FQ + ph) * 8 * FQ
                for d in [0, 4 * FQ] {
                    let Y = Num.round(y + d)
                    if inB(Double(x), Y) && T[Int(Y) * W + x] == 1 && Colour.bayI(x, Int(Y)) < 0.8 {
                        base[Int(Y) * W + x] = Colour.pack(Colour.mix(Colour.unpack(base[Int(Y) * W + x]), colSandDark, 0.6))
                    }
                }
            }
        }
        // fire pits
        for _ in 0..<cnt(Pr["firepits"].num ?? 0) {
            guard let s = placeOnSand(9, 9, 14, 3) else { continue }
            let cx = s.x + 4, cy = s.y + 4, r = roll()
            for y in -3...3 { for x in -3...3 {
                let d = x * x + y * y
                if d >= 6 && d <= 10 { bset(cx + Double(x), cy + Double(y), Noise.hash2(Double(x), Double(y), 4) < 0.5 ? RGB(120, 116, 110) : RGB(150, 146, 140)) }
                else if d < 6 { bset(cx + Double(x), cy + Double(y), RGB(60, 52, 46)) }
            } }
            if lightsOn { for j in 0..<4 { let a = Double(j) * 1.57 + r[0]; bset(cx + cos(a) * 5.5, cy + sin(a) * 5.5, SKIN[j % 5]) } }
            firepits.append(P2(cx, cy))
        }
        // starfish
        for _ in 0..<(cnt(Pr["starfish"].num ?? 0) * 6) {
            let x = Num.round(range(4, Wd - 4)), y = Num.round(shoreAt(x) + range(0.5, 3))
            if !inB(x, y) || T[Int(y) * W + Int(x)] != 1 { continue }
            let c = R() < 0.5 ? RGB(214, 96, 52) : RGB(150, 70, 140)
            bset(x, y, c); bset(x - 1, y, c); bset(x + 1, y, c); bset(x, y - 1, c); bset(x, y + 1, c)
        }
        // flags
        for f in flags where inB(f.x, f.y) { bset(f.x, f.y, RGB(90, 90, 90)); bset(f.x, f.y + 1, RGB(90, 90, 90)) }
        // hibiscus
        for _ in 0..<cnt(Pr["hibiscus"].num ?? 0) {
            let x = (R() * Wd).rounded(.down), r = Num.round(range(2.5, 4.5))
            let y = Num.round(Double(vegEnd[Int(x)]) + r + 2 + R() * max(1, pathY - Double(vegEnd[Int(x)]) - 2 * r - 4))
            if y + r >= pathY { continue }
            if site != nil {
                if !inB(x, y) { continue }
                let i = Int(y) * W + Int(x)
                if occ[i] != 0 || (T[i] != 3 && T[i] != 4) || sub[i] == 3 { continue }
            }
            let fl = pick([RGB(226, 62, 74), RGB(245, 180, 60), RGB(242, 120, 170)])
            let ri = Int(r)
            for yy in -ri...ri { for xx in -ri...ri where xx * xx + yy * yy <= ri * ri { cast(x + Double(xx), y + Double(yy), 0.5, 0.5, 0.8) } }
            for yy in -ri...ri { for xx in -ri...ri where xx * xx + yy * yy <= ri * ri {
                let h = Noise.hash2(x + Double(xx), y + Double(yy), sd + 40)
                bset(x + Double(xx), y + Double(yy), h < 0.12 ? fl : h < 0.55 ? vegC[0] : vegC[1])
            } }
        }
        // tiki torches along the path
        if Pr["torches"].truthy && site != nil {
            for wy in walkways {
                var next = range(4, 24)
                walkLine(wy.pts) { x, y, nx, ny, a in
                    if a < next { return }
                    next = a + 32
                    let X = Num.round(x + nx * 2), Y = Num.round(y + ny * 2)
                    if !inB(X, Y) { return }
                    let t = T[Int(Y) * W + Int(X)]
                    if t != 4 && t != 3 && t != 5 { return }
                    let se = Double(sandEnd[Int(X)])
                    if Y < se - 2 || Y - se > 26 * FQ { return }
                    torches.append(P2(X, Y)); bset(X, Y, RGB(90, 60, 34)); bset(X, Y - 1, RGB(90, 60, 34))
                }
            }
        } else if Pr["torches"].truthy {
            var x = Num.round(range(10, 30))
            while x < Wd {
                let y = pathY - 2
                if inB(x, y) && T[Int(y) * W + Int(x)] == 4 { torches.append(P2(x, y)); bset(x, y, RGB(90, 60, 34)); bset(x, y - 1, RGB(90, 60, 34)) }
                x += 34
            }
        }
        // pop-up canopy tents: families camped out for the day, on the sand or the park lawn
        for _ in 0..<fitted("tents") {
            // the tent, and the family and their cooler round it, clear of everything else
            var spot: P2? = R() < 0.6 ? placeOnSand(13, 12, 12, 2).map { P2($0.x + 2, $0.y) } : nil
            if spot == nil && site != nil {
                for _ in 0..<120 {
                    let x = (R() * (Wd - 10)).rounded(.down), y = (R() * (Hd - 10)).rounded(.down)
                    if sub[Int(y + 4) * W + Int(x) + 4] == 1 && freeRect(x - 2, y, 13, 12, [4], 1) { mark(x - 2, y, 13, 12); spot = P2(x, y); break }
                }
            }
            guard let s = spot else { continue }
            // (the tent itself goes up when the family comes, and down when they go: see Happenings.pitch)
            let c = pick([RGB(46, 110, 190), RGB(230, 232, 228), RGB(56, 140, 90), RGB(214, 70, 60), RGB(240, 190, 60), RGB(40, 60, 110)])
            var ppl: [(RGB, RGB, RGB, Double)] = []
            for _ in 0..<3 { let a = pick(SKIN), b = pick(CLOTH), c2 = pick(HAIR), d = R(); ppl.append((a, b, c2, d)) }
            let cooler = pick([RGB(230, 230, 226), RGB(60, 110, 190), RGB(214, 60, 50)])
            camps.append(Camp(x: s.x, y: s.y, ppl: ppl, cooler: cooler, c: c))
        }
        // food trucks parked by the road, with a queue and picnic tables
        if site != nil {
            for _ in 0..<cnt(Pr["trucks"].num ?? 0) {
                for _ in 0..<400 {
                    let x = (R() * (Wd - 12)).rounded(.down), y = (R() * (Hd - 16)).rounded(.down)
                    if !freeRect(x, y, 12, 14, [4, 5], 0) { continue }
                    var road = false
                    var yy = 0
                    while yy < 14 && !road {
                        for xx in -5..<17 { let X = x + Double(xx), Y = y + Double(yy); if inB(X, Y) && T[Int(Y) * W + Int(X)] == 6 { road = true; break } }
                        yy += 3
                    }
                    if !road { continue }
                    mark(x, y, 12, 14)
                    let c = pick([RGB(244, 196, 60), RGB(226, 90, 64), RGB(90, 170, 214), RGB(248, 248, 244), RGB(120, 190, 110), RGB(236, 120, 170)])
                    shadowRect(x, y, 5, 13, 0.8)
                    for yy in 0..<13 { for xx in 0..<5 {
                        bset(x + Double(xx), y + Double(yy), yy < 3 ? (yy == 1 && xx > 0 && xx < 4 ? RGB(44, 54, 68) : RGB(236, 236, 232)) : (xx == 0 || xx == 4) ? Colour.mix(c, BLACK, 0.2) : (yy % 4 == 0 ? Colour.mix(c, WHITE, 0.3) : c))
                    } }
                    for yy in 4..<12 { bset(x + 5, y + Double(yy), yy % 2 != 0 ? RGB(214, 52, 48) : RGB(246, 244, 238)) }
                    for yy in 0..<3 { for xx in 0..<4 { bset(x + 8 + Double(xx), y + 9 + Double(yy), yy == 1 ? RGB(140, 100, 62) : RGB(118, 84, 52)) } }
                    var q: [(RGB, RGB, RGB, Double)] = []
                    for _ in 0..<4 { let a = pick(SKIN), b = pick(CLOTH), c2 = pick(HAIR), d = R(); q.append((a, b, c2, d)) }
                    // (the first to come is at the front, and the queue grows back from there)
                    q.sort { $0.3 < $1.3 }
                    trucks.append(Truck(x: x, y: y, q: q))
                    break
                }
            }
        }
        // feral chickens scratching about the lawns
        if site != nil {
            for _ in 0..<cnt(Pr["chickens"].num ?? 0) {
                for _ in 0..<80 {
                    let x = (R() * Wd).rounded(.down), y = (R() * Hd).rounded(.down), i = Int(y) * W + Int(x)
                    if T[i] == 4 && sub[i] != 3 && occ[i] == 0 {
                        let flock = 1 + pickI(3)
                        for _ in 0..<flock {
                            let cx = x + range(-4, 4), cy = y + range(-3, 3), ph = R() * 6.28
                            let c = pick([RGB(150, 74, 40), RGB(110, 60, 36), RGB(236, 232, 220), RGB(60, 46, 40)])
                            // each scratches about its own patch of lawn, clear of the others and of the paths
                            if !freeRect(cx - 6, cy - 5, 13, 10, [4], 0) { continue }
                            mark(cx - 6, cy - 5, 13, 10)
                            chickens.append(Chicken(x: cx, y: cy, ph: ph, c: c))
                        }
                        break
                    }
                }
            }
        }
        // skydivers drifting down from the airfield
        for _ in 0..<cnt(Pr["skydivers"].num ?? 0) {
            let x0 = range(Wd * 0.1, Wd * 0.9), ph = R() * 60, per = range(50, 80), c = pick(FABRIC), drift = range(-3, 3)
            chutes.append(Chute(x0: x0, ph: ph, per: per, c: c, drift: drift))
        }
    }
}
