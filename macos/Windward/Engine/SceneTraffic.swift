// Traffic: cars on a real place's roads and people on its footpaths, taking turns.
//
// Everyone keeps to a loop: a car to its lane (driven off one edge, back in at the other), a stroller to a
// footpath, walked out and back on the right-hand side. Wherever two loops come close enough for two of
// them to touch (a junction, a crossing, the turn at the end of a path) is a zone, worked out once for
// the place, and only one of them is in a zone at a time. Someone waits short of a zone until it's free,
// and only goes in when there's room to come out the other side, so nobody ever stops inside one and the
// queues never lock up. Behind someone slower or waiting, they keep their distance.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

final class Traffic {
    struct Loop {
        var pts: [P2], cum: [Double], L: Double
        /// walked out and back (a cycle twice the path's length), keeping right
        var bounce: Bool
        var hl, hw: Double          // half length and half width of whoever uses it
        var used = true
        var Lc: Double { bounce ? 2 * L : L }
        /// stretches of the loop where it meets others, and the zones each one takes
        var zones: [(a: Double, b: Double, ids: [Int])] = []
        /// each zone's own part of the loop (a stretch is let go of zone by zone as each is left behind)
        var parts: [(a: Double, b: Double, id: Int)] = []
    }
    struct Agent {
        var loop: Int, p: Double, v: Double
        var car: Bool
        /// left off the scene altogether
        var gone = false
        var active = false, waitSince = -1.0
        /// when it last moved at all (for tests: nobody should stand still for long)
        var movedAt = 0.0
        var held: [Int] = []
        /// the segment of its path it was last found on, where the search for it starts next time
        var seg = 1
    }
    static let GAP = 1.0, KEEP_RIGHT = 2.5

    let W: Int, H: Int
    var loops: [Loop] = []
    var agents: [Agent] = []
    private var holder: [Int] = [], reserved: [Int] = []
    private var lastT = -1.0
    /// those out on each loop, in order along it, and where each is in its loop's list
    private var onLoop: [[Int]] = [], slot: [Int] = []

    init(W: Int, H: Int) { self.W = W; self.H = H }

    func addLoop(_ pl: PathLine, bounce: Bool, hl: Double, hw: Double) -> Int {
        loops.append(Loop(pts: pl.pts, cum: pl.cum, L: pl.L, bounce: bounce, hl: hl, hw: hw)); return loops.count - 1
    }

    /// where someone at p on a loop is, and which way they face
    func pose(_ li: Int, _ p0: Double) -> (x: Double, y: Double, ux: Double, uy: Double) {
        // the segment it's on: the first point at or past it along the loop, found by halving (the distances
        // along a loop only ever grow) rather than by walking from the start, which is where nearly all of the
        // time went for those looking ahead along long footpaths every frame
        let l = loops[li], s = along(l, p0).s
        var lo = 1, hi = l.cum.count - 1
        while lo < hi { let m = (lo + hi) / 2; if l.cum[m] < s { lo = m + 1 } else { hi = m } }
        var k = lo
        return pose(li, p0, &k)
    }
    /// how far along a loop's path p0 is, and whether it's on the way back (a loop that bounces runs out and back)
    @inline(__always) private func along(_ l: Loop, _ p0: Double) -> (s: Double, back: Bool) {
        let s = Num.modP(p0, l.Lc)
        return l.bounce && s > l.L ? (2 * l.L - s, true) : (s, false)
    }
    /// where agent i is, and which way it faces
    func pose(of i: Int) -> (x: Double, y: Double, ux: Double, uy: Double) { pose(agents[i].loop, agents[i].p, &agents[i].seg) }
    /// the same, starting the search for its segment from k (and leaving k there, for the next one nearby)
    private func pose(_ li: Int, _ p0: Double, _ k: inout Int) -> (x: Double, y: Double, ux: Double, uy: Double) {
        let l = loops[li], (s, back) = along(l, p0)
        while k < l.cum.count - 1 && l.cum[k] < s { k += 1 }
        while k > 1 && l.cum[k - 1] > s { k -= 1 }
        let a = l.pts[k - 1], b = l.pts[k], sl0 = l.cum[k] - l.cum[k - 1], sl = sl0 == 0 ? 1 : sl0, f = (s - l.cum[k - 1]) / sl
        var x = a.x + (b.x - a.x) * f, y = a.y + (b.y - a.y) * f, ux = (b.x - a.x) / sl, uy = (b.y - a.y) / sl
        if back { ux = -ux; uy = -uy }
        if l.bounce {
            // the right-hand side, turning across at the ends
            let off = Traffic.KEEP_RIGHT * min(1, s / 2.5, (l.L - s) / 2.5)
            x += -uy * off; y += ux * off
        }
        return (x, y, ux, uy)
    }

