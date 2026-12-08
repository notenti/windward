// Now and then: things that happen on the beach at random, so a place never runs like clockwork.
//
// Everything else in a scene follows the clock: the crowd fills the sand by lunch, towels come and go as it
// does, cars go round their lanes. The happenings are the stories in between, with a beginning and an end,
// that leave the beach a little changed. A director looks around every few seconds and, if the moment suits
// one (the light, how busy the beach is, whether it's filling up or emptying), starts it. Each kind keeps its
// own gap between turns, with some jitter, so nothing comes round on a beat.
//
// Coming and going: one of the cars on the road pulls over to the kerb and parks (or, where there's no road,
// people walk in off the edge of the scene), the people get out, walk down to a spot on the sand and roll out
// a towel; one lies down and the other goes in for a swim. Later the same people come out of the sea, roll the
// towel up, walk back to their car and pull out into the traffic again.
//
// Nobody just appears on the sand, or vanishes from it. The crowd says how many towels should be out; when it
// rises past a towel, the towel stays away until its people have come and set it out, and when it falls below
// one, it stays out until they've packed up and gone (see `latch` and `flow`). So the beach fills through the
// morning as people arrive, a few at a time, and empties in the evening as they head home. Only when the
// clock races ahead faster than anyone could walk (as it can in the tools' fast runs) does the rest of the crowd
// simply come and go.
//
// Like everything else, they keep out of each other's way: a way is found round whatever's put down on the
// sand, the swimmers and the crabs; nobody steps into a road with a car coming, or across a footpath or a
// beach walker's way with someone on it; and two happenings never set off along ways that meet.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

/// How someone in a happening looks.
struct Beachgoer { var hair, skin, shirt: RGB }

/// The frame's own pens (so the overlap check sees what a happening draws, like everything else).
struct Pens {
    let plot: (Double, Double, RGB, Double) -> Void
    let plotW: (Double, Double, RGB, Double) -> Void
    let towel: (Double, Double, RGB, Double) -> Void
    let own: (String) -> Void
    /// what's drawn next isn't anything solid (spray, flotsam): nothing to keep out of anyone's way
    let free: () -> Void
    /// light given off (a flame, a screen): drawn over the frame after the night's darkened it
    var glow: (Double, Double, RGB, Double) -> Void = { _, _, _, _ in }
}

fileprivate struct MinHeap {
    var k: [Float] = [], v: [Int32] = []
    var isEmpty: Bool { k.isEmpty }
    mutating func push(_ key: Float, _ val: Int32) {
        k.append(key); v.append(val)
        var i = k.count - 1
        while i > 0 { let p = (i - 1) / 2; if k[p] <= k[i] { break }; k.swapAt(p, i); v.swapAt(p, i); i = p }
    }
    mutating func pop() -> (Float, Int32) {
        let top = (k[0], v[0]), lk = k.removeLast(), lv = v.removeLast()
        if !k.isEmpty {
            k[0] = lk; v[0] = lv
            var i = 0
            let n = k.count
            while true {
                let l = 2 * i + 1, r = l + 1
                var m = i
                if l < n && k[l] < k[m] { m = l }
                if r < n && k[r] < k[m] { m = r }
                if m == i { break }
                k.swapAt(m, i); v.swapAt(m, i); i = m
            }
        }
        return top
    }
}

final class Happenings {
    unowned let s: Scene
    private var rng: Mulberry32
    func R() -> Double { rng.next() }
    func range(_ a: Double, _ b: Double) -> Double { a + R() * (b - a) }

    struct Now { var t = 0.0, dt = 0.0, hour = 12.0, crowd = 1.0, walkers = 1.0, surfers = 1.0, lights = 0.0, trend = 0.0, amt = 0.3
        var wind = 0.0, tide = 0.0, rain = 0.0, fog = 0.0, clouds = 0.0, sv = P2(0, 0), showIn = Double.nan
        /// the month (1–12) and day of the week (Sunday 0), where they're known (0 and -1 where not)
        var month = 0, weekday = -1 }
    private(set) var now = Now()

    /// Each towel: 0 out as the crowd says; 1 put away (not here yet, or packed up and gone); 2 out whatever the
    /// crowd says; 3 out, with nobody lying on it (they're up and about)
    var mode: [UInt8]
    /// towels a happening is busy with
    var claimed = Set<Int>()
    /// towels whose people have packed up early for the day (a shower came in), and don't come back
    var goingHome = Set<Int>()
    /// each party's day so far, as it'll be told when they go home: the time, and what happened
    var stories: [Int: [String]] = [:]
    /// towels whose umbrella and chair their people are putting up or taking down (drawn by their Outing)
    var gearBusy = Set<Int>()
    /// traffic cars taken off the road (parked, or pulling in or out)
    private(set) var held = Set<Int>()
    /// cars parked at the kerb by the people who came in them
    struct Parked { var spot: Int; var agent: Int; var c: RGB; var x, y, ux, uy: Double; var towel: Int }
    private(set) var parked: [Parked] = []
    /// where the parked cars stand, and anything a happening has put down, which nobody walks through
    /// (a count: things may overlap)
    private(set) var blocked: [UInt8] = []
    var outings: [Happening] = []
    private var nextLook = 0.0, lastT = -1.0, crowdSlow = -1.0
    /// whether each towel was out at the last look, so a change in the crowd never makes one appear or vanish
    private var wasOut: [Bool] = []
    /// when the crowd's comings and goings are next looked at, when the next party may try to set off, and
    /// how often each towel's people found no way to go
    private var nextFlow = 0.0, nextTry = 0.0, noWay: [Int: Int] = [:]
    /// towels whose people found their way crossed by something going on (a sandcastle being dug, say), and
    /// when to look at them again: meanwhile the next in line goes
    private var blockedUntil: [Int: Double] = [:]
    /// towels whose people came (or went) a little ahead of the crowd, to spread out the morning's arrivals
    /// and the evening's going home: left as they are until the crowd catches up (or a while has passed)
    private var earlyUntil: [Int: Double] = [:]
    /// how fast the clock runs against real time, smoothed
    private var lastHour = -1.0, clockRate = 1.0
    /// the clock is racing on faster than anyone could walk: the crowd just comes and goes
    /// at most this many towels' people coming or going at once; any more waiting than this just come or go
    /// (more on a beach with room for more)
    var flowAtOnce: Int { max(6, mode.count / 20) }
    /// at most this many everyday happenings (a game of catch, a dip) at once
    var everydayAtOnce: Int { min(6, max(3, mode.count / 15)) }
    var flowBacklog: Int { max(10, mode.count / 8) }
    /// towels with nowhere near to swim from (by a pool, say), whose people lie on them whoever they are
    var lounging = Set<Int>()
    /// towels (and the people with them) that came or went on the spot, the crowd outrunning everyone (for checks)
    var popped = 0
    /// the swimmers, snorkelers and surfers waiting for a wave: whether each is in the sea (they only get there
    /// by wading or paddling out from the sand, and leave the same way; see SceneBathers), and those on the way
    var bathOn: [[Bool]] = [], bathBusy = Set<Bather>()
    var nextBath = 0.0, nextBathTry = 0.0, bathNoWay: [Bather: Int] = [:]
    /// the water round everyone in it (see markWater), and the pixels marked
    var waterMask: [UInt8] = [], waterMarked: [Int] = []
    /// the campers, the queue at the food trucks and the turtle watchers: whether each is at their place (they
    /// only get there by walking in, see SceneVisitors), and those on their way
    var visitOn: [Visit: Bool] = [:], visitBusy = Set<Visit>(), visitsSet = false
    /// who's sitting at each picnic table (whoever came from the queue with their food: see SceneVisitors)
    var dinerLook: [Visit: Beachgoer] = [:]
    /// who's queueing at each food truck, once someone at its front has gone to sit down (the next to come is someone else)
    var queueLook: [Visit: Beachgoer] = [:]
    /// how far up each family's tent is (see pitchTents)
    var pitch: [Int: Double] = [:]
    var nextVisit = 0.0, nextVisitTry = 0.0, visitNoWay: [Visit: Int] = [:], visitBlocked: [Visit: Double] = [:]
    private var notBefore: [String: Double] = [:]
    /// the torch dive's been tonight (see keepTorches)
    var torchDone = false
    /// whether the castles standing at the start have been put out (see standingCastles)
    private var castlesSet = false
    /// for a look at one: start this kind at the next look, whatever the moment
    static var force: String? = nil
    /// for a look at what's happening: told of each happening as it starts, parks, sets out and ends
    static var trace: ((String) -> Void)? = nil

    init(_ s: Scene) {
        self.s = s
        rng = Mulberry32(UInt32(bitPattern: Num.i32(s.seed * 7919 + 4111)))
        mode = [UInt8](repeating: 0, count: s.towelsLive.count)
        blocked = [UInt8](repeating: 0, count: s.N)
        nextLook = 4 + rng.next() * 10
    }

    func holds(_ agent: Int) -> Bool { held.contains(agent) }
    func towelMode(_ k: Int) -> UInt8 { k < mode.count ? mode[k] : 0 }
    func hold(_ agent: Int) { held.insert(agent) }
    func release(_ agent: Int) { held.remove(agent) }

    // MARK: - the director

    /// Move every happening on to animation time t, and perhaps start another.
    func step(_ t: Double, _ live: LiveInputs) {
        let dt = lastT < 0 ? 0 : max(0, min(1, t - lastT))
        lastT = t
        if lastHour >= 0 && dt > 0 {
            var dh = live.hour - lastHour
            if dh < -12 { dh += 24 }
            clockRate += (dh * 3600 / dt - clockRate) * min(1, dt / 3)
        }
        lastHour = live.hour
        // whether the beach is filling up or emptying: the crowd against where it was a few minutes ago
        crowdSlow = crowdSlow < 0 ? live.crowd : crowdSlow + (live.crowd - crowdSlow) * min(1, dt / 300)
        now = Now(t: t, dt: dt, hour: live.hour, crowd: live.crowd, walkers: live.walkers, surfers: live.surfers, lights: live.lights, trend: live.crowd - crowdSlow, amt: live.amt,
                  wind: live.wind, tide: live.tide, rain: live.rain, fog: live.fog, clouds: live.clouds, sv: P2(live.sv.x, live.sv.y), showIn: live.showIn, month: live.month, weekday: live.weekday)
        // a new day: whatever was left out overnight has gone
        if live.hour < 4 && outings.isEmpty && (!parked.isEmpty || mode.contains { $0 != 0 }) { reset() }
        tidy()
        keepTorches()
        if !castlesSet { standingCastles() }
        outings = outings.filter { o in
            o.stepped = true
            o.age += dt
            // someone stuck on the way (nobody's moved for a minute and a half, or it's gone on for a quarter of
            // an hour) just gets there, or away
            if o.flow && (o.stillFor > 90 || o.age > 900), o.giveUp() { Happenings.trace?(String(format: "%6.1f %@ stuck: %@", now.t, o.kind, o.describe)); return false }
            if o.step(now) { return true }
            if !(o is Outing) { Happenings.trace?(String(format: "%6.1f %@ over", now.t, o.kind)) }
            return false
        }
        // (after the others have moved on: whoever sets off now is first drawn next frame)
        flow()
        bathFlow()
        visitFlow()
        pitchTents(dt)
        if t >= nextLook {
            nextLook = t + range(4, 12)
            look()
        }
    }

    func draw(_ t: Double, _ pen: Pens) {
        for p in parked { pen.own("parked car"); Happenings.car(p.x, p.y, p.ux, p.uy, p.c, now.amt, pen.plot) }
        // (one started just now is drawn from the next frame: whoever it takes over was drawn in this one)
        for o in outings where o.stepped { o.draw(t, pen) }
    }
    /// what's in the air, over everything
    func drawAir(_ t: Double, _ pen: Pens) { for o in outings where o.stepped { o.drawAir(t, pen) } }
    /// the weather the happenings bring (a passing squall), on top of the day's
    func weather(_ t: Double) -> (clouds: Double, rain: Double, grey: Double, dark: Double) {
        var w = (clouds: 0.0, rain: 0.0, grey: 0.0, dark: 1.0)
        for o in outings { if let x = o.weather(t) { w = (max(w.clouds, x.clouds), max(w.rain, x.rain), max(w.grey, x.grey), min(w.dark, x.dark)) } }
        return w
    }
    /// a swimmer a happening has taken over (and draws itself meanwhile)
    func hides(swimmer i: Int) -> Bool { outings.contains { $0.swimmer == i } }
    func troubles(swimmer i: Int) -> Bool { outings.contains { $0.troubled == i } }

    /// someone came or went on the spot (for checks)
    func noteSpot(_ what: String, _ why: String) {
        popped += 1
        Happenings.trace?(String(format: "%6.1f   on the spot: %@ (%@)", now.t, what, why))
    }

    /// is towel k out (as drawn), with the crowd at c?
    func towelOut(_ k: Int, _ c: Double) -> Bool { mode[k] >= 2 || (mode[k] == 0 && s.towelsLive[k].vis <= c) }

    /// Before the frame is drawn: where the crowd has just risen past a towel that isn't out, it stays away until
    /// its people come and set it out; where it has fallen below one that is, it stays until they pack up and go.
    var racing: Bool { clockRate > 20 }

