// The scene builder: a place, generated from a seed, ready for the live wallpaper to animate.
//
// Everything about a place follows from its seed: the shoreline, rocks and land, the colours of the water
// and the ground, real beaches' roads and buildings, structures, props, trees, and everything that moves.
// Each stage draws its random numbers in a fixed order, so the same seed always gives the same place.
// The water depth and the land bands are stored as Float, which also fixes where their edges fall.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

/// Something that casts a shadow: a pixel standing from height k0 to k1 (see Scene.cast).
struct Caster { var x: Float, y: Float, k0: Float, k1: Float, s: UInt8 }

struct SceneOptions {
    var biome: String = "auto"
    var tod: String = "midday"
    var weather: String = "clear"
    var whales = true
    var live = false
}

/// A rock, headland, stack, berg or floe outline (see inRock).
struct RockShape {
    var cx, cy, rx, ry, n, f: Double
    var kind: String
    var style: String? = nil
    var float = false
}

final class Scene {
    // MARK: inputs and the random stream
    let seed: Double, W: Int, H: Int, N: Int
    let opts: SceneOptions
    let bk: String, B: JValue, TOD: JValue, wxKey: String, WX: JValue
    let night: Bool, lightsOn: Bool
    private var rng: Mulberry32
    let wf, FS, FQ, sd: Double

    @inline(__always) func R() -> Double { rng.next() }
    @inline(__always) func range(_ a: Double, _ b: Double) -> Double { a + R() * (b - a) }
    func pick<T>(_ arr: [T]) -> T { arr[Int((R() * Double(arr.count)).rounded(.down))] }
    func cnt(_ v: Double) -> Int {
        if v == 0 || v.isNaN { return 0 }
        let x = v * wf * max(1, Double(H) / 300)
        return x < 1 ? (R() < x ? 1 : 0) : Int(Num.round(x * (0.6 + R() * 0.8)))
    }
    func between(_ a: JValue) -> Int {
        guard a.truthy, let a0 = a[0].num, let a1 = a[1].num else { return 0 }
        return Int(Num.round(a0 + R() * (a1 - a0) * max(0.6, min(1.6, wf))))
    }

    // MARK: colours
    var colSand = RGB(), colSandDark = RGB(), colSandLight = RGB(), colWet = RGB()
    var colFoam = Colour.WHITE, colCaustic = RGB()
    let WC: [RGB]
    let SV: RGB

    // MARK: real places
    var site: SiteGrid?
    var siteCls: [UInt8] = []
    var mpp = 1.0, oyM = 0.0, oxM = 0.0

    // MARK: terrain
    var shore: [Float]
    var shapes: [RockShape] = []
    var rockC: [RGB]? = nil
    struct River { var rx0, rph, mouthY, mouthX: Double; var c: [RGB] }
    var river: River?
    var sandEnd: [Float], vegEnd: [Float]
    var pathH = 0.0, pathY = 0.0, backMin = 0.0
    /// T: 0 water, 1 sand, 2 rock, 3 veg, 4 back, 5 path, 6 road, 7 building, 8 pool
    var T: [UInt8], shapeOf: [Int16], isRiv: [UInt8], sub: [UInt8], isReef: [UInt8]
    var dist: [Float] = [], rd: [Float] = []
    var nearRock: [UInt8] = [], nearBerg: [UInt8] = [], extraFoam: [UInt8] = []
    var isWater: [UInt8] = [], isRock: [UInt8] = []

    // MARK: colours
    var base: [UInt32] = []
    var waterIdx: [Int32] = [], waterDn: [Float] = []
    var deepCap = 16.0
    var vegC: [RGB] = [], backC: [RGB] = []

