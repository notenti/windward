// Visitors: the people who come to something on the land (a family to their pop-up tent, someone to the
// queue at a food truck, a couple to watch a turtle basking, someone to lie on a sun lounger) walk there, and
// walk away again.
//
// As with the towels and the bathers, the crowd says who should be there; whoever it brings walks in off the
// edge of the scene to their place, and whoever it sends home walks off again, a few at a time. Whoever's at
// the front of a food truck's queue when a seat at its picnic table is wanted gets their food and sits down
// there (and the queue moves up behind them); with nobody queueing, someone brings theirs from elsewhere. The first of
// a family to come brings the tent, rolled up, and the cooler, and the tent goes up once they're there; the
// last to go takes it down before they leave, and carries it off.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

/// someone at a place on the land: `kind` 0 a camper at tent `i` (`k` which of the family), 1 someone in
/// the queue at food truck `i` (`k` their place in it), 2 the couple watching basking turtle `i`, 3 whoever
/// lies on sun lounger `i`, 4 someone eating at food truck `i`'s picnic table (`k` which side)
struct Visit: Hashable { var kind: Int; var i: Int; var k: Int }

extension Happenings {
    /// at most this many visitors on their way at once (more would only get in each other's way), and this many
    /// waiting to go (any more just come or go; more where there are more of them, a row of loungers)
    var visitAtOnce: Int { 3 }
    var visitBacklog: Int { max(6, visits.count / 4) }
    /// how long a tent takes to go up, or come down
    static let PITCH_S = 4.0

    /// everyone who might visit, with how busy the beach must be for them to be there, where they stand, and
    /// the ground that's theirs to walk over (the tent's pitch, the truck's patch, the stretch by the turtle)
    var visits: [(v: Visit, vis: Double, at: P2, ground: Rect)] {
        var out: [(Visit, Double, P2, Rect)] = []
        for (i, cp) in s.camps.enumerated() {
            // (the pitch is theirs to walk on, but not through the tent while it's up: see pitchTents)
            for (k, p) in cp.ppl.enumerated() { out.append((Visit(kind: 0, i: i, k: k), p.3, P2(cp.x + [-2.0, 9, 3][k], cp.y + [3.0, 5, 9][k] + 1), Rect(x: cp.x - 2, y: cp.y, w: 13, h: 12))) }
        }
        for (i, tr) in s.trucks.enumerated() {
            for (k, p) in tr.q.enumerated() { out.append((Visit(kind: 1, i: i, k: k), p.3, P2(tr.x + 7, tr.y + 4 + Double(k) * 2 + (k > 1 ? 1 : 0)), Rect(x: tr.x, y: tr.y, w: 12, h: 14))) }
        }
        // (the turtle watchers stand off to its side: their ground stops short of the turtle, whichever way it lies)
        for (i, tb) in s.baskers.enumerated() { if let f = tb.fans { out.append((Visit(kind: 2, i: i, k: 0), f.5, P2(tb.x + 8, tb.y + 5), Rect(x: tb.x + 6, y: tb.y - 5, w: 6, h: 12))) } }
        for (i, st) in s.seats.enumerated() { out.append((Visit(kind: 3, i: i, k: 0), st.vis, P2(st.x + 1, st.y + 3), st.ground)) }
        for (i, tr) in s.trucks.enumerated() {
            // (wanted only once the beach is busier than it takes for someone to be queueing: that's who sits down)
            for k in 0..<2 {
                let vis = max(0.3 + 0.3 * Noise.hash2(Double(i), Double(k), s.sd + 640), tr.q[0].3 + 0.04 * Double(k + 1))
                out.append((Visit(kind: 4, i: i, k: k), vis, Happenings.dinerSeat(tr, k), Rect(x: tr.x, y: tr.y, w: 12, h: 14)))
            }
        }
        return out
    }

