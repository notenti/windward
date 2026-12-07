// Bathers: the people in the sea get there the way anyone does, by wading in off the sand.
//
// The crowd says how many swimmers, snorkelers and surfers waiting for a wave should be out. Whoever it
// brings walks down from a towel that's out nearby (or in off the edge of the scene, where there's none),
// wades in and swims (or paddles a board) out to their place; whoever it sends home swims back in, walks up
// the sand and sits down at a towel nearby (or walks off the edge of the scene). A few at a time, like the
// towels' people (see Happenings.flow); only when the clock races on faster than anyone could swim does the
// rest of the crowd simply come and go.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

enum BathKind: Int { case swimmer, snorkeler, surfer }
/// one of the people who swim or surf (riders on the waves aren't: they come and go off the edge of the scene)
struct Bather: Hashable { var kind: BathKind; var i: Int }

extension Happenings {
    static let BATH_AT_ONCE = 4, BATH_BACKLOG = 8

    /// every swimmer, snorkeler and surfer waiting for a wave, by kind
    private var bathCounts: [Int] { [s.swimmers.count, s.snorkelers.count, s.surfers.count] }

    /// should bather b be in the sea, by the crowd?
    func bathWanted(_ b: Bather) -> Bool {
        switch b.kind {
        case .swimmer: return s.swimmers[b.i].vis < now.crowd
        case .snorkeler: return s.snorkelers[b.i].vis < now.crowd
        case .surfer: return !(s.surfers[b.i].vis > now.surfers)
        }
    }
    /// is bather b in the sea where they belong (not on their way there, or back)?
    func bathShown(_ b: Bather) -> Bool {
        b.kind.rawValue < bathOn.count && b.i < bathOn[b.kind.rawValue].count && bathOn[b.kind.rawValue][b.i] && !bathBusy.contains(b)
    }
    /// where bather b is at time t, as drawn
    func bathAt(_ b: Bather, _ t: Double) -> P2 {
        switch b.kind {
        case .swimmer: return s.swimmerAt(b.i, t)
        case .snorkeler: return s.snorkelerAt(b.i, t)
        case .surfer: return s.surferAt(b.i, t) + P2(0, 2)
        }
    }
    /// how bather b swims out to their place or back in: as they are once they're there
    func bathAfloat(_ b: Bather) -> Afloat {
        switch b.kind {
        case .swimmer: return s.swimmers[b.i].board != nil ? .swim(.board) : .swim(.crawl)
        case .snorkeler: return .swim(.snorkel)
        case .surfer: return .paddle(s.surfers[b.i].long ? .long : .short)
        }
    }
    /// what bather b looks like on the way, and the board they carry, if any
    func bathLook(_ b: Bather) -> (Beachgoer, RGB?) {
        switch b.kind {
        case .swimmer: let w = s.swimmers[b.i]; return (Beachgoer(hair: w.hair, skin: w.skin, shirt: w.skin), w.board)
        case .snorkeler: let w = s.snorkelers[b.i]; return (Beachgoer(hair: w.suit, skin: w.skin, shirt: w.suit), nil)
        case .surfer: let w = s.surfers[b.i]; return (Beachgoer(hair: w.hair, skin: w.skin, shirt: s.surferSuit(w)), w.board)
        }
    }

    /// Before the frame is drawn: the first time, everyone the crowd wants is in the sea already.
    func latchBathers(_ live: LiveInputs) {
        let counts = bathCounts
        guard bathOn.count != 3 || zip(bathOn, counts).contains(where: { $0.count != $1 }) else { return }
        let c = live.crowd
        bathOn = [s.swimmers.map { $0.vis < c }, s.snorkelers.map { $0.vis < c }, s.surfers.map { !$0.ride && !($0.vis > live.surfers) }]
    }

