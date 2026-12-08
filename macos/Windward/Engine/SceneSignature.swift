// Happenings that belong to particular beaches, each something that beach is known for. They happen only
// where the coast lists them under "happenings" in coasts.json (see Happenings.local):
//
//   torchdive   Kāʻanapali: at sunset a cliff diver runs along Puʻu Kekaʻa (Black Rock) lighting its torches
//               one by one, throws a lei into the sea and dives off after it
//   showtime    Waikīkī: before Friday's fireworks people walk down to the water's edge to watch, phones up,
//               and drift home once they're over
//   rigging     Hoʻokipa: late in the morning, as the surfers hand the break over to them, windsurfers carry
//               their gear down, rig their sails on the sand, wade in and sail out through the waves
//   kiting      Kailua: kitesurfers lay their kites out on the sand, launch them into the trade wind, and ride out
//   kayakline   Lanikai: at sunrise a guided tour carries its kayaks down in single file and paddles out in a line
//               towards the Mokulua islands
//   wedding     Napili (and other sunset beaches): a just-married couple and their photographer at the water's
//               edge in the last of the light, posing this way and that while the photographer moves around them
//   drumcircle  Mākena: on Sunday afternoons people gather in a ring on the sand to drum into the sunset, a few
//               dancing in the middle, a fire spinner once it's dark enough
//   honuwatch   Hanauma: a few snorkelers from the beach swim out to where a turtle's grazing and float round it,
//               watching, before swimming back
//   contest     Pipeline: a winter weekend contest day: the judges' tower up at the back of the sand, photographers
//               with long lenses along the water, people watching, a water-patrol jet ski circling past the break
//   riders      Mokulēʻia: a string of horses from the ranch up the road, walked along the water's edge from one
//               end of the beach to the other
//   blowhole    Waiʻānapanapa: a hole in the lava at the water's edge that a bigger wave sends shooting up in a
//               plume of spray, drifting off on the wind
//   closing     Hanauma: near closing time a ranger walks the length of the beach along the water, waving the
//               swimmers in

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

extension Happenings {
    /// A way in off the scene at one end of the beach (either), along the sand `up` pixels from the water's
    /// edge to the other end, and off again.
    func shoreWalk(_ up: Double) -> [P2]? {
        let W = Double(s.W)
        var xs: [Int] = []
        for x in stride(from: 4, to: s.W - 4, by: 3) { if s.T[cell(P2(Double(x), s.shoreAt(Double(x)) + up))] == 1 { xs.append(x) } }
        guard let a = xs.first, let b = xs.last, b - a > Int(W * 0.3) else { return nil }
        var pts: [P2] = []
        for x in stride(from: a, through: b, by: 2) {
            // (following the line of the beach, not every scallop the waves leave in it)
            let ys = stride(from: -10, through: 10, by: 2).map { s.shoreAt(Double(min(s.W - 1, max(0, x + $0)))) }
            let y = Num.round(max(s.shoreAt(Double(x)), ys.reduce(0, +) / Double(ys.count)) + up)
            if s.T[cell(P2(Double(x), y))] == 1 { pts.append(P2(Double(x), y)) }
        }
        guard let first = pts.first, let last = pts.last else { return nil }
        // (where the sand runs off the side of the scene, in and out that way; else by the way off the beach)
        guard let inWay = first.x < 12 ? [P2(-8, first.y)] : exitRoute(from: first, allow: nil),
              let outWay = last.x > W - 12 ? [P2(W + 8, last.y)] : exitRoute(from: last, allow: nil) else { return nil }
        return R() < 0.5 ? inWay.reversed() + pts + outWay : outWay.reversed() + pts.reversed() + inWay
    }

    static func signatureKinds() -> [Kind] {
        [
            Kind(name: "torchdive", gap: (3600, 3600), big: true,
                 weight: { h in !h.torchDone && h.now.hour > 15 && h.now.lights > 0.12 && h.now.lights < 0.8 ? 6 : 0 }, make: TorchDive.make, local: true),
            Kind(name: "showtime", gap: (3600, 3600), big: false,
                 weight: { h in h.now.showIn > -0.05 && h.now.showIn < 0.4 ? 8 : 0 }, make: Showtime.make, local: true),
            Kind(name: "rigging", gap: (150, 420), big: false,
                 weight: { h in h.now.hour > 10.2 && h.now.hour < 13.5 && h.now.rain < 0.1 ? 1.5 : 0 }, make: Rigging.make, local: true),
            Kind(name: "kiting", gap: (180, 480), big: false,
                 weight: { h in h.now.hour > 10.5 && h.now.hour < 16.5 && h.now.rain < 0.1 ? 1.2 : 0 }, make: { Rigging.make($0, kite: true) }, local: true),
            Kind(name: "kayakline", gap: (1800, 3600), big: true,
                 weight: { h in h.now.rain > 0.2 ? 0 : h.now.hour > 6.2 && h.now.hour < 7.8 ? 6 : h.now.hour > 7.8 && h.now.hour < 10 ? 0.5 : 0 }, make: KayakLine.make, local: true),
            Kind(name: "wedding", gap: (900, 2400), big: false,
                 weight: { h in h.now.hour > 16 && h.now.lights < 0.12 && h.now.rain < 0.05 ? 2 : 0 }, make: Wedding.make, local: true),
            Kind(name: "drumcircle", gap: (7200, 7200), big: false,
                 weight: { h in h.now.weekday == 0 && h.now.hour > 15.5 && h.now.lights < 0.6 && h.now.rain < 0.1 ? 10 : 0 }, make: DrumCircle.make, local: true),
            Kind(name: "honuwatch", gap: (240, 600), big: false,
                 weight: { h in h.now.hour > 7 && h.now.hour < 16 && h.now.rain < 0.2 && h.now.crowd > 0.1 ? 1.5 : 0 }, make: HonuWatch.make, local: true),
            Kind(name: "closing", gap: (3600, 3600), big: false,
                 weight: { h in h.now.hour > 15.55 && h.now.hour < 15.9 && h.now.crowd > 0.02 ? 10 : 0 }, make: Closing.make, local: true),
            Kind(name: "contest", gap: (21600, 21600), big: true,
                 weight: { h in [12, 1, 2].contains(h.now.month) && [5, 6, 0].contains(h.now.weekday) && h.now.hour > 7.8 && h.now.hour < 13 && h.now.rain < 0.3 ? 10 : 0 },
                 make: Contest.make, local: true),
            Kind(name: "riders", gap: (1800, 4200), big: false,
                 weight: { h in (h.now.hour > 8 && h.now.hour < 10.5) || (h.now.hour > 15.5 && h.now.hour < 17.5) ? (h.now.rain < 0.2 ? 2 : 0) : 0 },
                 make: Riders.make, local: true),
            Kind(name: "blowhole", gap: (1, 5), big: false, weight: { _ in 50 }, make: Blowhole.make, local: true),
        ]
    }

    /// The rock's torches where the diver lights them at sunset: none before (in the evening), as many as
    /// they've lit so far while they do, all of them after (and through the night, if the dive was missed).
    func keepTorches() {
        guard s.torchCeremony else { return }
        if now.lights < 0.1 { torchDone = false }
        if let d = outings.first(where: { $0 is TorchDive }) as? TorchDive { s.torchLit = d.lit; return }
        s.torchLit = torchDone || now.lights > 0.9 ? Int.max : 0
    }
}

// MARK: - the torch dive off Black Rock

final class TorchDive: Happening {
    override var big: Bool { true }
    /// the edge of the rock they dive from, and the water below it
    let edge: P2, water: P2
    /// the torches in the order they're lit (furthest from the edge first), and the way along them
    let order: [Int], way: PathLine, stopsAt: [Double]
    enum Phase { case walk, light, offer, dive, swim, done }
    private var phase = Phase.walk
    private var at = 0.0, next = 0
    /// how many torches are lit
    private(set) var lit = 0
    private var leiU = -1.0

    init(_ h: Happenings, _ edge: P2, _ water: P2, _ order: [Int], _ way: PathLine, _ stopsAt: [Double]) {
        self.edge = edge; self.water = water; self.order = order; self.way = way; self.stopsAt = stopsAt
        super.init(h)
        party = [Beachgoer(hair: RGB(28, 22, 20), skin: SKIN[3], shirt: RGB(196, 40, 36))]
    }