    // MARK: layers and things
    var over: [UInt32] = [], canopy: [UInt32] = []   // structures over water/land; tree crowns above moving things
    /// how deep in shadow each pixel is (0–255), on land and water, for this time of day's sun: the shader
    /// lights it with the sky rather than the sun. The live wallpaper redraws it from `casters` as the sun moves.
    var wshade: [UInt8] = [], occ: [UInt8] = []
    /// everything that casts a shadow, and how high whatever stands on each pixel reaches (in units of SV)
    var casters: [Caster] = [], topH: [Float] = [], floatH: [Float] = []
    /// how high the palm crowns stand: apart from floatH, since a crown sways and its shadow is drawn each frame
    var crownH: [Float] = []
    var amt = 0.0
    /// the sun's shadow vector this frame (set as a frame starts)
    var liveSV = RGB(0, 0, 0)
    var boats: [Boat] = []
    var villaLights: [SceneLight] = []
    var lanes: [PathLine] = [], walkways: [PathLine] = []
    var parkSpots: [(Double, Double, RGB, Double)] = []
    var towelsLive: [Towel] = []
    var monks: [P2] = [], baskers: [Basker] = []
    var oceanPool: Rect? = nil
    /// the lifeguard tower's top-left corner (6×6), if there is one
    var lifeguard: P2? = nil
    var lighthouse: P2? = nil
    var flags: [P2] = [], firepits: [P2] = [], torches: [P2] = []
    var seats: [Seat] = []
    var camps: [Camp] = [], trucks: [Truck] = [], chickens: [Chicken] = [], chutes: [Chute] = []
    var palms: [Palm] = []
    var whales: [Whale] = [], dolphinPod: Pod? = nil, critters: [Critter] = [], pinnipeds: [Pinniped] = []
    var penguins: [Penguin] = [], tortoises: [Tortoise] = [], crabs: [Crab] = []
    /// the small life of the place (SceneFauna), and what goes round in the air over one spot
    var beasts: [Beast] = [], bats: [Glider] = [], gliders: [Glider] = []
    var swimmers: [Swimmer] = [], snorkelers: [Snorkeler] = [], surfers: [Surfer] = [], walkers: [Walker] = []
    /// whether each beach walker is out, which only changes while they're out of sight (see latchWalkers)
    var walkerOn: [Bool] = []
    /// the same for the surfers riding the waves (see latchRiders)
    var riderOn: [Bool] = []
    var cars: [Car] = [], strollers: [Stroller] = [], kites: [Kite] = [], volley: Volley? = nil, birds: [Bird] = []
    let birdLooks = BirdLooks(), surferLooks = SurferLooks(), swimLooks = SwimLooks(), walkLooks = WalkLooks()
    /// all the water a surfer waiting for a wave on a shortboard or a longboard can take (see Lineup)
    lazy var lineupShort: [[(Int, Int)]] = Lineup.footprint(self.surferLooks, long: false)
    lazy var lineupLong: [[(Int, Int)]] = Lineup.footprint(self.surferLooks, long: true)
    var poolSwimmers: [PoolSwimmer] = [], diver: P2? = nil, rockTorches: [P2] = []
    /// where the cliff diver lights the torches at sunset and dives once (the torch dive, see SceneSignature),
    /// rather than diving all day long: how many of the rock's torches are lit just now
    var torchLit = Int.max
    /// which way the diver dives from the edge of their rock (to the water)
    var diverDir = P2(0, -1)
    var torchCeremony: Bool { B["happenings"]["torchdive"].truthy }
    /// street lamps along the roads and the promenade, lit after dark
    var streetLamps: [P2] = []
    // the caustic grid, the swell's shoreline (see swellShore), the cloud and fog fields
    var cg = 9.0, cgw = 0, cgh = 0, cox: [Float] = [], coy: [Float] = [], cph: [Float] = [], swellShore: [Float] = []
    var cloudTex: NoiseTex? = nil, fogTex: NoiseTex? = nil
    /// where each car was drawn this frame, for its lights
    var carState: [(on: Bool, x: Double, y: Double, ux: Double, uy: Double)] = []
    /// the courses of everything that crosses the scene (SceneSpace), where a surfer can ride a wave clear of
    /// everything, and the cars and strollers taking turns (SceneTraffic)
    var courses: [Course] = [], rideOK: [Bool] = []
    var traffic: Traffic? = nil
    /// things that happen now and then (SceneEvents), for the live wallpaper; made on the first frame drawn
    var happenings: Happenings? = nil
    /// for tests: set it, and each frame notes any two solid things drawn over each other
    var overlaps: Overlaps? = nil

    @inline(__always) func shoreAt(_ x: Double) -> Double { Double(shore[Int(Colour.clamp(Num.round(x), 0, Double(W - 1)))]) }

