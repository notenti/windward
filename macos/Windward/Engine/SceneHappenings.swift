// The happenings the director chooses from (SceneEvents), each a short story that starts, plays out and ends:
//
//   surge           now and then a bigger wave runs much further up the sand, soaking a towel or two, and a
//                   pair of flip-flops floats off as it goes back
//   gust            the wind takes an empty towel down the beach; its owner runs out of the sea after it, brings
//                   it back, lays it out again and goes back in. Or it takes someone's umbrella: they jump up,
//                   chase it down the sand, bring it back and put it up again
//   squall          a shower blows through: the sky darkens, it pours for a minute or two, and it passes
//   honu            a green sea turtle swims in, hauls itself up the sand to bask a while, and goes back
//   rescue          the lifeguard runs down with a rescue board to a swimmer in trouble and brings them in
//   canoe           a crew carries an outrigger canoe down the beach, launches it and paddles out
//   castle          a child digs a sandcastle by the water, bit by bit, until a wave knocks it down
//   fisher          someone wades along the shallows casting a throw net, at dawn and in the evening
//   helicopter      a tour helicopter flies over, its shadow sweeping the beach under it
//
// (People arriving at the beach and leaving it aren't among them: the crowd sends them, see Happenings.flow.)
//
// Each one finds its place when it starts (where there's room, and a way to it clear of everything else) and
// keeps to it; the director never starts two whose ways would meet, nor two big ones at once.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

extension Happenings {
    static func allKinds() -> [Kind] {
        [
            Kind(name: "surge", gap: (180, 480), big: true, weight: { h in h.daytime && h.s.B["surf"].num ?? 0 > 0 ? 0.25 : 0 }, make: Surge.make),
            Kind(name: "gust", gap: (240, 720), big: false, weight: { h in h.daytime && h.now.crowd > 0.2 ? 0.6 * h.now.wind : 0 },
                 make: { h in (h.R() < 0.6 ? Blowaway.make(h) : nil) ?? Gust.make(h) }),
            Kind(name: "squall", gap: (2400, 6000), big: true, weight: { h in h.daytime && h.rainy && h.now.rain < 0.05 && h.now.fog < 0.1 ? 0.12 : 0 }, make: Squall.make),
            Kind(name: "honu", gap: (900, 2400), big: false, weight: { h in h.turtles && h.now.lights < 0.6 ? (h.now.hour > 15 ? 0.4 : 0.2) : 0 }, make: Honu.make),
            Kind(name: "rescue", gap: (900, 2700), big: true, weight: { h in h.daytime && h.s.lifeguard != nil && h.now.crowd > 0.3 ? 0.15 : 0 }, make: Rescue.make),
            Kind(name: "canoe", gap: (1200, 3000), big: true, weight: { h in h.hawaiian && h.daytime && h.now.hour > 7 && h.now.hour < 17.5 ? 0.2 : 0 }, make: Canoe.make),
            Kind(name: "castle", gap: (600, 1500), big: false, weight: { h in h.daytime && h.now.crowd > 0.3 ? 0.25 : 0 }, make: Sandcastle.make),
            Kind(name: "fisher", gap: (1500, 3600), big: false,
                 weight: { h in h.warm && h.now.lights < 0.5 && (h.now.hour < 10 || h.now.hour > 16) ? 0.3 : 0 }, make: Fisher.make),
            Kind(name: "catch", gap: (40, 150), big: false, weight: { h in h.daytime && h.now.crowd > 0.15 && h.now.rain < 0.05 ? 0.7 : 0 }, make: Catch.make, everyday: true),
            Kind(name: "dip", gap: (30, 120), big: false,
                 weight: { h in h.daytime && h.now.crowd > 0.15 && h.now.hour > 8.5 && h.now.hour < 18 && h.now.rain < 0.05 ? 0.8 : 0 }, make: Splash.make, everyday: true),
            Kind(name: "helicopter", gap: (900, 2400), big: true, weight: { h in h.hawaiian && h.daytime ? 0.2 : 0 }, make: Heli.make),
        ] + signatureKinds()
    }

    var daytime: Bool { now.lights < 0.3 }
    /// Hawaii: the real beaches
    var hawaiian: Bool { s.site != nil }
    /// warm water, where people fish with throw nets
    var warm: Bool { hawaiian }
    /// where turtles come ashore
    var turtles: Bool { hawaiian || s.B["animals"]["basking"].truthy || s.B["animals"]["monk"].truthy }
    /// where showers blow through
    var rainy: Bool { hawaiian || (s.B["wx"]["rain"].num ?? 0) > 0 }

    /// Is the box all on screen, every pixel of one of `kinds`, with nothing put down there or next to it, nobody
    /// staying about, nothing a happening has put down, (and, if `walkers`, off the beach walkers' ways)?
    func clearBox(_ x0: Double, _ y0: Double, _ w: Int, _ hgt: Int, kinds: Set<UInt8>, walkers: Bool) -> Bool {
        let X0 = Int(Num.round(x0)), Y0 = Int(Num.round(y0))
        if X0 < 1 || Y0 < 1 || X0 + w >= s.W - 1 || Y0 + hgt >= s.H - 1 { return false }
        for y in Y0..<(Y0 + hgt) { for x in X0..<(X0 + w) {
            let i = y * s.W + x
            if !kinds.contains(s.T[i]) || s.over[i] != 0 || avoid[i] != 0 || blocked[i] != 0 || strollNear[i] != 0 || laneNear[i] != 0 { return false }
            if s.T[i] == 1 && occNear[i] != 0 { return false }
            if walkers && courseNear[i] != 0 { return false }
        } }
        return true
    }

    /// Like clearBox for sand, but towels that aren't out (and nobody's busy with) don't count: it says which
    /// they are, to be kept away while something passes over their place; none if it isn't clear.
    func clearOfAllButTowels(_ x0: Double, _ y0: Double, _ w: Int, _ hgt: Int) -> [Int]? {
        let X0 = Int(Num.round(x0)), Y0 = Int(Num.round(y0)), c = now.crowd
        if X0 < 1 || Y0 < 1 || X0 + w >= s.W - 1 || Y0 + hgt >= s.H - 1 { return nil }
        var hold = Set<Int>()
        for y in Y0..<(Y0 + hgt) { for x in X0..<(X0 + w) {
            let i = y * s.W + x
            if s.T[i] != 1 || s.over[i] != 0 || avoid[i] != 0 || blocked[i] != 0 || strollNear[i] != 0 || laneNear[i] != 0 || occNearBare[i] != 0 { return nil }
            let k = Int(towelNear[i])
            if k >= 0 {
                let tw = s.towelsLive[k]
                if claimed.contains(k) || mode[k] >= 2 || (mode[k] == 0 && tw.vis <= c) { return nil }
                hold.insert(k)
            }
        } }
        return Array(hold)
    }
    /// each pixel on or next to a towel's place: which towel (-1: none)
    var towelNear: [Int16] { towelMaps.near }
    /// pixels next to anything put down but the towels
    var occNearBare: [UInt8] { towelMaps.bare }

    /// Will no beach walker come within r of any of these places at about the time given (seconds from now)?
    func walkersClear(_ pts: [(P2, Double)], r: Double) -> Bool {
        for (wi, wk) in s.walkers.enumerated() where s.walkerOn[wi] {
            for (p, at) in pts {
                for k in -2...3 {
                    let tau = at + Double(k) * 0.5, x = s.wrapX(wk.x0 + wk.vx * (now.t + tau)), y = wk.path ? wk.y : s.courses[wk.course].at(x)
                    if !y.isNaN && abs(x - p.x) < r && abs(y + 1 - p.y) < r { return false }
                }
            }
        }
        return true
    }

    /// the water's edge furthest down the screen (up the sand) between two columns
    func shoreMax(_ a: Double, _ b: Double) -> Double {
        var m = 0.0, x = a
        while x <= b { m = max(m, s.shoreAt(x)); x += 1 }
        return m.rounded(.up)
    }