    func latch(_ live: LiveInputs) {
        let c = live.crowd
        latchBathers(live)
        latchVisitors(c)
        if wasOut.count != mode.count { wasOut = mode.indices.map { towelOut($0, c) }; return }
        for k in mode.indices {
            if mode[k] == 0 && !claimed.contains(k) && towelOut(k, c) != wasOut[k] { mode[k] = wasOut[k] ? 2 : 1 }
            wasOut[k] = towelOut(k, c)
        }
    }

    /// Send people off to the towels the crowd says should be out and aren't yet, and home from those it says
    /// should have gone: a few at a time, staggered, those longest overdue first.
    private func flow() {
        guard now.t >= nextFlow, !wasOut.isEmpty else { return }
        nextFlow = now.t + 0.5
        let c = now.crowd, tw = s.towelsLive
        var ins: [Int] = [], outs: [Int] = []
        for k in mode.indices where !claimed.contains(k) {
            if let until = earlyUntil[k] {
                if now.t < until && (mode[k] == 1) == (tw[k].vis <= c) { continue }
                earlyUntil[k] = nil
            }
            // (a family whose child is down by the water building a castle waits for them to come back)
            // (and those who've packed up early for the day go, and don't come back)
            let home = goingHome.contains(k)
            if mode[k] == 1 && tw[k].vis <= c && !home { ins.append(k) }
            else if ((mode[k] >= 2 && tw[k].vis > c) || (home && towelOut(k, c))) && !childOut(k) { outs.append(k) }
        }
        ins.sort { tw[$0].vis < tw[$1].vis }
        // (those packing up early go first, ahead of the crowd's own, and never just vanish)
        let homeOuts = outs.filter { goingHome.contains($0) }
        outs = outs.filter { !goingHome.contains($0) }.sorted { tw[$0].vis > tw[$1].vis }
        // more waiting than could ever walk in (or out) in time, or the clock racing on: the rest of the crowd
        // just is there, or isn't
        let keep = racing ? 0 : flowBacklog
        for k in ins.dropFirst(keep) { popIn(k, racing ? "racing" : "backlog") }
        for k in outs.dropFirst(keep) { popOut(k, racing ? "racing" : "backlog") }
        ins = Array(ins.prefix(keep)); outs = (racing ? [] : homeOuts) + Array(outs.prefix(keep))
        if racing { for k in homeOuts { popOut(k, "racing") } }
        guard now.t >= nextTry, outings.filter({ $0 is Outing }).count < flowAtOnce else { return }
        // one party at a time sets off (finding their way is work): those longest overdue, on whichever side
        // has more waiting
        // (those packing up early for a shower go first)
        var arriving = ins.count >= outs.count && homeOuts.isEmpty, early = false
        var next = (arriving ? ins : outs).first(where: { blockedUntil[$0, default: 0] <= now.t })
        if next == nil && ins.isEmpty && outs.isEmpty && abs(now.trend) > 0.004 {
            // nobody waiting, and the beach filling up (or emptying): those the crowd will want in the next ten
            // minutes or so may as well come (or go) now, while there's room
            let soon = c + now.trend * 2
            arriving = now.trend > 0
            let list = mode.indices.filter { k in
                !claimed.contains(k) && earlyUntil[k] == nil && blockedUntil[k, default: 0] <= now.t
                    && towelOut(k, c) != arriving && (arriving ? tw[k].vis <= soon : tw[k].vis > soon)
            }
            next = arriving ? list.min { tw[$0].vis < tw[$1].vis } : list.max { tw[$0].vis < tw[$1].vis }
            early = true
        }
        guard let k = next else { return }
        nextTry = now.t + 2
        guard let o = arriving ? Outing.arrive(self, k) : Outing.leave(self, k) else {
            // nowhere for them to come from, or go to: after a few tries, they just come, or go (when it's
            // their time: ahead of it, they just don't)
            if early { blockedUntil[k] = now.t + 120; return }
            noWay[k, default: 0] += 1
            if noWay[k]! >= 3 { noWay[k] = nil; if arriving { popIn(k, "no way") } else { popOut(k, "no way") } }
            return
        }
        o.flow = true
        // (and nobody sets off along a way that someone going the other way, in or out, is still on: meeting
        // them head on is what gets people stuck)
        if let other = outings.first(where: { $0 !== o && (meets(o, $0) || headOnWays(o, $0)) }) {
            Happenings.trace?(String(format: "%6.1f   (towel %d %@ waits for %@ %@, %.0f s in)", now.t, k, arriving ? "in" : "out", other.kind, other.describe, other.since))
            blockedUntil[k] = now.t + range(15, 30)
            o.cancel(); return
        }
        noWay[k] = nil; blockedUntil[k] = nil
        if early { earlyUntil[k] = now.t + 1200 }
        o.kind = arriving ? "arrive" : "leave"; o.flow = true
        o.begin()
        outings.append(o)
        Happenings.trace?(String(format: "%6.1f %@ ", now.t, o.kind) + o.describe)
        // the next party a little while after
        nextTry = now.t + range(1.5, 6)
    }
    /// towel k is out from now on (nobody could have walked there in time)
    private func popIn(_ k: Int, _ why: String) { mode[k] = 2; wasOut[k] = true; noteSpot("towel \(k) in", why) }
    /// towel k is gone from now on, and the car its people came in
    private func popOut(_ k: Int, _ why: String) {
        mode[k] = 1; wasOut[k] = false; noteSpot("towel \(k) out", why)
        if let p = unpark(k) { held.remove(p.agent) }
    }

    /// What towel k's people are like, which decides how their day goes: whether there's a child with them (who
    /// may go down to build a sandcastle), and whether they sit out a shower (as anyone with an umbrella does)
    /// or pack up and go. The same every day for the same towel.
    struct Plan { var kid: Bool; var hardy: Bool }
    func plan(_ k: Int) -> Plan {
        let K = Double(k), sd = s.sd, tw = s.towelsLive[k]
        return Plan(kid: Noise.hash2(K, 7, sd + 500) < 0.4, hardy: tw.umb != nil || Noise.hash2(K, 8, sd + 500) < 0.3)
    }
    /// Note something in towel k's people's day (see `stories`).
    func log(_ k: Int, _ what: String) {
        let h = now.hour, H = Int(h), M = Int((h - Double(H)) * 60)
        stories[k, default: []].append(String(format: "%d:%02d %@", H, M, what))
    }
    /// Their day's over: tell it (for a look at what's happening), and forget it.
    func tell(_ k: Int) {
        if let st = stories.removeValue(forKey: k) { Happenings.trace?(String(format: "%6.1f   towel %d's day: ", now.t, k) + st.joined(separator: "; ")) }
    }
    /// A shower's coming in: those who'd rather not sit it out (no umbrella, and not the sort) pack up early.
    func showerComing() {
        let c = now.crowd
        for k in mode.indices where towelOut(k, c) && !claimed.contains(k) && !plan(k).hardy && R() < 0.35 {
            goingHome.insert(k); log(k, "saw the shower coming and packed up early")
        }
    }

    /// is a child of towel k's family down by the water with a castle (on their way, building, or coming back)?
    func childOut(_ k: Int) -> Bool { outings.contains { ($0 as? Sandcastle).map { $0.towel == k && $0.childOut } ?? false } }

    /// The first time round in the day: the castles the beach has standing already (built earlier, by children
    /// long since gone back), as many as it's known for.
    private func standingCastles() {
        castlesSet = true
        guard daytime, now.crowd > 0.3, let v = s.B["props"]["castles"].num, v > 0 else { return }
        let x = v * s.wf * max(1, Double(s.H) / 300)
        let n = x < 1 ? (R() < x ? 1 : 0) : Int(Num.round(x))
        for _ in 0..<n {
            guard let c = Sandcastle.standing(self) else { break }
            c.kind = "castle"; c.begin(); outings.append(c)
            Happenings.trace?(String(format: "%6.1f castle standing ", now.t) + c.describe)
        }
    }

    /// towels the happenings set out or took away go back to the crowd's say once the crowd agrees with them
    private func tidy() {
        let c = now.crowd
        for k in mode.indices where mode[k] != 0 && !claimed.contains(k) {
            let v = s.towelsLive[k].vis
            if (mode[k] == 1 && v > c) || (mode[k] >= 2 && v <= c) { mode[k] = 0 }
        }
    }

    private func reset() {
        for p in parked { held.remove(p.agent); block(Happenings.carCells(p.x, p.y, p.ux, p.uy), false) }
        parked = []; claimed = []; gearBusy = []; goingHome = []; stories = [:]
        for k in mode.indices { mode[k] = 0 }
    }

    /// A kind of happening: how long it waits before it can come round again (at random between the two),
    /// whether it's big (draws the eye: never two at once), how much the moment suits it (0: not at all), and
    /// how to start one (none, if there's nowhere for it just now). A `local` kind belongs to particular beaches
    /// and happens only where the coast lists it.
    struct Kind { let name: String; let gap: (Double, Double); let big: Bool; let weight: (Happenings) -> Double; let make: (Happenings) -> Happening?; var local = false
        /// one of the everyday things people get up to (a game of catch, a dip): counted apart from the rest
        var everyday = false }
    lazy var kinds: [Kind] = Happenings.allKinds()

    private func ready(_ kind: String) -> Bool { now.t >= notBefore[kind, default: 0] }
    /// How much more (or less) this beach goes in for a kind than anywhere else: the coast's "happenings" (1 for
    /// a kind it doesn't list, or 0 for a local one: those happen only where they're listed)
    func local(_ K: Kind) -> Double { s.B["happenings"][K.name].num ?? (K.local ? 0 : 1) }

    /// Is now the moment for something? Weigh up each kind that could happen, and perhaps start one.
    private func look() {
        // to begin with, each kind is some way into its wait, so they don't all come at once
        // (a beach's own, which mostly keep to their hour of the day, not long after it comes round)
        if notBefore.isEmpty { for k in kinds { notBefore[k.name] = now.t + R() * (k.local ? min(k.gap.0, 60) : k.gap.0) } }
        if let f = Happenings.force { Happenings.force = nil; start(f); return }
        // (at most three things going on at once, and a few everyday ones besides, more on a bigger beach)
        let small = outings.filter { $0.everyday }.count, rest = outings.filter { !$0.flow && !$0.lingering && !$0.everyday }.count
        let bigOn = outings.contains { $0.big }
        let options = kinds.filter { ready($0.name) && !(bigOn && $0.big) && ($0.everyday ? small < everydayAtOnce : rest < 3) }.map { ($0.name, $0.weight(self) * local($0)) }.filter { $0.1 > 0 }
        let tot = options.reduce(0) { $0 + $1.1 }
        // most looks find nothing worth starting
        var r = R() * max(tot, 1.6)
        for (k, w) in options {
            r -= w
            if r <= 0 { start(k); return }
        }
    }

    @discardableResult
    private func start(_ kind: String) -> Bool {
        guard let K = kinds.first(where: { $0.name == kind }) else { return false }
        var o: Happening? = nil
        // a couple of goes at it: the first place picked may have no way to it clear of what's already going on
        for _ in 0..<2 where o == nil {
            o = K.make(self)
            if let x = o, clashes(x) { x.cancel(); o = nil }
        }
        guard let o else { return false }
        o.kind = kind
        o.begin()
        outings.append(o)
        notBefore[kind] = now.t + range(K.gap.0, K.gap.1)
        Happenings.trace?(String(format: "%6.1f %@ ", now.t, kind) + o.describe)
        return true
    }
    /// start one of a kind now, whatever the moment (for a look at it)
    @discardableResult
    func startNow(_ kind: String) -> Bool { start(kind) }

    /// would a happening's ways come close to any other's?
    func clashes(_ a: Happening) -> Bool { outings.contains { $0 !== a && meets(a, $0) } }
    /// Are two parties of beachgoers going opposite ways (one coming, one going home) along ways that come close?
    func headOnWays(_ a: Happening, _ b: Happening) -> Bool {
        guard let A = a as? Outing, let B = b as? Outing, A.arriving != B.arriving else { return false }
        let pa = A.walkWay, pb = B.walkWay
        for p in pa { for q in pb where abs(p.x - q.x) < 4 && abs(p.y - q.y) < 4 { return true } }
        return false
    }
    /// Do two happenings' ways come close anywhere? (Two lots of people coming or going may walk the same
    /// ways, keeping out of each other's way as they go (see `busy`): only where either stops for a while, at a
    /// towel or a car, must the other's way keep clear.)
    func meets(_ a: Happening, _ b: Happening) -> Bool {
        // (something just standing there, a sandcastle, keeps everyone off its own patch already: nobody need
        // wait for it)
        if a.lingering || b.lingering { return false }
        func near(_ pa: [P2], _ pb: [P2]) -> Bool {
            for p in pa { for q in pb where abs(p.x - q.x) < 6 && abs(p.y - q.y) < 6 { return true } }
            return false
        }
        if a.flow && b.flow {
            // (passing close by someone standing at their towel is fine: they're waited for, see `busy`)
            func close(_ pa: [P2], _ pb: [P2]) -> Bool {
                for p in pa { for q in pb where abs(p.x - q.x) < 4 && abs(p.y - q.y) < 4 { return true } }
                return false
            }
            return close(a.stops(), b.footprint()) || close(b.stops(), a.footprint())
        }
        return near(a.footprint(), b.footprint())
    }