    init(seed: Double, W: Int, H: Int, opts: SceneOptions) {
        self.seed = seed; self.W = W; self.H = H; N = W * H; self.opts = opts
        bk = EngineData.resolve(opts.biome, seed)
        B = EngineData.biomes[bk]
        let tod = EngineData.tods[opts.tod.isEmpty ? "midday" : opts.tod]
        TOD = tod
        let wk = opts.weather.isEmpty ? "clear" : (opts.weather == "auto" ? EngineData.weatherFor(seed, B) : opts.weather)
        wxKey = wk
        WX = EngineData.weather[wk].exists ? EngineData.weather[wk] : EngineData.weather["clear"]
        night = TOD["lights"].num == 2; lightsOn = (TOD["lights"].num ?? 0) > 0
        let bi = Double((EngineData.biomeKeys.firstIndex(of: bk) ?? -1) + 1)
        rng = Mulberry32(UInt32(bitPattern: Num.i32(seed * 2654435761) ^ Num.i32(bi * 40503)))
        wf = Double(W) / 320
        sd = Num.mod(seed, 99991)
        FS = max(1, Double(H) / 300); FQ = FS.squareRoot()
        let cs = B["sand"].colours
        colSand = cs[0]; colSandDark = cs[1]; colSandLight = cs[2]; colWet = cs[3]
        WC = B["water"].colours
        colCaustic = Colour.mix(WC[0], Colour.WHITE, 0.6)
        let sv = tod["sv"].nums
        SV = RGB(sv[0], sv[1], 0)
        shore = [Float](repeating: 0, count: W)
        sandEnd = [Float](repeating: 0, count: W); vegEnd = sandEnd
        T = [UInt8](repeating: 0, count: W * H); shapeOf = [Int16](repeating: -1, count: W * H)
        isRiv = T; sub = T; isReef = T
    }

    /// Build the whole scene (it takes about a tenth of a second; the live wallpaper does it on a background queue).
    func build() {
        buildSite()
        buildShoreline()
        buildRocks()
        buildRiver()
        buildTerrain()
        buildDistances()
        buildWaterColours()
        buildLandColours()
        over = [UInt32](repeating: 0, count: N); canopy = over
        wshade = [UInt8](repeating: 0, count: N); occ = wshade; topH = [Float](repeating: 0, count: N); floatH = topH; crownH = topH
        amt = (TOD["amt"].num ?? 0) * (WX["amt"].num ?? 1)
        buildSitePlaces()
        let ground = base
        buildStructures()
        buildProps()
        buildVillages()
        buildTrees()
        buildMoving()
        carState = Array(repeating: (false, 0, 0, 0, 0), count: cars.count)
        buildTraffic()
        if opts.live { buildLiveExtras() }
        buildStreetLamps()
        // things set down on the ground (loungers, huts, umbrellas) stand a little above it, out of the low shadows
        for i in 0..<N where base[i] != ground[i] && topH[i] == 0 && floatH[i] == 0 && crownH[i] == 0 { topH[i] = 0.6 }
        shadowMask(SV, into: &wshade)
    }

    // MARK: - real place: sample the site grid onto the canvas

    /// the most of the sand the places of the things people bring may take (see buildProps)
    static let SAND_SHARE = 0.22
    static let SC = (sea: UInt8(126), reef: UInt8(102), fresh: UInt8(119), sand: UInt8(115), rock: UInt8(114),
                     veg: UInt8(118), lawn: UInt8(103), land: UInt8(100), park: UInt8(80), paved: UInt8(112))
    @inline(__always) func isSea(_ ch: UInt8) -> Bool { ch == Scene.SC.sea || ch == Scene.SC.reef }