    /// how far up the sand the swash runs at x just now (as the shader draws it)
    func swash(_ x: Double) -> Double { max(0, 1.5 + 1.8 * sin(now.t * 0.9 + x * 0.035) + now.tide * 2.2) }
    /// is a pixel open sea (not a river, nor under a pier, nor where someone or something is)?
    func openSea(_ p: P2) -> Bool { let i = cell(p); return s.T[i] == 0 && s.isRiv[i] == 0 && s.over[i] == 0 && avoidFixed[i] == 0 && s.nearRock[i] == 0 && !swimmerNear(p) }
}

// MARK: - a bigger wave

final class Surge: Happening {
    let x0: Double, x1: Double, reach: Double, slipX: Double, slipC: RGB
    static let RISE = 2.4, HOLD = 1.0, FALL = 3.6, DRY = 50.0
    override var big: Bool { true }

    init(_ h: Happenings, _ x0: Double, _ x1: Double) {
        self.x0 = x0; self.x1 = x1; reach = h.range(6, 11); slipX = h.range(x0 + 6, x1 - 6); slipC = CLOTH[Int((h.R() * Double(CLOTH.count)).rounded(.down))]
        super.init(h)
    }
    /// a stretch of open beach, sand all along the water's edge
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W)
        for _ in 0..<30 {
            let w = h.range(26, 54), a = (h.range(0.08, 0.92) * W - w / 2).rounded(.down)
            if a < 2 || a + w > W - 2 { continue }
            var ok = 0, n = 0, x = a
            while x <= a + w {
                n += 1
                let y = s.shoreAt(x)
                if y + 12 < Double(s.H) && s.T[h.cell(P2(x, y + 2))] == 1 && s.T[h.cell(P2(x, y + 12))] == 1 { ok += 1 }
                x += 1
            }
            if Double(ok) > Double(n) * 0.9 { return Surge(h, a, a + w) }
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f), %.0f wide", (x0 + x1) / 2, h.s.shoreAt((x0 + x1) / 2), x1 - x0) }
    override func step(_ n: Happenings.Now) -> Bool {
        let was = since
        since += n.dt
        // at its height: whoever's towel it ran up over finds it soaked
        if was < Surge.RISE && since >= Surge.RISE {
            let c = h.now.crowd
            for (k, tw) in h.s.towelsLive.enumerated() where h.towelOut(k, c) && tw.x + 4 >= x0 && tw.x <= x1 {
                let x = Colour.clamp(tw.x + 2, x0, x1)
                if h.s.shoreAt(x) + reachAt(x) >= tw.y { h.log(k, "a big wave ran up the sand and soaked their towel") }
            }
        }
        return since < Surge.RISE + Surge.HOLD + Surge.FALL + Surge.DRY
    }

    /// Is its water running up over p just now (as far up as it gets, while it's at its height)?
    func over(_ p: P2) -> Bool {
        guard p.x >= x0 && p.x <= x1, since > Surge.RISE * 0.6, since < Surge.RISE + Surge.HOLD + Surge.FALL * 0.3 else { return false }
        return h.s.shoreAt(p.x) + reachAt(p.x) * extent >= p.y - 1
    }
    /// how far past the shore it gets at x (a rounded tongue, a little ragged)
    private func reachAt(_ x: Double) -> Double {
        let u = Colour.clamp((x - x0) / (x1 - x0), 0, 1)
        return reach * pow(sin(Double.pi * u), 0.6) * (0.75 + 0.5 * Noise.vnoise(x * 0.12, seed, 7))
    }
    /// how far it has run up (0 to 1)
    private var extent: Double {
        let S = LiveMath.smooth, a = Surge.RISE, b = a + Surge.HOLD
        return since < a ? S(0, a, since) : since < b ? 1 : 1 - S(b, b + Surge.FALL, since)
    }

    override func draw(_ t: Double, _ pen: Pens) {
        let s = h.s, e = extent, b = Surge.RISE + Surge.HOLD
        let dry = 1 - LiveMath.smooth(b, b + Surge.FALL + Surge.DRY, since)
        for xi in Int(x0)...Int(x1) {
            let x = Double(xi), sy = Double(s.shore[xi]).rounded(.up), run = h.swash(x), r = reachAt(x)
            // the sand it soaked, drying out
            let wetTo = since < Surge.RISE ? r * e : r
            var y = sy + run.rounded(.down)
            while y < sy + wetTo { if s.T[h.cell(P2(x, y))] == 1 { pen.towel(x, y, s.colWet, 0.5 * dry) }; y += 1 }
            // the water itself, and the foam at its edge
            let front = r * e
            if front > run + 0.5 {
                y = sy + run.rounded(.down)
                while y < sy + front - 1 {
                    if s.T[h.cell(P2(x, y))] == 1 {
                        pen.towel(x, y, s.WC[0], 0.55)
                        if Noise.hash2(x, y + (t * 3).rounded(.down), seed) < 0.18 { pen.towel(x, y, s.colFoam, 0.6) }
                    }
                    y += 1
                }
                if s.T[h.cell(P2(x, sy + front - 1))] == 1 { pen.towel(x, sy + front - 1, s.colFoam, 0.9) }
            }
        }
        // a pair of flip-flops lifted off the sand, carried down with it and off into the shallows
        if since > Surge.RISE * 0.8 {
            let xi = Int(slipX), sy = Double(s.shore[xi]), top = reachAt(slipX) * 0.8
            let gone = since - b - Surge.FALL
            let y = gone < 0 ? sy + top * min(1, e + 0.2) : sy - gone * 0.7
            let a = gone < 0 ? 1 : max(0, 1 - gone / 10)
            if a > 0 {
                for (dx, dy) in [(0.0, 0.0), (2.0, 1.0)] {
                    let p = P2(slipX + dx + sin(t * 0.8 + dx) * 0.6, y + dy)
                    if s.T[h.cell(p)] == 1 { pen.towel(p.x, p.y, slipC, a); pen.towel(p.x, p.y + 1, slipC, a) }
                    else { pen.free(); pen.plotW(p.x, p.y, slipC, a) }
                }
            }
        }
    }
}

// MARK: - the wind takes a towel

final class Gust: Happening {
    let k: Int, tw: Towel, before: UInt8
    let flight: PathLine, land: P2
    var chase: PathLine, back: PathLine, swim: PathLine
    enum Phase { case fly, fetch, spread, swim, done }
    private var phase = Phase.fly
    private var rows = 11.0
    /// got it, and bringing it back
    private var carrying = false

    init(_ h: Happenings, _ k: Int, _ flight: PathLine, _ chase: PathLine, _ back: PathLine, _ swim: PathLine) {
        self.k = k; tw = h.s.towelsLive[k]; before = h.mode[k]
        self.flight = flight; land = flight.pts[flight.pts.count - 1]
        self.chase = chase; self.back = back; self.swim = swim
        super.init(h)
        party = [Happening.look([tw.r[3], tw.r[1], tw.r[2]])]
    }