    /// Send a few people into the sea, or out of it, as the crowd says: a few at a time, staggered.
    func bathFlow() {
        guard now.t >= nextBath, bathOn.count == 3 else { return }
        nextBath = now.t + 0.5
        // (a swimmer in a story of their own, being rescued say, stays where the story has them)
        let taken = Set(outings.compactMap { $0.takes })
        var ins: [Bather] = [], outs: [Bather] = []
        for (k, n) in bathCounts.enumerated() {
            let kind = BathKind(rawValue: k)!
            for i in 0..<n {
                let b = Bather(kind: kind, i: i)
                if (kind == .surfer && s.surfers[i].ride) || bathBusy.contains(b) || taken.contains(b) || hides(swimmer: kind == .swimmer ? i : -1) { continue }
                let want = bathWanted(b), on = bathOn[k][i]
                if want && !on { ins.append(b) } else if !want && on { outs.append(b) }
            }
        }
        // more waiting than could ever swim out (or in) in time, or the clock racing on: the rest just are
        // there, or aren't
        let keep = racing ? 0 : Happenings.BATH_BACKLOG
        for b in ins.dropFirst(keep) { bathOn[b.kind.rawValue][b.i] = true; noteSpot("\(b.kind) \(b.i) in", racing ? "racing" : "backlog") }
        for b in outs.dropFirst(keep) { bathOn[b.kind.rawValue][b.i] = false; noteSpot("\(b.kind) \(b.i) out", racing ? "racing" : "backlog") }
        ins = Array(ins.prefix(keep)); outs = Array(outs.prefix(keep))
        guard now.t >= nextBathTry, outings.filter({ $0 is Dip }).count < Happenings.BATH_AT_ONCE else { return }
        // one at a time (finding the way is work), any of them: who goes first needn't follow any order
        let arriving = ins.count >= outs.count, list = arriving ? ins : outs
        guard !list.isEmpty else { return }
        let b = list[Int((R() * Double(list.count)).rounded(.down)) % list.count]
        nextBathTry = now.t + 2
        guard let o = Dip.make(self, b, arriving: arriving) else {
            bathNoWay[b, default: 0] += 1
            if bathNoWay[b]! >= 3 { bathNoWay[b] = nil; bathOn[b.kind.rawValue][b.i] = arriving; noteSpot("\(b.kind) \(b.i) \(arriving ? "in" : "out")", "no way") }
            return
        }
        o.flow = true
        if clashes(o) { o.cancel(); return }
        bathNoWay[b] = nil
        o.kind = arriving ? "bather in" : "bather out"; o.flow = true
        o.begin()
        outings.append(o)
        Happenings.trace?(String(format: "%6.1f %@ ", now.t, o.kind) + o.describe)
        nextBathTry = now.t + range(1, 4)
    }

    /// The water round everyone in the sea just now but bather b: where they bob about, which nobody swims
    /// through (2 in `waterMask`), and a stroke or two round that, which they keep clear of where they can (1).
    /// (Cleared again by the next call.)
    func markWater(except b: Bather?) {
        if waterMask.count != s.N { waterMask = [UInt8](repeating: 0, count: s.N) }
        for i in waterMarked { waterMask[i] = 0 }
        waterMarked.removeAll(keepingCapacity: true)
        // (everyone bobs about a few pixels either way of their place: an ellipse round it)
        func disc(_ c: P2, _ rx: Int, _ ry: Int) {
            let X = Int(Num.round(c.x)), Y = Int(Num.round(c.y)), mx = rx + 2, my = ry + 2
            for dy in -my...my { for dx in -mx...mx {
                let x = X + dx, y = Y + dy
                guard x >= 0 && y >= 0 && x < s.W && y < s.H else { continue }
                let inner = Double(dx * dx) / Double(rx * rx) + Double(dy * dy) / Double(ry * ry) <= 1
                let outer = Double(dx * dx) / Double(mx * mx) + Double(dy * dy) / Double(my * my) <= 1
                if !outer { continue }
                let i = y * s.W + x, v: UInt8 = inner ? 2 : 1
                if waterMask[i] == 0 { waterMarked.append(i) }
                waterMask[i] = max(waterMask[i], v)
            } }
        }
        // (each as far as they reach as drawn, arms, fins and board and all, and room for someone swimming past)
        for (i, sw) in s.swimmers.enumerated() where Bather(kind: .swimmer, i: i) != b && (bathShown(Bather(kind: .swimmer, i: i)) || hides(swimmer: i)) {
            if sw.board != nil { disc(P2(sw.x, sw.y + 1), 9, 7) } else { disc(P2(sw.x, sw.y + 0.5), 8, 6) }
        }
        for (i, sn) in s.snorkelers.enumerated() where Bather(kind: .snorkeler, i: i) != b && bathShown(Bather(kind: .snorkeler, i: i)) { disc(P2(sn.x, sn.y + 2), 9 + Int(abs(sn.drift) * 8), 7) }
        for (i, sf) in s.surfers.enumerated() where !sf.ride && Bather(kind: .surfer, i: i) != b && bathShown(Bather(kind: .surfer, i: i)) { disc(P2(sf.x0, s.surferAt(i, now.t).y + 5), 17, 10) }
    }