    /// is visitor v at their place (not on their way there, or away)?
    func visitShown(_ v: Visit) -> Bool { visitOn[v] == true && !visitBusy.contains(v) }
    /// is anyone of tent i's family there (with the cooler they brought)?
    func campOccupied(_ i: Int) -> Bool { s.camps[i].ppl.indices.contains { visitShown(Visit(kind: 0, i: i, k: $0)) } }
    /// where someone sits at a food truck's picnic table: on its far side (k 0) or its near side (k 1)
    static func dinerSeat(_ tr: Truck, _ k: Int) -> P2 { k == 0 ? P2(tr.x + 8, tr.y + 8) : P2(tr.x + 11, tr.y + 12) }
    /// how far up tent i is (0 rolled up and away, 1 pitched)
    func tentUp(_ i: Int) -> Double { pitch[i, default: 0] }

    /// Each frame: a tent goes up while its family's there, and comes down once the last of them is leaving
    /// (who waits for it, see Stroll). While it's up, nobody walks through it, nor brushes its side.
    func pitchTents(_ dt: Double) {
        for i in s.camps.indices {
            let want = campOccupied(i) ? 1.0 : 0.0, p = pitch[i, default: 0]
            guard p != want else { continue }
            let q = want > p ? min(1, p + dt / Happenings.PITCH_S) : max(0, p - dt / Happenings.PITCH_S)
            pitch[i] = q
            if (p > 0) != (q > 0) { block(tentCells(i), q > 0) }
        }
    }
    /// the pixels tent i covers when it's up, and a pixel round it
    func tentCells(_ i: Int) -> [P2] {
        let cp = s.camps[i]
        var out: [P2] = []
        for y in -1...8 { for x in -1...8 { out.append(P2(cp.x + Double(x), cp.y + Double(y))) } }
        return out
    }

    /// who visitor v is: what they look like, and what they carry
    func visitParty(_ v: Visit) -> [Beachgoer] {
        switch v.kind {
        case 0: let p = s.camps[v.i].ppl[v.k]; return [Beachgoer(hair: p.2, skin: p.0, shirt: p.1)]
        case 1: let p = s.trucks[v.i].q[v.k]; return [queueLook[v] ?? Beachgoer(hair: p.2, skin: p.0, shirt: p.1)]
        case 3: return [s.seats[v.i].look]
        case 4: let p = s.trucks[v.i].q[v.k]; return [dinerLook[v] ?? Beachgoer(hair: p.2, skin: p.0, shirt: p.1)]
        default:
            let f = s.baskers[v.i].fans!
            return [Beachgoer(hair: f.2, skin: f.1, shirt: f.0), Beachgoer(hair: HAIR[0], skin: f.4, shirt: f.3)]
        }
    }

    /// Before the frame is drawn: the first time, everyone the crowd wants is there already.
    func latchVisitors(_ c: Double) {
        guard !visitsSet else { return }
        visitsSet = true
        for (v, vis, _, _) in visits { visitOn[v] = vis < c }
        // (and the tents of those there already are up)
        for i in s.camps.indices where campOccupied(i) { pitch[i] = 1; block(tentCells(i), true) }
    }