    // MARK: - zones

    private struct Sample { var li: Int; var p, x, y, ux, uy: Double }
    /// every pixel's step along every loop where it can be seen, and which of them touch (worked out once)
    private var samples: [Sample] = [], touching: [Int: [(Int, Int)]]? = nil

    private func findTouching() {
        typealias S = Sample
        // only where it can be seen: off screen, nobody minds
        let m = 8.0
        func seen(_ x: Double, _ y: Double) -> Bool { x > -m && y > -m && x < Double(W) + m && y < Double(H) + m }
        samples = []
        for li in loops.indices {
            let n = max(1, Int(loops[li].Lc.rounded(.up)))
            var k = 1
            for i in 0..<n { let p = Double(i), q = pose(li, p, &k); if seen(q.x, q.y) { samples.append(S(li: li, p: p, x: q.x, y: q.y, ux: q.ux, uy: q.uy)) } }
        }
        // two boxes overlap unless some axis of either separates them
        func touch(_ a: S, _ b: S) -> Bool {
            let la = loops[a.li], lb = loops[b.li], g = Traffic.GAP / 2
            let A = (la.hl + g, la.hw + g), B = (lb.hl + g, lb.hw + g), dx = b.x - a.x, dy = b.y - a.y
            for (ax, ay) in [(a.ux, a.uy), (-a.uy, a.ux), (b.ux, b.uy), (-b.uy, b.ux)] {
                let ra = A.0 * abs(a.ux * ax + a.uy * ay) + A.1 * abs(-a.uy * ax + a.ux * ay)
                let rb = B.0 * abs(b.ux * ax + b.uy * ay) + B.1 * abs(-b.uy * ax + b.ux * ay)
                if abs(dx * ax + dy * ay) > ra + rb { return false }
            }
            return true
        }
        let cell = 12.0
        var grid: [Int: [Int]] = [:]
        func key(_ cx: Int, _ cy: Int) -> Int { (cx + 4096) * 8192 + (cy + 4096) }
        for (i, s) in samples.enumerated() { grid[key(Int((s.x / cell).rounded(.down)), Int((s.y / cell).rounded(.down))), default: []].append(i) }
        // the samples of each pair of loops that touch
        var pairs: [Int: [(Int, Int)]] = [:]
        for (i, a) in samples.enumerated() {
            let cx = Int((a.x / cell).rounded(.down)), cy = Int((a.y / cell).rounded(.down))
            for gx in (cx - 1)...(cx + 1) { for gy in (cy - 1)...(cy + 1) {
                guard let list = grid[key(gx, gy)] else { continue }
                for j in list where j > i {
                    let b = samples[j]
                    if a.li == b.li {
                        // the same stretch of the same loop isn't a meeting
                        let l = loops[a.li], d = Num.modP(b.p - a.p, l.Lc)
                        if min(d, l.Lc - d) <= 2 * l.hl + Traffic.GAP + 1 { continue }
                    }
                    if touch(a, b) { pairs[min(a.li, b.li) * loops.count + max(a.li, b.li), default: []].append((i, j)) }
                }
            } }
        }
        touching = pairs
    }