    /// an empty towel out on the sand, room downwind for it to blow to, and a way for its owner from the sea to
    /// it, back to the towel's place, and back into the sea
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, c = h.now.crowd
        var empty: [Int] = []
        for (k, tw) in s.towelsLive.enumerated() where !h.claimed.contains(k) {
            let m = h.mode[k], shown = m >= 2 || (m == 0 && tw.vis <= c)
            let lying = (tw.r[0] < 0.8 || h.lounging.contains(k)) && m != 3
            if shown && !lying { empty.append(k) }
        }
        guard !empty.isEmpty else { return nil }
        let k = empty[Int((h.R() * Double(empty.count)).rounded(.down))], tw = s.towelsLive[k]
        let dir: Double = h.R() < 0.5 ? -1 : 1, rect = Rect(x: tw.x, y: tw.y, w: 5, h: 11)
        let from = P2(tw.x + 2, tw.y + 5)
        // downwind across the sand, drifting a little, coming down somewhere clear of everything else
        let dist = h.range(24, 42), drift = h.range(-5, 5)
        let to = P2(from.x + dir * dist, from.y + drift)
        guard h.clearBox(to.x - 3, to.y - 2, 7, 5, kinds: [1], walkers: false) else { return nil }
        var pts: [P2] = []
        for j in 0...Int(dist) {
            let u = Double(j) / dist, p = P2(from.x + dir * Double(j), from.y + drift * u)
            if s.T[h.cell(p)] != 1 { return nil }
            pts.append(p)
        }
        let fl = h.path(pts, reach: 1)
        // the owner: out of the sea, after it, back with it, and in again
        guard let sea = h.seaRoute(from: to, allow: nil),
              let back = h.route(from: [h.cell(to)], cost: { h.walkCost($0, rect) }, goal: { $0 == h.cell(P2(tw.x + 2, tw.y + 1)) }),
              let swim = h.seaRoute(from: P2(tw.x + 2, tw.y + 9), allow: rect) else { return nil }
        return Gust(h, k, fl, h.path(sea.reversed()), h.path(back.map(h.pt)), h.path(swim))
    }
    override var describe: String { String(format: "towel %d at (%.0f, %.0f) to (%.0f, %.0f)", k, tw.x, tw.y, land.x, land.y) }
    override func footprint() -> [P2] { along([flight, chase, back, swim]) + [P2(tw.x + 2, tw.y + 5)] }
    override func begin() {
        h.claimed.insert(k); h.mode[k] = 1
        legs = [Leg(who: 0, pl: chase, s: -1, v: h.range(4.5, 5.5), seaStart: 6, hideBefore: true)]
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .fly:
            // the owner comes running as soon as it goes
            _ = moveLegs(n)
            if since > 4.5 { phase = .fetch }
        case .fetch:
            if moveLegs(n) {
                if carrying { rows = 0; phase = .spread; since = 0 }
                else { carrying = true; legs = [Leg(who: 0, pl: back, s: 0, v: h.range(3, 3.6))] }
            }
        case .spread:
            rows = min(11, rows + n.dt * 4.5)
            if rows >= 11 {
                // back as it was (but nobody on it: they're off for a swim)
                let v = tw.vis, c = h.now.crowd
                h.mode[k] = before == 2 ? 2 : (v <= c && !(tw.r[0] < 0.8 && v < c * 0.85) ? 0 : 3)
                legs = [Leg(who: 0, pl: swim, s: 0, v: h.range(2.8, 3.4), seaEnd: 6, hideAfter: true)]
                phase = .swim
            }
        case .swim:
            if moveLegs(n) { h.claimed.remove(k); phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .fly, .fetch, .swim: return legFigures(carry: { _ in self.carrying && self.phase == .fetch ? self.tw.fab[0] : nil })
        case .spread: return [Figure(p: P2(tw.x + 2, tw.y + 1 + max(0, (rows - 2).rounded(.down))), who: 0, leg: -1, moving: false, alpha: 1, carry: nil)]
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        let f0 = tw.fab[0], f1 = tw.fab[1]
        switch phase {
        case .fly:
            // tumbling along, flapping, its shadow on the sand
            let u = min(1, since / 4.5), p = pathAt(flight, flight.L * (1 - (1 - u) * (1 - u))).p
            let hop = abs(sin(since * 3.1)) * 4 * (1 - u), flap = Int((t * 8).rounded(.down)) % 2
            for dx in -1...1 { pen.towel(p.x + Double(dx) + 1, p.y + 1, Colour.SHADOW, 0.25) }
            for (dx, dy) in flap == 0 ? [(-2, 0), (-1, 0), (0, 0), (1, 0), (-1, -1), (0, -1), (1, 1)] : [(-1, -1), (0, -1), (1, -1), (-1, 0), (0, 0), (2, 0), (0, 1)] {
                pen.towel(p.x + Double(dx), p.y - hop + Double(dy), (dx + dy) % 2 == 0 ? f0 : f1, 1)
            }
        case .fetch:
            // lying crumpled where it came down, until it's picked up
            if !carrying {
                for (dx, dy) in [(-2, 0), (-1, 0), (0, 0), (1, 0), (-1, -1), (0, -1), (0, 1), (1, 1)] { pen.towel(land.x + Double(dx), land.y + Double(dy), (dx + dy) % 2 == 0 ? f0 : f1, 1) }
            }
        case .spread: Outing.towel(tw, rows, pen)
        default: break
        }
        super.draw(t, pen)
    }
}

// MARK: - the wind takes an umbrella

final class Blowaway: Happening {
    let k: Int, tw: Towel, u: Umbrella, before: UInt8
    let flight: PathLine, land: P2, chase: PathLine, back: PathLine, stand: P2
    enum Phase { case fly, fetch, plant, done }
    private var phase = Phase.fly
    private var carrying = false, open = 0.0

    private init(_ h: Happenings, _ k: Int, _ flight: PathLine, _ chase: PathLine, _ back: PathLine, _ stand: P2) {
        self.k = k; tw = h.s.towelsLive[k]; u = tw.umb!; before = h.mode[k]
        self.flight = flight; land = flight.pts[flight.pts.count - 1]; self.chase = chase; self.back = back; self.stand = stand
        super.init(h)
        party = [Happening.look([tw.r[3], tw.r[1], tw.r[2]])]
    }

    /// someone lying under their umbrella, room downwind for it to roll to, and a way for them after it and back
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, c = h.now.crowd
        let under = s.towelsLive.indices.filter { k in
            let tw = s.towelsLive[k], m = h.mode[k]
            return tw.umb != nil && h.towelOut(k, c) && !h.claimed.contains(k) && !h.gearBusy.contains(k) && !h.goingHome.contains(k)
                && (tw.r[0] < 0.8 || h.lounging.contains(k)) && m != 3
        }
        guard !under.isEmpty else { return nil }
        let k = under[Int((h.R() * Double(under.count)).rounded(.down))], tw = s.towelsLive[k], u = tw.umb!
        // downwind across the sand, coming down somewhere clear (a few goes at finding where)
        let from = P2(u.cx, u.cy)
        var found: [P2]? = nil
        tries: for _ in 0..<6 {
            let dir: Double = h.R() < 0.5 ? -1 : 1, dist = h.range(24, 40), drift = h.range(-4, 4)
            let to = P2(from.x + dir * dist, from.y + drift)
            guard h.clearBox(to.x - 3, to.y - 3, 7, 7, kinds: [1], walkers: false) else { continue }
            var pts: [P2] = []
            for j in 0...Int(dist) {
                let p = P2(from.x + dir * Double(j), from.y + drift * Double(j) / dist)
                if s.T[h.cell(p)] != 1 { continue tries }
                pts.append(p)
            }
            found = pts; break
        }
        guard let pts = found, let to = pts.last else { return nil }
        // (their place is the towel and the umbrella's patch beside it; they stand by the pole to put it up
        // again, as when they first came)
        let rect = Rect(x: u.cx - u.r, y: u.cy - u.r, w: u.r * 2 + 3, h: max(u.r * 2 + 1, u.r + 9)), stand = P2(u.cx + 1, u.cy + 2)
        guard let chase = h.route(from: [h.cell(P2(tw.x + 2, tw.y + 1))], cost: { h.walkCost($0, rect) }, goal: { $0 == h.cell(to) }, limit: 400),
              let back = h.route(from: [h.cell(to)], cost: { h.walkCost($0, rect) }, goal: { $0 == h.cell(stand) }, limit: 400) else { return nil }
        return Blowaway(h, k, h.path(pts, reach: 1), h.path(chase.map(h.pt)), h.path(back.map(h.pt)), stand)
    }
    override var describe: String { String(format: "the umbrella of towel %d at (%.0f, %.0f) to (%.0f, %.0f)", k, u.cx, u.cy, land.x, land.y) }
    override func footprint() -> [P2] { along([flight, chase, back]) + [stand] }
    override func begin() {
        // up off the towel and after it
        h.claimed.insert(k); h.gearBusy.insert(k); h.mode[k] = 3
        legs = [Leg(who: 0, pl: chase, s: 0, v: h.range(4.2, 5.2))]
        h.log(k, "the wind took their umbrella down the beach")
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .fly:
            _ = moveLegs(n)
            if since > 4 { phase = .fetch }
        case .fetch:
            if moveLegs(n) {
                if carrying { phase = .plant; since = 0 }
                else { carrying = true; legs = [Leg(who: 0, pl: back, s: 0, v: h.range(3, 3.6))] }
            }
        case .plant:
            open = min(1, open + n.dt / 2.5)
            if open >= 1 {
                // back under it
                h.mode[k] = before; h.claimed.remove(k); h.gearBusy.remove(k)
                h.log(k, "they caught it, brought it back and put it up again")
                phase = .done; return false
            }
        case .done: return false
        }
        return true
    }

    override func giveUp() -> Bool {
        h.mode[k] = before; h.claimed.remove(k); h.gearBusy.remove(k)
        h.noteSpot("umbrella of towel \(k) back", "stuck")
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .fly, .fetch:
            var out = legFigures()
            if carrying { for i in out.indices { out[i].pole = u.fab[0] } }
            return out
        case .plant: return [Figure(p: stand, who: 0, leg: -1, moving: false, alpha: 1, carry: nil)]
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        let sv = h.now.sv, amt = h.now.amt
        // whatever else they brought stays where it was
        var rest = tw; rest.umb = nil
        pen.free()
        Outing.gear(rest, 1, sv, amt, pen.towel, above: pen.plot)
        var only = tw; only.chair = nil; only.board = nil
        switch phase {
        case .fly:
            // bowling along on its rim, spinning, hopping, its shadow on the sand
            let w = min(1, since / 4), p = pathAt(flight, flight.L * (1 - (1 - w) * (1 - w))).p
            let hop = abs(sin(since * 2.6)) * 3 * (1 - w), spin = since * 9
            for dx in -2...2 { pen.towel(p.x + Double(dx), p.y + 2, Colour.SHADOW, 0.25) }
            for dy in -2...2 { for dx in -3...3 where dx * dx + dy * dy * 2 <= 9 {
                let seg = Int((Num.mod(atan2(Double(dy), Double(dx)) + spin, 6.283) / 6.283 * 6).rounded(.down)) % 2
                pen.plot(p.x + Double(dx), p.y - hop + Double(dy), seg == 0 ? u.fab[0] : u.fab[1], 1)
            } }
        case .fetch:
            // tipped over on the sand where it came down, till it's picked up
            if !carrying {
                for dx in -3...3 { pen.plot(land.x + Double(dx), land.y, abs(dx) % 2 == 0 ? u.fab[0] : u.fab[1], 1) }
                for dx in -2...2 { pen.plot(land.x + Double(dx), land.y - 1, Colour.mix(dx % 2 == 0 ? u.fab[1] : u.fab[0], Colour.BLACK, 0.12), 1) }
                pen.plot(land.x + 4, land.y + 1, RGB(90, 70, 50), 1)
            }
        case .plant: Outing.gear(only, open, sv, amt, pen.towel, above: pen.plot)
        default: break
        }
        pen.own("beachgoers")
        super.draw(t, pen)
    }
}