    /// Send a few people to their places on the land, or away from them, as the crowd says.
    func visitFlow() {
        guard now.t >= nextVisit, visitsSet else { return }
        nextVisit = now.t + 0.5
        var ins: [(Visit, P2, Rect)] = [], outs: [(Visit, P2, Rect)] = []
        for (v, vis, at, ground) in visits where !visitBusy.contains(v) {
            let want = vis < now.crowd, on = visitOn[v] == true
            if want && !on { ins.append((v, at, ground)) } else if !want && on { outs.append((v, at, ground)) }
        }
        let keep = racing ? 0 : visitBacklog
        for (v, _, _) in ins.dropFirst(keep) { visitOn[v] = true; noteSpot("visitor \(v.kind):\(v.i):\(v.k) in", racing ? "racing" : "backlog") }
        for (v, _, _) in outs.dropFirst(keep) { visitOn[v] = false; noteSpot("visitor \(v.kind):\(v.i):\(v.k) out", racing ? "racing" : "backlog") }
        guard now.t >= nextVisitTry, outings.filter({ $0 is Stroll }).count < visitAtOnce else { return }
        // one at a time (finding the way is work)
        let arriving = ins.count >= outs.count
        guard let (v, at, ground) = (arriving ? ins : outs).prefix(keep).first(where: { visitBlocked[$0.0, default: 0] <= now.t }) else { return }
        nextVisitTry = now.t + 2
        // (a seat at a picnic table: whoever's at the front of the queue, with their food, if anyone is)
        let front = Visit(kind: 1, i: v.i, k: 0)
        // (and if someone's on their way to the front of it, or about to be, the seat waits for them)
        if v.kind == 4 && arriving && !visitShown(front) && s.trucks[v.i].q[0].3 < now.crowd && !racing { visitBlocked[v] = now.t + 10; return }
        let moveUp = v.kind == 4 && arriving && visitShown(front) ? Stroll.fromQueue(self, v, front, at, ground) : nil
        guard let o = moveUp ?? Stroll.make(self, v, at, ground, arriving: arriving) else {
            visitNoWay[v, default: 0] += 1
            if visitNoWay[v]! >= 3 { visitNoWay[v] = nil; visitOn[v] = arriving; noteSpot("visitor \(v.kind):\(v.i):\(v.k) \(arriving ? "in" : "out")", "no way") }
            return
        }
        // (a visitor waits till their whole way is clear of everyone else's, not just their place: there's no
        // hurry, and meeting someone head on along it is what gets people stuck)
        o.flow = false
        if clashes(o) { visitBlocked[v] = now.t + range(15, 30); o.cancel(); return }
        o.flow = true
        visitNoWay[v] = nil; visitBlocked[v] = nil
        o.kind = arriving ? "visitor in" : "visitor out"; o.flow = true
        o.begin()
        outings.append(o)
        Happenings.trace?(String(format: "%6.1f %@ ", now.t, o.kind) + o.describe)
        nextVisitTry = now.t + range(2, 6)
    }
}

/// Someone walking in off the edge of the scene to their place on the land, or away from it again.
final class Stroll: Happening {
    let v: Visit, arriving: Bool
    private let way: PathLine
    /// the cooler and the rolled-up tent, carried by the first of a family to come (or the last to go)
    private let cooler: RGB?
    /// who left the queue to sit down with their food (a diner who came from it)
    private var from: Visit? = nil
    /// a diner on their way to the table carries their food
    private var food: RGB? { v.kind == 4 && arriving ? RGB(248, 246, 238) : nil }
    private var tent: RGB? { cooler != nil ? h.s.camps[v.i].c : nil }

    private init(_ h: Happenings, _ v: Visit, arriving: Bool, way: PathLine) {
        self.v = v; self.arriving = arriving; self.way = way
        cooler = v.kind == 0 && !h.s.camps[v.i].ppl.indices.contains { $0 != v.k && h.visitShown(Visit(kind: 0, i: v.i, k: $0)) } ? h.s.camps[v.i].cooler : nil
        super.init(h)
        party = h.visitParty(v)
    }
    override var describe: String {
        String(format: "%@ %d (%d) at (%.0f, %.0f)%@%@", ["camper at tent", "in the queue at truck", "turtle watchers at", "sunbather on lounger", "diner at truck"][v.kind], v.i, v.k,
               pathAt(way, arriving ? way.L : 0).p.x, pathAt(way, arriving ? way.L : 0).p.y, cooler != nil ? (arriving ? ", bringing the tent" : ", taking the tent") : "",
               from != nil ? ", from the front of the queue" : "")
    }