    /// Find every stretch of a loop where someone could touch someone on another loop (or on the same loop
    /// further along it), among the loops in use. Each place two loops meet is a zone; the zones a loop passes
    /// through close together make one stretch of it, entered only with all of them.
    func buildZones() {
        if touching == nil { findTouching() }
        let pairs = touching!.filter { loops[$0.key / loops.count].used && loops[$0.key % loops.count].used }
        // each pair of loops: the places they meet (touching samples, joined along each loop) are zones
        var stretches: [[(a: Double, b: Double, id: Int)]] = Array(repeating: [], count: loops.count)
        var nz = 0
        for key in pairs.keys.sorted() {
            var parent: [Int: Int] = [:]
            func find(_ i: Int) -> Int { var i = i; while let p = parent[i], p != i { i = p }; return i }
            func join(_ a: Int, _ b: Int) { let ra = find(a), rb = find(b); if ra != rb { parent[max(ra, rb)] = min(ra, rb) } }
            for (i, j) in pairs[key]! { if parent[i] == nil { parent[i] = i }; if parent[j] == nil { parent[j] = j }; join(i, j) }
            // samples near each other along a loop belong to the same meeting
            var byLoop: [Int: [Int]] = [:]
            for i in parent.keys { byLoop[samples[i].li, default: []].append(i) }
            for (li, list) in byLoop {
                let l = loops[li], sorted = list.sorted(), room = 2 * l.hl + 2 * Traffic.GAP + 2
                for k in 0..<sorted.count {
                    let a = sorted[k], b = sorted[(k + 1) % sorted.count]
                    if a != b && Num.modP(samples[b].p - samples[a].p, l.Lc) <= room { join(a, b) }
                }
            }
            var ids: [Int: Int] = [:]
            for i in parent.keys.sorted() { let r = find(i); if ids[r] == nil { ids[r] = nz; nz += 1 } }
            // each zone's samples on each loop, as stretches (a run may wrap round the end of the loop)
            var members: [Int: [Int: [Int]]] = [:]
            for i in parent.keys { members[ids[find(i)]!, default: [:]][samples[i].li, default: []].append(i) }
            for (id, perLoop) in members {
                for (li, list) in perLoop {
                    // a zone can meet a loop in more than one place (a path's way out and way back at a corner)
                    let l = loops[li], ps = list.map { samples[$0].p }.sorted(), room = 2 * l.hl + 2 * Traffic.GAP + 2
                    var a = ps[0]
                    for k in 0..<ps.count where k == ps.count - 1 || ps[k + 1] - ps[k] > room {
                        stretches[li].append((a - 0.5, ps[k] + 0.5, id))
                        if k + 1 < ps.count { a = ps[k + 1] }
                    }
                }
            }
        }
        // where a loop passes through zones close together it takes them all at once
        for li in loops.indices {
            let l = loops[li], room = 2 * l.hl + 2 * Traffic.GAP + 2
            var st = stretches[li].sorted { $0.a < $1.a }
            var out: [(a: Double, b: Double, ids: [Int])] = []
            for z in st {
                if let last = out.last, z.a <= last.b + room { out[out.count - 1].b = max(last.b, z.b); out[out.count - 1].ids.append(z.id) }
                else { out.append((z.a, z.b, [z.id])) }
            }
            // and round the end of the loop
            if out.count > 1, out[0].a + l.Lc <= out[out.count - 1].b + room {
                let last = out.removeLast()
                out[0] = (last.a - l.Lc, max(out[0].b, last.b - l.Lc), out[0].ids + last.ids)
            }
            loops[li].parts = st.map { (Num.modP($0.a, l.Lc), Num.modP($0.a, l.Lc) + ($0.b - $0.a), $0.id) }
            st = []
            loops[li].zones = out.map { (Num.modP($0.a, l.Lc), Num.modP($0.a, l.Lc) + ($0.b - $0.a), Array(Set($0.ids))) }
        }
        holder = [Int](repeating: -1, count: nz)
        reserved = holder
    }