    // MARK: - keeping out of the way

    func isRoad(_ p: P2) -> Bool { s.T[cell(p)] == 6 || laneNear[cell(p)] != 0 }

    /// someone at p is on a beach walker's way (within a step or two of it)
    private func onCourse(_ p: P2) -> Bool {
        for (wi, wk) in s.walkers.enumerated() where s.walkerOn[wi] {
            let y = wk.path ? wk.y + 1 : s.courses[wk.course].at(p.x) + 1
            if !y.isNaN && abs(y - p.y) < 3.5 { return true }
        }
        return false
    }

    /// someone at p is where they must keep moving: crossing a road, a footpath or a beach walker's way
    func crossing(_ p: P2) -> Bool { isRoad(p) || strollNear[cell(p)] != 0 || onCourse(p) }

    /// Would someone stepping from `cur` to `next` walk into something, now or in the next few seconds? Cars
    /// coming (before stepping onto a road), people strolling or walking the beach, and those of the same party
    /// ahead of them. Once crossing something they don't stop in the middle of it.
    func busy(_ cur: P2, _ ahead: [P2], me: Happening, leg: Int) -> Bool {
        let next = ahead[0]
        func near(_ x: Double, _ y: Double, _ r: Double) -> Bool { abs(x - next.x) < r && abs(y - next.y) < r }
        let mid = crossing(cur)
        for o in outings { if let c = o.car, near(c.x, c.y, 7) { return true } }
        if let tr = s.traffic {
            let nC = s.cars.count
            if !mid {
                for si in s.strollers.indices where tr.agents[nC + si].active {
                    let a = tr.agents[nC + si]
                    for k in 0...6 { let q = tr.pose(a.loop, a.p + a.v * Double(k) * 0.5); if ahead.contains(where: { abs(q.x - $0.x) < 4.5 && abs(q.y - $0.y) < 4.5 }) { return true } }
                }
            }
        }
        if !mid {
            for (wi, wk) in s.walkers.enumerated() where s.walkerOn[wi] {
                for k in 0...8 {
                    let x = s.wrapX(wk.x0 + wk.vx * (now.t + Double(k) * 0.5)), y = wk.path ? wk.y : s.courses[wk.course].at(x)
                    if !y.isNaN && ahead.contains(where: { abs(x - $0.x) < 6 && abs(y + 1 - $0.y) < 5.5 }) { return true }
                }
            }
        }
        // (those ahead who've got there are where the rest are going: no need to wait for them)
        for f in me.figures() where f.leg >= 0 && f.leg < leg && !me.arrived(f.leg) { if near(f.p.x, f.p.y, 3) { return true } }
        // someone else coming or going just ahead: wait for them to get by (whoever's going the same way, or
        // standing there), unless they're coming straight at us and we set off first: then they step aside
        if me.flow {
            for o in outings where o !== me && o.flow && o.stepped {
                for f in o.figures() where ahead.contains(where: { abs($0.x - f.p.x) < 3.5 && abs($0.y - f.p.y) < 3.5 }) {
                    if f.moving && o.age < me.age && comingAt(cur, o, f) { continue }
                    return true
                }
            }
        }
        if !mid { for c in s.carState where c.on { if near(c.x, c.y, 5) { return true } } }
        return false
    }

    /// Is figure f (of happening o) walking straight at someone standing at p?
    func comingAt(_ p: P2, _ o: Happening, _ f: Figure) -> Bool {
        guard f.leg >= 0 && f.leg < o.legs.count else { return false }
        let L = o.legs[f.leg]
        return [2.5, 5, 7.5].contains { d in let q = o.legAt(L, d); return abs(q.x - p.x) < 3.5 && abs(q.y - p.y) < 3.5 }
    }
    /// Someone of another lot coming or going (who set off first, unless `anyone`) face to face with someone at
    /// `cur` of `me`, each in the other's way? Where they are, if so.
    func headOn(_ cur: P2, _ ahead: [P2], me: Happening, anyone: Bool = false) -> P2? {
        for o in outings where o !== me && o.flow && o.stepped && (anyone || o.age > me.age) {
            for f in o.figures() where ahead.contains(where: { abs($0.x - f.p.x) < 3.5 && abs($0.y - f.p.y) < 3.5 }) && comingAt(cur, o, f) { return f.p }
        }
        return nil
    }
    /// Which way to step aside off leg L of `me` (4 pixels either side), if there's room: nil if there isn't.
    /// Away from whoever's coming (at `from`) if they're already off to one side, or not at all; face to face,
    /// everyone keeps to their right, so two stepping aside for each other never step into each other's way
    /// again. (A side is measured from the way someone's going: +4 is the right of one and the left of anyone
    /// coming at them.)
    func sideStep(_ me: Happening, _ L: Leg, from: P2) -> Double? {
        func ok(_ p: P2) -> Bool { let i = cell(p); return walkCost(i, nil) != nil || (s.T[i] == 0 && s.over[i] == 0 && avoidFixed[i] == 0) }
        _ = R() // (as many draws as ever, so the rest of the beach's day is as it was)
        let (_, d) = pathAt(L.pl, max(0, L.s)), v = me.legAt(L) - from, off = v.y * d.x - v.x * d.y
        // (never toward someone already off to one side: that's where they've stepped, out of our way)
        for side in off < -1 ? [-4.0] : off > 1 ? [4.0] : [4.0, -4.0] {
            var M = L; M.side = side
            if [0.0, 2.5, 5, 7.5].allSatisfy({ ok(me.legAt(M, $0)) }) { return side }
        }
        return nil
    }

    /// Before stepping onto a road: will the way across it (as far as it runs on the road) be clear of every car
    /// coming, all the time they're on it? Those out of sight count too: they come back on at the edges.
    func roadClear(_ pl: PathLine, from s0: Double, speed: Double) -> Bool {
        guard let tr = s.traffic else { return true }
        var pts: [(P2, Double)] = [], d = 0.0
        while d < 80 { let p = pathAt(pl, s0 + d).p; if d > 2 && !isRoad(p) || s0 + d >= pl.L { break }; pts.append((p, d / speed)); d += 1.5 }
        let T = (pts.last?.1 ?? 0) + 1.5
        for o in outings { if let c = o.car, pts.contains(where: { Num.hypot($0.0.x - c.x, $0.0.y - c.y) < 30 }) { return false } }
        // (only where the way crosses a lane can a car come at them: beside one, on the kerb side of a parked
        // car say, they're clear of the traffic going by)
        pts = pts.filter { laneNear[cell($0.0)] != 0 }
        if pts.isEmpty { return true }
        // a car can't be anywhere sooner than its pace would get it there (it may well be later, held up at a
        // junction): so the way's clear where every car either has gone by or can't get there before they've crossed
        for (i, a) in tr.agents.enumerated() where a.car && !a.gone && !held.contains(i) {
            let reach = a.v * (T + 1)
            let here = tr.pose(a.loop, a.p)
            if !pts.contains(where: { Num.hypot($0.0.x - here.x, $0.0.y - here.y) < reach + 12 }) { continue }
            for (k, q) in tr.points(a.loop, from: a.p - 6, to: a.p + reach, step: 1.5).enumerated() {
                let when = max(0, Double(k) * 1.5 - 6) / a.v
                for (p, at) in pts where when <= at + 1 && abs(p.x - q.x) < 6 && abs(p.y - q.y) < 6 { return false }
            }
        }
        return true
    }

    func park(_ p: Parked) {
        parked.append(p)
        block(Happenings.carCells(p.x, p.y, p.ux, p.uy), true)
        Happenings.trace?(String(format: "%6.1f   car parks at the kerb for towel %d at (%.0f, %.0f)", now.t, p.towel, p.x, p.y))
    }
    func unpark(_ towel: Int) -> Parked? {
        guard let i = parked.firstIndex(where: { $0.towel == towel }) else { return nil }
        let p = parked.remove(at: i)
        block(Happenings.carCells(p.x, p.y, p.ux, p.uy), false)
        return p
    }
    /// mark pixels as taken (or let them go), for working out ways round them
    func block(_ pts: [P2], _ on: Bool) {
        for i in Set(pts.map(cell)) { blocked[i] = on ? blocked[i] &+ 1 : (blocked[i] > 0 ? blocked[i] - 1 : 0) }
    }
    /// the pixels a car covers (and a pixel round it)
    static func carCells(_ x: Double, _ y: Double, _ ux: Double, _ uy: Double) -> [P2] {
        var out: [P2] = []
        for uu in stride(from: -4.0, through: 4.0, by: 0.5) { for v in stride(from: -2.0, through: 2.0, by: 0.5) { out.append(P2(x + ux * uu - uy * v, y + uy * uu + ux * v)) } }
        return out
    }

    // MARK: - finding the way

    static let STEPS: [(Int, Int, Float)] = [(1, 0, 1), (-1, 0, 1), (0, 1, 1), (0, -1, 1), (1, 1, 1.414), (1, -1, 1.414), (-1, 1, 1.414), (-1, -1, 1.414)]
    private var distBuf: [Float] = [], prevBuf: [Int32] = []
    private var courseNearMap: [UInt8] = []
    /// the stretches of walkers' courses bent round things just now
    private var bentRanges: [Int: [(Int, Int)]] = [:]

    /// The cheapest way (eight ways round, Dijkstra) from any of `from` to the first pixel `goal` accepts, over
    /// pixels `cost` allows (nil: can't go there), from start to goal; none if it would cost more than `limit`
    /// (so a search with nowhere to go gives up before it has looked everywhere).
    func route(from: [Int], cost: (Int) -> Float?, goal: (Int) -> Bool, limit: Float = 1400, toward: P2? = nil) -> [Int]? {
        let W = s.W, H = s.H
        if distBuf.count != s.N { distBuf = [Float](repeating: .infinity, count: s.N); prevBuf = [Int32](repeating: -1, count: s.N) }
        var touched: [Int] = [], heap = MinHeap()
        defer { for i in touched { distBuf[i] = .infinity; prevBuf[i] = -1 } }
        // heading for one place, the search looks that way first (no step costs less than its length)
        let tx = Float(toward?.x ?? 0), ty = Float(toward?.y ?? 0), aim = toward != nil
        func est(_ i: Int) -> Float { guard aim else { return 0 }; let dx = Float(i % W) - tx, dy = Float(i / W) - ty; return (dx * dx + dy * dy).squareRoot() }
        for i in from where i >= 0 && i < s.N && distBuf[i] > 0 { distBuf[i] = 0; touched.append(i); heap.push(est(i), Int32(i)) }
        while !heap.isEmpty {
            let (f, iv) = heap.pop(), i = Int(iv), d = distBuf[i]
            if f > d + est(i) + 1e-3 { continue }
            if d > limit { return nil }
            if goal(i) {
                var path = [i], j = Int(prevBuf[i])
                while j >= 0 { path.append(j); j = Int(prevBuf[j]) }
                return path.reversed()
            }
            let x = i % W, y = i / W
            for (dx, dy, w) in Happenings.STEPS {
                let X = x + dx, Y = y + dy
                if X < 0 || Y < 0 || X >= W || Y >= H { continue }
                let j = Y * W + X
                guard let c = cost(j) else { continue }
                let nd = d + c * w
                if nd < distBuf[j] {
                    if distBuf[j] == .infinity { touched.append(j) }
                    distBuf[j] = nd; prevBuf[j] = Int32(i); heap.push(nd + est(j), Int32(j))
                }
            }
        }
        return nil
    }

    func cell(_ p: P2) -> Int {
        let x = Int(Colour.clamp(Num.round(p.x), 0, Double(s.W - 1))), y = Int(Colour.clamp(Num.round(p.y), 0, Double(s.H - 1)))
        return y * s.W + x
    }
    func pt(_ i: Int) -> P2 { P2(Double(i % s.W), Double(i / s.W)) }
    func inRect(_ i: Int, _ r: Rect) -> Bool {
        let x = Double(i % s.W), y = Double(i / s.W)
        return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h
    }