    private func buildSite() {
        guard let id = B["site"].str, let S = SiteGrid.load(id) else { return }
        site = S
        let SC = Scene.SC
        // zoom in on the middle of the site, and put the back of the sand two-thirds of the way down
        // (how much of it: enough that the people and the things they bring, drawn bigger than life so they can be
        // made out, are about twice their real size beside the true-to-scale roads and buildings, and the cars and
        // tents about true)
        let zoom = EngineData.zoomOverride ?? B["zoom"].or(0.5), vw = S.w * zoom, ox = (S.w - vw) / 2
        mpp = vw / Double(W); oxM = ox
        let target = B["beachShare"].or(0.67), vh = Double(H) * mpp, cs = S.cell
        let c0 = Int((ox / cs).rounded(.down)), c1 = Int(((ox + vw) / cs).rounded(.up))
        func share(_ oy: Double) -> Double {
            var b = 0.0, n = 0.0, ym = oy
            while ym < oy + vh {
                let r = Int((ym / cs).rounded(.down))
                for c in c0..<c1 {
                    n += 1
                    if r < 0 { b += 1; continue }
                    let ch = S.g[min(r, S.rows - 1) * S.cols + min(c, S.cols - 1)]
                    if ch == SC.sea || ch == SC.reef || ch == SC.sand { b += 1 }
                }
                ym += cs
            }
            return b / n
        }
        var lo = 0.0, hi = S.h - vh
        for _ in 0..<24 { let mid = (lo + hi) / 2; if share(mid) > target { lo = mid } else { hi = mid } }
        oyM = (lo + hi) / 2
        var backs: [Double] = []
        for c in c0..<c1 {
            var r = 0
            while r < S.rows && (S.g[r * S.cols + c] == SC.sea || S.g[r * S.cols + c] == SC.reef) { r += 1 }
            var r2 = r
            while r2 < S.rows && S.g[r2 * S.cols + c] == SC.sand { r2 += 1 }
            if r2 > r && r < S.rows { backs.append(Double(r2) * cs) }
        }
        if !backs.isEmpty { backs.sort(); oyM = max(oyM, backs[Int((Double(backs.count) * 0.5).rounded(.down))] - 0.88 * vh) }
        siteCls = [UInt8](repeating: 0, count: N)
        let jit = S.cell * 1.3
        for y in 0..<H { for x in 0..<W {
            let xd = Double(x), yd = Double(y)
            let xm = xd * mpp + oxM + (Noise.vnoise(xd * 0.22, yd * 0.22, sd + 140) - 0.5) * jit
            let ym = yd * mpp + oyM + (Noise.vnoise(xd * 0.22, yd * 0.22, sd + 141) - 0.5) * jit
            let r = Int((ym / S.cell).rounded(.down)), c = Int(Colour.clamp((xm / S.cell).rounded(.down), 0, Double(S.cols - 1)))
            siteCls[y * W + x] = r < 0 ? SC.sea : S.g[min(r, S.rows - 1) * S.cols + c]
        } }
    }

    // MARK: - shoreline

    private func buildShoreline() {
        let sy = B["shoreY"].nums
        let sBase = range(sy[0], sy[1])
        let bayDir: Double = R() < 0.5 ? 1 : -1, tilt = (R() - 0.5) * 0.1
        let Wd = Double(W), Hd = Double(H)
        if site != nil {
            // the shore is the first solid land coming down each column (skipping specks of rock)
            for x in 0..<W {
                var y = 0
                while y < H {
                    let ch = siteCls[y * W + x]
                    if isSea(ch) || ch == Scene.SC.fresh { y += 1; continue }
                    var ok = true
                    var k = 1
                    while k < 6 && y + k < H { if isSea(siteCls[(y + k) * W + x]) { ok = false; break }; k += 1 }
                    if ok { break }
                    y += 1
                }
                shore[x] = Float(y)
            }
        } else {
            let layout = B["layout"].str
            for x in 0..<W {
                let u = Double(x) / Wd
                var y = Hd * sBase + (Noise.fbm(Double(x) * 0.011 / FS, 3.7, sd) - 0.5) * Hd * 0.14 + sin(u * .pi) * Hd * 0.05 * bayDir + (u - 0.5) * Hd * tilt
                if layout == "cove" { y += sin(u * .pi) * Hd * 0.08 - Hd * 0.04 }
                if layout == "atoll" { y += (Noise.fbm(Double(x) * 0.006 / FS, 8.1, sd) - 0.5) * Hd * 0.12 }
                shore[x] = Float(y)
            }
        }
    }

    // MARK: - rocks

