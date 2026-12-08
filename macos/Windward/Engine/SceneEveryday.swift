// The everyday things people get up from their towels to do, which keep a beach busy between the bigger
// happenings (SceneHappenings) and the crowd's comings and goings:
//
//   catch   two of them walk down onto the open sand and throw a frisbee, knock a ball back and forth with
//           wooden paddles, or toss a football, now and then missing it and fetching it, then go back
//   dip     someone (often with a child) runs down into the shallows, splashes about a while, and runs back
//
// They're small (never what the director counts against the bigger ones), and the director starts them
// often, a few at once, whenever the beach is busy enough.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

extension Happenings {
    /// towels out on the sand with someone lying on them, nobody busy with them, who might get up for something
    func idleTowels() -> [Int] {
        let c = now.crowd
        var out: [Int] = []
        for (k, tw) in s.towelsLive.enumerated() where !claimed.contains(k) && !goingHome.contains(k) && !lounging.contains(k) && !gearBusy.contains(k) {
            let m = mode[k]
            if (m == 2 || (m == 0 && tw.vis <= c)) && tw.r[0] < 0.8 && !childOut(k) { out.append(k) }
        }
        return out.shuffledBy(self)
    }
}

// MARK: - a game of catch

final class Catch: Happening {
    override var everyday: Bool { true }
    enum Game { case frisbee, paddle, football }
    let game: Game, k: Int, before: UInt8, tw: Towel
    /// where the two of them stand, and their ways there from the towel
    let spot: [P2], ways: [PathLine]
    /// the patch they play over, kept clear while they do
    let patch: [P2]
    let toy: RGB, kid: Bool
    enum Phase { case come, play, go, done }
    private var phase = Phase.come
    private let playFor: Double
    /// who has it, how far it's flown (-1: in hand), how long it's been held
    private var holder = 0, u = -1.0, held = 0.0
    /// a throw that's going to be missed: where it lands, and the catcher off to fetch it (0 there, 1 back)
    private var miss: P2? = nil, fetch = 0.0, fetching = false
    private var blockedOn = false

    init(_ h: Happenings, _ k: Int, _ game: Game, _ spot: [P2], _ ways: [PathLine], _ patch: [P2]) {
        self.k = k; self.game = game; self.spot = spot; self.ways = ways; self.patch = patch
        tw = h.s.towelsLive[k]; before = h.mode[k]
        playFor = h.range(100, 260)
        toy = game == .football ? RGB(132, 74, 40)
            : game == .paddle ? RGB(236, 232, 210)
            : [RGB(240, 70, 60), RGB(250, 210, 50), RGB(60, 170, 240), RGB(250, 120, 200), RGB(120, 230, 90)][Int((h.R() * 5).rounded(.down))]
        kid = game != .paddle && h.R() < 0.35
        super.init(h)
        party = [Happening.look([tw.r[3], tw.r[1], tw.r[2]]), Happening.look([h.R(), h.R(), h.R()])]
        // (they walk among everyone else coming and going, keeping out of their way)
        flow = true
    }

    static func make(_ h: Happenings) -> Happening? {
        let s = h.s
        for k in h.idleTowels().prefix(5) {
            let tw = s.towelsLive[k], rect = Rect(x: tw.x, y: tw.y, w: 5, h: 11), home = P2(tw.x + 2, tw.y + 10)
            let r = h.R(), game: Game = r < 0.45 ? .frisbee : r < 0.8 ? .paddle : .football
            let dist = game == .frisbee ? h.range(20, 30) : game == .paddle ? h.range(9, 12) : h.range(16, 24)
            // where each of them stands, and a few steps behind for fetching a throw that gets away, on open
            // sand off everyone's ways (the ball flies over whatever's between them)
            func free(_ p: P2, _ back: P2) -> [P2]? {
                var out: [P2] = []
                for t in 0...6 {
                    let q = P2(Num.round(p.x + back.x * Double(t)), Num.round(p.y + back.y * Double(t)))
                    if !h.clearBox(q.x - 2, q.y - 2, 5, 5, kinds: [1], walkers: true) { return nil }
                    for dy in -1...1 { for dx in -1...1 { out.append(q + P2(Double(dx), Double(dy))) } }
                }
                return out
            }
            var tries = 0
            while tries < 60 {
                tries += 1
                let cx = Num.round(home.x + h.range(-50, 50))
                if cx < 12 || cx > Double(s.W) - 12 { continue }
                // along the beach (give or take), or up and down it
                var d = P2(12, s.shoreAt(cx + 6) - s.shoreAt(cx - 6))
                d = d / Num.hypot(d.x, d.y)
                let turn = h.R() < 0.3 ? Double.pi / 2 : h.range(-0.5, 0.5)
                d = P2(d.x * cos(turn) - d.y * sin(turn), d.x * sin(turn) + d.y * cos(turn))
                let c = P2(cx, s.shoreAt(cx) + h.range(7, 60))
                let a = P2(Num.round(c.x - d.x * dist / 2), Num.round(c.y - d.y * dist / 2))
                let b = P2(Num.round(c.x + d.x * dist / 2), Num.round(c.y + d.y * dist / 2))
                guard let pa = free(a, d * -1), let pb = free(b, d) else { continue }
                guard let wa = h.route(from: [h.cell(home)], cost: { h.walkCost($0, rect) }, goal: { $0 == h.cell(a) }, limit: 400),
                      let wb = h.route(from: [h.cell(home)], cost: { h.walkCost($0, rect) }, goal: { $0 == h.cell(b) }, limit: 400) else { continue }
                return Catch(h, k, game, [a, b], [h.path(wa.map(h.pt)), h.path(wb.map(h.pt))], pa + pb)
            }
        }
        return nil
    }