    /// What it takes to walk over a pixel: footpaths and lawns are easy, sand fine (round anything put down on it),
    /// scrub and rock hard going, roads and footpaths crossed rather than walked along; never the water, buildings,
    /// pools, a parked car or the people and animals that stay about one place.
    func walkCost(_ i: Int, _ allow: Rect?, roads: Bool = true, squeeze: Bool = false) -> Float? {
        // their own towel, and the pixel round it (where they step on and off), unless something's in the way
        // there just now (a tent that's up)
        if let r = allow, blocked[i] == 0 {
            let x = Double(i % s.W), y = Double(i / s.W)
            if x >= r.x - 1 && y >= r.y - 1 && x < r.x + r.w + 1 && y < r.y + r.h + 1 && (inRect(i, r) || (s.occ[i] == 0 && s.T[i] == 1)) { return 1 }
        }
        let c = walkBase[i]
        // (squeezing by: between the towels and things put down on a packed beach, where there's no other way)
        if c < 0 && squeeze && blocked[i] == 0 && s.T[i] == 1 && s.occ[i] == 0 && s.over[i] == 0 && avoid[i] == 0 { return 8 }
        if c < 0 || blocked[i] != 0 || (!roads && c >= 9) { return nil }
        return c
    }
    /// what each pixel costs to walk over, apart from parked cars (-1: can't), worked out once
    private lazy var walkBase: [Float] = {
        var m = [Float](repeating: -1, count: s.N)
        for i in 0..<s.N {
            if s.over[i] != 0 || avoid[i] != 0 { continue }
            let busy: Float = strollNear[i] != 0 || courseNear[i] != 0 ? 3 : 0
            switch s.T[i] {
            case 1: m[i] = occNear[i] != 0 ? -1 : 1.2 + busy
            case 2: m[i] = 5
            case 3: m[i] = 2.5 + busy
            case 4: m[i] = s.sub[i] == 3 ? (s.occ[i] != 0 ? -1 : 1.5) : 1.4 + busy
            case 5: m[i] = 2 + busy
            case 6: m[i] = laneNear[i] != 0 ? 9 : 2.5
            default: break
            }
        }
        return m
    }()

    /// pixels round the people and animals that stay about one place (swimmers, snorkelers, crabs, chickens,
    /// kite flyers): a way never goes through them
    lazy var avoid: [UInt8] = {
        var m = avoidFixed
        func disc(_ x: Double, _ y: Double, _ r: Double) {
            let ri = Int(r.rounded(.up))
            for dy in -ri...ri { for dx in -ri...ri where Double(dx * dx + dy * dy) <= r * r {
                let X = Int(Num.round(x)) + dx, Y = Int(Num.round(y)) + dy
                if X >= 0 && Y >= 0 && X < s.W && Y < s.H { m[Y * s.W + X] = 1 }
            } }
        }
        for sw in s.swimmers { disc(sw.x, sw.y + 1, 6) }
        for sn in s.snorkelers { disc(sn.x, sn.y + 2, 6 + sn.drift * 8) }
        return m
    }()
    /// the same, but for the swimmers (who are only in the water when the beach is busy enough)
    lazy var avoidFixed: [UInt8] = {
        var m = [UInt8](repeating: 0, count: s.N)
        func disc(_ x: Double, _ y: Double, _ r: Double) {
            let ri = Int(r.rounded(.up))
            for dy in -ri...ri { for dx in -ri...ri where Double(dx * dx + dy * dy) <= r * r {
                let X = Int(Num.round(x)) + dx, Y = Int(Num.round(y)) + dy
                if X >= 0 && Y >= 0 && X < s.W && Y < s.H { m[Y * s.W + X] = 1 }
            } }
        }
        for cb in s.crabs { for dx in stride(from: -3.0, through: 3.0, by: 1) { disc(cb.x + dx, s.shoreAt(cb.x + dx) + cb.off, 3) } }
        for ck in s.chickens { disc(ck.x, ck.y, 5) }
        for b in s.beasts where b.kind != "mongoose" && b.on != 3 { disc(b.x, b.y, b.r + 3) }
        for f in s.flags { disc(f.x + 1, f.y, 4) }
        for cp in s.camps { disc(cp.x + 4, cp.y + 5, 9) }
        for tr in s.trucks { for k in 0..<6 { disc(tr.x + 8, tr.y + 4 + Double(k) * 2, 3) }; disc(tr.x + 9, tr.y + 10, 4) }
        if let v = s.volley { for k in 0..<5 { disc(v.x + Double(k) * 6, v.y + 6, 9) } }
        for k in s.kites { disc(k.x, k.y, 3) }
        for tt in s.tortoises { for dx in stride(from: -6.0, through: 6.0, by: 2) { disc(tt.x + dx, tt.y, 6) } }
        for cr in s.critters { disc(cr.x, cr.y, cr.r + 7) }
        for pg in s.penguins { disc(pg.x, pg.y, pg.swim ? 13 : 7) }
        for pn in s.pinnipeds { disc(pn.x, pn.y, 7) }
        return m
    }()

    /// pixels next to anything put down (someone a pixel wide walking past mustn't brush it)
    lazy var occNear: [UInt8] = {
        var m = [UInt8](repeating: 0, count: s.N)
        let W = s.W, H = s.H
        for y in 0..<H { for x in 0..<W where s.occ[y * W + x] != 0 {
            for dy in -1...1 { for dx in -1...1 { let X = x + dx, Y = y + dy; if X >= 0 && Y >= 0 && X < W && Y < H { m[Y * W + X] = 1 } } }
        } }
        return m
    }()

    /// the towels' places (and a pixel round), and what's put down on the sand besides them (and a pixel round)
    lazy var towelMaps: (near: [Int16], bare: [UInt8]) = {
        let W = s.W, H = s.H
        var near = [Int16](repeating: -1, count: s.N), inTowel = [UInt8](repeating: 0, count: s.N), bare = [UInt8](repeating: 0, count: s.N)
        for (k, tw) in s.towelsLive.enumerated() {
            for y in (Int(tw.y) - 1)...(Int(tw.y) + 11) { for x in (Int(tw.x) - 1)...(Int(tw.x) + 5) where x >= 0 && y >= 0 && x < W && y < H {
                near[y * W + x] = Int16(k)
                if x >= Int(tw.x) && x < Int(tw.x) + 5 && y >= Int(tw.y) && y < Int(tw.y) + 11 { inTowel[y * W + x] = 1 }
            } }
        }
        for y in 0..<H { for x in 0..<W where s.occ[y * W + x] != 0 && inTowel[y * W + x] == 0 {
            for dy in -1...1 { for dx in -1...1 { let X = x + dx, Y = y + dy; if X >= 0 && Y >= 0 && X < W && Y < H { bare[Y * W + X] = 1 } } }
        } }
        return (near, bare)
    }()

    /// pixels on the beach walkers' ways (crossed rather than walked along: they don't stop for anyone)
    var courseNear: [UInt8] {
        if courseNearMap.isEmpty {
            var m = [UInt8](repeating: 0, count: s.N)
            for wk in s.walkers where !wk.path {
                for x in 0..<s.W {
                    let y = s.courses[wk.course].at(Double(x))
                    if y.isNaN { continue }
                    for dy in -2...4 { let Y = Int(Num.round(y)) + dy; if Y >= 0 && Y < s.H { m[Y * s.W + x] = 1 } }
                }
            }
            courseNearMap = m
        }
        return courseNearMap
    }

    // MARK: - beach walkers stepping round things

    /// A way for the beach walkers round a box put down on the sand: the courses that would brush it swing out
    /// round it to one side and back, and any beyond them on that side move over just as far as they must to
    /// keep their distance (never closer than they were), all clear of the sand's clutter. The new courses'
    /// rows by column; none if they can't all get round.
    func detour(_ bx: Box) -> [Int: [Float]]? {
        let E = Course.E, W = s.W
        let mine = Array(Set(s.walkers.filter { !$0.path }.map { $0.course })).sorted()
        let ramp = 12, a = Int((bx.x0 - 2).rounded(.down)), b = Int((bx.x1 + 2).rounded(.up))
        let span = (a - ramp)...(b + ramp)
        func yAt(_ c: Int, _ x: Int) -> Double? { let ys = s.courses[c].y, k = x + E; return k >= 0 && k < ys.count && !ys[k].isNaN ? Double(ys[k]) : nil }
        // how far in from the box's span each column is (1 across the box, easing to 0 over the ramp)
        func f(_ x: Int) -> Double { x < a ? LiveMath.smooth(Double(a - ramp), Double(a), Double(x)) : x > b ? 1 - LiveMath.smooth(Double(b), Double(b + ramp), Double(x)) : 1 }
        // a walker is drawn from its head (the course's row) down two rows, and a pixel either side
        func clearAt(_ x: Double, _ y: Double) -> Bool {
            for dy in -1...3 { for dx in -1...1 {
                let X = Int(Num.round(x)) + dx, Y = Int(Num.round(y)) + dy
                if X < 0 || X >= W { continue }
                if Y < 0 || Y >= s.H { return false }
                let i = Y * W + X
                if s.T[i] != 1 || s.occ[i] != 0 || blocked[i] != 0 || avoidFixed[i] != 0 { return false }
            } }
            return true
        }
        let hit = mine.filter { c in (a...b).contains { x in guard let y = yAt(c, x) else { return false }; return y + 3 >= bx.y0 && y - 1 <= bx.y1 } }
        if hit.isEmpty { return [:] }
        // a course with a gap near it jumps from one row to another there: no bending that round anything
        for c in hit { for x in span where yAt(c, x) == nil { return nil } }
        // each course's row across the box (a course may have gaps, where nobody walks)
        func row(_ c: Int) -> Double? { let ys = span.compactMap { yAt(c, $0) }; return ys.isEmpty ? nil : ys.reduce(0, +) / Double(ys.count) }
        let mid = (bx.y0 + bx.y1) / 2, avg = hit.compactMap(row).reduce(0, +) / Double(hit.count)
        sides: for side in (avg < mid ? [-1.0, 1.0] : [1.0, -1.0]) {
            // those on that side of the box's middle (or on it), nearest it first
            let order = mine.filter { c in guard let y = row(c) else { return false }; return side > 0 ? y + 3 >= bx.y0 : y - 1 <= bx.y1 }
                .sorted { (row($0) ?? 0) * side < (row($1) ?? 0) * side }
            var out: [Int: [Float]] = [:], prev: [Int: Double] = [:]  // column -> the moved course before this one
            var prevOrig: [Int: Double] = [:]
            for c in order {
                // how far it must move: clear of the box, and of the one moved before it
                var D = 0.0
                for x in span {
                    guard let y = yAt(c, x) else { continue }
                    if (a...b).contains(x) { D = max(D, side > 0 ? (bx.y1 + 2) - y : y - (bx.y0 - 4)) }
                    if let p = prev[x], let po = prevOrig[x] {
                        let gap = min(5, abs(y - po)), now = side > 0 ? y - p : p - y
                        if now < gap { D = max(D, (gap - now) / max(0.05, f(x))) }
                    }
                }
                if D <= 0 { if hit.contains(c) { continue sides }; break }
                var ny = s.courses[c].y
                for x in span {
                    guard let y = yAt(c, x) else { continue }
                    let y2 = y + side * D * f(x)
                    ny[x + E] = Float(y2)
                    prev[x] = y2; prevOrig[x] = y
                    if y2 != y && !clearAt(Double(x), y2) { continue sides }
                }
                out[c] = ny
            }
            if hit.allSatisfy({ out[$0] != nil }) { return out }
        }
        return nil
    }

    /// is no beach walker on these courses near columns a...b (so a course there can change under nobody)?
    func nobodyOn(_ courses: [Int], _ a: Double, _ b: Double) -> Bool {
        for wk in s.walkers where !wk.path && courses.contains(wk.course) {
            let x = s.wrapX(wk.x0 + wk.vx * now.t)
            if x > a - 26 && x < b + 26 { return false }
        }
        return true
    }
    /// Somewhere to put a box down on the sand, with the walkers' courses bent round it (only the stretches
    /// that change, none overlapping another's): none if they can't all get round.
    func footing(_ bx: Box) -> Footing? {
        guard let d = detour(bx) else { return nil }
        let f = Footing(bx)
        for (c, ny) in d {
            let ys = s.courses[c].y
            var lo = -1, hi = -1
            for k in ys.indices where ny[k] != ys[k] && !(ny[k].isNaN && ys[k].isNaN) { if lo < 0 { lo = k }; hi = k }
            if lo < 0 { continue }
            if bentRanges[c, default: []].contains(where: { $0.0 <= hi + 2 && lo <= $0.1 + 2 }) { return nil }
            f.bends.append((c, lo, Array(ny[lo...hi]), Array(ys[lo...hi])))
        }
        return f
    }
    /// Put it down: the box is taken and the walkers go round it (once none of them is near enough to see
    /// their way change). True once it's down.
    func putDown(_ f: Footing) -> Bool {
        if f.down { return true }
        guard nobodyOn(f.bends.map { $0.c }, f.bx.x0 - 12, f.bx.x1 + 12) else { return false }
        for b in f.bends {
            for (j, v) in b.new.enumerated() { s.courses[b.c].y[b.lo + j] = v }
            bentRanges[b.c, default: []].append((b.lo, b.lo + b.new.count - 1))
        }
        block(f.cells, true); courseNearMap = []; f.down = true
        return true
    }
    /// Take it up again, and the walkers' ways go back as they were (once nobody's near). True once it's up.
    func pickUp(_ f: Footing) -> Bool {
        if !f.down { return true }
        guard nobodyOn(f.bends.map { $0.c }, f.bx.x0 - 12, f.bx.x1 + 12) else { return false }
        for b in f.bends {
            for (j, v) in b.old.enumerated() { s.courses[b.c].y[b.lo + j] = v }
            bentRanges[b.c]?.removeAll { $0.0 == b.lo }
        }
        block(f.cells, false); courseNearMap = []; f.down = false
        return true
    }