    private func buildRocks() {
        if B["rock"].truthy { rockC = B["rock"]["c"].colours }
        guard B["rock"].truthy, site == nil else { return }
        let Wd = Double(W)
        let hd = B["headland"].nums
        let nh = R() < hd[0] ? (hd[1] > 1 && (B["layout"].str == "cove" || R() < 0.4) ? 2 : 1) : 0
        let firstSide: Double = R() < 0.5 ? -1 : 1
        for k in 0..<nh {
            let side = k == 0 ? firstSide : -firstSide
            let Rr = range(30, 48) * FS
            let cx = side < 0 ? range(-Rr * 0.2, Wd * 0.1) : range(Wd * 0.9, Wd + Rr * 0.2)
            let cy = shoreAt(cx) - Rr * range(0.15, 0.4)
            let ry = Rr * range(0.6, 0.8)
            shapes.append(RockShape(cx: cx, cy: cy, rx: Rr, ry: ry, n: 0.9, f: 0.09 / FS, kind: "head"))
        }
        let nb = between(B["boulders"])
        for _ in 0..<max(0, nb) {
            let cxc = range(Wd * 0.05, Wd * 0.95), cyc = shoreAt(cxc) + range(-18, 6) * FS
            let m = 1 + Int((R() * 4).rounded(.down))
            for _ in 0..<m {
                let r = range(3, 11) * FQ
                let cx = cxc + range(-14, 14) * FS, cy = cyc + range(-8, 8) * FS, ry = r * range(0.75, 1)
                shapes.append(RockShape(cx: cx, cy: cy, rx: r, ry: ry, n: 0.35, f: 2.2 / r, kind: "boulder"))
            }
        }
        let ns = between(B["stacks"])
        for k in 0..<max(0, ns) {
            let r = (k == 0 ? range(12, 18) : range(4, 10)) * FS
            let cx = range(Wd * 0.08, Wd * 0.92)
            let cy = shoreAt(cx) - range(14 * FS, max(16 * FS, shoreAt(cx) * 0.75))
            let ry = r * range(0.7, 1)
            shapes.append(RockShape(cx: cx, cy: cy, rx: r, ry: ry, n: 0.5, f: 2.5 / r, kind: "stack"))
        }
        let nk = between(B["karst"])
        for _ in 0..<max(0, nk) {
            let r = range(10, 24) * FS
            let cx = range(Wd * 0.1, Wd * 0.9)
            let cy = shoreAt(cx) - range(22 * FS, max(26 * FS, shoreAt(cx) * 0.8))
            let ry = r * range(0.65, 0.95)
            shapes.append(RockShape(cx: cx, cy: cy, rx: r, ry: ry, n: 0.7, f: 1.8 / r, kind: "karst"))
        }
        let nbg = between(B["bergs"])
        for _ in 0..<max(0, nbg) {
            let r = range(8, 22) * FS
            let cx = range(Wd * 0.06, Wd * 0.94)
            let cy = shoreAt(cx) - range(30 * FS, max(34 * FS, shoreAt(cx) * 0.85))
            let ry = r * range(0.6, 0.9)
            shapes.append(RockShape(cx: cx, cy: cy, rx: r, ry: ry, n: 0.6, f: 2 / r, kind: "berg", style: "ice", float: true))
        }
        let nfl = between(B["floes"])
        for _ in 0..<max(0, nfl) {
            let r = range(2, 6) * FQ
            let cx = range(Wd * 0.03, Wd * 0.97)
            let cy = shoreAt(cx) - range(5 * FS, 40 * FS)
            let ry = r * range(0.6, 1)
            shapes.append(RockShape(cx: cx, cy: cy, rx: r, ry: ry, n: 0.5, f: 2.5 / r, kind: "floe", style: "ice", float: true))
        }
    }

    func inRock(_ x: Double, _ y: Double) -> Int {
        for k in 0..<shapes.count {
            let sh = shapes[k], dx = (x - sh.cx) / sh.rx, dy = (y - sh.cy) / sh.ry, d = dx * dx + dy * dy
            if d > 2.2 { continue }
            if d < 0.72 + (Noise.fbm(x * sh.f, y * sh.f, sd + 11 + Double(Num.i32(sh.cx))) - 0.5) * sh.n { return k }
        }
        return -1
    }