    // MARK: - moving

    /// how far ahead along its loop q is from p
    @inline(__always) private func ahead(_ li: Int, _ p: Double, _ q: Double) -> Double { Num.modP(q - p, loops[li].Lc) }

    /// put everyone out in order along their loops (nobody overtakes on a loop, so the order holds while they move)
    private func sortLoops() {
        onLoop = Array(repeating: [], count: loops.count)
        if slot.count != agents.count { slot = [Int](repeating: -1, count: agents.count) }
        for i in agents.indices where agents[i].active { onLoop[agents[i].loop].append(i) }
        for li in onLoop.indices {
            onLoop[li].sort { agents[$0].p != agents[$1].p ? agents[$0].p < agents[$1].p : $0 < $1 }
            for (k, i) in onLoop[li].enumerated() { slot[i] = k }
        }
    }
    /// the nearest active agent ahead of agent i on its loop, and how far
    private func leader(_ i: Int) -> (Int, Double)? {
        let list = onLoop[agents[i].loop]
        if list.count < 2 { return nil }
        let j = list[(slot[i] + 1) % list.count], d = ahead(agents[i].loop, agents[i].p, agents[j].p)
        // level with each other: the lower index is behind
        return (j, d == 0 && j < i ? loops[agents[i].loop].Lc : d)
    }
    /// does the stretch [lo, hi] of a loop (lo <= hi, measured from p0) meet a zone's stretch?
    /// does [lo, hi] meet [za, zb] on loop li? Touching counts, unless strict (then they must overlap)
    private func meets(_ li: Int, _ za: Double, _ zb: Double, _ lo: Double, _ hi: Double, strict: Bool = false) -> Bool {
        let Lc = loops[li].Lc, e = strict ? -0.01 : 0.01
        for k in -1...1 { let a = za + Double(k) * Lc, b = zb + Double(k) * Lc; if a <= hi + e && lo <= b + e { return true } }
        return false
    }
    private func meets(_ li: Int, _ z: (a: Double, b: Double, ids: [Int]), _ lo: Double, _ hi: Double) -> Bool { meets(li, z.a, z.b, lo, hi) }
    private func body(_ i: Int) -> (Double, Double) { let a = agents[i], r = loops[a.loop].hl + Traffic.GAP; return (a.p - r, a.p + r) }

    /// Can agent i appear where it is now (clear of every zone, and of everyone on its loop)? Then it does.
    private func appear(_ i: Int) -> Bool {
        let a = agents[i], l = loops[a.loop], (lo, hi) = body(i)
        for z in l.zones where meets(a.loop, z, lo, hi) { return false }
        // only the neighbours either side along the loop can be too close
        var list = onLoop[a.loop], k = 0
        while k < list.count && agents[list[k]].p < a.p { k += 1 }
        for j in list.isEmpty ? [] : [list[k % list.count], list[(k + list.count - 1) % list.count]] {
            let d = ahead(a.loop, a.p, agents[j].p), gap = min(d, l.Lc - d)
            if gap < 2 * l.hl + Traffic.GAP { return false }
        }
        list.insert(i, at: k)
        onLoop[a.loop] = list
        for (m, j) in list.enumerated() { slot[j] = m }
        agents[i].held = []; agents[i].active = true; agents[i].waitSince = -1; agents[i].movedAt = lastT
        return true
    }
    private func vanish(_ i: Int) {
        for id in agents[i].held where holder[id] == i { holder[id] = -1 }
        agents[i].held = []; agents[i].active = false; agents[i].waitSince = -1
        let li = agents[i].loop
        onLoop[li].removeAll { $0 == i }
        for (m, j) in onLoop[li].enumerated() { slot[j] = m }
    }