    override var describe: String { String(format: "%@ from towel %d at (%.0f, %.0f)", "\(game)", k, spot[0].x, spot[0].y) }
    override func footprint() -> [P2] { along(ways) + patch }
    override func stops() -> [P2] { patch }
    override func begin() {
        h.claimed.insert(k); h.mode[k] = 3
        // (their patch is theirs from the start: nothing else is put down there, nor any walker's way bent over it)
        h.block(patch, true); blockedOn = true
        legs = [Leg(who: 0, pl: ways[0], s: -0.01, v: h.range(2.6, 3.2), hideBefore: true),
                Leg(who: 1, pl: ways[1], s: -2, v: h.range(2.6, 3.2), hideBefore: true)]
        h.log(k, "got up for a game of \(game)")
    }
    private var dist: Double { Num.hypot(spot[1].x - spot[0].x, spot[1].y - spot[0].y) }
    private var flightTime: Double { game == .paddle ? 0.5 : game == .frisbee ? dist / 13 : dist / 15 }
    private var holdTime: Double { game == .paddle ? 0.05 : game == .frisbee ? 1.1 : 1.4 }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come:
            if moveLegs(n) { phase = .play; since = 0; legs = [] }
        case .play:
            if fetching {
                // off after it, and back
                fetch += n.dt * 3 / max(1, missDist)
                if fetch >= 2 { fetching = false; fetch = 0; miss = nil; held = 0 }
                return true
            }
            if u < 0 {
                held += n.dt
                if held >= holdTime {
                    // (it's over once whoever has it decides so)
                    if since > playFor { return finish() }
                    u = 0; held = 0
                    if game != .paddle && h.R() < 0.12 {
                        let dd = (spot[1 - holder] - spot[holder]) / dist
                        miss = spot[1 - holder] + dd * h.range(3, 5.5) + P2(-dd.y, dd.x) * h.range(-1, 1)
                    }
                }
            } else {
                u += n.dt / flightTime
                if u >= 1 {
                    u = -1; holder = 1 - holder
                    if miss != nil { fetching = true; fetch = 0 }
                }
            }
        case .go:
            if moveLegs(n) { h.mode[k] = before; h.claimed.remove(k); phase = .done; return false }
        case .done: return false
        }
        return true
    }
    private var missDist: Double { miss.map { Num.hypot($0.x - spot[holder].x, $0.y - spot[holder].y) } ?? 1 }
    private func finish() -> Bool {
        h.block(patch, false); blockedOn = false
        legs = [Leg(who: 0, pl: h.path(ways[0].pts.reversed()), s: 0, v: h.range(2.6, 3.2)),
                Leg(who: 1, pl: h.path(ways[1].pts.reversed()), s: -2, v: h.range(2.6, 3.2))]
        phase = .go
        return true
    }

    /// where each of them is while they play (the catcher off after a miss)
    private func at(_ j: Int) -> P2 {
        guard fetching, j == holder, let m = miss else { return spot[j] }
        let f = fetch < 1 ? fetch : 2 - fetch
        return spot[j] + (m - spot[j]) * LiveMath.smooth(0, 1, f)
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go: return legFigures(carry: { _ in self.game == .paddle ? RGB(150, 104, 60) : nil }, small: { L in self.kid && L.who == 1 })
        case .play:
            return [0, 1].map { j in
                let p = at(j), o = spot[1 - j], away = fetching && j == holder && fetch < 1
                let dir = away ? atan2(miss!.y - spot[j].y, miss!.x - spot[j].x) : atan2(o.y - p.y, o.x - p.x)
                return Figure(p: P2(Num.round(p.x), Num.round(p.y)), who: j, leg: -1, moving: fetching && j == holder, alpha: 1,
                              carry: game == .paddle ? RGB(150, 104, 60) : nil, small: kid && j == 1, dir: dir)
            }
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        guard phase == .play else { return }
        pen.free()
        let sv = h.now.sv, amt = h.now.amt
        func put(_ p: P2, _ ht: Double) {
            pen.plot(Num.round(p.x + sv.x * ht * 0.5), Num.round(p.y + sv.y * ht * 0.5), Colour.SHADOW, 0.35 * amt / 0.4)
            pen.plot(Num.round(p.x), Num.round(p.y - ht), toy, 1)
            if game == .frisbee { pen.plot(Num.round(p.x) + 1, Num.round(p.y - ht), Colour.mix(toy, Colour.WHITE, 0.3), 1) }
            if game == .football { pen.plot(Num.round(p.x) + 1, Num.round(p.y - ht), Colour.mix(toy, Colour.BLACK, 0.2), 1) }
        }
        if fetching, let m = miss {
            // on the sand where it came down, till it's picked up
            if fetch < 1 { put(m, 0) }
            return
        }
        if u >= 0 {
            let a = spot[holder], b = miss ?? spot[1 - holder]
            let peak = game == .football ? 7.0 : game == .frisbee ? 3.0 : 2.0
            put(a + (b - a) * u, 1 + peak * 4 * u * (1 - u))
        }
    }
}