    static func make(_ h: Happenings) -> Happening? {
        let s = h.s
        guard let dv = s.diver, !s.rockTorches.isEmpty else { return nil }
        let edge = dv, water = dv + s.diverDir * 10
        // furthest first, ending at the edge
        // (the scene keeps them in that order too, so the first so many are the ones lit)
        s.rockTorches.sort { Num.hypot($0.x - dv.x, $0.y - dv.y) > Num.hypot($1.x - dv.x, $1.y - dv.y) }
        let order = Array(s.rockTorches.indices)
        // in from beyond the first torch (away from the edge), from torch to torch, out to the edge
        let first = s.rockTorches[order[0]]
        var d = first - dv
        let L = Num.hypot(d.x, d.y)
        d = L > 0.5 ? d / L : P2(0, 1)
        var pts = [first + d * 10]
        for k in order { pts.append(s.rockTorches[k] + P2(1, 0)) }
        pts.append(edge)
        // (straight from one to the next, a pixel at a time)
        var line: [P2] = [pts[0]], stopsAt: [Double] = [], run = 0.0
        for j in 1..<pts.count {
            let a = pts[j - 1], b = pts[j], n = max(1, Int(Num.hypot(b.x - a.x, b.y - a.y).rounded(.up)))
            for i in 1...n { line.append(a + (b - a) * (Double(i) / Double(n))) }
            run += Num.hypot(b.x - a.x, b.y - a.y)
            if j < pts.count - 1 { stopsAt.append(run) }
        }
        let cum = s.cumulative(line)
        return TorchDive(h, edge, water, order, PathLine(pts: line, cum: cum, L: cum[cum.count - 1]), stopsAt)
    }
    override var describe: String { String(format: "off the rock at (%.0f, %.0f), %d torches", edge.x, edge.y, order.count) }
    override func footprint() -> [P2] { along([way]) + [water] }
    override func begin() { h.s.torchLit = 0 }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .walk:
            // a quick walk along the rock, a torch of their own held up
            at = min(way.L, at + 3.2 * n.dt)
            if next < stopsAt.count && at >= stopsAt[next] { at = stopsAt[next]; phase = .light; since = 0 }
            else if at >= way.L { phase = .offer; since = 0 }
        case .light:
            // the torch held to the next one's wick a moment, and it catches
            if since > 1.6 { lit = next + 1; next += 1; phase = .walk; since = 0 }
        case .offer:
            // at the edge, arms raised to the sea, a lei thrown down into it
            if since > 3 && leiU < 0 { leiU = 0 }
            if leiU >= 0 { leiU += n.dt / 1.2 }
            if since > 7.5 { phase = .dive; since = 0 }
        case .dive:
            if since > 3.5 { phase = .swim; since = 0 }
        case .swim:
            if since > 14 { phase = .done; h.torchDone = true; return false }
        case .done: return false
        }
        return true
    }

    private var here: P2 { pathAt(way, at).p }

    override func figures() -> [Figure] {
        switch phase {
        case .walk, .light, .offer:
            let p = here, ahead = pathAt(way, min(way.L, at + 2)).p - p
            let dir: Double? = phase == .offer ? -.pi / 2 : abs(ahead.x) + abs(ahead.y) > 0.1 ? atan2(ahead.y, ahead.x) : nil
            return [Figure(p: P2(Num.round(p.x), Num.round(p.y)), who: 0, leg: -1, moving: phase == .walk, alpha: 1, carry: phase == .offer ? nil : RGB(90, 60, 34), dir: dir)]
        default: return []
        }
    }

    /// a torch's flame, and the light round it
    private func flame(_ x: Double, _ y: Double, _ t: Double, _ pen: Pens) {
        let f = Noise.hash2(x, y, (t * 10).rounded(.down))
        for dy in -4...4 { for dx in -4...4 {
            let d = Double(dx * dx + dy * dy)
            if d <= 16 && Colour.bay(x + Double(dx), y - 1 + Double(dy)) < 0.9 * (1 - d / 17) { pen.plot(x + Double(dx), y - 1 + Double(dy), RGB(255, 170, 80), 0.3) }
        } }
        pen.plot(x, y - 1, f < 0.5 ? RGB(255, 210, 90) : RGB(255, 140, 50), 1)
        pen.plot(x, y - 2, f < 0.3 ? RGB(255, 240, 170) : RGB(255, 170, 70), f < 0.7 ? 1 : 0.5)
    }

    override func draw(_ t: Double, _ pen: Pens) {
        let b = party[0]
        pen.own("torch diver")
        super.draw(t, pen)
        pen.free()
        switch phase {
        case .walk, .light:
            // their own torch, held up in front of them
            let p = here
            flame(Num.round(p.x) + 1, Num.round(p.y) - 1, t, pen)
        case .offer:
            let p = P2(Num.round(here.x), Num.round(here.y))
            // arms up
            if since > 1 { pen.plot(p.x - 1, p.y - 1, b.skin, 1); pen.plot(p.x + 1, p.y - 1, b.skin, 1) }
            if leiU >= 0 {
                // the lei arcs down into the sea and floats there
                let u = min(1, leiU), q = p + (water + P2(2, 0) - p) * u + P2(0, -3 * 4 * u * (1 - u))
                let cols = [RGB(250, 210, 60), RGB(240, 90, 60), RGB(250, 240, 220), RGB(240, 140, 180)]
                for (j, o) in [P2(0, 0), P2(1, 0), P2(0, 1), P2(1, 1)].enumerated() {
                    if u < 1 { pen.plot(Num.round(q.x + o.x), Num.round(q.y + o.y), cols[j], 1) } else { pen.plotW(Num.round(q.x + o.x), Num.round(q.y + o.y), cols[j], 0.85) }
                }
            }
        case .dive, .swim:
            let cyc = since
            // the lei floating where it fell
            let lei = water + P2(2, 0) + P2(sin(t * 0.7) * 0.6, 0)
            let fade = phase == .swim ? max(0, 1 - since / 14) : 1
            for (j, o) in [P2(0, 0), P2(1, 0), P2(0, 1), P2(1, 1)].enumerated() {
                pen.plotW(Num.round(lei.x + o.x), Num.round(lei.y + o.y), [RGB(250, 210, 60), RGB(240, 90, 60), RGB(250, 240, 220), RGB(240, 140, 180)][j], 0.85 * fade)
            }
            if phase == .dive {
                if cyc < 1 {
                    // off the edge, arms out, down to the water
                    let p = edge + (water - edge) * (cyc * cyc)
                    pen.plot(Num.round(p.x), Num.round(p.y), b.skin, 1); pen.plot(Num.round(p.x), Num.round(p.y) + 1, b.shirt, 1)
                    if cyc < 0.6 { pen.plot(Num.round(p.x) - 1, Num.round(p.y), b.skin, 1); pen.plot(Num.round(p.x) + 1, Num.round(p.y), b.skin, 1) }
                } else {
                    // the splash, spreading in rings
                    let f = (cyc - 1) / 2.5, rr = 1 + f * 6
                    var a = 0.0
                    while a < 6.28 { pen.plotW(Num.round(water.x + cos(a) * rr), Num.round(water.y + sin(a) * rr * 0.8), RGB(236, 228, 218), 1 - f * 0.7); a += 0.5 / rr }
                    if cyc < 1.6 { for k in 0..<5 { pen.plotW(water.x + Double(k % 3) - 1, water.y - Double(k / 2) - 1, RGB(245, 245, 240), 0.9) } }
                }
            } else {
                // up again, swimming off round the rock
                let p = water + P2(-since * 0.9, -since * 0.2)
                pen.plotW(Num.round(p.x), Num.round(p.y), b.hair, fade); pen.plotW(Num.round(p.x), Num.round(p.y) + 1, b.skin, 0.4 * fade)
            }
        default: break
        }
    }
}

// MARK: - watching the fireworks

final class Showtime: Happening {
    /// each watcher's place on the sand, their way there and back, and how long after the others they come
    let spots: [P2], ways: [PathLine], late: [Double], phone: [Bool]
    /// where the fireworks go up
    let show: P2
    enum Phase { case come, watch, go, done }
    private var phase = Phase.come
    private var stayOn: [Double]

    init(_ h: Happenings, _ spots: [P2], _ ways: [PathLine], _ show: P2) {
        self.spots = spots; self.ways = ways; self.show = show
        late = spots.map { _ in h.range(0, 60) }
        phone = spots.map { _ in h.R() < 0.45 }
        stayOn = spots.map { _ in h.range(5, 60) }
        super.init(h)
        party = spots.map { _ in Happening.look([h.R(), h.R(), h.R()]) }
        // (they come and go like anyone else going to the beach, keeping out of everyone's way as they walk)
        flow = true
    }