    /// Move everyone on to animation time t. want(i) says whether agent i should be out now; offscreen(i)
    /// whether it's where nobody sees it come or go (cars only come and go off screen).
    func step(_ t: Double, want: (Int) -> Bool) {
        let dt = lastT < 0 ? 0 : max(0, min(0.25, t - lastT))
        let first = lastT < 0
        lastT = t
        sortLoops()
        // come and go: cars beyond the edges; strollers there too, or at either end of their footpath (where it
        // meets a road, a car park, a building), never halfway along it
        for i in agents.indices {
            let w = want(i) && !agents[i].gone
            if w && !agents[i].active && !first && !agents[i].car && !offscreen(i) && !atEnd(i) {
                // (not out yet, so nobody sees them waiting at the end of the path to set off)
                agents[i].p = i % 2 == 0 ? 0 : loops[agents[i].loop].L
            }
            let off = first || offscreen(i) || (!agents[i].car && atEnd(i))
            if agents[i].active && !w && off { vanish(i) }
            else if !agents[i].active && w && off { _ = appear(i) }
        }
        // those waiting longest go first, and whoever is first in line at a zone has it next
        for k in reserved.indices { reserved[k] = -1 }
        let order = agents.indices.filter { agents[$0].active }.sorted {
            let a = agents[$0].waitSince, b = agents[$1].waitSince
            if (a < 0) != (b < 0) { return a >= 0 }
            return a != b ? a < b : $0 < $1
        }
        for i in order {
            let a = agents[i], l = loops[a.loop], step = a.v * dt
            var go = step
            let lead = leader(i)
            if let (j, d) = lead { go = min(go, d - l.hl - loops[agents[j].loop].hl - Traffic.GAP) }
            // zones ahead: in only if it's free and there's room beyond it
            let front = l.hl + Traffic.GAP
            let (lo0, hi0) = body(i)
            for z in l.zones where !z.ids.allSatisfy({ agents[i].held.contains($0) }) {
                var da = ahead(a.loop, a.p + front, z.a)
                // its start is behind the front: either it's behind altogether, or the front is at it (perhaps a
                // hair past, having stopped there) and it must be taken before going on
                if da > l.Lc - 2 * front - 0.01 { if meets(a.loop, z, lo0, hi0) { da = 0 } else { continue } }
                if da > max(go, 0) + 0.001 { continue }
                let roomy: Bool = {
                    guard let (j, d) = lead else { return true }
                    let rear = d - loops[agents[j].loop].hl, end = ahead(a.loop, a.p, z.b)
                    return rear - end >= 2 * l.hl + 2 * Traffic.GAP + 1
                }()
                if roomy && z.ids.allSatisfy({ (holder[$0] == -1 || holder[$0] == i) && (reserved[$0] == -1 || reserved[$0] == i) }) {
                    for id in z.ids where holder[id] != i { holder[id] = i; agents[i].held.append(id) }
                } else {
                    go = min(go, da)
                    if roomy && da < 0.5 { for id in z.ids where reserved[id] == -1 { reserved[id] = i } }
                }
            }
            go = max(0, go)
            agents[i].p = Num.modP(a.p + go, l.Lc)
            if go > 0 || dt == 0 { agents[i].movedAt = t }
            if go < step - 1e-6 { if agents[i].waitSince < 0 { agents[i].waitSince = t } } else { agents[i].waitSince = -1 }
            // let go of each zone once its part of the stretch is behind (just touching the next stretch while
            // waiting to go in doesn't count as being in it)
            let (lo, hi) = body(i)
            let inside = l.zones.first { meets(a.loop, $0.a, $0.b, lo, hi, strict: true) }
            agents[i].held = agents[i].held.filter { id in
                for part in l.parts where part.id == id {
                    if meets(a.loop, part.a, part.b, lo, hi, strict: true) { return true }
                    // not yet left behind: its end is still ahead of the rear, within the stretch it's in
                    if let z = inside, ahead(a.loop, lo, part.b) <= ahead(a.loop, lo, z.b) + 0.01 { return true }
                }
                if holder[id] == i { holder[id] = -1 }
                return false
            }
        }
        // those not out keep going round, so they turn up somewhere new
        for i in agents.indices where !agents[i].active { agents[i].p = Num.modP(agents[i].p + agents[i].v * dt, loops[agents[i].loop].Lc) }
    }