    // MARK: - river channel cut through the land (river mouth coasts)

    func riverCxAt(_ y: Double) -> Double {
        guard let r = river else { return 0 }
        return r.rx0 + sin(y * 0.025 / FS + r.rph) * Double(W) * 0.05 + (Noise.fbm(y * 0.02 / FS, 2.2, sd) - 0.5) * Double(W) * 0.06
    }
    func riverWAt(_ y: Double) -> Double {
        guard let r = river else { return 0 }
        return (13 + 8 * max(0, 1 - (y - r.mouthY) / (Double(H) * 0.3)) + 26 * pow(max(0, 1 - (y - r.mouthY) / (14 * FS)), 1.5)) * FQ
    }

    private func buildRiver() {
        guard B["river"].truthy else { return }
        let rx0 = range(Double(W) * 0.3, Double(W) * 0.7), rph = R() * 6.28
        river = River(rx0: rx0, rph: rph, mouthY: 0, mouthX: 0, c: ["#6f8256", "#5d7049", "#8b9a6a"].map(Colour.hex))
        let mouthY = shoreAt(riverCxAt(shoreAt(rx0)))
        river!.mouthY = mouthY
        river!.mouthX = riverCxAt(mouthY)
    }

    // MARK: - land bands and the terrain map

    private func buildTerrain() {
        let SC = Scene.SC, Hd = Double(H)
        pathH = B["path"].truthy ? 6 : 0
        pathY = B["path"].truthy ? Num.round(Hd - range(12, 18) * FS) : Hd + 10
        backMin = (B["path"].truthy ? 26 : 16) * FS
        if site != nil {
            for x in 0..<W {
                var y = Int(shore[x])
                while y < H && siteCls[y * W + x] == SC.sand { y += 1 }
                sandEnd[x] = Float(y); vegEnd[x] = Float(y + 2)
            }
        } else {
            let sandFrac = B["sandFrac"].num ?? 0
            for x in 0..<W {
                sandEnd[x] = Float(min(Double(shore[x]) + Hd * (sandFrac + Noise.fbm(Double(x) * 0.02 / FS, 9, sd) * 0.1), Hd - backMin))
                vegEnd[x] = Float(Double(sandEnd[x]) + (3 + Noise.fbm(Double(x) * 0.1 / FQ, 4, sd) * 7) * FQ)
            }
        }
        if site != nil {
            for i in 0..<N {
                let ch = siteCls[i]
                if ch == SC.sea { T[i] = 0 }
                else if ch == SC.reef { T[i] = 0; isReef[i] = 1 }
                else if ch == SC.fresh { T[i] = 0; isRiv[i] = 1 }
                else if ch == SC.sand { T[i] = 1 }
                else if ch == SC.rock { T[i] = 2 }
                else if ch == SC.veg { T[i] = 3 }
                else { T[i] = 4; sub[i] = ch == SC.lawn ? 1 : ch == SC.park ? 3 : ch == SC.paved ? 4 : 2 }
            }
        } else {
            for y in 0..<H { for x in 0..<W {
                let i = y * W + x, xd = Double(x), yd = Double(y)
                let si = inRock(xd, yd)
                if si >= 0 { T[i] = 2; shapeOf[i] = Int16(si) }
                else if river != nil && yd >= Double(shore[x]) - 1 && abs(xd - riverCxAt(yd)) < riverWAt(yd) / 2 { T[i] = 0; isRiv[i] = 1 }
                else if yd < Double(shore[x]) { T[i] = 0 }
                else if yd < Double(sandEnd[x]) { T[i] = 1 }
                else if yd < Double(vegEnd[x]) { T[i] = 3 }
                else if yd >= pathY && yd < pathY + pathH { T[i] = 5 }
                else { T[i] = 4 }
            } }
        }
    }

    // MARK: - distances