// MARK: - a passing shower

final class Squall: Happening {
    let up = 45.0, hold: Double, down = 60.0
    override var big: Bool { true }
    override init(_ h: Happenings) { hold = h.range(70, 160); super.init(h) }
    /// (as the sky darkens, those who'd rather not sit it out pack up)
    override func begin() { h.showerComing() }
    static func make(_ h: Happenings) -> Happening? { Squall(h) }
    override var describe: String { String(format: "for %.0f s", up + hold + down) }
    override func step(_ n: Happenings.Now) -> Bool { since += n.dt; return since < up + hold + down }
    override func draw(_ t: Double, _ pen: Pens) {}
    override func weather(_ t: Double) -> (clouds: Double, rain: Double, grey: Double, dark: Double)? {
        let e = LiveMath.smooth(0, up, since) * (1 - LiveMath.smooth(up + hold, up + hold + down, since))
        // the rain comes in behind the cloud, and stops before it clears
        let r = LiveMath.smooth(up * 0.6, up, since) * (1 - LiveMath.smooth(up + hold, up + hold + down * 0.6, since))
        return (0.85 * e, 1.3 * r, 0.3 * e, 1 - 0.24 * e)
    }
}

// MARK: - a turtle comes ashore

final class Honu: Happening {
    let way: PathLine, landAt: Double, box: Rect, foot: Footing
    let rest: Double, ph: Double
    enum Phase { case come, bask, go, done }
    private var phase = Phase.come
    private var s = 0.0