    // MARK: - for the happenings (SceneEvents): a car pulling over to park at the kerb, and back out into the traffic

    /// Take agent i off the road (it goes on round its loop unseen, and comes back when it's wanted again).
    func takeOff(_ i: Int) { if agents[i].active { vanish(i) } }
    /// Put agent i back on its loop at p; whoever puts it there has seen that there's room (see `clear`).
    func putOn(_ i: Int, at p: Double) {
        agents[i].p = Num.modP(p, loops[agents[i].loop].Lc)
        agents[i].held = []; agents[i].active = true; agents[i].waitSince = -1; agents[i].movedAt = lastT
    }
    /// Is there nobody on loop li from `behind` before p to `ahead` after it (but agent `except`)?
    func clear(_ li: Int, _ p: Double, behind: Double, ahead: Double, except: Int = -1) -> Bool {
        let Lc = loops[li].Lc
        for (i, a) in agents.enumerated() where a.active && a.loop == li && i != except {
            let d = Num.modP(a.p - p, Lc)
            if d <= ahead || Lc - d <= behind { return false }
        }
        return true
    }
    /// points along loop li from a to b, every `step`
    func points(_ li: Int, from a: Double, to b: Double, step: Double) -> [P2] {
        var out: [P2] = [], k = 1, p = a
        while p <= b { let q = pose(li, p, &k); out.append(P2(q.x, q.y)); p += step }
        return out
    }
    /// Is the stretch [a, b] of loop li clear of every zone?
    func zoneFree(_ li: Int, _ a: Double, _ b: Double) -> Bool { !loops[li].zones.contains { meets(li, $0.a, $0.b, a, b) } }

    /// Is agent i at one end of a footpath it walks out and back along?
    private func atEnd(_ i: Int) -> Bool {
        let l = loops[agents[i].loop]
        guard l.bounce else { return false }
        let s = Num.modP(agents[i].p, l.Lc)
        return min(s, abs(s - l.L), l.Lc - s) < 1.2
    }
    private func offscreen(_ i: Int) -> Bool {
        let q = pose(of: i), r = loops[agents[i].loop].hl + 2
        return q.x < -r || q.y < -r || q.x > Double(W) + r || q.y > Double(H) + r
    }
}