    /// What it costs to go through a pixel on the way between the sand and someone's place in the sea: open
    /// water clear of everyone else in it, or wherever people walk.
    func bathCost(_ i: Int, allow: Rect?) -> Float? {
        if s.T[i] == 0 {
            // (a river or a lagoon is water like any other here; close by the rocks, only if there's no other way)
            if s.over[i] != 0 || avoidFixed[i] != 0 || waterMask[i] == 2 { return nil }
            return waterMask[i] == 1 || s.nearRock[i] != 0 ? 4 : 1
        }
        return walkCost(i, allow)
    }
}

/// Someone wading into the sea to their place in it, or coming out and up the sand.
final class Dip: Happening {
    let b: Bather, arriving: Bool
    /// the towel they come from or go to (-1: off the edge of the scene)
    let towel: Int
    private let way: PathLine, board: RGB?
    private enum Phase { case walk, settle, done }
    private var phase = Phase.walk
    /// where they finished the way, on arriving (they then swim the last stretch to their place as it moves)
    private var end = P2(0, 0)

    override var takes: Bather? { b }

    private init(_ h: Happenings, _ b: Bather, arriving: Bool, towel: Int, way: PathLine) {
        self.b = b; self.arriving = arriving; self.towel = towel; self.way = way
        let (look, bd) = h.bathLook(b)
        board = bd
        super.init(h)
        party = [look]
    }
    override var describe: String { String(format: "%@ %d %@ %@", "\(b.kind)", b.i, arriving ? "from" : "to", towel >= 0 ? "towel \(towel)" : "the edge") }

    /// a way between bather b's place in the sea and a towel that's out nearby, or the edge of the scene
    static func make(_ h: Happenings, _ b: Bather, arriving: Bool) -> Dip? {
        let s = h.s, p = h.bathAt(b, h.now.t), start = h.cell(p)
        h.markWater(except: b)
        guard s.T[start] == 0, h.waterMask[start] < 2 else { return nil }
        // the nearest towels out within reach (each one's own towel, and the pixel round it, may be stepped on)
        var near: [(Int, Double)] = []
        for (k, tw) in s.towelsLive.enumerated() where !h.claimed.contains(k) && h.towelOut(k, h.now.crowd) {
            let d = Num.hypot(tw.x + 2 - p.x, tw.y + 1 - p.y)
            if d < 130 { near.append((k, d)) }
        }
        var cells: [Int]? = nil, towel = -1
        for (k, d) in near.sorted(by: { $0.1 < $1.1 }).prefix(2) {
            let tw = s.towelsLive[k], rect = Rect(x: tw.x, y: tw.y, w: 5, h: 11), top = P2(tw.x + 2, tw.y + 1), goal = h.cell(top)
            if let c = h.route(from: [start], cost: { h.bathCost($0, allow: rect) }, goal: { $0 == goal }, limit: Float(d) * 2 + 20, toward: top) { cells = c; towel = k; break }
        }
        if cells == nil {
            // (no towel near: up the beach to where the way off the scene is known, and off it)
            guard let lead = h.route(from: [start], cost: { h.bathCost($0, allow: nil) }, goal: { s.T[$0] != 0 && h.exitField[$0].isFinite }, limit: 300),
                  let rest = h.exitDescent(from: lead[lead.count - 1]) else { return nil }
            let c = lead + rest.dropFirst()
            // a few steps beyond the edge, out of sight
            let e = h.pt(c[c.count - 1]), W = Double(s.W - 1), H = Double(s.H - 1)
            let out = e.x <= 0 ? P2(-1, 0) : e.x >= W ? P2(1, 0) : e.y >= H ? P2(0, 1) : P2(0, -1)
            var pts = c.map(h.pt)
            for k in 1...8 { pts.append(e + out * Double(k)) }
            pts[0] = p
            return Dip(h, b, arriving: arriving, towel: -1, way: h.path(arriving ? Array(pts.reversed()) : pts))
        }
        var pts = cells!.map(h.pt)
        pts[0] = p
        return Dip(h, b, arriving: arriving, towel: towel, way: h.path(arriving ? Array(pts.reversed()) : pts))
    }