    /// is a swimmer or snorkeler in the water near p (or about to be, as the beach fills)?
    func swimmerNear(_ p: P2) -> Bool {
        let c = now.crowd + 0.3
        for (i, sw) in s.swimmers.enumerated() where sw.vis < c || bathShown(Bather(kind: .swimmer, i: i)) { if abs(sw.x - p.x) < 7 && abs(sw.y + 1 - p.y) < 7 { return true } }
        for sn in s.snorkelers where sn.vis < c { let r = 7 + sn.drift * 8; if abs(sn.x - p.x) < r && abs(sn.y + 2 - p.y) < r { return true } }
        return false
    }

    /// pixels close to where the traffic drives
    lazy var laneNear: [UInt8] = near(of: carLoops(), r: 3)
    /// pixels close to where people stroll the footpaths
    lazy var strollNear: [UInt8] = {
        guard let tr = s.traffic else { return [UInt8](repeating: 0, count: s.N) }
        return near(of: Array(Set(tr.agents.filter { !$0.car && !$0.gone }.map { $0.loop })), r: 3)
    }()

    private func near(of loops: [Int], r: Int) -> [UInt8] {
        var m = [UInt8](repeating: 0, count: s.N)
        guard let tr = s.traffic else { return m }
        for li in loops {
            var p = 0.0
            while p < tr.loops[li].Lc {
                let q = tr.pose(li, p)
                for dy in -r...r { for dx in -r...r {
                    let X = Int(Num.round(q.x)) + dx, Y = Int(Num.round(q.y)) + dy
                    if X >= 0 && Y >= 0 && X < s.W && Y < s.H { m[Y * s.W + X] = 1 }
                } }
                p += 1
            }
        }
        return m
    }

    func carLoops() -> [Int] {
        guard let tr = s.traffic else { return [] }
        return Array(Set(tr.agents.filter { $0.car && !$0.gone }.map { $0.loop })).sorted()
    }

    /// where people can walk in from off the scene: the edge of the land, never a road or a car park (along
    /// the beach too, as the beach walkers do)
    lazy var exitMask: [UInt8] = {
        var m = [UInt8](repeating: 0, count: s.N)
        let W = s.W, H = s.H
        func ok(_ i: Int) -> Bool { let t = s.T[i]; return (t == 1 || t == 3 || t == 4 || t == 5) && s.over[i] == 0 && s.occ[i] == 0 && !(t == 4 && s.sub[i] == 3) && laneNear[i] == 0 }
        for x in 0..<W { for y in [0, H - 1] where ok(y * W + x) { m[y * W + x] = 1 } }
        for y in 0..<H { for x in [0, W - 1] where ok(y * W + x) { m[y * W + x] = 1 } }
        return m
    }()

    /// How far it is to walk off the edge of the scene from each pixel, never along or across a road with
    /// traffic on it (worked out once: people leave all day, and finding the way each time is work). Where the
    /// only way off is over a road, it isn't known here, and a way is found the long way (see exitRoute).
    lazy var exitField: [Float] = {
        var d = [Float](repeating: .infinity, count: s.N), heap = MinHeap()
        let W = s.W, H = s.H
        for i in 0..<s.N where exitMask[i] != 0 { d[i] = 0; heap.push(0, Int32(i)) }
        while !heap.isEmpty {
            let (v, iv) = heap.pop(), i = Int(iv)
            if v > d[i] { continue }
            let x = i % W, y = i / W
            for (dx, dy, w) in Happenings.STEPS {
                let X = x + dx, Y = y + dy
                if X < 0 || Y < 0 || X >= W || Y >= H { continue }
                let j = Y * W + X, c = walkBase[j]
                if c < 0 || c >= 9 { continue }
                let nd = v + c * w
                if nd < d[j] { d[j] = nd; heap.push(nd, Int32(j)) }
            }
        }
        return d
    }()

    /// The way off the edge of the scene from pixel i, downhill all the way (nil where it can't be walked from,
    /// or something's been put down in the way since).
    func exitDescent(from i0: Int) -> [Int]? {
        let f = exitField, W = s.W, H = s.H
        guard f[i0].isFinite else { return nil }
        var path = [i0], i = i0
        while exitMask[i] == 0 {
            let x = i % W, y = i / W
            var best = i
            for (dx, dy, _) in Happenings.STEPS {
                let X = x + dx, Y = y + dy
                if X < 0 || Y < 0 || X >= W || Y >= H { continue }
                let j = Y * W + X
                if f[j] < f[best] { best = j }
            }
            if best == i || blocked[best] != 0 || path.count > 4 * (W + H) { return nil }
            path.append(best); i = best
        }
        return path
    }

    /// From a pocket of sand closed in by towels, squeezing between them to where the way off the scene is
    /// known, and on from there.
    private func squeezeOut(_ start: Int, _ allow: Rect?) -> [Int]? {
        guard let lead = route(from: [start], cost: { self.walkCost($0, allow, squeeze: true) }, goal: { self.exitField[$0].isFinite }, limit: 600),
              let rest = exitDescent(from: lead[lead.count - 1]) else { return nil }
        return lead + rest.dropFirst()
    }

    /// a way from a pixel off the edge of the scene, ending a few steps beyond it (across no road with traffic
    /// on it, if there's a way round)
    func exitRoute(from a: P2, allow: Rect?) -> [P2]? {
        // the first few steps (off their own towel, say) to where the way off is known, and downhill from there
        let start = cell(a)
        var cells: [Int]? = nil
        if let lead = route(from: [start], cost: { self.walkCost($0, allow) }, goal: { i in self.exitField[i].isFinite && (allow.map { !self.inRect(i, $0) } ?? true) }, limit: 40),
           let rest = exitDescent(from: lead[lead.count - 1]) {
            cells = lead + rest.dropFirst()
        }
        guard let cells = cells
                ?? route(from: [start], cost: { self.walkCost($0, allow, roads: false) }, goal: { self.exitMask[$0] != 0 }, limit: 900)
                ?? route(from: [start], cost: { self.walkCost($0, allow) }, goal: { self.exitMask[$0] != 0 })
                // (a pocket of sand closed in by towels on a packed beach: squeezing between them to where the
                // way off is known)
                ?? squeezeOut(start, allow) else { return nil }
        var pts = cells.map(pt)
        let e = pts[pts.count - 1], W = Double(s.W - 1), H = Double(s.H - 1)
        let out = e.x <= 0 ? P2(-1, 0) : e.x >= W ? P2(1, 0) : e.y >= H ? P2(0, 1) : P2(0, -1)
        for k in 1...8 { pts.append(e + out * Double(k)) }
        return pts
    }

    /// a way from a spot on the sand down to the sea and a few strokes out (clear of anyone already in it)
    func seaRoute(from a: P2, allow: Rect?) -> [P2]? {
        func sea(_ i: Int) -> Bool { s.T[i] == 0 && s.isRiv[i] == 0 && s.over[i] == 0 && s.occ[i] == 0 && avoid[i] == 0 }
        guard let cells = route(from: [cell(a)], cost: { i in self.s.T[i] == 0 ? (sea(i) ? 1 : nil) : self.walkCost(i, allow) }, goal: sea, limit: 260) else { return nil }
        var pts = cells.map(pt)
        let n = pts.count, e = pts[n - 1], b = pts[max(0, n - 4)]
        var d = e - b
        let L = (d.x * d.x + d.y * d.y).squareRoot()
        d = L > 0.1 ? d / L : P2(0, -1)
        for k in 1...6 { let q = e + d * Double(k); if !sea(cell(q)) { break }; pts.append(q) }
        return pts
    }

    func path(_ pts: [P2], reach: Int = 2) -> PathLine {
        let cum = s.cumulative(pts)
        return s.smoothed(PathLine(pts: pts, cum: cum, L: cum[cum.count - 1]), reach: reach)
    }

    // MARK: - parking at the kerb

    /// A place at the kerb a car can pull over to: off its lane, clear of the other lanes and of junctions and
    /// crossings for a car's length or two either side (where it slows down, and where it pulls out again).
    struct Spot { var li: Int; var q: Double; var c: P2; var u: P2 }
    static let KERB = 4.4

    lazy var spots: [Spot] = findSpots()

    private func findSpots() -> [Spot] {
        guard let tr = s.traffic else { return [] }
        let loops = carLoops(), W = s.W, H = s.H
        // which lane runs close by each pixel (-2: more than one)
        var owner = [Int16](repeating: -1, count: s.N)
        for li in loops {
            var p = 0.0
            while p < tr.loops[li].Lc {
                let q = tr.pose(li, p)
                for dy in -2...2 { for dx in -2...2 {
                    let X = Int(Num.round(q.x)) + dx, Y = Int(Num.round(q.y)) + dy
                    if X >= 0 && Y >= 0 && X < W && Y < H { let i = Y * W + X; owner[i] = owner[i] == -1 || owner[i] == Int16(li) ? Int16(li) : -2 }
                } }
                p += 1
            }
        }
        var out: [Spot] = []
        for li in loops {
            let Lc = tr.loops[li].Lc
            // a car along every half minute or so, or nobody would wait for one
            let cars = tr.agents.filter { $0.car && !$0.gone && $0.loop == li }
            guard let v = cars.first?.v, Lc / v / Double(cars.count) < 30 else { continue }
            var q = 0.0
            while q < Lc {
                defer { q += 3 }
                let o = tr.pose(li, q), c = P2(o.x - o.uy * Happenings.KERB, o.y + o.ux * Happenings.KERB)
                if c.x < 14 || c.y < 14 || c.x > Double(W) - 14 || c.y > Double(H) - 14 { continue }
                if !tr.zoneFree(li, q - 26, q + 16) { continue }
                // a straight stretch of road to pull in and out along
                let a = tr.pose(li, q - 22), b = tr.pose(li, q + 12)
                if a.ux * b.ux + a.uy * b.uy < 0.94 { continue }
                // the car's place: on the road's edge, the pavement or the verge, nothing else there, no other lane
                var good = true
                for uu in stride(from: -4.0, through: 4.0, by: 1) where good { for v in stride(from: 3.0, through: 6.0, by: 1) {
                    let i = cell(P2(o.x + o.ux * uu - o.uy * v, o.y + o.uy * uu + o.ux * v)), t = s.T[i]
                    if !(t == 3 || t == 4 || t == 5 || t == 6) || s.over[i] != 0 || ((t == 3 || t == 4) && (s.occ[i] != 0 || s.sub[i] == 3))
                        || owner[i] == -2 || (owner[i] >= 0 && owner[i] != Int16(li)) || strollNear[i] != 0 { good = false; break }
                } }
                if good { out.append(Spot(li: li, q: q, c: c, u: P2(o.ux, o.uy))) }
            }
        }
        return out
    }

    /// the way in (A: along the lane, easing over to the kerb and slowing to a stop) and out (D: easing back out)
    func carRoutes(_ sp: Spot) -> (A: PathLine, D: PathLine) {
        let tr = s.traffic!
        func at(_ p: Double, _ off: Double) -> P2 { let o = tr.pose(sp.li, p); return P2(o.x - o.uy * off, o.y + o.ux * off) }
        let K = Happenings.KERB, sm = LiveMath.smooth
        let a = stride(from: sp.q - 22, through: sp.q, by: 1).map { at($0, K * sm(sp.q - 18, sp.q - 10, $0)) }
        let d = stride(from: sp.q, through: sp.q + 12, by: 1).map { at($0, K * (1 - sm(sp.q + 2, sp.q + 10, $0))) }
        return (PathLine(pts: a, cum: s.cumulative(a), L: s.cumulative(a).last!), PathLine(pts: d, cum: s.cumulative(d), L: s.cumulative(d).last!))
    }
    /// where the people get in and out, on the kerb side
    func door(_ sp: Spot) -> P2 { sp.c + P2(-sp.u.y, sp.u.x) * 4.5 }

    /// A place at the kerb near the towel, clear of the cars already parked there (and those pulling in or out),
    /// with a way from it to the towel that crosses no road (on a busy one there may never be a gap).
    func pickSpot(near k: Int, rect: Rect, goal: Int) -> (Int, [Int])? {
        let taken = parked.map { spots[$0.spot] } + outings.compactMap { o in (o as? Outing).flatMap { $0.spotIndex >= 0 ? spots[$0.spotIndex] : nil } }
        var doors = [Int32](repeating: -1, count: s.N), any = false
        for (i, sp) in spots.enumerated() {
            let Lc = s.traffic!.loops[sp.li].Lc
            if taken.contains(where: { o in
                if o.li != sp.li { return Num.hypot(o.c.x - sp.c.x, o.c.y - sp.c.y) < 10 }
                let d = Num.modP(o.q - sp.q, Lc)
                return min(d, Lc - d) < 34
            }) { continue }
            let d = cell(door(sp))
            if walkCost(d, nil) != nil { doors[d] = Int32(i); any = true }
        }
        guard any, let w = route(from: [goal], cost: { self.walkCost($0, rect, roads: false) }, goal: { doors[$0] >= 0 }, limit: 500) else { return nil }
        return (Int(doors[w[w.count - 1]]), w.reversed())
    }

    // MARK: - drawing