extension Scene {
    /// Put the cars and strollers on their loops and find where the loops meet.
    func buildTraffic() {
        if cars.isEmpty && strollers.isEmpty { return }
        let tr = Traffic(W: W, H: H)
        var laneLoop: [Int: Int] = [:], wayLoop: [Int: Int] = [:]
        // a car is 7 long and 2.4 wide; a stroller a 3-pixel cross
        for c in cars where laneLoop[c.lane] == nil { laneLoop[c.lane] = tr.addLoop(lanes[c.lane], bounce: false, hl: 3.5, hw: 1.3) }
        for s in strollers where wayLoop[s.way] == nil { wayLoop[s.way] = tr.addLoop(smoothed(walkways[s.way]), bounce: true, hl: 1.5, hw: 1.5) }
        for c in cars { tr.agents.append(Traffic.Agent(loop: laneLoop[c.lane]!, p: c.s0, v: c.v, car: true)) }
        for s in strollers { tr.agents.append(Traffic.Agent(loop: wayLoop[s.way]!, p: s.s0, v: s.v, car: false)) }
        // where a stretch is needed by more people than it can take in turn (a footpath merging with another for a
        // while, or mapped twice), they'd queue for minutes: leave strollers off it, one by one, until it can
        tr.buildZones()
        var count = [Int](repeating: 0, count: tr.loops.count)
        for a in tr.agents { count[a.loop] += 1 }
        for _ in 0..<tr.agents.count {
            // how much of the time each zone is needed: each user is in its part for its share of the loop
            var demand: [Int: Double] = [:], users: [Int: [Int: Double]] = [:]
            for (li, l) in tr.loops.enumerated() where l.used {
                for part in l.parts { let d = Double(count[li]) * (part.b - part.a) / l.Lc; demand[part.id, default: 0] += d; users[part.id, default: [:]][li, default: 0] += d }
            }
            guard let (id, most) = demand.max(by: { $0.value < $1.value }), most > 0.45,
                  let li = users[id]?.filter({ tr.loops[$0.key].bounce }).max(by: { $0.value < $1.value })?.key,
                  let i = tr.agents.lastIndex(where: { $0.loop == li && !$0.gone }) else { break }
            tr.agents[i].gone = true
            count[li] -= 1
            // a footpath nobody walks any more meets nobody: the zones are worked out again without it
            if count[li] == 0 { tr.loops[li].used = false; tr.buildZones() }
        }
        traffic = tr
    }

    /// A footpath eased round its kinks (a running average a few pixels either way), so the two sides walked
    /// out and back stay apart instead of crossing at every corner.
    func smoothed(_ pl: PathLine, reach: Int = 6) -> PathLine {
        guard pl.L > 2 else { return pl }
        var pts: [P2] = [], k = 1
        var s = 0.0
        while s <= pl.L {
            while k < pl.cum.count - 1 && pl.cum[k] < s { k += 1 }
            let a = pl.pts[k - 1], b = pl.pts[k], sl = max(1e-9, pl.cum[k] - pl.cum[k - 1]), f = (s - pl.cum[k - 1]) / sl
            pts.append(a + (b - a) * f)
            s += 1
        }
        let n = pts.count
        var out: [P2] = []
        for i in 0..<n {
            let r = min(reach, i, n - 1 - i)
            var sum = P2(0, 0)
            for j in (i - r)...(i + r) { sum += pts[j] }
            out.append(sum / Double(2 * r + 1))
        }
        let cum = cumulative(out)
        return PathLine(pts: out, cum: cum, L: cum[cum.count - 1], kind: pl.kind)
    }
}

/// For tests: who drew each pixel of a frame, and every time two solid things (or one and a structure, land
/// it shouldn't be on, or something on the sand) were drawn over each other.
final class Overlaps {
    private var owner: [Int32], stamp: [UInt32]
    private var frame: UInt32 = 0
    private(set) var names: [String] = []
    private(set) var hits: [String: Int] = [:], examples: [String: String] = [:]
    private var t = 0.0
    let W: Int
    init(W: Int, H: Int) { self.W = W; owner = .init(repeating: -1, count: W * H); stamp = .init(repeating: 0, count: W * H) }
    func begin(_ t: Double) { frame &+= 1; names.removeAll(keepingCapacity: true); self.t = t }
    func new(_ name: String) -> Int { names.append(name); return names.count - 1 }
    /// thing `who` drew pixel i
    func touch(_ i: Int, _ who: Int) {
        if stamp[i] == frame && owner[i] != Int32(who) { note(names[Int(owner[i])], names[who], i) }
        stamp[i] = frame; owner[i] = Int32(who)
    }
    func note(_ a: String, _ b: String, _ i: Int) {
        let k = [a, b].map { String($0.split(separator: "#").first ?? "") }.sorted().joined(separator: " × ")
        hits[k, default: 0] += 1
        if examples[k] == nil { examples[k] = "\(a) and \(b) at (\(i % W), \(i / W)), t=\(String(format: "%.1f", t))" }
    }
}