    /// places along the water's edge with a clear view out to sea, each with a way in from off the scene
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W), sx = (s.B["fireworks"]["x"].num ?? 0.5) * W
        let show = P2(sx, s.shoreAt(sx) - Double(s.H) * 0.15)
        let want = Int(h.range(10, 18))
        var spots: [P2] = [], ways: [PathLine] = []
        // (keeping clear of whatever else is going on, where nobody's way may cross)
        var busy = Set<Int>()
        for o in h.outings where !o.flow { for p in o.footprint() { for dy in -5...5 { for dx in -5...5 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        for o in h.outings where o.flow { for p in o.stops() { for dy in -3...3 { for dx in -3...3 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        var tries = 0
        while spots.count < want && tries < 200 {
            tries += 1
            // (most near where they go up, a few further along)
            let x = Num.round(Colour.clamp(sx + h.range(-0.35, 0.35) * W * (h.R() < 0.7 ? 0.6 : 1), 8, W - 8))
            // (by the water if there's room, else further up the sand, off the beach walkers' ways)
            let p = P2(x, Num.round(s.shoreAt(x) + h.range(5, 16 + Double(tries) / 4)))
            if spots.contains(where: { abs($0.x - p.x) < 4 && abs($0.y - p.y) < 4 }) { continue }
            guard h.clearBox(p.x - 2, p.y - 2, 5, 5, kinds: [1], walkers: true),
                  let out = h.exitRoute(from: p, allow: nil), !out.contains(where: { busy.contains(h.cell($0)) }) else { continue }
            spots.append(p); ways.append(h.path(out.reversed()))
        }
        return spots.count < 5 ? nil : Showtime(h, spots, ways, show)
    }
    override var describe: String { String(format: "%d watching, from (%.0f, %.0f)", spots.count, spots[0].x, spots[0].y) }
    override func footprint() -> [P2] { along(ways) }
    override func stops() -> [P2] { spots }
    override func begin() {
        legs = ways.enumerated().map { j, w in Leg(who: j, pl: w, s: -late[j] * 3, v: h.range(2.4, 3.2), hideBefore: true) }
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come:
            // (once they're all there, or the show's begun and everyone's on their way)
            if moveLegs(n) { phase = .watch; since = 0 }
        case .watch:
            // till it's over, then each in their own time
            let over = n.showIn.isNaN || -n.showIn > (h.s.B["fireworks"]["for"].num ?? 0.3)
            if over {
                if legs.allSatisfy({ $0.s >= $0.pl.L }) {
                    legs = ways.enumerated().map { j, w in Leg(who: j, pl: h.path(w.pts.reversed()), s: -stayOn[j] * 3, v: h.range(2.4, 3.2), hideAfter: true) }
                }
                phase = .go
            }
        case .go:
            if moveLegs(n) { phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go:
            return legFigures().map { f in
                // (standing at their place, before they set off home, they face the sea)
                var g = f
                if phase == .go && legs[f.leg].s <= 0 { g.dir = atan2(show.y - f.p.y, show.x - f.p.x); g.moving = false }
                return g
            }
        case .watch:
            return spots.enumerated().map { j, p in Figure(p: p, who: j, leg: -1, moving: false, alpha: 1, carry: nil, dir: atan2(show.y - p.y, show.x - p.x)) }
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        // phones held up to film it, their screens glowing
        guard phase == .watch || phase == .go, !(h.now.showIn.isNaN) else { return }
        let on = h.now.showIn < 0.01
        pen.free()
        for (j, p) in spots.enumerated() where phone[j] && on {
            if phase == .go && legs[j].s > 0 { continue }
            let d = show - p, L = Num.hypot(d.x, d.y), u = d / max(1, L)
            pen.plot(Num.round(p.x + u.x * 1.6), Num.round(p.y + u.y * 1.6), RGB(210, 230, 255), 0.9)
        }
    }
}

// MARK: - windsurfers rigging up and sailing out (or kitesurfers launching and riding out)

final class Rigging: Happening {
    /// a kitesurfer: a kite laid out and launched, rather than a sail rigged
    let kite: Bool
    /// where they rig (the sail laid out along the sand beside them), and their ways in, down to the water and out
    let spot: P2, come: PathLine, down: PathLine, out: [P2]
    let sail: RGB, trim: RGB
    enum Phase { case come, rig, carry, sail, done }
    private var phase = Phase.come
    private let rigFor: Double
    private var along = 0.0, waiting = 0.0

    init(_ h: Happenings, _ spot: P2, _ come: PathLine, _ down: PathLine, _ out: [P2], kite: Bool) {
        self.spot = spot; self.come = come; self.down = down; self.out = out; self.kite = kite
        let f = FABRIC[Int((h.R() * Double(FABRIC.count)).rounded(.down))]
        sail = f[0]; trim = [RGB(250, 220, 60), RGB(40, 40, 46), RGB(240, 90, 160), RGB(90, 220, 240)][Int((h.R() * 4).rounded(.down))]
        rigFor = h.range(35, 80)
        super.init(h)
        party = [Happening.look([h.R(), h.R(), h.R()])]
        // (they walk among everyone else coming and going, keeping out of their way)
        flow = true
    }

    /// a patch of sand near the water, off the walkers' ways, with a way in from off the scene, a way down into
    /// the sea, and open water out beyond the break
    static func make(_ h: Happenings) -> Happening? { make(h, kite: false) }
    static func make(_ h: Happenings, kite: Bool) -> Happening? {
        let s = h.s, W = Double(s.W)
        for _ in 0..<120 {
            let x = Num.round(h.range(W * 0.08, W * 0.92)), p = P2(x, Num.round(s.shoreAt(x) + h.range(5, 45)))
            // (towels that aren't out just now are kept away while the gear's down there)
            // (and the beach walkers going round it while it's there)
            let tall = kite ? 12 : 6
            guard let hold = h.clearOfAllButTowels(p.x - 1, p.y - 3, 11, tall),
                  let foot = h.footing(Box(x0: p.x - 2, y0: p.y - 4, x1: p.x + 10, y1: p.y + Double(tall) - 3)) else { continue }
            let rect = Rect(x: p.x - 1, y: p.y - 3, w: 11, h: Double(tall))
            guard let inn = h.exitRoute(from: p, allow: rect), let sea = h.seaRoute(from: p, allow: rect) else { continue }
            // out through the break to open water, a little across the wind
            let end = sea[sea.count - 1], drift = h.R() < 0.5 ? -0.45 : 0.45
            var line: [P2] = [], ok = true
            for k in 1...90 {
                let q = P2(Num.round(end.x + Double(k) * drift), Num.round(end.y - Double(k)))
                if q.y < 2 || q.x < 2 || q.x > W - 3 { break }
                // (over the reef's fine, but not through anyone in the water, nor surfers waiting for a wave)
                let i = h.cell(q)
                if s.T[i] != 0 || s.isRiv[i] != 0 || s.over[i] != 0 || h.swimmerNear(q)
                    || s.surfers.indices.contains(where: { !s.surfers[$0].ride && Num.hypot(s.surferAt($0, h.now.t).x - q.x, s.surferAt($0, h.now.t).y - q.y) < 7 }) { ok = false; break }
                line.append(q)
            }
            if !ok || line.count < 30 { continue }
            let made = Rigging(h, p, h.path(inn.reversed()), h.path(sea), line, kite: kite)
            made.held = hold; made.foot = foot
            return made
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", spot.x, spot.y) }
    override func footprint() -> [P2] { along([come, down]) + out + (0..<10).map { spot + P2(Double($0), 0) } }
    /// towels whose places the gear's put down over, kept away till it's gone
    var held: [Int] = []
    var foot: Footing! = nil
    override func begin() {
        for k in held { h.claimed.insert(k); h.mode[k] = 1 }
        legs = [Leg(who: 0, pl: come, s: -0.01, v: h.range(2.6, 3.2), hideBefore: true)]
    }
    private func letGo() { for k in held { h.claimed.remove(k); h.mode[k] = 0 }; held = [] }

    /// riding surfers coming along the waves near their way out in the next few seconds
    private func surfersNear() -> Bool {
        let x = out[0].x
        for (fi, sf) in h.s.surfers.enumerated() where sf.ride && fi < h.s.riderOn.count && h.s.riderOn[fi] {
            for k in 0...8 { let sx = h.s.rider(fi, h.now.t + Double(k) * 0.5).x; if abs(sx - x) < 14 { return true } }
        }
        return false
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come:
            // the walkers go round the patch before the gear's put down there
            let L = legs[0]
            if L.pl.L - L.s < 12 && !h.putDown(foot) { return true }
            if moveLegs(n) { phase = .rig; since = 0 }
        case .rig:
            if since > rigFor { phase = .carry; since = 0; letGo(); legs = [Leg(who: 0, pl: down, s: 0, v: h.range(2.2, 2.7), seaEnd: 0)] }
        case .carry:
            // (their patch given back to the walkers once they've carried it all off it)
            if foot.down && legs[0].s > 10 { _ = h.pickUp(foot) }
            if moveLegs(n) {
                // waiting for a gap in the riders, then up on the board and away
                waiting += n.dt
                if !surfersNear() || waiting > 30 { phase = .sail; since = 0 }
            }
        case .sail:
            along += min(9, 2 + since * 3) * n.dt
            if foot.down { _ = h.pickUp(foot) }
            if along >= Double(out.count - 1) && !foot.down { phase = .done; return false }
        case .done: return false
        }
        return true
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .carry: return legFigures().map { var f = $0; if h.s.T[h.cell(f.p)] == 0 { f.afloat = nil }; return f }
        case .rig:
            // kneeling at the mast, working along the boom
            let bob = Num.mod((h.now.t * 1.5).rounded(.down), 2) != 0 ? 1.0 : 0
            return [Figure(p: spot + P2(2 + bob * 3, 2), who: 0, leg: -1, moving: false, alpha: 1, carry: nil, dir: -.pi / 2)]
        default: return []
        }
    }

    /// the kite up in the wind, off to one side of its rider and ahead, its lines down to them
    override func drawAir(_ t: Double, _ pen: Pens) {
        guard kite else { return }
        var at: P2? = nil, fade = 1.0
        switch phase {
        case .carry: if let f = figures().first { at = f.p }
        case .sail:
            let i = min(out.count - 1, Int(along)); at = out[i]; fade = min(1, Double(out.count - 1 - i) / 15)
        default: break
        }
        guard let p = at else { return }
        // (it climbs as they set off, then swings about in the wind)
        let up = phase == .carry ? min(1, since / 4) : 1
        let k = p + P2(9 + sin(t * 0.7 + seed) * 4, -16 - cos(t * 0.5 + seed) * 2) * up
        for j in 1..<10 { let q = p + (k - p) * (Double(j) / 10); pen.plot(Num.round(q.x), Num.round(q.y), RGB(40, 40, 44), 0.35 * fade) }
        for j in 0...8 {
            let a = Double.pi * Double(j) / 8, q = k + P2(-cos(a) * 4, -sin(a) * 1.8)
            pen.plot(Num.round(q.x), Num.round(q.y), j == 4 ? trim : sail, fade)
        }
    }

    /// the sail from above, its mast from (x, y) along `u`, its belly to one side
    private func drawSail(_ x: Double, _ y: Double, _ u: P2, _ side: Double, _ len: Double, _ wide: Double, _ pen: Pens, water: Bool) {
        let n = P2(-u.y, u.x) * side
        for i in 0...Int(len) {
            let k = Double(i), w = wide * (1 - k / (len + 1))
            for j in 0...Int(w.rounded(.up)) {
                let q = P2(x, y) + u * k + n * Double(j)
                let c = j == 0 ? RGB(230, 230, 228) : (i == Int(len / 2) ? trim : sail)
                water ? pen.plotW(Num.round(q.x), Num.round(q.y), c, 1) : pen.plot(Num.round(q.x), Num.round(q.y), c, 1)
            }
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        pen.own("windsurfer")
        switch phase {
        case .come where kite, .carry where kite:
            // (the kite's up once they set off for the water: see drawAir)
            super.draw(t, pen)
        case .rig where kite:
            // the kite laid out on the sand in an arc, its lines run out to the bar, the board beside
            for k in 0...10 {
                let a = Double.pi * Double(k) / 10, q = spot + P2(4 - cos(a) * 5, 8 - sin(a) * 2.5)
                pen.plot(Num.round(q.x), Num.round(q.y), k == 5 ? trim : sail, 1)
            }
            for k in 0..<3 { pen.plot(spot.x + 8 + Double(k), spot.y + 3, Double(k) == 1 ? RGB(40, 40, 44) : RGB(246, 246, 240), 1) }
            super.draw(t, pen)
        case .sail where kite:
            let i = min(out.count - 1, Int(along)), p = out[i], fade = min(1, Double(out.count - 1 - i) / 15)
            for k in -1...1 { pen.plotW(Num.round(p.x + Double(k)), Num.round(p.y), RGB(246, 246, 242), fade) }
            pen.plotW(Num.round(p.x), Num.round(p.y) - 1, party[0].hair, fade)
            pen.free()
            for k in 2..<7 { pen.plotW(Num.round(p.x + (Noise.hash2(Double(k), (t * 10).rounded(.down), seed) - 0.5) * 1.5), Num.round(p.y + Double(k)), h.s.colFoam, 0.8 * fade) }
        case .come, .carry:
            super.draw(t, pen)
            // the rig held up over their head, its mast across their shoulders, the sail's colour either side
            // (no further out than they are: everyone keeps their distance by that much)
            if let f = figures().first {
                let d = f.dir.map { P2(cos($0), sin($0)) } ?? P2(0, -1), n = P2(-d.y, d.x)
                let water = h.s.T[h.cell(f.p)] == 0
                for k in -1...1 {
                    let q = f.p + n * Double(k)
                    let c = k == 0 ? RGB(230, 230, 228) : sail
                    water ? pen.plotW(Num.round(q.x), Num.round(q.y), c, 1) : pen.plot(Num.round(q.x), Num.round(q.y), c, 1)
                }
                let b = f.p - d + n * 2
                water ? pen.plotW(Num.round(b.x), Num.round(b.y), trim, 1) : pen.plot(Num.round(b.x), Num.round(b.y), trim, 1)
            }
        case .rig:
            // the sail laid out flat on the sand, the board beside it, fluttering as it's rigged
            let flap = sin(t * 4 + seed) > 0.3 ? 0.4 : 0
            drawSail(spot.x, spot.y, P2(1, 0), -1, 9, 3 + flap, pen, water: false)
            for k in 0..<8 { pen.plot(spot.x + Double(k), spot.y + 1, k == 0 || k == 7 ? RGB(220, 220, 214) : RGB(246, 246, 240), 1) }
            super.draw(t, pen)
        case .sail:
            let i = min(out.count - 1, Int(along)), p = out[i], u = (out[min(out.count - 1, i + 1)] - out[max(0, i - 1)])
            let L = max(0.1, Num.hypot(u.x, u.y)), d = u / L, fade = min(1, Double(out.count - 1 - i) / 15)
            // the board, the rider leaning back on the boom and the sail filled, a wake behind
            for k in -3...3 { pen.plotW(Num.round(p.x + d.x * Double(k)), Num.round(p.y + d.y * Double(k)), RGB(246, 246, 242), fade) }
            let n = P2(-d.y, d.x)
            for k in 0...3 { for j in 0...2 where j <= 3 - k {
                let q = p + d * (Double(k) - 1) + n * Double(j + 1)
                pen.plotW(Num.round(q.x), Num.round(q.y), j == 0 ? RGB(230, 230, 228) : sail, fade)
            } }
            pen.plotW(Num.round(p.x - n.x), Num.round(p.y - n.y), party[0].hair, fade)
            pen.free()
            for k in 4..<10 { pen.plotW(Num.round(p.x - d.x * Double(k) + (Noise.hash2(Double(k), (t * 10).rounded(.down), seed) - 0.5) * 1.5), Num.round(p.y - d.y * Double(k)), h.s.colFoam, 0.8 * fade) }
        default: break
        }
    }
}

// MARK: - the sunrise kayak tour out to the Mokulua islands

/// A guide and their tour carry the kayaks down a lane through the sand in single file, two to a boat, set
/// them in at the water's edge, climb in one after another and paddle out in a line towards the islands.
final class KayakLine: Happening {
    override var big: Bool { true }
    static let LEN = 9.0, GAP = 13.0
    let x: Double, shore: Double, dir: P2, far: Double
    var held: [Int] = []
    struct Boat { var y: Double; var s = -1.0; var since = 0.0; let c: RGB; let a: Beachgoer; let b: Beachgoer }
    private var boats: [Boat]
    private var waiting = 0.0, crossing = false

    init(_ h: Happenings, _ x: Double, _ y0: Double, _ shore: Double, _ dir: P2, _ far: Double, _ n: Int) {
        self.x = x; self.shore = shore; self.dir = dir; self.far = far
        let cols = [RGB(232, 196, 40), RGB(214, 64, 44), RGB(240, 132, 36), RGB(40, 160, 168), RGB(232, 196, 40), RGB(214, 64, 44), RGB(40, 160, 168)]
        boats = (0..<n).map { i in
            Boat(y: y0 + Double(i) * KayakLine.GAP, c: cols[i % cols.count],
                 a: Happening.look([h.R(), h.R(), h.R()]), b: Happening.look([h.R(), h.R(), h.R()]))
        }
        super.init(h)
    }

    /// a lane from the back of the sand to the water, and a clear way out over open sea towards the islands
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W)
        let n = 4 + Int(h.R() * 4)
        let side = (s.B["kayakline"].num ?? 0.35)
        let cols = Array(stride(from: Int(W * 0.15), to: Int(W * 0.85), by: 3)).shuffledBy(h)
        for xi in cols {
            let x = Double(xi), sy = Double(s.shore[xi]), back = Double(s.sandEnd[xi])
            if back - sy < KayakLine.LEN + 10 { continue }
            guard let hold = h.clearOfAllButTowels(x - 4, sy + 2, 9, Int(back - sy) - 3) else { continue }
            let d = P2(side, -1) * (1 / (side * side + 1).squareRoot())
            var far = 0.0, ok = true
            while far < 140 {
                let p = P2(x, sy - 2) + d * far
                if p.y < -12 || p.x < -12 || p.x > W + 12 { break }
                for o in [-4.0, 0, 4] where !h.openSea(P2(p.x + o, p.y)) { ok = false; break }
                if !ok { break }
                far += 2
            }
            if !ok || far < 60 { continue }
            let k = KayakLine(h, x, back - KayakLine.LEN - 1, sy, d, far, n)
            k.held = hold
            return k
        }
        return nil
    }
    override var describe: String { String(format: "%d kayaks at (%.0f, %.0f)", boats.count, x, shore) }
    override func begin() { for k in held { h.claimed.insert(k); h.mode[k] = 1 } }
    private func letGo() { for k in held { h.claimed.remove(k); h.mode[k] = 0 }; held = [] }
    private var launch: P2 { P2(x, shore - KayakLine.LEN + 2) }
    override func footprint() -> [P2] {
        let land = stride(from: shore - 2, through: shore + 4 + KayakLine.GAP * Double(boats.count), by: 2).flatMap { [P2(x - 3, $0), P2(x, $0), P2(x + 3, $0)] }
        let sea = stride(from: 0.0, through: far, by: 3).map { launch + dir * $0 }
        return land + sea
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        // the ones still on the sand, carried down together a step at a time; across the walkers' way only in a gap
        if let first = boats.firstIndex(where: { $0.s < 0 }) {
            let next = boats[first].y - 3 * n.dt
            let tail = boats.last!.y + KayakLine.LEN
            let band = stride(from: next - 2, through: tail, by: 2).flatMap { yy in [P2(x - 3, yy), P2(x + 3, yy)] }
            let onWay = band.contains(where: { h.courseNear[h.cell($0)] != 0 })
            if !onWay { crossing = false }
            var go = true
            if onWay && !crossing && waiting < 90 {
                let cross = stride(from: next - 30, through: tail, by: 2).map { P2(x, $0) }
                if !h.walkersClear(stride(from: 0.0, through: 18, by: 3).flatMap { at in cross.map { ($0, at) } }, r: 8) { waiting += n.dt; go = false }
                else { crossing = true }
            }
            if go {
                // close behind the one in front; at the water's edge till the one before has pushed off
                for i in first..<boats.count {
                    var lo = -Double.infinity
                    if i > 0 && boats[i - 1].s < 0 { lo = boats[i - 1].y + KayakLine.GAP }
                    else if i > 0 && boats[i - 1].s < 5 { lo = shore + 1 }
                    boats[i].y = max(lo, boats[i].y - 3 * n.dt)
                }
                if boats[first].y <= launch.y { boats[first].s = 0 }
            }
        }
        if !held.isEmpty && boats.allSatisfy({ $0.s >= 0 }) { letGo() }
        // in the water: a moment to climb in, then out along the line, faster once past the break
        for i in boats.indices where boats[i].s >= 0 {
            boats[i].since += n.dt
            if boats[i].since > 1.5 { boats[i].s += min(3.4, 1.2 + (boats[i].since - 1.5) * 1.0) * n.dt }
        }
        return !boats.allSatisfy { $0.s >= far }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        pen.own("kayak")
        for (i, b) in boats.enumerated() {
            if b.s < 0 {
                // carried down the lane, nose to the sea, one at each end
                for k in 0..<Int(KayakLine.LEN) { let end = k == 0 || k == Int(KayakLine.LEN) - 1; pen.plot(x, b.y + Double(k), end ? b.c * 0.8 : b.c, 1); if !end { pen.plot(x + 1, b.y + Double(k), b.c * 0.85, 1) } }
                let bob = Num.mod((t * 4 + Double(i)).rounded(.down), 2) != 0 ? 0.5 : 0
                for (who, at, sd) in [(b.a, 1.0, 3.0), (b.b, KayakLine.LEN - 2, -2.0)] {
                    pen.plot(x + sd, b.y + at - 1 + bob, who.hair, 1); pen.plot(x + sd, b.y + at + bob, who.shirt, 1)
                }
            } else {
                // afloat: along the way out, the paddle dipping side to side
                let fade = b.s > far - 20 ? max(0, (far - b.s) / 20) : 1
                if fade <= 0 { continue }
                let tip = launch + dir * b.s, perp = P2(-dir.y, dir.x)
                for k in 0..<Int(KayakLine.LEN) {
                    let p = tip - dir * Double(k)
                    let end = k == 0 || k == Int(KayakLine.LEN) - 1
                    pen.plotW(p.x, p.y, end ? b.c * 0.8 : b.c, fade)
                    if !end { let q = p + perp; pen.plotW(q.x, q.y, b.c * 0.85, fade) }
                }
                let seat = tip - dir * 4
                pen.plotW(seat.x, seat.y, b.a.skin, fade); pen.plotW(seat.x - dir.x, seat.y - dir.y, b.a.shirt, fade)
                if b.since > 1.5 {
                    let sd: Double = Num.mod((t * 1.3 + Double(i) * 0.4).rounded(.down), 2) != 0 ? 1 : -1
                    for r in [1.0, 2.0, 3.0] { let q = seat + perp * (sd * r) + dir * 0.5; pen.plotW(q.x, q.y, r == 3 ? RGB(60, 60, 64) : RGB(40, 40, 44), fade) }
                    let q = seat - perp * (sd * 2) - dir * 0.5; pen.plotW(q.x, q.y, RGB(60, 60, 64), fade * 0.8)
                    for w in 1...3 { let p = tip - dir * (KayakLine.LEN + Double(w)); pen.plotW(p.x, p.y, h.s.colFoam, (0.5 - Double(w) * 0.12) * fade) }
                }
            }
        }
    }
}

// MARK: - wedding photos at sunset

/// A couple just married, she in white and he in a dark suit, come down to the water's edge with their
/// photographer, who works around them from three places up the sand while they pose: side by side looking
/// out to sea, facing each other, turned to the camera, a kiss. Then all three go back the way they came.
final class Wedding: Happening {
    /// the couple's places, the photographer's three, and the ways in for each of them
    let couple: [P2], shots: [P2], ways: [PathLine], patch: [P2]
    enum Phase { case come, pose, go, done }
    private var phase = Phase.come
    private let shootFor: Double
    private var pose = 0, poseLeft = 6.0, shot = 0, from = 0, moveU = 1.0, flash = -1.0
    private var blockedOn = false
    var foot: Footing? = nil
    /// towel places under where they stand, kept empty till they've gone
    var held: [Int] = []

    init(_ h: Happenings, _ couple: [P2], _ shots: [P2], _ ways: [PathLine], _ patch: [P2]) {
        self.couple = couple; self.shots = shots; self.ways = ways; self.patch = patch
        shootFor = h.range(90, 170)
        super.init(h)
        let a = Happening.look([h.R(), h.R(), h.R()]), b = Happening.look([h.R(), h.R(), h.R()]), c = Happening.look([h.R(), h.R(), h.R()])
        party = [Beachgoer(hair: a.hair, skin: a.skin, shirt: RGB(250, 248, 240)),
                 Beachgoer(hair: b.hair, skin: b.skin, shirt: RGB(36, 38, 48)),
                 Beachgoer(hair: c.hair, skin: c.skin, shirt: RGB(70, 72, 76))]
        flow = true
    }

    /// a clear stretch at the water's edge with room up the sand for the photographer, and ways in to it all
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W)
        var busy = Set<Int>()
        for o in h.outings where !o.flow { for p in o.footprint() { for dy in -4...4 { for dx in -4...4 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        for o in h.outings where o.flow { for p in o.stops() { for dy in -3...3 { for dx in -3...3 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        for tries in 0..<160 {
            let x = Num.round(h.range(W * 0.1, W * 0.9))
            // (by the water if there's room, else a little further up, off the beach walkers' ways)
            let c = P2(x, Num.round(s.shoreAt(x) + h.range(4, 8 + Double(tries) / 4)))
            let couple = [c, c + P2(2, 0)]
            var patch: [P2] = [], hold = Set<Int>()
            func take(_ p: P2, _ r: Int) -> Bool {
                guard !busy.contains(h.cell(p)), let t = h.clearOfAllButTowels(p.x - Double(r), p.y - Double(r), 2 * r + 1, 2 * r + 1) else { return false }
                for dy in -r...r { for dx in -r...r where h.courseNear[h.cell(p + P2(Double(dx), Double(dy)))] != 0 { return false } }
                hold.formUnion(t)
                for dy in -r...r { for dx in -r...r { patch.append(p + P2(Double(dx), Double(dy))) } }
                return true
            }
            if !take(couple[0], 1) || !take(couple[1], 1) { continue }
            // the photographer's places up the sand from them, as many (up to three) as there's room for, and
            // their way round from one to the next
            var shots: [P2] = []
            for a in [0.0, -0.9, 0.9, -0.5, 0.5, -1.2, 1.2] where shots.count < 3 {
                let r = h.range(8, 12), q = P2(Num.round(c.x + 1 + sin(a) * r), Num.round(c.y + cos(a) * r))
                let saved = (patch.count, hold)
                var ok = take(q, 1)
                if ok, let last = shots.first {
                    for k in 1..<6 where ok { let m = last + (q - last) * (Double(k) / 6); ok = take(P2(Num.round(m.x), Num.round(m.y)), 0) }
                }
                if ok { shots.append(q) } else { patch.removeLast(patch.count - saved.0); hold = saved.1 }
            }
            if shots.isEmpty { continue }
            var ok = true
            // (the beach walkers' ways bent round them all while they're there)
            let xs = (couple + shots).map { $0.x }, ys = (couple + shots).map { $0.y }
            let bx = Box(x0: xs.min()! - 2, y0: ys.min()! - 2, x1: xs.max()! + 2, y1: ys.max()! + 2)
            let onWay = patch.contains { h.courseNear[h.cell($0)] != 0 }
            let foot = onWay ? h.footing(bx) : nil
            if onWay && foot == nil { continue }
            var ways: [PathLine] = []
            for p in couple + [shots[0]] {
                guard let out = h.exitRoute(from: p, allow: nil), !out.contains(where: { busy.contains(h.cell($0)) }) else { ok = false; break }
                ways.append(h.path(out.reversed()))
            }
            if !ok { continue }
            let w = Wedding(h, couple, shots, ways, patch)
            w.foot = foot; w.held = Array(hold)
            return w
        }
        return nil
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", couple[0].x, couple[0].y) }
    override func footprint() -> [P2] { along(ways) + patch }
    override func stops() -> [P2] { patch }
    override func begin() {
        h.block(patch, true); blockedOn = true
        for k in held { h.claimed.insert(k); h.mode[k] = 1 }
        legs = [Leg(who: 0, pl: ways[0], s: -0.01, v: 2.8, hideBefore: true),
                Leg(who: 1, pl: ways[1], s: -0.6, v: 2.8, hideBefore: true),
                Leg(who: 2, pl: ways[2], s: -4, v: 3, hideBefore: true)]
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come:
            // the walkers go round before anyone's standing in their way
            if let f = foot, legs.contains(where: { $0.pl.L - $0.s < 14 }) && !h.putDown(f) { return true }
            if moveLegs(n) { phase = .pose; since = 0; legs = [] }
        case .pose:
            if moveU < 1 { moveU = min(1, moveU + n.dt / 3) }
            if flash >= 0 { flash += n.dt; if flash > 0.15 { flash = -1 } }
            // a picture every second or two while they hold it (a flash now and then as the light goes)
            else if moveU >= 1 && h.R() < n.dt * 0.6 && h.now.lights > 0.02 { flash = 0 }
            poseLeft -= n.dt
            if poseLeft <= 0 {
                if since > shootFor && shot == 0 && moveU >= 1 {
                    h.block(patch, false); blockedOn = false
                    legs = ways.enumerated().map { j, w in Leg(who: j, pl: h.path(w.pts.reversed()), s: j == 2 ? -2 : -0.6 * Double(j), v: j == 2 ? 3 : 2.8, hideAfter: true) }
                    phase = .go
                    return true
                }
                pose = (pose + 1 + Int(h.R() * 3)) % 4
                poseLeft = h.range(6, 14)
                // the photographer moves round now and then (and back to the middle at the end)
                let next = since > shootFor ? 0 : h.R() < 0.5 ? Int(h.R() * Double(shots.count)) % shots.count : shot
                if next != shot { from = shot; shot = next; moveU = 0 }
            }
        case .go:
            if let f = foot, f.down && legs.allSatisfy({ $0.s > 14 }) { _ = h.pickUp(f) }
            if moveLegs(n) {
                if let f = foot, f.down && !h.pickUp(f) { return true }
                for k in held { h.claimed.remove(k); h.mode[k] = 0 }
                phase = .done; return false
            }
        case .done: return false
        }
        return true
    }

    private var camera: P2 {
        if moveU >= 1 { return shots[shot] }
        // (from one side to the other by way of the middle)
        let a = shots[from], b = shots[shot], u = LiveMath.smooth(0, 1, moveU)
        if from != 0 && shot != 0 { return u < 0.5 ? a + (shots[0] - a) * (u * 2) : shots[0] + (b - shots[0]) * (u * 2 - 1) }
        return a + (b - a) * u
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go: return legFigures()
        case .pose:
            let cam = camera, sea = -Double.pi / 2
            let kiss = pose == 3
            let ps = kiss ? [couple[0] + P2(0.5, 0), couple[1] - P2(0.5, 0)] : couple
            let dirs: [Double] = pose == 0 ? [sea, sea]
                : pose == 2 ? ps.map { atan2(cam.y - $0.y, cam.x - $0.x) }
                : [0, Double.pi]
            var out = (0..<2).map { j in Figure(p: P2(Num.round(ps[j].x), Num.round(ps[j].y)), who: j, leg: -1, moving: false, alpha: 1, carry: nil, dir: dirs[j]) }
            let mid = (couple[0] + couple[1]) / 2
            out.append(Figure(p: P2(Num.round(cam.x), Num.round(cam.y)), who: 2, leg: -1, moving: moveU < 1, alpha: 1, carry: nil, dir: atan2(mid.y - cam.y, mid.x - cam.x)))
            return out
        case .done: return []
        }
    }

    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        guard phase == .pose else { return }
        pen.free()
        // her dress spreading out round her and its train on the sand, her veil, a bouquet in her hands, the camera's flash
        let kiss = pose == 3, b = couple[0] + (kiss ? P2(1, 0) : P2(0, 0)), W = RGB(244, 248, 255)
        for (dx, dy, a) in [(-1.0, 1.0, 0.9), (0, 1, 1), (1, 1, 0.9), (0, 2, 0.95), (-1, 2, 0.6), (0, 3, 0.5)] { pen.plot(b.x + dx, b.y + dy, W, a) }
        pen.plot(b.x - 1, b.y, RGB(236, 236, 240), 0.7)
        if !kiss { pen.plot(b.x + (pose == 1 ? 1 : 0), b.y - 1, RGB(240, 110, 140), 1) }
        if flash >= 0 { let c = camera; pen.plot(c.x, c.y - 2, RGB(255, 255, 250), 1); pen.plot(c.x + 1, c.y - 2, RGB(255, 255, 250), 0.6) }
    }
}

// MARK: - the Sunday drum circle

/// People come down in ones and twos to a ring on the sand, most with a drum between their knees, and drum
/// till it's dark, while a few dance in the middle (one of them, once the light's gone, spinning fire); then
/// they drift off home.
final class DrumCircle: Happening {
    let c: P2, ring: [P2], ways: [PathLine], drum: [Bool], late: [Double], patch: [P2]
    /// how many of the party (the last ones) dance in the middle rather than sit in the ring
    let dancers: Int
    enum Phase { case come, play, go, done }
    private var phase = Phase.come
    private var stayOn: [Double]
    private let tempo: Double

    init(_ h: Happenings, _ c: P2, _ ring: [P2], _ ways: [PathLine], _ dancers: Int, _ patch: [P2]) {
        self.c = c; self.ring = ring; self.ways = ways; self.dancers = dancers; self.patch = patch
        drum = ring.indices.map { j in j < ring.count - dancers && h.R() < 0.75 }
        late = ring.map { _ in h.range(0, 150) }
        stayOn = ring.map { _ in h.range(0, 90) }
        tempo = h.range(2.2, 2.8)
        super.init(h)
        party = ring.map { _ in Happening.look([h.R(), h.R(), h.R()]) }
        flow = true
    }

    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W)
        var busy = Set<Int>()
        for o in h.outings where !o.flow { for p in o.footprint() { for dy in -4...4 { for dx in -4...4 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        for o in h.outings where o.flow { for p in o.stops() { for dy in -3...3 { for dx in -3...3 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        let seats = Int(h.range(10, 16)), dancers = 1 + Int(h.R() * 3)
        for tries in 0..<200 {
            let x = Num.round(h.range(W * 0.1, W * 0.9))
            let c = P2(x, Num.round(s.shoreAt(x) + h.range(14, 20 + Double(tries) / 4)))
            // the ring and what's inside it, clear of everything but towels that aren't out, and off the walkers' ways
            var patch: [P2] = [], ok = true
            var hold = Set<Int>()
            for dy in -8...8 { for dx in -10...10 where Double(dx * dx) / 100 + Double(dy * dy) / 64 <= 1 {
                let p = c + P2(Double(dx), Double(dy)), i = h.cell(p)
                if busy.contains(i) || h.courseNear[i] != 0 { ok = false; break }
                patch.append(p)
            }; if !ok { break } }
            if !ok { continue }
            guard let t = h.clearOfAllButTowels(c.x - 10, c.y - 8, 21, 17) else { continue }
            hold.formUnion(t)
            var ring: [P2] = []
            for j in 0..<seats {
                let a = Double(j) / Double(seats) * 2 * Double.pi + 0.3
                ring.append(P2(Num.round(c.x + cos(a) * 8), Num.round(c.y + sin(a) * 6)))
            }
            for j in 0..<dancers {
                let a = Double(j) / Double(dancers) * 2 * Double.pi
                ring.append(P2(Num.round(c.x + cos(a) * 3), Num.round(c.y + sin(a) * 2)))
            }
            var ways: [PathLine] = []
            for p in ring {
                guard let out = h.exitRoute(from: p, allow: nil), !out.contains(where: { busy.contains(h.cell($0)) }) else { ok = false; break }
                ways.append(h.path(out.reversed()))
            }
            if !ok { continue }
            let d = DrumCircle(h, c, ring, ways, dancers, patch)
            d.held = Array(hold)
            return d
        }
        return nil
    }
    var held: [Int] = []
    override var describe: String { String(format: "%d at (%.0f, %.0f)", ring.count, c.x, c.y) }
    /// (their ways in and out only while someone's on them: in between, it's just the ring)
    override func footprint() -> [P2] { phase == .play && legs.allSatisfy({ $0.s >= $0.pl.L }) ? patch : along(ways) + patch }
    override func stops() -> [P2] { patch }
    override func begin() {
        h.block(patch, true)
        for k in held { h.claimed.insert(k); h.mode[k] = 1 }
        legs = ways.enumerated().map { j, w in Leg(who: j, pl: w, s: -late[j] * 2.8, v: h.range(2.4, 3.1), hideBefore: true) }
    }
    private var over: Bool { h.now.lights > 0.85 || since > 3000 || h.now.rain > 0.3 }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come:
            // (playing as soon as the first few are there; the rest join as they come)
            if moveLegs(n) { phase = .play }
            if over { phase = .play }
        case .play:
            if !legs.isEmpty && !legs.allSatisfy({ $0.s >= $0.pl.L }) { _ = moveLegs(n) }
            if over && legs.allSatisfy({ $0.s >= $0.pl.L }) {
                legs = ways.enumerated().map { j, w in Leg(who: j, pl: h.path(w.pts.reversed()), s: -stayOn[j] * 2.8, v: h.range(2.4, 3.1), hideAfter: true) }
                phase = .go
            }
        case .go:
            if moveLegs(n) {
                h.block(patch, false)
                for k in held { h.claimed.remove(k); h.mode[k] = 0 }
                phase = .done; return false
            }
        case .done: return false
        }
        return true
    }

    /// who's in their place (not still on the way, nor gone)
    private func here(_ j: Int) -> Bool {
        let L = legs[j]
        return phase == .go ? L.s <= 0 : L.s >= L.pl.L
    }
    private func dancer(_ j: Int) -> Bool { j >= ring.count - dancers }
    private func spot(_ j: Int, _ t: Double) -> P2 {
        guard dancer(j) else { return ring[j] }
        // round and round the middle, each their own way
        let k = j - (ring.count - dancers), a = t * (0.5 + 0.15 * Double(k)) * (k % 2 == 0 ? 1 : -1) + Double(k) * 2.1
        return P2(Num.round(c.x + cos(a) * 3), Num.round(c.y + sin(a) * 2))
    }

    override func figures() -> [Figure] {
        if phase == .done { return [] }
        let t = h.now.t
        let walking = legFigures().filter { !here($0.who) }
        var out = walking
        for j in ring.indices where here(j) {
            let p = spot(j, t), d = dancer(j)
            out.append(Figure(p: p, who: j, leg: -1, moving: d, alpha: 1, carry: nil, dir: d ? t * 2 + Double(j) : atan2(c.y - p.y, c.x - p.x)))
        }
        return out
    }

    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        if phase == .done { return }
        pen.free()
        // the drums, between each drummer and the middle, their heads catching the light as they're struck
        let beat = Num.mod(t * tempo, 1)
        for j in ring.indices where drum[j] && here(j) {
            let p = ring[j], u = (c - p) / max(1, Num.hypot(c.x - p.x, c.y - p.y)), q = p + u * 1.6
            let hit = Num.mod(beat + Double(j % 3) * 0.33, 1) < 0.18
            pen.plot(Num.round(q.x), Num.round(q.y), hit ? RGB(236, 214, 170) : RGB(120, 76, 44), 1)
        }
        // once it's dark enough, fire spun round the first dancer
        if h.now.lights > 0.2 {
            let j = ring.count - dancers
            if here(j) {
                let p = spot(j, t)
                // its light on the sand round them
                for dy in -5...5 { for dx in -5...5 {
                    let d = Double(dx * dx + dy * dy)
                    if d <= 25 && Colour.bay(p.x + Double(dx), p.y + Double(dy)) < 0.8 * (1 - d / 26) { pen.glow(p.x + Double(dx), p.y + Double(dy), RGB(255, 150, 60), 0.18) }
                } }
                for k in 0..<2 {
                    let a = t * 7 + Double(k) * Double.pi
                    for tail in 0..<4 {
                        let b = a - Double(tail) * 0.35
                        pen.glow(Num.round(p.x + cos(b) * 2.5), Num.round(p.y - 1 + sin(b) * 2.5), tail == 0 ? RGB(255, 236, 150) : RGB(255, 140, 40), tail == 0 ? 1 : 0.7 - Double(tail) * 0.15)
                    }
                }
            }
        }
    }
}

// MARK: - snorkelers round a turtle

/// Two to four snorkelers from a towel wade in and swim out to where a turtle's grazing on the reef, float
/// round it at a respectful distance as it goes, and swim back.
final class HonuWatch: Happening {
    let k: Int, before: UInt8, cr: Int, ways: [PathLine]
    enum Phase { case come, watch, go, done }
    private var phase = Phase.come
    private let stay: Double
    /// each one's place round the turtle (angle, distance)
    private let around: [(Double, Double)]

    init(_ h: Happenings, _ k: Int, _ cr: Int, _ ways: [PathLine]) {
        self.k = k; self.cr = cr; self.ways = ways
        before = h.mode[k]
        stay = h.range(50, 120)
        around = ways.indices.map { j in (Double(j) * 2 * Double.pi / Double(ways.count) + h.range(-0.4, 0.4), h.range(12, 14)) }
        super.init(h)
        let tw = h.s.towelsLive[k]
        party = ways.indices.map { j in j == 0 ? Happening.look([tw.r[3], tw.r[1], tw.r[2]]) : Happening.look([h.R(), h.R(), h.R()]) }
        flow = true
    }

    /// where the turtle is now
    private func turtle(_ t: Double) -> P2 {
        let c = h.s.critters[cr], th = c.ph + t * c.w
        return P2(c.x + cos(th) * c.r, c.y + sin(th) * c.r * 0.6)
    }

    static func make(_ h: Happenings) -> Happening? {
        let s = h.s
        let turtles = s.critters.indices.filter { s.critters[$0].kind == "turtle" }
        if turtles.isEmpty { return nil }
        for k in h.idleTowels().prefix(6) {
            let tw = s.towelsLive[k], rect = Rect(x: tw.x, y: tw.y, w: 5, h: 11)
            guard let pts = h.seaRoute(from: P2(tw.x + 2, tw.y + 10), allow: rect),
                  let wet = pts.firstIndex(where: { s.T[h.cell($0)] == 0 }) else { continue }
            let shore = pts[min(pts.count - 1, wet + 2)]
            // the nearest turtle there's open water all the way out to
            for ci in turtles.sorted(by: { Num.hypot(s.critters[$0].x - shore.x, s.critters[$0].y - shore.y) < Num.hypot(s.critters[$1].x - shore.x, s.critters[$1].y - shore.y) }) {
                let c = s.critters[ci], goal = P2(c.x, c.y)
                let d = Num.hypot(goal.x - shore.x, goal.y - shore.y)
                if d > 140 { continue }
                let n = max(1, Int(d / 2))
                var line: [P2] = [], ok = true
                for j in 1...n { let p = shore + (goal - shore) * (Double(j) / Double(n)); if Num.hypot(p.x - goal.x, p.y - goal.y) < c.r + 12 { break }; if !h.openSea(p) && Num.hypot(p.x - goal.x, p.y - goal.y) > c.r + 8 { ok = false; break }; line.append(p) }
                if !ok { continue }
                let n2 = 2 + Int(h.R() * 3)
                let base = Array(pts[0...min(pts.count - 1, wet + 2)]) + line
                var ways: [PathLine] = []
                for j in 0..<n2 {
                    let dx: Int = j % 2 == 0 ? j / 2 : -(j + 1) / 2
                    let off = P2(Double(dx), 0)
                    ways.append(h.path(base.map { (q: P2) -> P2 in q + off }))
                }
                return HonuWatch(h, k, ci, ways)
            }
        }
        return nil
    }
    override var describe: String { String(format: "%d from towel %d out to the turtle at (%.0f, %.0f)", ways.count, k, h.s.critters[cr].x, h.s.critters[cr].y) }
    override func footprint() -> [P2] { along(ways) }
    override func begin() {
        h.claimed.insert(k); h.mode[k] = 3
        legs = ways.enumerated().map { j, w in
            var L = Leg(who: j, pl: w, s: -Double(j) * 1.5, v: h.range(2.6, 3.0), hideBefore: true)
            if j > 0 { L.follows = 0 }
            return L
        }
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .come: if moveLegs(n) { phase = .watch; since = 0 }
        case .watch:
            if since > stay {
                // (back from wherever they've drifted to round it, to the end of their way out, and in)
                legs = ways.enumerated().map { j, w in
                    // (round the turtle at a distance, not over it, to the end of their way out)
                    let from = place(j, h.now.t), tp = turtle(h.now.t), end = w.pts[w.pts.count - 1]
                    let a0 = atan2((from.y - tp.y) / 0.8, from.x - tp.x), a1 = atan2((end.y - tp.y) / 0.8, end.x - tp.x)
                    let da = Num.modP(a1 - a0 + .pi, 2 * .pi) - .pi
                    let arc = (1...6).map { i -> P2 in let a = a0 + da * Double(i) / 6; return tp + P2(cos(a) * 16, sin(a) * 16 * 0.8) }
                    return Leg(who: j, pl: h.path([from] + arc + w.pts.reversed()), s: -Double(j) * 1.5, v: h.range(2.6, 3.0))
                }
                phase = .go
            }
        case .go: if moveLegs(n) { h.mode[k] = before; h.claimed.remove(k); phase = .done; return false }
        case .done: return false
        }
        return true
    }
    private func place(_ j: Int, _ t: Double) -> P2 {
        let c = h.s.critters[cr], p = turtle(t), (a0, d) = around[j]
        // keeping their places round it as it turns, drifting a little
        let a = a0 + (c.ph + t * c.w) * 0.5 + sin(t * 0.3 + Double(j)) * 0.2
        return clear(P2(p.x + cos(a) * d, p.y + sin(a) * d * 0.8), t)
    }
    /// a swimmer's place moved out of the way of any turtle going by
    private func clear(_ p: P2, _ t: Double) -> P2 {
        var q = p
        for o in h.s.critters where o.kind == "turtle" {
            let oth = o.ph + t * o.w, op = P2(o.x + cos(oth) * o.r, o.y + sin(oth) * o.r * 0.6), dd = Num.hypot(q.x - op.x, q.y - op.y)
            if dd < 11 { q = dd < 0.01 ? q + P2(11, 0) : op + (q - op) * (11 / dd) }
        }
        return P2(Num.round(q.x), Num.round(q.y))
    }

    override func figures() -> [Figure] {
        switch phase {
        case .come, .go:
            return legFigures().map { f in
                var g = f
                if h.s.T[h.cell(f.p)] == 0, let L = legs.indices.contains(f.leg) ? legs[f.leg] : nil, L.s > 8 { g.afloat = .swim(.snorkel); g.alpha = 0.999; g.p = clear(f.p, h.now.t) }
                return g
            }
        case .watch:
            let tp = turtle(h.now.t)
            return ways.indices.map { j in
                let p = place(j, h.now.t)
                return Figure(p: p, who: j, leg: -1, moving: false, alpha: 0.999, carry: nil, dir: atan2(tp.y - p.y, tp.x - p.x) + .pi / 2, afloat: .swim(.snorkel))
            }
        case .done: return []
        }
    }
}

// MARK: - closing time

/// A ranger in khaki walks the beach from one end to the other along the water's edge, stopping now and then
/// to wave the swimmers in (whistle and all), then goes off the way they came.
final class Closing: Happening {
    let way: PathLine
    enum Phase { case walk, done }
    private var phase = Phase.walk
    private var wave = 0.0, nextStop: Double

    init(_ h: Happenings, _ way: PathLine) {
        self.way = way
        nextStop = h.range(30, 60)
        super.init(h)
        // (khaki, with a wide-brimmed hat)
        party = [Beachgoer(hair: RGB(196, 176, 120), skin: Happening.look([h.R(), h.R(), h.R()]).skin, shirt: RGB(150, 140, 96))]
        flow = true
    }
    /// in off the scene at one end of the beach, along the edge of the wet sand to the other end, and off
    static func make(_ h: Happenings) -> Happening? { h.shoreWalk(4).map { Closing(h, h.path($0)) } }
    override var describe: String { "the ranger's walk" }
    /// (only the few steps around them: they walk among everyone packing up, and out of their way)
    override func footprint() -> [P2] {
        let at = legs.first?.s ?? 0
        return stride(from: max(0, at - 4), through: min(way.L, at + 16), by: 2).map { pathAt(way, $0).p }
    }
    override func begin() { legs = [Leg(who: 0, pl: way, s: 0, v: 2.4, hideBefore: true, hideAfter: true)] }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        if wave > 0 { wave -= n.dt; return true }
        if since > nextStop { wave = h.range(4, 7); nextStop = since + h.range(25, 50) }
        if moveLegs(n) { phase = .done; return false }
        return true
    }
    override func figures() -> [Figure] {
        legFigures().map { f in
            var g = f
            // (stopped, facing the sea)
            if wave > 0 { g.moving = false; g.dir = -Double.pi / 2 }
            return g
        }
    }
    override func draw(_ t: Double, _ pen: Pens) {
        super.draw(t, pen)
        guard wave > 0, let f = figures().first else { return }
        // an arm up, waving the swimmers in
        pen.free()
        let up = Num.mod((t * 3).rounded(.down), 2) != 0
        pen.plot(f.p.x + (up ? 1 : 2), f.p.y - (up ? 2 : 1), party[0].skin, 1)
    }
}

// MARK: - a contest day at Pipeline

/// The judges' tower at the back of the sand, photographers on tripods along the water's edge, people come to
/// watch sitting about up the sand, and the water patrol's jet ski circling out past the break, from the
/// morning till the afternoon's last heat.
final class Contest: Happening {
    let tower: P2, spots: [P2], ways: [PathLine], late: [Double], shooters: Int
    let loop: [P2], patch: [P2]
    var held: [Int] = []
    enum Phase { case on, go, done }
    private var phase = Phase.on
    private var stayOn: [Double]

    init(_ h: Happenings, _ tower: P2, _ spots: [P2], _ ways: [PathLine], _ shooters: Int, _ loop: [P2], _ patch: [P2]) {
        self.tower = tower; self.spots = spots; self.ways = ways; self.shooters = shooters; self.loop = loop; self.patch = patch
        late = spots.map { _ in h.range(0, 500) }
        stayOn = spots.map { _ in h.range(0, 900) }
        super.init(h)
        party = spots.map { _ in Happening.look([h.R(), h.R(), h.R()]) }
        flow = true
    }

    static func make(_ h: Happenings) -> Happening? {
        let s = h.s, W = Double(s.W)
        var busy = Set<Int>()
        for o in h.outings where !o.flow { for p in o.footprint() { for dy in -4...4 { for dx in -4...4 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } } }
        // the tower: on the back of the sand, somewhere along the middle
        var tower: P2? = nil, patch: [P2] = [], hold = Set<Int>()
        for _ in 0..<200 {
            let x = Num.round(h.range(W * 0.3, W * 0.7))
            let back = Double(s.sandEnd[Int(x)]), y = Num.round(back - h.range(5, 12))
            if y < s.shoreAt(x) + 22 { continue }
            guard let t = h.clearOfAllButTowels(x - 7, y - 14, 15, 17) else { continue }
            var ok = true
            for dy in -14...2 { for dx in -7...7 where h.courseNear[h.cell(P2(x + Double(dx), y + Double(dy)))] != 0 || busy.contains(h.cell(P2(x + Double(dx), y + Double(dy)))) { ok = false } }
            if !ok { continue }
            tower = P2(x, y); hold.formUnion(t)
            for dy in -14...2 { for dx in -7...7 { patch.append(P2(x + Double(dx), y + Double(dy))) } }
            break
        }
        guard let tw = tower else { return nil }
        for p in patch { for dy in -3...3 { for dx in -3...3 { busy.insert(h.cell(p + P2(Double(dx), Double(dy)))) } } }
        // photographers along the water's edge in front of it, then people watching up the sand
        var spots: [P2] = [], ways: [PathLine] = []
        let shootWant = Int(h.range(5, 9)), watchWant = Int(h.range(10, 18))
        func add(_ p: P2) -> Bool {
            if spots.contains(where: { abs($0.x - p.x) < 4 && abs($0.y - p.y) < 4 }) { return false }
            guard h.clearBox(p.x - 2, p.y - 2, 5, 5, kinds: [1], walkers: true), !busy.contains(h.cell(p)),
                  let out = h.exitRoute(from: p, allow: nil), !out.contains(where: { busy.contains(h.cell($0)) }) else { return false }
            spots.append(p); ways.append(h.path(out.reversed()))
            return true
        }
        var tries = 0
        while spots.count < shootWant && tries < 200 {
            tries += 1
            let x = Num.round(Colour.clamp(tw.x + h.range(-90, 90), 8, W - 8))
            _ = add(P2(x, Num.round(s.shoreAt(x) + h.range(3, 8 + Double(tries) / 10))))
        }
        let shooters = spots.count
        tries = 0
        while spots.count < shooters + watchWant && tries < 300 {
            tries += 1
            let x = Num.round(Colour.clamp(tw.x + h.range(-120, 120), 8, W - 8))
            let back = Double(s.sandEnd[Int(x)]), front = s.shoreAt(x) + 8
            if back - front < 6 { continue }
            _ = add(P2(x, Num.round(h.range(front, back - 3))))
        }
        if shooters < 3 || spots.count < shooters + 5 { return nil }
        // the jet ski's round, out past where the waves break, open sea all the way
        var loop: [P2] = []
        let cy = s.shoreAt(tw.x) - h.range(55, 80)
        for k in 0..<60 {
            let a = Double(k) / 60 * 2 * Double.pi
            let p = P2(tw.x + cos(a) * 70, cy + sin(a) * 12)
            if !h.openSea(p) { loop = []; break }
            loop.append(p)
        }
        let c = Contest(h, tw, spots, ways, shooters, loop, patch)
        c.held = Array(hold)
        return c
    }
    override var describe: String { String(format: "tower at (%.0f, %.0f), %d shooting, %d watching%@", tower.x, tower.y, shooters, spots.count - shooters, loop.isEmpty ? "" : ", a jet ski") }
    override func footprint() -> [P2] { patch + spots }
    override func stops() -> [P2] { patch + spots }
    override func begin() {
        h.block(patch, true)
        for k in held { h.claimed.insert(k); h.mode[k] = 1 }
        legs = ways.enumerated().map { j, w in Leg(who: j, pl: w, s: -late[j] * 2.8, v: h.range(2.4, 3.1), hideBefore: true) }
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .on:
            if !legs.allSatisfy({ $0.s >= $0.pl.L }) { _ = moveLegs(n) }
            if (n.hour > 15.5 || since > 4 * 3600 || n.rain > 0.6) && legs.allSatisfy({ $0.s >= $0.pl.L || $0.s < 0 }) {
                legs = ways.enumerated().map { j, w in
                    let there = legs[j].s >= 0
                    return Leg(who: j, pl: h.path(w.pts.reversed()), s: there ? -stayOn[j] * 2.8 : 1e9, v: h.range(2.4, 3.1), hideAfter: true)
                }
                phase = .go
            }
        case .go:
            if moveLegs(n) {
                h.block(patch, false)
                for k in held { h.claimed.remove(k); h.mode[k] = 0 }
                phase = .done; return false
            }
        case .done: return false
        }
        return true
    }
    private func here(_ j: Int) -> Bool { phase == .go ? legs[j].s <= 0 : legs[j].s >= legs[j].pl.L }

    override func figures() -> [Figure] {
        if phase == .done { return [] }
        var out = legFigures().filter { !here($0.who) && $0.p.x.isFinite }
        if phase == .go { out = out.filter { legs[$0.leg].s < legs[$0.leg].pl.L } }
        let sea = -Double.pi / 2
        for j in spots.indices where here(j) { out.append(Figure(p: spots[j], who: j, leg: -1, moving: false, alpha: 1, carry: nil, small: false, dir: sea)) }
        return out
    }

    override func draw(_ t: Double, _ pen: Pens) {
        if phase == .done { return }
        // the tower: a scaffold two decks high (the judges up top under a tent roof, the commentators below),
        // a banner across the front, and its shadow on the sand
        let x = tower.x, y = tower.y
        let sv = h.now.sv, amt = h.now.amt
        pen.free()
        for dy in -13...0 { for dx in -6...6 { pen.towel(x + Double(dx) + Num.round(sv.x * 1.1), y + Double(dy) + Num.round(sv.y * 1.1), Colour.SHADOW, 0.28 * amt / 0.4) } }
        pen.own("contest tower")
        let steel = RGB(156, 158, 164), dark = RGB(110, 112, 118), deck = RGB(206, 194, 170)
        for dy in -13...0 { for lx in [-6.0, 6] { pen.plot(x + lx, y + Double(dy), steel, 1) } }
        for dx in -6...6 {
            pen.plot(x + Double(dx), y, dark, 1)
            for (dy, c) in [(-1, deck), (-2, deck), (-3, RGB(236, 236, 240))] { pen.plot(x + Double(dx), y + Double(dy), c, 1) }
            // (a cross-brace between the decks)
            let bx = Double(dx), by = -4 - Num.round(abs(bx) / 2)
            pen.plot(x + bx, y + by, dark, 1)
            for dy in -9...(-7) { pen.plot(x + bx, y + Double(dy), dy == -7 ? RGB(236, 236, 240) : deck, 1) }
            for dy in -13...(-10) { pen.plot(x + bx, y + Double(dy), (dx + 20) % 2 == 0 ? RGB(214, 38, 40) : RGB(248, 248, 248), 1) }
        }
        // people up on it, at the rail
        for (k, dx) in [-4.0, -1, 2, 4].enumerated() { pen.plot(x + dx, y - 8, party[k % party.count].shirt, 1); pen.plot(x + dx, y - 2, party[(k + 3) % party.count].hair, 1) }
        for dx in -5...5 { pen.plot(x + Double(dx), y + 1, dx % 2 == 0 ? RGB(30, 120, 200) : RGB(250, 210, 40), 1) }
        super.draw(t, pen)
        // tripods and long lenses out in front of the photographers
        pen.free()
        for j in 0..<shooters where here(j) {
            pen.plot(spots[j].x, spots[j].y - 2, RGB(40, 40, 44), 1)
            pen.plot(spots[j].x, spots[j].y - 3, RGB(232, 232, 228), 1)
        }
        // the jet ski, round and round outside, its wake behind
        if !loop.isEmpty {
            let u = Num.mod(t * 0.05, 1) * Double(loop.count)
            let i = Int(u) % loop.count, a = loop[i], b = loop[(i + 1) % loop.count], f = u - Double(Int(u))
            let p = a + (b - a) * f, d = (b - a) / max(0.01, Num.hypot(b.x - a.x, b.y - a.y))
            pen.own("jetski")
            pen.plotW(Num.round(p.x), Num.round(p.y), RGB(240, 240, 236), 1)
            pen.plotW(Num.round(p.x - d.x), Num.round(p.y - d.y), RGB(220, 40, 40), 1)
            pen.plotW(Num.round(p.x - d.x * 2), Num.round(p.y - d.y * 2), RGB(250, 80, 50), 1)
            pen.free()
            for k in 3...9 { pen.plotW(Num.round(p.x - d.x * Double(k)), Num.round(p.y - d.y * Double(k) + (k % 2 == 0 ? 0.6 : -0.6)), h.s.colFoam, 0.8 - Double(k) * 0.07) }
        }
    }
}

// MARK: - horseback riders along the water

/// Three to five horses in a string, walked along the water's edge, a rider on each, the guide's in front.
final class Riders: Happening {
    let way: PathLine, n: Int, coats: [RGB]
    static let GAP = 8.0

    init(_ h: Happenings, _ way: PathLine, _ n: Int) {
        self.way = way; self.n = n
        let all = [RGB(110, 70, 40), RGB(70, 46, 30), RGB(150, 104, 60), RGB(200, 180, 150), RGB(46, 36, 30), RGB(130, 90, 60)]
        coats = (0..<n).map { _ in all[Int(h.R() * Double(all.count)) % all.count] }
        super.init(h)
        party = (0..<n).map { _ in Happening.look([h.R(), h.R(), h.R()]) }
        flow = true
    }
    static func make(_ h: Happenings) -> Happening? {
        guard let pts = h.shoreWalk(6) else { return nil }
        return Riders(h, h.path(pts), 3 + Int(h.R() * 3))
    }
    override var describe: String { "\(n) horses" }
    private var at = 0.0
    /// (only round the string itself: they come along among everyone else)
    override func footprint() -> [P2] {
        stride(from: max(0, at - Riders.GAP * Double(n) - 4), through: min(way.L, at + 14), by: 2).map { pathAt(way, $0).p }
    }
    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        at += 1.5 * n.dt
        return at - Riders.GAP * Double(self.n) < way.L
    }
    override func figures() -> [Figure] { [] }
    override func draw(_ t: Double, _ pen: Pens) {
        let sv = h.now.sv, amt = h.now.amt
        for k in 0..<n {
            let u = at - Double(k) * Riders.GAP
            if u < 0 || u > way.L { continue }
            let a = pathAt(way, u).p, b = pathAt(way, min(way.L, u + 1)).p
            var d = b - a; let L = Num.hypot(d.x, d.y); if L < 0.01 { d = P2(1, 0) } else { d = d / L }
            let pp = P2(-d.y, d.x), c = coats[k], step = Num.mod((t * 4 + Double(k)).rounded(.down), 2) != 0
            // shadow first, as nothing solid
            pen.free()
            for j in -3...3 { let q = a + d * Double(j) + sv * 0.6; pen.plot(Num.round(q.x), Num.round(q.y), Colour.SHADOW, 0.3 * amt / 0.4) }
            pen.own("horses")
            // body, two wide; the head and neck out in front; the tail behind; legs stepping out either side
            for j in -2...2 { for w in [0.0, 1.0] { let q = a + d * Double(j) + pp * (w - 0.5); pen.plot(Num.round(q.x), Num.round(q.y), w == 0 ? c : Colour.mix(c, Colour.BLACK, 0.15), 1) } }
            for (j, col) in [(3.0, c), (4.0, Colour.mix(c, Colour.BLACK, 0.25))] { let q = a + d * j; pen.plot(Num.round(q.x), Num.round(q.y), col, 1) }
            let tail = a - d * 3.3 + pp * (step ? 0.4 : -0.4); pen.plot(Num.round(tail.x), Num.round(tail.y), Colour.mix(c, Colour.BLACK, 0.45), 1)
            for (j, sd) in [(1.6, 1.4), (-1.6, -1.4)] { let q = a + d * (j + (step ? 0.5 : -0.5)) + pp * sd; pen.plot(Num.round(q.x), Num.round(q.y), Colour.mix(c, Colour.BLACK, 0.35), 0.8) }
            // the rider, sitting up in the middle (the guide in a red shirt)
            let r = a - d * 0.3
            pen.plot(Num.round(r.x), Num.round(r.y), k == 0 ? RGB(200, 40, 40) : party[k].shirt, 1)
            pen.plot(Num.round(r.x + d.x), Num.round(r.y + d.y - 0.6), party[k].hair, 1)
        }
    }
}

// MARK: - a blowhole in the lava

/// Where the coast gives "blowhole": [x, y] (fractions of the view), the lava's edge nearest there with the sea
/// right against it. Every so often a wave drives up through it in a plume of spray that hangs, drifts off on
/// the wind and falls back as foam over the rock; a big set sends up two or three in a row.
final class Blowhole: Happening {
    let at: P2, out: P2
    private var next: Double, burst = -1.0, size = 1.0
    override var lingering: Bool { true }
    override var everyday: Bool { true }

    init(_ h: Happenings, _ at: P2, _ out: P2) {
        self.at = at; self.out = out
        next = h.range(3, 12)
        super.init(h)
    }
    static func make(_ h: Happenings) -> Happening? {
        let s = h.s
        guard !h.outings.contains(where: { $0 is Blowhole }), let fx = s.B["blowhole"][0].num, let fy = s.B["blowhole"][1].num else { return nil }
        let hint = P2(fx * Double(s.W), fy * Double(s.H))
        func t(_ p: P2) -> UInt8? { let x = Int(p.x), y = Int(p.y); return x >= 0 && y >= 0 && x < s.W && y < s.H ? s.T[y * s.W + x] : nil }
        var best: (P2, P2, Double)? = nil
        for y in max(2, Int(hint.y) - 50)...min(s.H - 3, Int(hint.y) + 50) { for x in max(2, Int(hint.x) - 50)...min(s.W - 3, Int(hint.x) + 50) {
            let p = P2(Double(x), Double(y)), here = s.T[y * s.W + x]
            guard here == 2 || here == 3 || here == 4 else { continue }
            let d = Num.hypot(p.x - hint.x, p.y - hint.y)
            if let b = best, b.2 <= d { continue }
            for dir in [P2(-1, 0), P2(1, 0), P2(0, -1), P2(0, 1), P2(0.7, -0.7), P2(-0.7, -0.7)]
                where [2.0, 4].allSatisfy({ t(p + dir * $0) == 0 }) && [2.0, 4].allSatisfy({ t(p - dir * $0).map { $0 >= 2 && $0 <= 4 } ?? false }) {
                best = (p - dir * 3, dir, d); break
            }
        } }
        guard let b = best else { return nil }
        return Blowhole(h, b.0, b.1)
    }
    override var describe: String { String(format: "at (%.0f, %.0f)", at.x, at.y) }
    override func footprint() -> [P2] { [] }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        if burst >= 0 { burst += n.dt; if burst > 7 { burst = -1 } }
        next -= n.dt
        if next <= 0 && burst < 0 {
            burst = 0; size = h.range(0.7, 1.3)
            // (a set: another close behind, now and then)
            next = h.R() < 0.3 ? h.range(4, 8) + 7 : h.range(10, 28)
        }
        // (it's always there; the director starts it again whenever this one's run its time)
        return since < 900
    }

    override func draw(_ t: Double, _ pen: Pens) {
        guard burst >= 0 else { return }
        pen.free()
        let foam = Colour.WHITE, sv = h.now.sv, wind = (P2(1, -0.2) * (0.3 + h.now.wind * 0.5) - out * 0.8)
        let fr = (t * 12).rounded(.down)
        // up it goes (seen from above, a spreading burst at the hole, and the plume leaning away from the sun's
        // side as it rises, its shadow thrown on the rock), then it hangs and drifts off
        let rise = min(1, burst / 0.8), hang = max(0, burst - 0.8) / 6.2
        let tall = 22 * size * rise
        for k in 0..<Int(110 * size) {
            let r1 = Noise.hash2(Double(k), fr, seed), r2 = Noise.hash2(fr, Double(k), seed + 1), r3 = Noise.hash2(Double(k), 3, seed + 2)
            let up = r3 * tall, spread = (1.2 + up * 0.3) * (1 + hang * 2)
            let p = at + out * (r1 * 1.5) + P2((r2 - 0.5) * spread * 2, -up * 0.6) + wind * (hang * 18 + up * 0.15)
            let a = (1 - hang) * (0.8 + 0.2 * (1 - r3)) * (rise < 1 ? 1 : 1 - hang * 0.4)
            if a <= 0.05 { continue }
            pen.plot(Num.round(p.x), Num.round(p.y), foam, min(1, a))
            if k % 4 == 0 && h.now.amt > 0.1 { pen.plot(Num.round(p.x + sv.x * up * 0.12), Num.round(p.y + sv.y * up * 0.12 + up * 0.6), Colour.SHADOW, 0.25 * a) }
        }
        // the water running back off the rock round the hole
        if burst > 0.5 && burst < 5 {
            let f = (burst - 0.5) / 4.5
            for k in 0..<14 {
                let a = Double(k) / 14 * 2 * Double.pi, r = 2 + f * 4
                pen.plot(Num.round(at.x + cos(a) * r), Num.round(at.y + sin(a) * r * 0.7), h.s.colFoam, 0.6 * (1 - f))
            }
        }
    }
}