    /// a car from above, at (x, y) facing (ux, uy), as the traffic draws them
    static func car(_ x: Double, _ y: Double, _ ux: Double, _ uy: Double, _ col: RGB, _ amt: Double, _ plot: (Double, Double, RGB, Double) -> Void) {
        var uu = -3.0
        while uu <= 3 { plot(x + ux * uu + 1, y + uy * uu + 1, Colour.SHADOW, 0.25 * amt / 0.4); uu += 0.5 }
        uu = -3
        while uu <= 3 {
            var v = -1.2
            while v <= 1.2 {
                var c = col
                if uu > 0.8 && uu < 1.9 { c = RGB(44, 54, 68) } else if uu < -1.7 && uu > -2.6 { c = RGB(58, 68, 82) } else if abs(v) < 0.4 && uu > -1.7 && uu <= 0.8 { c = Colour.mix(col, Colour.WHITE, 0.14) }
                plot(x + ux * uu - uy * v, y + uy * uu + ux * v, c, 1)
                v += 0.6
            }
            uu += 0.5
        }
    }
}

/// Where along a path someone is, and which way it runs there.
func pathAt(_ pl: PathLine, _ s0: Double) -> (p: P2, d: P2) {
    let s = Colour.clamp(s0, 0, pl.L)
    var k = 1
    while k < pl.cum.count - 1 && pl.cum[k] < s { k += 1 }
    let a = pl.pts[k - 1], b = pl.pts[min(k, pl.pts.count - 1)], sl = max(1e-9, pl.cum[min(k, pl.cum.count - 1)] - pl.cum[k - 1])
    return (a + (b - a) * ((s - pl.cum[k - 1]) / sl), (b - a) / sl)
}
/// a car's place and heading along a path (the heading eased over a few pixels, so it turns rather than snaps)
func carAt(_ pl: PathLine, _ s: Double) -> (x: Double, y: Double, ux: Double, uy: Double) {
    let p = pathAt(pl, s).p, a = pathAt(pl, s - 2).p, b = pathAt(pl, s + 2).p
    var d = b - a
    let L = (d.x * d.x + d.y * d.y).squareRoot()
    d = L > 1e-6 ? d / L : pathAt(pl, s).d
    return (p.x, p.y, d.x, d.y)
}

/// A box put down on the sand by a happening, and the stretches of the beach walkers' courses bent round it.
final class Footing {
    let bx: Box, cells: [P2]
    var bends: [(c: Int, lo: Int, new: [Float], old: [Float])] = []
    var down = false
    init(_ bx: Box) {
        self.bx = bx
        var c: [P2] = []
        var y = bx.y0.rounded(.down)
        while y <= bx.y1 { var x = bx.x0.rounded(.down); while x <= bx.x1 { c.append(P2(x, y)); x += 1 }; y += 1 }
        cells = c
    }
}

/// Someone at the beach walking a way: hidden before its start (still in the car, or not yet on screen) if
/// `hideBefore`, and after its end (in the car, or gone) if `hideAfter`; fading in or out over its stretch in the sea.
struct Leg { var who: Int; var pl: PathLine; var s: Double; var v: Double; var seaEnd = 0.0, seaStart = 0.0; var hideBefore = false, hideAfter = false; var waited = 0.0, moved = false
    /// seen the road clear, and going across it
    var crossing = false; var follows = -1
    /// how far they've stepped aside of their way (to let someone coming the other way by), and to where
    var side = 0.0, sideTo = 0.0 }

/// Someone to be drawn, and how: where, which of the party, walking or not, how far out of the sea, what
/// they're carrying, and whether they're a child.
struct Figure { var p: P2; var who: Int; var leg: Int; var moving: Bool; var alpha: Double; var carry: RGB?; var small = false; var board: RGB? = nil
    /// a furled umbrella over their shoulder
    var pole: RGB? = nil
    /// the way they face (radians, screen axes; nil: toward the bottom of the scene)
    var dir: Double? = nil
    /// how they're drawn in the water: swimming, or lying on a board paddling (nil: wading, head and shoulders out)
    var afloat: Afloat? = nil }

/// someone in the sea, as drawn: swimming (treading water, crawl, on a bodyboard, snorkelling) or paddling a board
enum Afloat { case swim(SwimPose), paddle(SurferBoard) }

/// A thing that happens: the director starts it, steps it along each frame and draws it, until it's over.
class Happening {
    unowned let h: Happenings
    /// something to look at: nothing else big happens at the same time
    var big: Bool { false }
    /// it's there, but nothing's going on with it (a sandcastle standing): it doesn't count as something
    /// happening, for the director
    var lingering: Bool { false }
    /// one of the everyday things people get up to, not a story of its own (see SceneEveryday)
    var everyday: Bool { false }
    var since = 0.0
    /// who's in it, and the ways they're walking
    var party: [Beachgoer] = []
    var legs: [Leg] = []
    /// a car of theirs, while it moves
    var car: (x: Double, y: Double, ux: Double, uy: Double)? = nil
    /// for telling the frames of one from another's
    let seed: Double
    /// which kind it is
    var kind = ""
    /// one of the people the crowd sends to the beach, or home (not a story of its own)
    var flow = false
    /// it's been stepped along at least once (and so may be drawn)
    var stepped = false
    /// how long it's been going, and how long since anyone in it last took a step
    var age = 0.0, stillFor = 0.0
    /// It's taken far too long (someone stuck on the way): end it at once, as if it were over. False if it
    /// can't be cut short.
    func giveUp() -> Bool { false }

    init(_ h: Happenings) { self.h = h; seed = h.R() * 1000 }
    /// for a trace: what and where
    var describe: String { "" }
    /// it's on
    func begin() {}
    /// it's off after all (before it began)
    func cancel() {}
    /// false once it's over
    func step(_ n: Happenings.Now) -> Bool { false }
    func draw(_ t: Double, _ pen: Pens) { pen.own("beachgoers"); drawFigures(t, pen, figures()) }
    /// in the air, over everything (the trees too)
    func drawAir(_ t: Double, _ pen: Pens) {}
    /// everywhere it'll be, for keeping other happenings out of its way
    func footprint() -> [P2] { [] }
    /// where its people stay a while (at a towel, a car, a place in the sea), which nobody else's way may
    /// cross; everywhere it'll be, unless it says otherwise
    func stops() -> [P2] { footprint() }
    /// the weather it brings, if any
    func weather(_ t: Double) -> (clouds: Double, rain: Double, grey: Double, dark: Double)? { nil }
    /// a swimmer it has taken over, if any
    var swimmer: Int { -1 }
    /// a swimmer this has in trouble, waving for help (-1: none): they tread water where they are
    var troubled: Int { -1 }
    /// a bather it's busy with for the whole of it, if any (nobody else sends them in or out meanwhile)
    var takes: Bather? { nil }

    func figures() -> [Figure] { legFigures() }
    func arrived(_ j: Int) -> Bool { legs[j].s >= legs[j].pl.L }
    /// where someone on leg L is (or will be, `ahead` further along it), stepped aside of it as far as they have
    func legAt(_ L: Leg, _ ahead: Double = 0) -> P2 {
        let (p, d) = pathAt(L.pl, max(0, L.s) + ahead)
        return L.side == 0 ? p : p + P2(-d.y, d.x) * L.side
    }

    /// points every two pixels along some ways, for a footprint
    func along(_ pls: [PathLine]) -> [P2] {
        var out: [P2] = []
        for pl in pls { var s = 0.0; while s < pl.L { out.append(pathAt(pl, s).p); s += 2 } }
        return out
    }

    /// Everyone walks on along their way, waiting for whatever's in it (and hurrying across roads and
    /// paths). True once they've all got there.
    func moveLegs(_ n: Happenings.Now) -> Bool {
        defer { stillFor = legs.contains { $0.moved } || legs.allSatisfy({ $0.s >= $0.pl.L }) ? 0 : stillFor + n.dt }
        for j in legs.indices {
            legs[j].moved = false
            let L = legs[j]
            if L.s >= L.pl.L { continue }
            // stepping aside (or back), and nothing else meanwhile
            if L.side != L.sideTo {
                let d = L.sideTo - L.side
                legs[j].side += (d > 0 ? 1 : -1) * min(abs(d), 3 * n.dt); legs[j].moved = true
                continue
            }
            let cur = legAt(L)
            let fast = h.crossing(cur), next = legAt(L, 2.5)
            var step = L.v * n.dt * (fast ? 1.7 : 1)
            // one behind another along the same way never passes them
            if L.follows >= 0 && legs[L.follows].s < legs[L.follows].pl.L { step = min(step, max(0, legs[L.follows].s - 4 - L.s)) }
            if !h.isRoad(cur) && !h.isRoad(next) { legs[j].crossing = false }
            if L.s + step >= 0 {
                // a road: only once there's time to get all the way across it (at a walk, to be sure)
                if h.isRoad(next) && !L.crossing {
                    if !h.roadClear(L.pl, from: max(0, L.s), speed: L.v) { legs[j].waited += n.dt; continue }
                    legs[j].crossing = true
                }
            }
            if L.s + step >= 0 && L.waited < 30 {
                let ahead = [2.5, 5, 7.5].map { legAt(L, $0) }
                if h.busy(cur, ahead, me: self, leg: j) {
                    legs[j].waited += n.dt
                    // face to face with someone coming the other way: whoever set off later steps out of the
                    // other's way (or, if they can't, the other does, after a moment)
                    if flow && L.side == 0 && L.s >= 0, let them = h.headOn(cur, ahead, me: self, anyone: legs[j].waited > 2), let side = h.sideStep(self, L, from: them) { legs[j].sideTo = side }
                    continue
                }
            }
            // stepped aside, and nobody near any more: back onto their way
            if L.side != 0 && L.sideTo != 0 {
                var M = L; M.side = 0
                if !h.busy(legAt(M), [2.5, 5, 7.5].map { legAt(M, $0) } + [legAt(M)], me: self, leg: j) { legs[j].sideTo = 0 }
            }
            // (a step taken: giving up on waiting only counts a wait that goes on and on, not a few short ones
            // on a long walk)
            legs[j].s = min(L.pl.L, L.s + step); legs[j].moved = true; legs[j].waited = 0
        }
        return legs.allSatisfy { $0.s >= $0.pl.L }
    }

    /// everyone out on their legs who can be seen
    func legFigures(carry: (Leg) -> RGB? = { _ in nil }, small: (Leg) -> Bool = { _ in false }, board: (Leg) -> RGB? = { _ in nil }) -> [Figure] {
        var out: [Figure] = []
        for (j, L) in legs.enumerated() {
            if L.s < 0 && L.hideBefore { continue }
            if L.s >= L.pl.L && L.hideAfter { continue }
            var a = 1.0
            if L.seaEnd > 0 { a = min(a, (L.pl.L - L.s) / L.seaEnd) }
            if L.seaStart > 0 { a = min(a, max(0, L.s) / L.seaStart) }
            // facing along their way, smoothed over a few pixels (the ways are routed pixel by pixel)
            let d = legAt(L, 2) - legAt(L, -2), dir: Double? = abs(d.x) + abs(d.y) > 0.1 ? atan2(d.y, d.x) : nil
            // (out of their depth they swim, or paddle what they brought)
            let bd = board(L)
            out.append(Figure(p: legAt(L), who: L.who, leg: j, moving: L.moved, alpha: Colour.clamp(a, 0, 1), carry: carry(L), small: small(L), board: bd, dir: dir,
                              afloat: bd != nil ? .paddle(.short) : .swim(.crawl)))
        }
        return out
    }

    /// people from above: on land a head, arms and a step; in the sea, a head and shoulders (on a board, if any)
    func drawFigures(_ t: Double, _ pen: Pens, _ figs: [Figure]) {
        // everyone on land casts a shadow (first, and as nothing solid: then the party owns what's drawn, as one)
        pen.free()
        for f in figs where h.s.T[h.cell(f.p)] != 0 && f.alpha >= 1 {
            Shadows.standing(Num.round(f.p.x), Num.round(f.p.y), sv: h.now.sv, amt: h.now.amt, tall: f.small ? 0.65 : 1) { pen.plot($0, $1, $2, $3) }
        }
        pen.own("beachgoers")
        for f in figs {
            let b = party[f.who], x = f.p.x, y = f.p.y
            if h.s.T[h.cell(f.p)] == 0 || f.alpha < 1 {
                if let how = f.afloat {
                    // swimming or paddling the way they're going, fading in as they get out of their depth
                    let hd = f.dir ?? -.pi / 2, cx = Num.round(x), cy = Num.round(y)
                    let fr = f.moving ? Int((t * 4 + Double(f.who) * 0.7 + seed).rounded(.down)) : 1
                    switch how {
                    case .swim(let pose):
                        for (dx, dy, p) in h.s.swimLooks.pixels(f.moving ? pose : .tread, heading: f.moving ? hd : -.pi / 2, frame: fr) {
                            let (c, a) = SwimSprite.colour(p, skin: b.skin, hair: b.hair, suit: b.shirt, board: f.board ?? Colour.WHITE)
                            pen.plotW(cx + Double(dx), cy + Double(dy), c, a * f.alpha)
                        }
                    case .paddle(let shape):
                        for (dx, dy, p) in h.s.surferLooks.pixels(board: shape, heading: hd, pose: .paddle, frame: fr, lean: 1) {
                            let (c, a) = SurferSprite.colour(p, board: f.board ?? Colour.WHITE, suit: b.shirt, skin: b.skin, hair: b.hair)
                            pen.plotW(cx + Double(dx), cy + Double(dy), c, a * f.alpha)
                        }
                    }
                    continue
                }
                if let bd = f.board { for v in -2...2 { pen.plotW(x, y + Double(v), bd, f.alpha) } }
                pen.plotW(x, y - 1, b.hair, f.alpha); pen.plotW(x, y, b.skin, (f.board != nil ? 0.9 : 0.35) * f.alpha)
                if f.moving && Num.mod((t * 3 + Double(f.who)).rounded(.down), 2) != 0 { pen.plotW(x + 1, y, Colour.WHITE, 0.5 * f.alpha) }
                continue
            }
            // on land: from above, facing the way they're going, stepping out if they're on the move
            let frame = f.moving ? Int((t * 5 + Double(f.who) * 0.5 + seed).rounded(.down)) : 1
            let cx = Num.round(x), cy = Num.round(y)
            for (dx, dy, p) in h.s.walkLooks.person(heading: f.dir ?? .pi / 2, frame: frame, small: f.small, carrying: f.carry != nil) {
                pen.plot(cx + Double(dx), cy + Double(dy), p == .hair ? b.hair : p == .shirt ? b.shirt : p == .carry ? f.carry! : b.skin, 1)
            }
            if let c = f.pole { pen.plot(x - 1, y - 1, Colour.mix(c, Colour.BLACK, 0.15), 1); pen.plot(x - 2, y - 2, c, 1); pen.plot(x - 3, y - 3, RGB(90, 70, 50), 1) }
        }
    }