// MARK: - a splash in the shallows

final class Splash: Happening {
    override var everyday: Bool { true }
    let k: Int, before: UInt8, tw: Towel
    let ways: [PathLine], spots: [P2]
    let kid: Bool
    enum Phase { case come, splash, go, done }
    private var phase = Phase.come
    private let stay: Double

    init(_ h: Happenings, _ k: Int, _ ways: [PathLine], _ spots: [P2], _ kid: Bool) {
        self.k = k; self.ways = ways; self.spots = spots; self.kid = kid
        tw = h.s.towelsLive[k]; before = h.mode[k]
        stay = h.range(20, 55)
        super.init(h)
        party = [Happening.look([tw.r[3], tw.r[1], tw.r[2]]), Happening.look([h.R(), h.R(), h.R()])]
        flow = true
    }

    /// a way from the towel down into the shallows, knee deep and clear of anyone swimming there
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s
        for k in h.idleTowels().prefix(5) {
            let tw = s.towelsLive[k], rect = Rect(x: tw.x, y: tw.y, w: 5, h: 11)
            guard let pts = h.seaRoute(from: P2(tw.x + 2, tw.y + 10), allow: rect),
                  let wet = pts.firstIndex(where: { s.T[h.cell($0)] == 0 }) else { continue }
            let end = min(pts.count - 1, wet + 3)
            let a = pts[end]
            guard h.openSea(a), h.openSea(a + P2(0, -3)) else { continue }
            let first = h.path(Array(pts[0...end]))
            let two = h.R() < 0.6, b = a + P2(h.R() < 0.5 ? 3 : -3, 1)
            if two && h.openSea(b) {
                return Splash(h, k, [first, h.path(Array(pts[0...end]) + [b])], [a, b], h.R() < 0.7)
            }
            return Splash(h, k, [first], [a], false)
        }
        return nil
    }
    override var describe: String { String(format: "from towel %d into the sea at (%.0f, %.0f)", k, spots[0].x, spots[0].y) }
    override func footprint() -> [P2] { along(ways) + spots.flatMap { [$0, $0 + P2(0, -3)] } }
    override func stops() -> [P2] { spots }
    override func begin() {
        h.claimed.insert(k); h.mode[k] = 3
        legs = ways.enumerated().map { j, w in
            var L = Leg(who: j, pl: w, s: j == 0 ? -0.01 : -2, v: h.range(4, 5), hideBefore: true)
            if j > 0 { L.follows = 0 }
            return L
        }
        h.log(k, kid && spots.count > 1 ? "took their child down for a splash in the shallows" : "ran down for a quick dip")
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come: if moveLegs(n) { phase = .splash; since = 0 }
        case .splash:
            if since > stay {
                legs = ways.enumerated().map { j, w in
                    var L = Leg(who: j, pl: h.path(w.pts.reversed()), s: j == 0 ? 0 : -2, v: h.range(3.4, 4.2))
                    if j > 0 { L.follows = 0 }
                    return L
                }
                // (whoever's further out goes first, so nobody passes anyone)
                phase = .go
            }
        case .go: if moveLegs(n) { h.mode[k] = before; h.claimed.remove(k); phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go:
            return legFigures(small: { L in self.kid && L.who == 1 }).map { f in var g = f; if h.s.T[h.cell(f.p)] == 0 { g.afloat = nil }; return g }
        case .splash:
            return spots.enumerated().map { j, p in
                // bobbing about, jumping the little waves
                let bob = sin(h.now.t * 2.2 + Double(j) * 1.7 + seed) > 0.6 ? -1.0 : 0
                return Figure(p: p + P2(0, bob), who: j, leg: -1, moving: true, alpha: 0.999, carry: nil, small: kid && j == 1)
            }
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        guard phase == .splash || phase == .come || phase == .go else { return }
        // spray kicked up round anyone in the water
        pen.free()
        let foam = h.s.colFoam, fr = (t * 5).rounded(.down)
        for f in figures() where h.s.T[h.cell(f.p)] == 0 {
            for j in 0..<5 {
                let r = Noise.hash2(Double(j) + fr, Double(f.who), seed)
                if r < (phase == .splash ? 0.6 : 0.3) {
                    let ang = r * 40, d = 1.5 + Noise.hash2(fr, Double(j) + 9, seed) * 1.5
                    pen.plotW(Num.round(f.p.x + cos(ang) * d), Num.round(f.p.y + sin(ang) * d * 0.7), Colour.mix(foam, Colour.WHITE, 0.5), 0.95)
                }
            }
        }
    }
}