    init(_ h: Happenings, _ way: PathLine, _ landAt: Double, _ box: Rect, _ foot: Footing) {
        self.way = way; self.landAt = landAt; self.box = box; self.foot = foot; rest = h.range(180, 420); ph = h.R() * 6.28
        super.init(h)
    }
    /// somewhere a few pixels up the sand, with room all round, off the walkers' ways, and open sea in front
    static func make(_ h: Happenings) -> Happening? {
        let sc = h.s, W = Double(sc.W)
        // right at the water's edge, half in the wash (where the beach walkers hardly ever go)
        for xi in Array(stride(from: Int(W * 0.06), to: Int(W * 0.94), by: 2)).shuffledBy(h) {
            let x = Double(xi), sy = h.shoreMax(x - 5, x + 5), y = sy - 1 + (h.R() < 0.5 ? 0 : 1)
            guard h.clearBox(x - 5, y - 6, 11, 12, kinds: [0, 1], walkers: false),
                  let foot = h.footing(Box(x0: x - 5, y0: y - 6, x1: x + 5, y1: y + 5)) else { continue }
            var pts: [P2] = [], ok = true
            var yy = sy - 16
            while yy <= y {
                // open sea in each column down to its own water's edge (the rest is the sand the box has cleared)
                for dx in [-3.0, 0, 3] where yy < sc.shoreAt(x + dx).rounded(.down) && !h.openSea(P2(x + dx, yy)) { ok = false }
                if !ok { break }
                pts.append(P2(x, yy)); yy += 1
            }
            if !ok { continue }
            return Honu(h, h.path(pts, reach: 1), 13, Rect(x: x - 5, y: y - 6, w: 11, h: 12), foot)
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", box.x + 7, box.y + box.h - 7) }
    override func footprint() -> [P2] { along([way]) + [P2(box.x + 7, box.y + box.h - 6)] }
    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        // swims in (waiting offshore till the walkers will step round it), hauls itself slowly up the sand; and back
        let v = s < landAt ? 3.5 : 0.7
        switch phase {
        case .come:
            // (far enough out that its shell is clear of the water's edge)
            if s >= landAt - 9 && !h.putDown(foot) { return true }
            s = min(way.L, s + v * n.dt)
            if s >= way.L { phase = .bask; since = 0 }
        case .bask:
            if since > rest { phase = .go }
        case .go:
            s = max(0, s - (s < landAt ? 3.5 : 0.7) * n.dt)
            if s <= 0 { if !h.pickUp(foot) { return true }; phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func draw(_ t: Double, _ pen: Pens) {
        pen.own("honu")
        let p = pathAt(way, s).p, inSea = s < landAt
        // facing up the beach as it comes and rests, down it as it goes
        let ang = phase == .go ? -Double.pi / 2 : Double.pi / 2, ca = cos(ang), sa = sin(ang)
        let paddle = phase == .bask ? 0 : sin(t * (inSea ? 4 : 2) + ph)
        let breath = phase == .bask && sin(t * 0.25 + ph) > 0.92 ? 0.6 : 0
        let a = inSea ? Colour.clamp(s / 6, 0, 1) * 0.8 : 1
        for yy in -5...5 { for xx in -5...5 {
            let u = Double(xx) * ca + Double(yy) * sa, v = -Double(xx) * sa + Double(yy) * ca, sh = (u / 2.8) * (u / 2.8) + (v / 2.2) * (v / 2.2)
            var c: RGB? = nil
            if sh < 1 { c = sh < 0.25 ? RGB(110, 112, 70) : Num.mod(Num.round(u) + Num.round(v), 2) != 0 ? RGB(84, 88, 56) : RGB(66, 70, 44) }
            else if u > 2.5 && u < 4.2 + breath && abs(v) < 0.9 { c = RGB(150, 142, 108) }
            else if u > 0.3 + paddle * 0.5 && u < 1.8 + paddle * 0.5 && abs(v) > 2 && abs(v) < 3.8 { c = RGB(128, 120, 90) }
            else if u > -3.2 && u < -2 && abs(v) > 1 && abs(v) < 2.3 { c = RGB(128, 120, 90) }
            if let c { inSea ? pen.plotW(p.x + Double(xx), p.y + Double(yy), c, a) : pen.plot(p.x + Double(xx), p.y + Double(yy), c, 1) }
        } }
    }
}

// MARK: - the lifeguard brings a swimmer in

final class Rescue: Happening {
    let si: Int, run: PathLine, home: PathLine, back: PathLine
    enum Phase { case out, tow, rest, back, done }
    private var phase = Phase.out
    override var big: Bool { true }
    // (the scene stops drawing the swimmer a little before the guard takes them over: it draws its swimmers
    // before the happenings move on, so it only sees the change a frame later)
    override var swimmer: Int { phase == .out && !near(16) ? -1 : si }
    override var troubled: Int { phase == .out ? si : -1 }
    override var takes: Bather? { Bather(kind: .swimmer, i: si) }
    /// the guard is nearly there
    private var close: Bool { near(15) }
    private func near(_ d: Double) -> Bool { phase != .out || (legs.first.map { $0.s > run.L - d } ?? false) }

    init(_ h: Happenings, _ si: Int, _ run: PathLine, _ home: PathLine, _ back: PathLine) {
        self.si = si; self.run = run; self.home = home; self.back = back
        super.init(h)
        let sw = h.s.swimmers[si]
        party = [Beachgoer(hair: HAIR[Int((h.R() * 4).rounded(.down))], skin: SKIN[Int((h.R() * 5).rounded(.down))], shirt: RGB(214, 58, 48)),
                 Beachgoer(hair: sw.hair, skin: sw.skin, shirt: CLOTH[Int((h.R() * Double(CLOTH.count)).rounded(.down))])]
    }
    /// a swimmer not far from the tower, with a clear run from the tower to the water and open sea out to them
    static func make(_ h: Happenings) -> Happening? {
        guard let lg = h.s.lifeguard else { return nil }
        let front = P2(lg.x + 3, lg.y - 2)
        let all = h.s.swimmers
        // (on their own: nobody else in the water right by them for the guard to bump into)
        let list = all.indices.filter { i in
            let sw = all[i]
            return h.bathShown(Bather(kind: .swimmer, i: i)) && sw.board == nil && Num.hypot(sw.x - front.x, sw.y - front.y) < 140
                && !all.indices.contains { j in j != i && Num.hypot(all[j].x - sw.x, all[j].y - sw.y) < 12 }
                && !h.s.snorkelers.contains { Num.hypot($0.x - sw.x, $0.y - sw.y) < 16 + $0.drift * 8 }
        }
        for si in list.shuffledBy(h) {
            let sw = h.s.swimmers[si], P = P2(sw.x, sw.y + 1)
            guard let land = h.seaRoute(from: front, allow: nil) else { return nil }
            // out across open water to them (past anyone else in it)
            let E = land[land.count - 1], d = Num.hypot(P.x - E.x, P.y - E.y)
            if d < 3 { continue }
            var swim: [P2] = [], ok = true
            for j in 1...Int(d) {
                let q = E + (P - E) * (Double(j) / d), i = h.cell(q)
                if h.s.T[i] != 0 || h.s.over[i] != 0 || (Num.hypot(q.x - P.x, q.y - P.y) > 7 && h.avoid[i] != 0) { ok = false; break }
                swim.append(q)
            }
            if !ok { continue }
            let out = land + swim
            // (and later the swimmer goes back out the same way)
            return Rescue(h, si, h.path(out), h.path(out.reversed()), h.path(out))
        }
        return nil
    }
    override var describe: String { String(format: "swimmer %d at (%.0f, %.0f)", si, h.s.swimmers[si].x, h.s.swimmers[si].y) }
    override func footprint() -> [P2] { along([run]) }
    override func begin() { legs = [Leg(who: 0, pl: run, s: 0, v: 4.8)] }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .out:
            if moveLegs(n) { legs = [Leg(who: 0, pl: home, s: 0, v: 2.4), Leg(who: 1, pl: home, s: -3, v: 2.4, follows: 0)]; phase = .tow; since = 0 }
        case .tow:
            if moveLegs(n) { phase = .rest; since = 0 }
        case .rest:
            // a minute on the sand by the tower, then back in (more carefully)
            if since > 20 { legs = [Leg(who: 1, pl: back, s: 0, v: 2.6)]; phase = .back; since = 0 }
        case .back:
            if moveLegs(n) { phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .out, .tow, .back:
            var f = legFigures(carry: { L in L.who == 0 ? RGB(242, 200, 64) : nil }, board: { L in L.who == 0 ? RGB(242, 200, 64) : nil })
            if phase == .out && close { f.append(Figure(p: pathAt(run, run.L).p, who: 1, leg: -1, moving: false, alpha: 0.999, carry: nil, afloat: .swim(.tread))) }
            // the guard waits at the water's edge while they go back in
            if phase == .back { f.append(Figure(p: pathAt(home, home.L).p + P2(2, 0), who: 0, leg: -1, moving: false, alpha: 1, carry: RGB(242, 200, 64))) }
            return f
        case .rest:
            let p = pathAt(home, home.L).p
            return [Figure(p: p, who: 0, leg: -1, moving: false, alpha: 1, carry: RGB(242, 200, 64)), Figure(p: p + P2(-4, 0), who: 1, leg: -1, moving: false, alpha: 1, carry: nil)]
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        // until the guard gets there, the swimmer waves for help
        if phase == .out && !near(16) {
            let sw = h.s.swimmers[si], x = sw.x + sin(t * 0.3 + sw.ph) * 3, y = sw.y + sin(t * 0.9 + sw.ph) * 1.2
            pen.own("swimmer waving")
            if Num.mod((t * 3).rounded(.down), 2) != 0 { pen.plotW(x + 1, y - 2, sw.skin, 1) } else { pen.plotW(x - 1, y - 2, sw.skin, 1) }
        }
        super.draw(t, pen)
    }
}

extension Array where Element == Int {
    /// in an order of the director's choosing
    func shuffledBy(_ h: Happenings) -> [Int] {
        var a = self
        for j in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(j, Int((h.R() * Double(j + 1)).rounded(.down))) }
        return a
    }
}

// MARK: - an outrigger canoe launched off the beach

final class Canoe: Happening {
    let x: Double, y0: Double, shore: Double, yEnd: Double
    let crew: [Beachgoer]
    /// towels whose places it passes over, kept away till it's gone by
    var held: [Int] = []
    private var y: Double
    enum Phase { case carry, launch, paddle, done }
    private var phase = Phase.carry
    private var waiting = 0.0
    /// seen a gap in the walkers, and going across their way
    private var crossing = false
    override var big: Bool { true }
    static let LEN = 16.0

    init(_ h: Happenings, _ x: Double, _ y0: Double, _ shore: Double, _ yEnd: Double) {
        self.x = x; self.y0 = y0; self.shore = shore; self.yEnd = yEnd; y = y0
        crew = (0..<6).map { _ in Happening.look([h.R(), h.R(), h.R()]) }
        super.init(h)
    }
    /// a lane from the back of the sand straight down to the water, clear of everything, and open sea out
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W)
        let cols = Array(stride(from: Int(W * 0.06), to: Int(W * 0.94), by: 2)).shuffledBy(h)
        for xi in cols {
            let x = Double(xi), sy = Double(s.shore[xi]), back = Double(s.sandEnd[xi])
            if back - sy < Canoe.LEN + 12 { continue }
            let y0 = back - Canoe.LEN - 2
            guard let hold = h.clearOfAllButTowels(x - 7, sy + 2, 11, Int(back - sy) - 3) else { continue }
            // out to sea as far as the top of the scene, or 60 pixels
            var yy = sy - 1, ok = true
            while yy > max(-1, sy - 60) {
                for dx in [-5.0, 0.0, 1.0] where !h.openSea(P2(x + dx, yy)) { ok = false; break }
                if !ok { break }
                yy -= 1
            }
            if !ok { continue }
            let c = Canoe(h, x, y0, sy, yy - Canoe.LEN)
            c.held = hold
            return c
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", x, shore) }
    override func begin() { for k in held { h.claimed.insert(k); h.mode[k] = 1 } }
    private func letGo() { for k in held { h.claimed.remove(k); h.mode[k] = 0 }; held = [] }
    override func footprint() -> [P2] { stride(from: yEnd, through: y0 + Canoe.LEN, by: 2).flatMap { [P2(x - 5, $0), P2(x, $0), P2(x + 4, $0)] } }

    /// riding surfers coming along the waves near the canoe in the next few seconds
    private func surfersNear() -> Bool {
        for (fi, sf) in h.s.surfers.enumerated() where sf.ride && h.s.riderOn[fi] {
            for k in 0...10 { let sx = h.s.rider(fi, h.now.t + Double(k) * 0.5).x; if abs(sx - x) < 12 { return true } }
        }
        return false
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .carry:
            // down the sand, a few steps at a time; across the walkers' way only once there's a gap
            let next = y - 2.2 * n.dt
            let band = stride(from: next - 2, through: next + Canoe.LEN, by: 2).flatMap { yy in [P2(x - 7, yy), P2(x - 2, yy), P2(x + 4, yy)] }
            let onWay = band.contains(where: { h.courseNear[h.cell($0)] != 0 })
            if !onWay { crossing = false }
            if onWay && !crossing && waiting < 90 {
                // all the way it'll go, all the while it takes to get across (and then it doesn't stop till it's over)
                let cross = stride(from: next - 44, through: next + Canoe.LEN, by: 2).map { P2(x - 2, $0) }
                if !h.walkersClear(stride(from: 0.0, through: 18, by: 3).flatMap { at in cross.map { ($0, at) } }, r: 9) { waiting += n.dt; return true }
                crossing = true
            }
            y = next
            // all the way into the water before stopping to climb in (off the walkers' way)
            if y + Canoe.LEN + 1 < shore { phase = .launch; since = 0; letGo() }
        case .launch:
            // in up to their knees, everyone climbs in, and off through the waves once there's a gap in the surfers
            if since > 2.5 && (!surfersNear() || since > 40) { phase = .paddle; since = 0 }
        case .paddle:
            y -= min(5, 1 + since * 2) * n.dt
            if y <= yEnd { phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func draw(_ t: Double, _ pen: Pens) {
        pen.own("canoe")
        let inSea = phase != .carry, fade = phase == .paddle && y - yEnd < 20 && yEnd > 0 ? (y - yEnd) / 20 : 1
        func put(_ px: Double, _ py: Double, _ c: RGB, _ a: Double = 1) { inSea ? pen.plotW(px, py, c, a * fade) : pen.plot(px, py, c, a) }
        // the hull, the float (ama) off its left side, and the two booms (iako) joining them
        for k in 0..<Int(Canoe.LEN) {
            let yy = y + Double(k), end = k == 0 || k == Int(Canoe.LEN) - 1
            put(x, yy, end ? RGB(150, 40, 30) : RGB(120, 34, 28)); if !end { put(x + 1, yy, RGB(150, 46, 36)) }
        }
        for k in 3..<13 { put(x - 5, y + Double(k), RGB(210, 196, 170)) }
        for b in [4.0, 11.0] { for dx in -4...(-1) { put(x + Double(dx), y + b, RGB(96, 72, 48)) } }
        // the crew: carrying it down, three each side; then sitting in it, paddling in time
        let stroke = Num.mod((t * 2.4).rounded(.down), 2) != 0
        for (j, b) in crew.enumerated() {
            let along = 2 + Double(j) * 2.4
            if phase == .carry {
                let side: Double = j % 2 == 0 ? 3 : -7, py = y + along + (Num.mod((t * 4 + Double(j)).rounded(.down), 2) != 0 ? 0.5 : 0)
                pen.plot(x + side, py - 1, b.hair, 1); pen.plot(x + side, py, b.shirt, 1); pen.plot(x + side + (side > 0 ? -1 : 1), py, b.skin, 1)
            } else {
                put(x, y + along, b.hair); put(x + 1, y + along, b.skin, 0.9)
                if phase == .paddle { put(stroke == (j % 2 == 0) ? x + 3 : x - 2, y + along + 1, h.s.colFoam, 0.7) }
            }
        }
        // a wake behind as it goes
        if phase == .paddle { for k in 1...5 { put(x + (Noise.hash2(Double(k), (t * 6).rounded(.down), seed) - 0.5) * 2, y + Canoe.LEN + Double(k), h.s.colFoam, 0.6 - Double(k) * 0.1) } }
    }
}

// MARK: - a sandcastle

/// A child from one of the towels comes down to the damp sand with a bucket, builds a castle bit by bit and
/// goes back to their family. The castle stands, whether or not they're still about, till the sea knocks it
/// down: a bigger wave running up over it, the tide coming up to it, or, by the end of an hour or so, a wave
/// that does. A wave that comes while it's being built knocks it down there and then, and the child goes back.
final class Sandcastle: Happening {
    let c: P2, buildFor: Double, standFor: Double, towel: Int
    let comeWay: PathLine, goWay: PathLine
    var foot: Footing! = nil
    enum Phase { case come, build, go, stand, wash, lump, done }
    private var phase = Phase.come
    private var stage = 0
    private let bucket: RGB

    /// the child's still about it (on their way down, building, or going back): their family doesn't go home yet
    var childOut: Bool { phase == .come || phase == .build || phase == .go || !legs.isEmpty && legs.contains { $0.s < $0.pl.L } }
    /// standing there, nobody about it: not something happening
    override var lingering: Bool { phase == .stand }

    init(_ h: Happenings, _ c: P2, _ come: PathLine, _ go: PathLine, _ towel: Int) {
        self.c = c; comeWay = come; goWay = go; self.towel = towel
        buildFor = h.range(240, 480); standFor = h.range(2400, 4200)
        bucket = [RGB(214, 58, 48), RGB(47, 134, 200), RGB(242, 200, 64), RGB(63, 163, 122)][Int((h.R() * 4).rounded(.down))]
        super.init(h)
        party = [Happening.look([h.R(), h.R(), h.R()])]
    }
    /// One built earlier, standing already (as the day's picked up): nobody about it, and some of its hour gone.
    static func standing(_ h: Happenings) -> Sandcastle? {
        guard let made = make(h, standing: true) as? Sandcastle else { return nil }
        made.phase = .stand; made.since = h.range(0, made.standFor * 0.6)
        return made
    }
    /// a patch of damp sand just up from the water, off the walkers' ways, with a child's towel not far off
    static func make(_ h: Happenings) -> Happening? { make(h, standing: false) }
    private static func make(_ h: Happenings, standing: Bool) -> Happening? {
        let s = h.s, W = Double(s.W), crowd = h.now.crowd
        var tries = 0
        for xi in Array(stride(from: Int(W * 0.06), to: Int(W * 0.94), by: 2)).shuffledBy(h) {
            // (from the water's edge furthest up the sand across its width: the shore is ragged)
            let x = Double(xi), sy = h.shoreMax(x - 9, x + 5)
            // (well away from any other castle: the walkers' ways bend round each, and one bend at a time is plenty)
            if h.outings.contains(where: { ($0 as? Sandcastle).map { abs($0.c.x - x) < 30 } ?? false }) { continue }
            // the castle (and a pixel round it), and where the child kneels beside it, some way up from the water:
            // where nobody's way crosses it if there's such a place, else where the walkers' ways can bend round it
            // (and above where the swash runs up to just now: the tide may come up to it later, but not straight away)
            var spot: (y: Double, foot: Footing)? = nil
            let lowest = Int((3.3 + 2.2 * max(0, h.now.tide) + 3).rounded(.up))
            for dy in Array(stride(from: lowest, through: 34, by: 2)).shuffledBy(h) {
                let y = sy + Double(dy)
                let A = h.clearBox(x - 5, y - 4, 11, 7, kinds: [1], walkers: false), B = h.clearBox(x - 9, y - 2, 4, 4, kinds: [1], walkers: false)
                let F = A && B ? h.footing(Box(x0: x - 9, y0: y - 4, x1: x + 5, y1: y + 2)) : nil
                if let F { spot = (y, F); break }
            }
            guard let (y, foot) = spot else { continue }
            tries += 1
            if tries > 8 { break }
            let kneel = P2(x - 7, y)
            // (one that's stood a while: up out of the swash, or the next wave would have had it)
            if standing {
                guard h.s.shoreAt(x) + h.swash(x) < y - 3, h.putDown(foot) else { continue }
                let still = PathLine(pts: [kneel], cum: [0], L: 0)
                let made = Sandcastle(h, P2(x, y), still, still, -1)
                made.foot = foot
                return made
            }
            // home: the nearest towel that's out, or else off the edge of the scene
            var best: (Int, Double)? = nil
            for (k, tw) in s.towelsLive.enumerated() where (h.mode[k] >= 2 || (h.mode[k] == 0 && tw.vis <= crowd)) && !h.claimed.contains(k) && h.plan(k).kid && !h.goingHome.contains(k) {
                let d = Num.hypot(tw.x + 2 - x, tw.y + 5 - y)
                if d < 110 && d < (best?.1 ?? 1e9) { best = (k, d) }
            }
            var way: [Int]? = nil
            if let (k, _) = best {
                let tw = s.towelsLive[k], rect = Rect(x: tw.x, y: tw.y, w: 5, h: 11)
                // (round the castle's patch, not across it: they'll walk back this way once it's built)
                let W = s.W
                way = h.route(from: [h.cell(P2(tw.x + 2, tw.y + 10))], cost: { i in
                    let px = Double(i % W), py = Double(i / W)
                    if px >= x - 5 && px <= x + 5 && py >= y - 4 && py <= y + 2 { return nil }
                    return h.walkCost(i, rect)
                }, goal: { $0 == h.cell(kneel) }, limit: 300)
            }
            var made: Sandcastle? = nil
            if let w = way { made = Sandcastle(h, P2(x, y), h.path(w.map(h.pt)), h.path(w.reversed().map(h.pt)), best!.0) }
            else if let r = h.exitRoute(from: kneel, allow: nil) { made = Sandcastle(h, P2(x, y), h.path(r.reversed()), h.path(r), -1) }
            if let made { made.foot = foot; return made }
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", c.x, c.y) }
    /// the child's way down, and the whole patch the castle and the child take up (not just its middle: anyone
    /// passing must keep clear of all of it)
    override func footprint() -> [P2] {
        // (once the child's gone back, only the castle's own patch: nobody needs to keep off the way they came by)
        let patch = foot?.cells ?? [c, c + P2(-7, 0)]
        return childOut ? along([comeWay]) + patch : patch
    }
    override func begin() {
        if phase == .come {
            legs = [Leg(who: 0, pl: comeWay, s: -0.01, v: h.range(2.6, 3.2), hideBefore: true)]
            if towel >= 0 { h.log(towel, "their child went down to build a sandcastle") }
        }
    }

    /// the sea up over it: a bigger wave running up the sand, or the swash with the tide in
    private var seaHere: Bool {
        h.s.shoreAt(c.x) + h.swash(c.x) >= c.y - 2 || h.outings.contains { ($0 as? Surge)?.over(c) ?? false }
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come:
            // the walkers go round the patch before the child kneels there
            let L = legs[0]
            if L.pl.L - L.s < 12 && !h.putDown(foot) { return true }
            if moveLegs(n) { phase = .build; since = 0 }
        case .build:
            stage = min(5, 1 + Int(since / buildFor * 5))
            let washed = seaHere
            if since > buildFor || washed { legs = [Leg(who: 0, pl: goWay, s: 0, v: h.range(2.6, 3.2), hideAfter: true)]; phase = washed ? .wash : .go; since = 0 }
            if washed {
                Happenings.trace?(String(format: "%6.1f   (the sea took the castle %@ while it was being built)", h.now.t, describe))
                if towel >= 0 { h.log(towel, "a wave knocked their child's sandcastle down before it was done") }
            }
        case .go:
            if moveLegs(n) {
                phase = .stand; since = 0
                if towel >= 0 { h.log(towel, "their child finished the sandcastle and came back") }
            }
        case .stand:
            if seaHere || since > standFor {
                Happenings.trace?(String(format: "%6.1f   (the sea took the castle %@ after %.0f s)", h.now.t, describe, since))
                if towel >= 0 && h.stories[towel] != nil { h.log(towel, "the sea took their child's sandcastle") }
                phase = .wash; since = 0
            }
        case .wash:
            // (a child who was building it goes back meanwhile)
            if !legs.isEmpty && moveLegs(n) { legs = [] }
            if since > 6 { phase = .lump; since = 0 }
        case .lump:
            if !legs.isEmpty && moveLegs(n) { legs = [] }
            if since > 60 && legs.isEmpty { if !h.pickUp(foot) { return true }; phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go: return legFigures(carry: { _ in self.bucket }, small: { _ in true })
        case .wash, .lump: return legs.isEmpty ? [] : legFigures(carry: { _ in self.bucket }, small: { _ in true })
        case .build:
            // kneeling, digging: bobbing over the sand
            let bob = Num.mod((h.now.t * 2.5).rounded(.down), 2) != 0 ? 0.0 : 1.0
            return [Figure(p: c + P2(-7, bob - 1), who: 0, leg: -1, moving: false, alpha: 1, carry: nil, small: true)]
        default: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        let s = h.s, L = s.colSandLight, D = s.colSandDark, M = s.colWet
        pen.own("sandcastle")
        func put(_ dx: Double, _ dy: Double, _ col: RGB, _ a: Double = 1) { pen.plot(c.x + dx, c.y + dy, col, a) }
        switch phase {
        case .build, .go, .stand:
            let st = phase == .build ? stage : 5
            if st >= 1 { for (dx, dy) in [(-1, 0), (0, 0), (1, 0), (0, -1)] { put(Double(dx), Double(dy), dy < 0 ? L : D) } }
            if st >= 2 { for (dx, dy) in [(-2, 1), (-1, 1), (0, 1), (1, 1), (2, 1), (2, 0), (-2, 0)] { put(Double(dx), Double(dy), D) } }
            if st >= 3 { put(-1, -1, L); put(-1, -2, L); put(1, -1, L); put(1, -2, L); put(0, -1, D) }
            if st >= 4 { for dx in -3...3 { put(Double(dx), 2, Colour.mix(D, Colour.BLACK, 0.1)) }; put(-3, 1, D); put(3, 1, D); put(-3, 0, L); put(3, 0, L) }
            if st >= 5 {
                // a moat round it, and a flag on top
                put(-4, 2, M); put(4, 2, M); put(-4, 1, M); put(4, 1, M); put(-4, 0, M); put(4, 0, M)
                put(0, -3, RGB(214, 58, 48))
            }
            // the bucket beside it, and sand flying while it's dug
            put(4, -2, bucket); put(4, -1, Colour.mix(bucket, Colour.BLACK, 0.3))
            if phase == .build && Noise.hash2((t * 3).rounded(.down), 1, seed) < 0.5 { put(-5 + Noise.hash2((t * 3).rounded(.down), 2, seed) * 2, -2, L) }
        case .wash:
            // a wave over it: water and foam, and it slumps
            let f = since / 6
            for dy in -3...2 { for dx in -5...5 where Double(dy) < -3 + 6 * min(1, f * 2) {
                pen.towel(c.x + Double(dx), c.y + Double(dy), Noise.hash2(Double(dx), Double(dy) + (t * 4).rounded(.down), seed) < 0.3 ? s.colFoam : s.WC[0], 0.6 * (1 - max(0, f - 0.5) * 2))
            } }
            for dx in -3...3 { put(Double(dx), 0, D); put(Double(dx), 1, D) }; if f < 0.5 { put(0, -1, L) }
        case .lump:
            let a = 1 - since / 60
            for dx in -3...3 { put(Double(dx), 0, Colour.mix(D, M, 0.4), a); if abs(dx) < 3 { put(Double(dx), 1, D, a) } }
        default: break
        }
        super.draw(t, pen)
    }
}

// MARK: - a throw-net fisherman

final class Fisher: Happening {
    let come: PathLine, wade: PathLine, go: PathLine
    let casts: [Double]
    enum Phase { case come, wade, cast, go, done }
    private var phase = Phase.come
    private var ws = 0.0, next = 0, catchFish = false

    init(_ h: Happenings, _ come: PathLine, _ wade: PathLine, _ go: PathLine) {
        self.come = come; self.wade = wade; self.go = go
        casts = [0.2, 0.5, 0.8].map { $0 * wade.L + h.range(-4, 4) }
        super.init(h)
        party = [Beachgoer(hair: HAIR[Int((h.R() * 3).rounded(.down))], skin: SKIN[2 + Int((h.R() * 3).rounded(.down))], shirt: [RGB(240, 238, 230), RGB(60, 70, 90), RGB(180, 60, 50)][Int((h.R() * 3).rounded(.down))])]
    }
    /// a stretch of shallows along the shore, open water out in front for each cast, and a way in and out
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W), len = h.range(45, 70)
        let starts = Array(stride(from: Int(W * 0.06), to: Int(W * 0.94 - len), by: 4)).shuffledBy(h)
        for xs in starts {
            let dir: Double = h.R() < 0.5 ? 1 : -1, xa = Double(xs)
            var pts: [P2] = [], ok = true, x = xa
            while x <= xa + len {
                let p = P2(x, Num.round(s.shoreAt(x) - 3))
                // knee deep, and the cast lands in open water ahead
                if !h.openSea(p) || !h.openSea(p + P2(0, -8)) || !h.openSea(p + P2(-4, -8)) || !h.openSea(p + P2(4, -8)) { ok = false; break }
                pts.append(p); x += 1
            }
            if !ok { continue }
            if dir < 0 { pts.reverse() }
            let a = pts[0], b = pts[pts.count - 1]
            let sa = P2(a.x, s.shoreAt(a.x) + 3), sb = P2(b.x, s.shoreAt(b.x) + 3)
            guard s.T[h.cell(sa)] == 1, s.T[h.cell(sb)] == 1, let inn = h.exitRoute(from: sa, allow: nil), let out = h.exitRoute(from: sb, allow: nil) else { continue }
            return Fisher(h, h.path(inn.reversed() + [a]), h.path(pts, reach: 3), h.path([b] + out))
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", wade.pts[wade.pts.count / 2].x, wade.pts[wade.pts.count / 2].y) }
    override func footprint() -> [P2] { along([come, wade, go]) + along([wade]).map { $0 + P2(0, -8) } }
    override func begin() { legs = [Leg(who: 0, pl: come, s: -0.01, v: h.range(2.4, 3), hideBefore: true)] }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come: if moveLegs(n) { phase = .wade; since = 0 }
        case .wade:
            ws = min(wade.L, ws + 1.1 * n.dt)
            if next < casts.count && ws >= casts[next] { phase = .cast; since = 0; catchFish = h.R() < 0.5 }
            else if ws >= wade.L { legs = [Leg(who: 0, pl: go, s: 0, v: h.range(2.4, 3), hideAfter: true)]; phase = .go }
        case .cast:
            if since > 9 { next += 1; phase = .wade }
        case .go: if moveLegs(n) { phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go: return legFigures()
        case .wade, .cast: return [Figure(p: pathAt(wade, ws).p, who: 0, leg: -1, moving: phase == .wade, alpha: 0.999, carry: nil)]
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        guard phase == .cast || phase == .wade else { return }
        let p = pathAt(wade, ws).p, b = party[0]
        // waist deep: his body shows through the water, and in a cast his arms go up and the net flies out
        pen.plotW(p.x, p.y, b.shirt, 0.6)
        guard phase == .cast else { return }
        let net = RGB(226, 224, 214)
        if since < 1.2 { pen.plotW(p.x - 1, p.y - 2, b.skin, 1); pen.plotW(p.x + 1, p.y - 2, b.skin, 1); return }
        let S = LiveMath.smooth
        // it opens as it falls, sinks, and is hauled back in
        let open = S(1.2, 2.2, since), sink = S(2.2, 3.5, since), haul = S(4, 8, since)
        let centre = p + P2(0, -8) * (1 - haul) + P2(0, -1) * haul, r = 6 * open * (1 - haul * 0.85)
        let a = 0.75 - 0.35 * sink + 0.2 * haul
        if r > 0.5 {
            var ang = 0.0
            while ang < Double.pi * 2 { pen.plotW(centre.x + cos(ang) * r, centre.y + sin(ang) * r * 0.8, net, a); ang += 0.9 / max(1, r) }
            if open < 1 { pen.plotW(centre.x, centre.y, net, 0.4) }
        }
        // the line back to his hand, and sometimes a fish flashing in it as it comes in
        pen.plotW(p.x, p.y - 2, b.skin, 1)
        if catchFish && haul > 0.6 && Num.mod((t * 6).rounded(.down), 2) != 0 { pen.plotW(centre.x, centre.y, RGB(220, 230, 236), 1) }
    }
}

// MARK: - a tour helicopter

final class Heli: Happening {
    let a: P2, b: P2, v: Double, L: Double, body: RGB
    override var big: Bool { true }
    init(_ h: Happenings, _ a: P2, _ b: P2) {
        self.a = a; self.b = b; v = h.range(24, 34); L = Num.hypot(b.x - a.x, b.y - a.y)
        body = [RGB(236, 236, 232), RGB(196, 40, 40), RGB(40, 80, 150), RGB(30, 32, 38)][Int((h.R() * 4).rounded(.down))]
        super.init(h)
    }
    /// in at one side, along the coast, and out at the other
    static func make(_ h: Happenings) -> Happening? {
        let W = Double(h.s.W), H = Double(h.s.H), left = h.R() < 0.5
        let y0 = h.range(H * 0.15, H * 0.75), y1 = y0 + h.range(-H * 0.25, H * 0.25)
        let a = P2(left ? -30 : W + 30, y0), b = P2(left ? W + 30 : -30, Colour.clamp(y1, 20, H - 20))
        return Heli(h, a, b)
    }
    override var describe: String { String(format: "from (%.0f, %.0f) to (%.0f, %.0f)", a.x, a.y, b.x, b.y) }
    override func step(_ n: Happenings.Now) -> Bool { since += n.dt; return since * v < L + 40 }
    override func draw(_ t: Double, _ pen: Pens) {}

    override func drawAir(_ t: Double, _ pen: Pens) {
        let u = (b - a) / L, p = a + u * min(L, since * v), side = P2(-u.y, u.x)
        // its shadow on the ground below, as far off as it flies high
        let sv = h.now.sv, sh = p + P2(sv.x * Scene.ALT.heli, sv.y * Scene.ALT.heli)
        func shape(_ o: P2, _ col: (Double) -> RGB, _ alpha: Double) {
            for k in -2...2 { for w in -1...1 where abs(k) + abs(w) < 3 { pen.plot(o.x + u.x * Double(k) + side.x * Double(w), o.y + u.y * Double(k) + side.y * Double(w), col(Double(k)), alpha) } }
            for k in 3...7 { pen.plot(o.x - u.x * Double(k), o.y - u.y * Double(k), col(-9), alpha) }
            pen.plot(o.x - u.x * 7 + side.x, o.y - u.y * 7 + side.y, col(-9), alpha)
        }
        shape(sh, { _ in Colour.SHADOW }, Scene.airShade(Scene.ALT.heli))
        shape(p, { k in k >= 2 ? RGB(70, 96, 120) : k <= -9 ? Colour.mix(self.body, Colour.BLACK, 0.3) : self.body }, 1)
        // the rotor, a blur going round
        let ang = t * 23
        for k in -5...5 where k != 0 {
            let c = cos(ang), s = sin(ang)
            pen.plot(p.x + c * Double(k), p.y + s * Double(k), RGB(40, 40, 44), 0.55)
        }
    }
}