    /// how someone looks, from a few numbers
    static func look(_ u: [Double]) -> Beachgoer {
        func of<T>(_ a: [T], _ x: Double) -> T { a[min(a.count - 1, Int((x * Double(a.count)).rounded(.down)))] }
        return Beachgoer(hair: of(HAIR, u[0]), skin: of(SKIN, u[1]), shirt: of(CLOTH, u[2]))
    }
}

/// Some people coming to the beach, or going home: a car to the kerb, a towel rolled out, a swim; and back.
final class Outing: Happening {
    let k: Int, tw: Towel, arriving: Bool
    /// the first of the party is lying on the towel (or will be, once it's out)
    var lying = false

    enum Phase { case waitCar, drive, walk, unroll, setUp, swim, emerge, takeDown, rollUp, walkOut, getIn, driveOut, done }
    private(set) var phase: Phase = .walk
    /// the ways to come by: into the sea from each one's place on the towel, or back to the car, or off the edge
    private var seaWays: [Int: PathLine] = [:]
    private var way: PathLine? = nil
    /// how many of the towel's rows are out, while it's being rolled out or up
    private var rows = 0.0
    /// how far up their umbrella and chair are (0 furled and folded, 1 up), while they're put up or taken down
    private var open = 0.0
    /// they bring an umbrella or a chair, which goes up once the towel's out and comes down before it's rolled up
    var hasGear: Bool { tw.umb != nil || tw.chair != nil || tw.board != nil }
    /// those of the party who swim out to become (or come back in from being) one of the swimmers in the sea
    private var dips: [Int: Bather] = [:]

    // the car: which place at the kerb, which of the traffic's cars, its ways in (A) and out (D), and where it is
    private(set) var spotIndex = -1
    private var agent = -1, carC = RGB(), carV = 6.0
    private var A: PathLine? = nil, D: PathLine? = nil
    private var cs = 0.0
    var byCar: Bool { spotIndex >= 0 }

    private var top: P2 { P2(tw.x + 2, tw.y + 1) }
    private var bottom: P2 { P2(tw.x + 2, tw.y + 9) }
    private var rect: Rect { Rect(x: tw.x, y: tw.y, w: 5, h: 11) }
    private var rollEnd: P2 { P2(tw.x + 2, tw.y + 1 + max(0, (rows - 2).rounded(.down))) }

    private init(_ h: Happenings, _ k: Int, arriving: Bool) {
        self.k = k; self.arriving = arriving
        tw = h.s.towelsLive[k]
        super.init(h)
        party = Outing.party(h, k)
    }
    override var describe: String { String(format: "towel %d at (%.0f, %.0f) (%@, party of %d%@)", k, tw.x, tw.y, byCar ? "by car" : "on foot", party.count, (tw.umb != nil ? ", umbrella" : "") + (tw.chair != nil ? ", chair" : "") + (tw.board != nil ? ", surfboard" : "")) }

    /// whoever lies on towel k looks as its sunbather does; someone may have come with them
    static func party(_ h: Happenings, _ k: Int) -> [Beachgoer] {
        let tw = h.s.towelsLive[k], sd = h.s.sd, K = Double(k)
        var p = [Happening.look([tw.r[3], tw.r[1], tw.r[2]])]
        if Noise.hash2(K, 1, sd + 300) < 0.6 { p.append(Happening.look([Noise.hash2(K, 2, sd + 300), Noise.hash2(K, 3, sd + 300), Noise.hash2(K, 4, sd + 300)])) }
        return p
    }

    /// where each of the party stands on the towel: one at the head, one at the foot (on their own, at the foot
    /// as they arrive, so they roll it out ahead of them, and at the head as they leave)
    private func spot(_ w: Int) -> P2 { (w == 1 || (arriving && party.count == 1)) ? bottom : top }
    /// those who swim: everyone but whoever's sunbathing (nobody, with no sea near)
    private var swimmers: [Int] { inland ? [] : party.indices.filter { !($0 == 0 && lying) } }
    /// there's nowhere near to swim from the towel
    private var inland = false
    /// Nowhere to swim from here: whoever comes just lies on the towel (and nobody else comes).
    private func stayInland() { inland = true; party = [party[0]]; lying = true }

    /// legs along one way for the whole party, a few steps apart
    private func walkers(_ pl: PathLine, hideBefore: Bool, hideAfter: Bool) -> [Leg] {
        party.indices.map { w in Leg(who: w, pl: pl, s: -Double(w) * 5 - (hideBefore ? 0.01 : 0), v: h.range(2.8, 3.5), hideBefore: hideBefore, hideAfter: hideAfter, follows: w - 1) }
    }

    override func stops() -> [P2] {
        // (where they stand rolling the towel out, or up)
        var out = [top, bottom]
        if spotIndex >= 0 { let sp = h.spots[spotIndex]; for k in -4...4 { out.append(sp.c + sp.u * Double(k)) } }
        // (and their places in the sea, where they swim out to, or in from)
        for pl in seaWays.values { out.append(pathAt(pl, pl.L).p); out.append(pathAt(pl, 0).p) }
        return out
    }
    /// the way they walk between the towel and their car (or the edge of the scene), every couple of pixels,
    /// while they've still that walk ahead of them
    var walkWay: [P2] {
        guard let way, arriving ? [.waitCar, .drive, .walk].contains(phase) : ![.getIn, .driveOut, .done].contains(phase) else { return [] }
        var out: [P2] = [], s = 0.0
        while s < way.L { out.append(pathAt(way, s).p); s += 2 }
        return out
    }
    override func footprint() -> [P2] {
        var out = [P2(tw.x + 2, tw.y + 1), P2(tw.x + 2, tw.y + 5), P2(tw.x + 2, tw.y + 9)]
        if spotIndex >= 0 { let sp = h.spots[spotIndex]; for k in -4...4 { out.append(sp.c + sp.u * Double(k)) } }
        for pl in [way].compactMap({ $0 }) + Array(seaWays.values) { var s = 0.0; while s < pl.L { out.append(pathAt(pl, s).p); s += 2 } }
        return out
    }

    // MARK: coming

    static func arrive(_ h: Happenings, _ k: Int) -> Outing? {
        let o = Outing(h, k, arriving: true)
        o.lying = o.tw.r[0] < 0.8
        if h.lounging.contains(k) || h.seaRoute(from: o.top, allow: o.rect) == nil { o.stayInland() }
        for w in o.swimmers {
            // out to a place in the sea, as one of its swimmers (else in, and out of sight under the water)
            if let (b, pl) = h.pickBather(for: o.spot(w), rect: o.rect, arriving: true), !o.dips.values.contains(b) { o.dips[w] = b; o.seaWays[w] = pl; continue }
            guard let r = h.seaRoute(from: o.spot(w), allow: o.rect) else { return nil }
            o.seaWays[w] = h.path(r)
        }
        // by car where there's a place at the kerb with a way from it to the towel, else on foot from the edge
        if h.R() < 0.8, let (i, w) = h.pickSpot(near: k, rect: o.rect, goal: h.cell(o.top)) {
            let r = h.carRoutes(h.spots[i])
            o.spotIndex = i; o.A = r.A; o.D = r.D
            o.way = h.path(w.map(h.pt))
            o.phase = .waitCar
        } else if let r = h.exitRoute(from: o.top, allow: o.rect) {
            o.way = h.path(r.reversed())
            o.phase = .walk
        } else { return nil }
        return o
    }

    /// it's on: the towel is theirs (and whatever they brought with it)
    override func begin() {
        h.claimed.insert(k)
        if hasGear { h.gearBusy.insert(k); open = arriving ? 0 : 1 }
        for b in dips.values { h.bathBusy.insert(b); if !arriving { h.bathOn[b.kind.rawValue][b.i] = false } }
        if arriving && inland { h.lounging.insert(k) }
        if arriving { h.mode[k] = 1; if let way { legs = walkers(way, hideBefore: true, hideAfter: false) } }
        else {
            h.mode[k] = lying ? 2 : 3
            for (n, w) in swimmers.enumerated() {
                // (a swimmer is out there already, waiting their turn; anyone else comes up out of the water)
                let dip = dips[w] != nil
                if let pl = seaWays[w] { legs.append(Leg(who: w, pl: pl, s: -Double(n) * 3, v: h.range(2.6, 3.3), seaStart: dip ? 0 : 6, hideBefore: !dip)) }
            }
            if legs.isEmpty { startRollUp() }
        }
    }

    /// a car going past the place to pull over, with nobody close behind: it's theirs
    private func hijack(_ dt: Double) -> Bool {
        guard let tr = h.s.traffic, spotIndex >= 0 else { return false }
        let sp = h.spots[spotIndex], Lc = tr.loops[sp.li].Lc, start = sp.q - 22
        for (i, a) in tr.agents.enumerated() where a.active && a.car && a.loop == sp.li && !h.holds(i) {
            // (passed it since the last frame: at a few frames a second a fast car covers several pixels)
            let d = Num.modP(a.p - start, Lc), win = a.v * max(dt, 0.1) + 1
            guard d < win || d > Lc - 0.3 else { continue }
            // (it keeps the traffic's pace until it's over at the kerb, so the car behind only needs its usual gap)
            guard tr.clear(sp.li, a.p, behind: 9, ahead: 0, except: i) else { continue }
            agent = i; carC = h.s.cars[i].c; carV = a.v; cs = d < win ? d : 0
            tr.takeOff(i); h.hold(i)
            return true
        }
        return false
    }

    // MARK: going

    static func leave(_ h: Happenings, _ k: Int) -> Outing? {
        let o = Outing(h, k, arriving: false)
        o.lying = (o.tw.r[0] < 0.8 || h.lounging.contains(k)) && h.mode[k] != 3
        if h.lounging.contains(k) || h.seaRoute(from: o.top, allow: o.rect) == nil {
            // (nowhere to swim: whoever's here is on the towel, or about, and goes on their own)
            o.inland = true; o.party = [o.party[0]]
        }
        // whoever's in the sea comes out first, back to their place on the towel (one of the swimmers out
        // there, if there's one near enough; else up out of the water)
        for w in o.swimmers {
            if let (b, pl) = h.pickBather(for: o.spot(w), rect: o.rect, arriving: false), !o.dips.values.contains(b) {
                o.dips[w] = b; o.seaWays[w] = h.path(Array(pl.pts.reversed())); continue
            }
            guard let r = h.seaRoute(from: o.spot(w), allow: o.rect) else { return nil }
            o.seaWays[w] = h.path(r.reversed())
        }
        // then back to the car they came in, or off the edge of the scene
        if let p = h.parked.first(where: { $0.towel == k }) {
            let sp = h.spots[p.spot], door = h.cell(h.door(sp))
            guard let w = h.route(from: [h.cell(o.top)], cost: { h.walkCost($0, o.rect, roads: false) }, goal: { $0 == door })
                    ?? h.route(from: [h.cell(o.top)], cost: { h.walkCost($0, o.rect) }, goal: { $0 == door }) else { return nil }
            let r = h.carRoutes(sp)
            o.spotIndex = p.spot; o.agent = p.agent; o.carC = p.c; o.A = r.A; o.D = r.D
            o.carV = h.s.traffic?.agents[p.agent].v ?? 6
            o.way = h.path(w.map(h.pt))
        } else if let r = h.exitRoute(from: o.top, allow: o.rect) {
            o.way = h.path(r)
        } else { return nil }
        o.phase = .emerge
        return o
    }

    private func startRollUp() { h.mode[k] = 1; h.lounging.remove(k); rows = 11; phase = .rollUp; since = 0 }
    /// the towel (and whatever they brought) is set out: whoever's sunbathing lies down, the others go in
    private func startSwim() {
        h.mode[k] = 2
        legs = swimmers.enumerated().compactMap { n, w in
            seaWays[w].map { Leg(who: w, pl: $0, s: -Double(n) * 1.5, v: h.range(2.8, 3.4), seaEnd: dips[w] == nil ? 6 : 0, hideAfter: true) }
        }
        phase = .swim; since = 0
    }