    /// From the front of food truck v.i's queue to seat v at its picnic table, round the table and the rest of
    /// the queue.
    static func fromQueue(_ h: Happenings, _ v: Visit, _ front: Visit, _ at: P2, _ ground: Rect) -> Stroll? {
        let tr = h.s.trucks[v.i], W = h.s.W, start = P2(tr.x + 7, tr.y + 4)
        let others = (1..<tr.q.count).map { k in P2(tr.x + 7, tr.y + 4 + Double(k) * 2 + (k > 1 ? 1 : 0)) }
        let goal = h.cell(at)
        guard let r = h.route(from: [h.cell(start)], cost: { i in
            if i == goal { return 1 }
            let x = Double(i % W), y = Double(i / W)
            // (not across the table, nor through where anyone else queues)
            if x >= tr.x + 8 && x <= tr.x + 11 && y >= tr.y + 9 && y <= tr.y + 11 { return nil }
            if others.contains(where: { (x == $0.x || x == $0.x + 1) && y == $0.y }) { return nil }
            return h.walkCost(i, ground)
        }, goal: { $0 == goal }, limit: 300) else { Happenings.trace?(String(format: "%6.1f   (no way from the queue to the table at truck %d)", h.now.t, v.i)); return nil }
        // (they're who sits down: the one who was queueing)
        h.dinerLook[v] = h.visitParty(front).first
        let o = Stroll(h, v, arriving: true, way: h.path(r.map(h.pt)))
        o.from = front
        return o
    }

    static func make(_ h: Happenings, _ v: Visit, _ at: P2, _ ground: Rect, arriving: Bool) -> Stroll? {
        // (someone bringing food from elsewhere looks like whoever they are)
        if v.kind == 4 && arriving { let p = h.s.trucks[v.i].q[(v.k + 2) % h.s.trucks[v.i].q.count]; h.dinerLook[v] = Beachgoer(hair: p.2, skin: p.0, shirt: p.1) }
        guard var r = h.exitRoute(from: at, allow: ground) else { return nil }
        r[0] = at
        return Stroll(h, v, arriving: arriving, way: h.path(arriving ? Array(r.reversed()) : r))
    }

    override func footprint() -> [P2] { along([way]) }
    override func stops() -> [P2] { [arriving ? pathAt(way, way.L).p : pathAt(way, 0).p] }

    override func begin() {
        h.visitBusy.insert(v)
        if !arriving { h.visitOn[v] = false }
        // (out of the queue: their place in it is free for the next to come, someone else)
        if let f = from { h.visitOn[f] = false; h.visitBusy.insert(f); h.queueLook[f] = Happening.look([h.R(), h.R(), h.R()]) }
        legs = party.indices.map { w in
            Leg(who: w, pl: way, s: (arriving ? -0.01 : 0) - Double(w) * 4, v: h.range(2.6, 3.2), hideBefore: arriving, hideAfter: !arriving, follows: w - 1)
        }
    }

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        // the last of a family to go takes the tent down first
        if !arriving && tent != nil && h.tentUp(v.i) > 0 { return true }
        if moveLegs(n) {
            if arriving { h.visitOn[v] = true }
            h.visitBusy.remove(v)
            if let f = from { h.visitBusy.remove(f) }
            return false
        }
        return true
    }

    override func giveUp() -> Bool {
        h.visitOn[v] = arriving; h.visitBusy.remove(v)
        if let f = from { h.visitBusy.remove(f) }
        h.noteSpot("visitor \(v.kind):\(v.i):\(v.k) \(arriving ? "in" : "out")", "stuck")
        return true
    }

    override func figures() -> [Figure] {
        var out = legFigures(carry: { L in L.who == 0 ? self.cooler ?? self.food : nil })
        // (the tent, rolled up over a shoulder, once it's down: not while it's being taken down)
        if let t = tent, arriving || h.tentUp(v.i) <= 0 { for i in out.indices where out[i].who == 0 && out[i].alpha >= 1 { out[i].pole = t } }
        return out
    }
}