    override func footprint() -> [P2] { along([way]) }
    override func stops() -> [P2] { [pathAt(way, 0).p, pathAt(way, way.L).p] }

    override func begin() {
        h.bathBusy.insert(b)
        // on the way out they leave their place in the sea now (and are drawn by the walk instead)
        if !arriving { h.bathOn[b.kind.rawValue][b.i] = false }
        let v = h.range(2.4, 3.2)
        legs = [Leg(who: 0, pl: way, s: arriving ? -0.01 : 0, v: v, hideBefore: arriving, hideAfter: !arriving)]
    }
    override func cancel() {}

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .walk:
            if moveLegs(n) {
                if !arriving { return finish() }
                end = pathAt(way, way.L).p; phase = .settle; since = 0
            }
        case .settle:
            // the last stroke or two to their place, wherever it's drifted to by now
            if since >= 1.2 { h.bathOn[b.kind.rawValue][b.i] = true; return finish() }
        case .done: return false
        }
        return true
    }
    private func finish() -> Bool {
        h.bathBusy.remove(b)
        phase = .done
        return false
    }
    override func giveUp() -> Bool {
        h.bathOn[b.kind.rawValue][b.i] = arriving
        h.noteSpot("\(b.kind) \(b.i) \(arriving ? "in" : "out")", "stuck")
        return finish()
    }

    override func figures() -> [Figure] {
        switch phase {
        case .walk:
            // carrying a board down the sand, lying on it once in the water
            let how = h.bathAfloat(b)
            return legFigures(carry: { _ in self.board }, board: { _ in self.board }).map { var f = $0; f.afloat = how; return f }
        case .settle:
            let u = LiveMath.smooth(0, 1.2, since), to = h.bathAt(b, h.now.t), d = to - end
            return [Figure(p: end + d * u, who: 0, leg: -1, moving: true, alpha: 1, carry: nil, board: board,
                           dir: abs(d.x) + abs(d.y) > 0.1 ? atan2(d.y, d.x) : nil, afloat: h.bathAfloat(b))]
        case .done: return []
        }
    }
}

extension Happenings {
    /// A swimmer near a towel for one of its party to become (on arriving: one not in the sea yet, best one the
    /// crowd wants there) or to be (on leaving: one in the sea, best one the crowd wants out), and their way
    /// between the towel and the swimmer's place, from the towel.
    func pickBather(for spot: P2, rect: Rect, arriving: Bool) -> (Bather, PathLine)? {
        let taken = Set(outings.compactMap { $0.takes })
        var list: [(Bather, Double)] = []
        for (i, sw) in s.swimmers.enumerated() where sw.board == nil {
            let b = Bather(kind: .swimmer, i: i)
            if bathBusy.contains(b) || taken.contains(b) || hides(swimmer: i) { continue }
            if arriving ? bathOn[0][i] : !bathShown(b) { continue }
            let d = Num.hypot(sw.x - spot.x, sw.y - spot.y)
            if d > 110 { continue }
            list.append((b, d - (bathWanted(b) == arriving ? 40 : 0)))
        }
        // (the nearest: finding the way is work)
        for (b, _) in list.sorted(by: { $0.1 < $1.1 }).prefix(1) {
            let p = bathAt(b, now.t), goal = cell(spot)
            markWater(except: b)
            guard s.T[cell(p)] == 0, waterMask[cell(p)] < 2,
                  let cells = route(from: [cell(p)], cost: { self.bathCost($0, allow: rect) }, goal: { $0 == goal }, limit: 170, toward: spot) else { continue }
            var pts = cells.map(pt)
            pts[0] = p
            return (b, path(Array(pts.reversed())))
        }
        return nil
    }
}