    /// Stuck on the way: they're there (or gone) at once, and so is their car, if they're leaving in one.
    override func giveUp() -> Bool {
        guard [.walk, .swim, .emerge, .walkOut].contains(phase) else { return false }
        if !arriving, let p = h.unpark(k) { h.release(p.agent) }
        h.noteSpot("towel \(k) \(arriving ? "in" : "out")", "stuck")
        return finish()
    }

    // MARK: stepping

    override func step(_ n: Happenings.Now) -> Bool {
        since += n.dt
        switch phase {
        case .waitCar:
            if hijack(n.dt) { phase = .drive; since = 0 }
            else if since > 60 {
                // no car came by: they walk in instead
                spotIndex = -1; A = nil; D = nil
                guard let r = h.exitRoute(from: top, allow: rect) else { return finish(aborted: true) }
                way = h.path(r.reversed())
                if h.clashes(self) { return finish(aborted: true) }
                legs = walkers(way!, hideBefore: true, hideAfter: false)
                phase = .walk; since = 0
            }
        case .drive:
            // at the traffic's pace while easing over to the kerb, then slowing to a stop
            guard let A else { return finish(aborted: true) }
            let v = cs < A.L - 10 ? carV : max(1.2, min(carV, 1.2 + (A.L - cs) * 0.8))
            cs = min(A.L, cs + v * n.dt)
            car = carAt(A, cs)
            if cs >= A.L, let c = car {
                h.park(Happenings.Parked(spot: spotIndex, agent: agent, c: carC, x: c.x, y: c.y, ux: c.ux, uy: c.uy, towel: k))
                car = nil; phase = .walk; since = 0
            }
        case .walk:
            // a moment to get out of the car
            if byCar && since < 1.2 { break }
            if moveLegs(n) { rows = 0; phase = .unroll; since = 0 }
        case .unroll:
            rows = min(11, rows + n.dt * 4.5)
            if rows >= 11 {
                // the towel's out: up goes the umbrella, out the chair (nobody lies down till they're done)
                if hasGear { h.mode[k] = 3; phase = .setUp; since = 0 } else { startSwim() }
            }
        case .setUp:
            open = min(1, open + n.dt / 3)
            if open >= 1 { startSwim() }
        case .swim:
            let done = moveLegs(n)
            // each one who's swum out to their place is one of the swimmers there now
            for L in legs where L.s >= L.pl.L { if let b = dips.removeValue(forKey: L.who) { h.bathOn[b.kind.rawValue][b.i] = true; h.bathBusy.remove(b) } }
            if done { return finish() }
        case .emerge:
            if moveLegs(n) {
                // everyone's back: down comes the umbrella, the chair's folded, then the towel's rolled up
                if hasGear { h.mode[k] = 3; h.lounging.remove(k); phase = .takeDown; since = 0 } else { startRollUp() }
            }
        case .takeDown:
            open = max(0, open - n.dt / 2.5)
            if open <= 0 { startRollUp() }
        case .rollUp:
            rows = max(0, rows - n.dt * 4.5)
            if rows <= 0, let way { legs = walkers(way, hideBefore: false, hideAfter: true); phase = .walkOut; since = 0 }
        case .walkOut:
            if moveLegs(n) {
                if !byCar { return finish() }
                if let p = h.unpark(k) { car = (p.x, p.y, p.ux, p.uy) }
                cs = 0; phase = .getIn; since = 0
            }
        case .getIn:
            // doors shut, then out into the traffic once there's room on the road behind
            guard let tr = h.s.traffic, spotIndex >= 0 else { return finish(aborted: true) }
            let sp = h.spots[spotIndex]
            if since > 1.5 && tr.clear(sp.li, sp.q + 12, behind: carV * 1.6 + 10, ahead: 10, except: agent) { phase = .driveOut; since = 0 }
        case .driveOut:
            guard let D, let tr = h.s.traffic else { return finish(aborted: true) }
            let sp = h.spots[spotIndex]
            cs = min(D.L, cs + min(carV, 2 + since * 9) * n.dt)
            car = carAt(D, cs)
            if cs >= D.L {
                // back into the traffic as it was
                tr.putOn(agent, at: sp.q + 12)
                h.release(agent)
                car = nil
                return finish()
            }
        case .done:
            return false
        }
        return phase != .done
    }

    private func finish(aborted: Bool = false) -> Bool {
        for b in dips.values { h.bathBusy.remove(b) }
        dips = [:]
        if aborted && arriving { h.mode[k] = 0 }
        else { h.mode[k] = arriving ? 2 : 1 }
        if aborted && agent >= 0 && h.holds(agent) && !h.parked.contains(where: { $0.agent == agent }) { h.release(agent) }
        h.claimed.remove(k); h.gearBusy.remove(k)
        Happenings.trace?(String(format: "%6.1f %@ towel %d %@", h.now.t, arriving ? "arrived" : "left", k, aborted ? "(gave up)" : "done"))
        if !aborted {
            if arriving {
                let brought = [tw.umb != nil ? "an umbrella" : nil, tw.chair != nil ? "a chair" : nil, tw.board != nil ? "a surfboard" : nil].compactMap { $0 }
                h.log(k, "came \(byCar ? "by car" : "on foot"), \(party.count == 1 ? "on their own" : "the \(party.count) of them")" + (brought.isEmpty ? "" : ", with " + brought.joined(separator: " and ")) + ", and settled in")
            } else { h.log(k, "packed up and went home"); h.tell(k) }
        }
        phase = .done
        return false
    }

    // MARK: drawing

    /// everyone of the party who can be seen, and where
    override func figures() -> [Figure] {
        var out: [Figure] = []
        switch phase {
        case .walk, .swim, .emerge, .walkOut:
            // carrying the towel rolled up, and a cool box or the folded chair; the umbrella furled over a
            // shoulder (the last of them has it)
            // (or, with a surfboard, that under the first one's arm)
            let carrying = phase == .walk || phase == .walkOut, chair = tw.chair?.fab[0], last = party.count - 1, board = tw.board?.c
            out = legFigures(carry: { L in carrying ? (L.who == 0 ? board ?? self.tw.fab[0] : chair ?? RGB(52, 128, 196)) : nil })
            if carrying, let u = tw.umb { for i in out.indices where out[i].who == last && out[i].alpha >= 1 { out[i].pole = u.fab[0] } }
        case .setUp, .takeDown:
            // one by the umbrella's pole (or the chair), the other at the head of the towel
            let at = tw.umb.map { P2($0.cx + 1, $0.cy + 2) } ?? tw.chair.map { P2($0.x - 1, $0.y + 3) } ?? tw.board.map { P2($0.x - 1, $0.y + 4) } ?? top
            for w in party.indices { out.append(Figure(p: w == party.count - 1 ? at : top, who: w, leg: -1, moving: false, alpha: 1, carry: nil)) }
        case .unroll, .rollUp:
            for w in party.indices {
                let p = (w == 1 || (arriving && party.count == 1)) ? rollEnd : top
                out.append(Figure(p: p, who: w, leg: -1, moving: false, alpha: 1, carry: nil))
            }
        default: break
        }
        return out
    }

    override func draw(_ t: Double, _ pen: Pens) {
        pen.own("beachgoers")
        // the towel, as far as it's rolled out, and the roll
        if phase == .unroll || phase == .rollUp { Outing.towel(tw, rows, pen) }
        // what they brought, from the moment the towel's out till it's rolled up again
        if hasGear && [.setUp, .swim, .emerge, .takeDown].contains(phase) {
            // (a canopy overhead is nothing anyone bumps into)
            pen.free()
            Outing.gear(tw, phase == .swim || phase == .emerge ? 1 : open, h.now.sv, h.now.amt, pen.towel, above: pen.plot)
            pen.own("beachgoers")
        }
        drawFigures(t, pen, figures())
        if let c = car { pen.own("car"); Happenings.car(c.x, c.y, c.ux, c.uy, carC, h.now.amt, pen.plot) }
    }

    /// What came with a towel, as far up as `open` (0 furled and folded, 1 up): the chair unfolds over the first
    /// half, while the umbrella's pole goes in and its canopy opens over the whole of it; and their shadows.
    /// The chair and the shadows go on the sand (`put`); the canopy over whoever's lying under it (`above`).
    static func gear(_ tw: Towel, _ open: Double, _ sv: P2, _ amt: Double, _ put: (Double, Double, RGB, Double) -> Void,
                     above: (Double, Double, RGB, Double) -> Void) {
        let SHADOW = Colour.SHADOW, sh = 0.25 * amt / 0.4
        if let b = tw.board, open > 0.3 {
            // laid down on the sand
            for yy in 0..<9 { for xx in 0..<3 {
                if (yy == 0 || yy == 8) && xx != 1 { continue }
                put(b.x + Double(xx), b.y + Double(yy), xx == 1 && yy > 1 && yy < 7 ? Colour.mix(b.c, Colour.WHITE, 0.4) : b.c, 1)
            } }
        }
        if let c = tw.chair {
            let rowsUp = Int((Colour.clamp(open * 2, 0, 1) * 8).rounded(.down))
            if rowsUp > 0 {
                // (the chair stands a little off the sand, so its shadow falls a little way off)
                for yy in 0..<rowsUp { for xx in 0..<4 { put(c.x + Double(xx) + sv.x * 0.4, c.y + Double(yy) + sv.y * 0.4, SHADOW, sh) } }
                for yy in 0..<rowsUp { for xx in 0..<4 {
                    put(c.x + Double(xx), c.y + Double(yy), (xx == 0 || xx == 3) ? RGB(235, 235, 230) : (yy % 2 != 0 ? c.fab[0] : c.fab[1]), 1)
                } }
            }
        }
        if let u = tw.umb {
            let pole = RGB(90, 70, 50)
            if open < 0.2 { above(u.cx, u.cy, pole, 1); return }
            // the canopy, opening out from the pole, with its shadow cast up on its pole's height
            let r = max(1.5, u.r * Colour.clamp((open - 0.2) / 0.8, 0, 1))
            var y = -r.rounded(.up)
            // (only where it falls clear of the canopy: the shade darkens whatever's at a pixel, the canopy too,
            // and under the canopy the sand's out of sight anyway)
            let o = P2(sv.x * 0.8, sv.y * 0.8)
            while y <= r { var x = -r.rounded(.up); while x <= r {
                let qx = x + o.x, qy = y + o.y
                if x * x + y * y <= r * r && qx.rounded() * qx.rounded() + qy.rounded() * qy.rounded() > r * r { put(u.cx + qx, u.cy + qy, SHADOW, sh) }
                x += 1 }; y += 1 }
            for p in canopy(u, r) { above(u.cx + p.x, u.cy + p.y, p.c, 1) }
            above(u.cx, u.cy, pole, 1)
        }
    }

    /// An umbrella's canopy at radius r: each pixel (from its middle) and its colour, in rows from the top.
    /// It's the same every frame for an umbrella that's up, so those are kept (and only those: one opening
    /// or closing has a new radius every frame).
    private struct CanopyKey: Hashable { let r, off: Double; let a, b: RGB }
    private static var canopies: [CanopyKey: [(x: Double, y: Double, c: RGB)]] = [:]
    private static func canopy(_ u: Umbrella, _ r: Double) -> [(x: Double, y: Double, c: RGB)] {
        let key = CanopyKey(r: r, off: u.off, a: u.fab[0], b: u.fab[1]), keep = r == u.r
        if keep, let px = canopies[key] { return px }
        var px: [(x: Double, y: Double, c: RGB)] = []
        var y = -r.rounded(.up)
        while y <= r {
            var x = -r.rounded(.up)
            while x <= r {
                defer { x += 1 }
                let d2 = x * x + y * y; if d2 > r * r { continue }
                let seg = (Num.mod(atan2(y, x) + u.off + 12.56, 6.283) / 6.283 * 8).rounded(.down)
                var c = Num.mod(seg, 2) != 0 ? u.fab[0] : u.fab[1]
                if d2 > (r - 1) * (r - 1) { c = Colour.mix(c, Colour.BLACK, 0.18) } else if x + y > r * 0.3 { c = Colour.mix(c, Colour.BLACK, 0.08) }
                px.append((x, y, c))
            }
            y += 1
        }
        if keep { if canopies.count > 4096 { canopies = [:] }; canopies[key] = px }
        return px
    }

    /// a towel rolled out as far as `rows`, and the roll
    static func towel(_ tw: Towel, _ rows: Double, _ pen: Pens) {
        let n = Int(rows.rounded(.down))
        for yy in 0..<min(11, n) { for xx in 0..<5 { pen.towel(tw.x + Double(xx), tw.y + Double(yy), xx % 2 != 0 ? tw.fab[0] : tw.fab[1], 1) } }
        if n < 11 { for xx in 0..<5 { pen.towel(tw.x + Double(xx), tw.y + Double(n), Colour.mix(tw.fab[0], Colour.BLACK, 0.3), 1) } }
    }
}