    /// exact Euclidean distance transform (Felzenszwalb & Huttenlocher): distance from each masked pixel
    /// to the nearest unmasked one
    func chamfer(_ mask: [UInt8]) -> [Float] {
        let INF = 1e20, M = max(W, H)
        var f = [Double](repeating: 0, count: M), d = f, v = [Int](repeating: 0, count: M), z = [Double](repeating: 0, count: M + 1)
        var g = [Double](repeating: 0, count: N)
        for i in 0..<N { g[i] = mask[i] != 0 ? INF : 0 }
        func pass(_ n: Int) {
            var k = 0; v[0] = 0; z[0] = -INF; z[1] = INF
            if n > 1 { for q in 1..<n {
                let qd = Double(q)
                var s = ((f[q] + qd * qd) - (f[v[k]] + Double(v[k] * v[k]))) / (2 * qd - 2 * Double(v[k]))
                while s <= z[k] { k -= 1; s = ((f[q] + qd * qd) - (f[v[k]] + Double(v[k] * v[k]))) / (2 * qd - 2 * Double(v[k])) }
                k += 1; v[k] = q; z[k] = s; z[k + 1] = INF
            } }
            k = 0
            for q in 0..<n { while z[k + 1] < Double(q) { k += 1 }; d[q] = Double((q - v[k]) * (q - v[k])) + f[v[k]] }
        }
        for x in 0..<W { for y in 0..<H { f[y] = g[y * W + x] }; pass(H); for y in 0..<H { g[y * W + x] = d[y] } }
        for y in 0..<H { let o = y * W; for x in 0..<W { f[x] = g[o + x] }; pass(W); for x in 0..<W { g[o + x] = d[x] } }
        var out = [Float](repeating: 0, count: N)
        for i in 0..<N { out[i] = g[i] >= INF * 0.5 ? 1e9 : Float(g[i].squareRoot()) }
        return out
    }

    private func buildDistances() {
        isWater = [UInt8](repeating: 0, count: N); isRock = isWater
        for i in 0..<N {
            isWater[i] = (T[i] == 0 || (shapeOf[i] >= 0 && shapes[Int(shapeOf[i])].float)) ? 1 : 0
            isRock[i] = T[i] == 2 ? 1 : 0
        }
        dist = chamfer(isWater)
        for y in 0..<H { for x in 0..<W { let i = y * W + x; if T[i] == 0 && dist[i] > 1e8 { dist[i] = Float(max(1, Double(shore[x]) - Double(y))) } } }
        rd = chamfer(isRock)
        nearRock = [UInt8](repeating: 0, count: N); nearBerg = nearRock; extraFoam = nearRock
        for y in 0..<H { for x in 0..<W where isRock[y * W + x] != 0 {
            let fl = shapeOf[y * W + x] >= 0 && shapes[Int(shapeOf[y * W + x])].float
            for dy in -3...3 { for dx in -3...3 {
                let X = x + dx, Y = y + dy
                if X >= 0 && Y >= 0 && X < W && Y < H { nearRock[Y * W + X] = 1; if fl && dx * dx + dy * dy <= 6 { nearBerg[Y * W + X] = 1 } }
            } }
        } }
    }
}

/// A real beach's class grid (Data/sites.json), decoded from its run-length rows.
struct SiteGrid {
    let id: String
    let data: JValue
    let w, h, cell: Double
    let cols, rows: Int
    let g: [UInt8]

    nonisolated(unsafe) private static var cache: [String: SiteGrid] = [:]

    static func load(_ id: String) -> SiteGrid? {
        if let c = cache[id] { return c }
        let s = EngineData.sites[id]
        guard s.exists, let w = s["w"].num, let h = s["h"].num, let cell = s["cell"].num else { return nil }
        let cols = Int(Num.round(w / cell)), rows = Int(Num.round(h / cell))
        var g = [UInt8](repeating: 0, count: cols * rows)
        for (r, rowV) in s["grid"].array.enumerated() {
            guard let row = rowV.str else { continue }
            var c = 0, num = 0, hasNum = false
            for u in row.utf8 {
                if u >= 48 && u <= 57 { num = num * 10 + Int(u - 48); hasNum = true; continue }
                let n = hasNum ? num : 1
                let lo = r * cols + c, hi = min(r * cols + c + n, g.count)
                if lo < hi { for k in lo..<hi { g[k] = u } }
                c += n; num = 0; hasNum = false
            }
        }
        let sg = SiteGrid(id: id, data: s, w: w, h: h, cell: cell, cols: cols, rows: rows, g: g)
        cache[id] = sg
        return sg
    }
}
