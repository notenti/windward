// A frame. Everything per pixel (water, foam, clouds, fog, light) is the
// Metal kernel's work (Windward.metal); this moves the living things and writes them into sparse sprite
// layers the kernel lays over its passes, and fills the kernel's inputs.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

/// One sprite layer: premultiplied R, G, B, A bytes in memory the GPU reads directly, cleared each frame by
/// remembering what was written.
final class SpriteLayer {
    let buf: UnsafeMutablePointer<UInt32>
    let count: Int
    private(set) var dirty: [Int32] = []
    /// where shadows drawn into this layer go instead (see deepen)
    var shade: SpriteLayer? = nil
    init(_ buf: UnsafeMutablePointer<UInt32>, count: Int) { self.buf = buf; self.count = count }
    func clear() { for i in dirty { buf[Int(i)] = 0 }; dirty.removeAll(keepingCapacity: true) }
    @inline(__always) func set(_ i: Int, _ v: UInt32) { if buf[i] == 0 { dirty.append(Int32(i)) }; buf[i] = v }
    /// For the shade layer: how deep in shadow pixel i is this frame (0–255), as deep as the deepest shadow
    /// laid on it. The shader lights it with the sky, as it does the fixed shadows, so every shadow looks alike.
    @inline(__always) func deepen(_ i: Int, _ s: Double) {
        let v = UInt32(Colour.clamp(Num.round(s * 255), 0, 255))
        if v == 0 { return }
        if buf[i] == 0 { dirty.append(Int32(i)) }
        if v > buf[i] { buf[i] = v }
    }
    /// lay colour c over what the layer holds at i with opacity a, as plot() mixes it over the frame
    @inline(__always) func put(_ i: Int, _ c: RGB, _ a: Double) {
        // a shadow (anything drawn in SHADOW) goes into the shade layer: a quarter-opaque overlay was about as
        // dark as three-quarters of a fixed shadow
        if c == Colour.SHADOW, let sh = shade { sh.deepen(i, min(1, a * 3)); return }
        if a >= 1 { set(i, Colour.pack(c)); return }
        let p = buf[i], ia = 1 - a
        if p == 0 { dirty.append(Int32(i)) }
        let r = Colour.clamp(c.x, 0, 255) * a + Double(p & 255) * ia
        let g = Colour.clamp(c.y, 0, 255) * a + Double(p >> 8 & 255) * ia
        let b = Colour.clamp(c.z, 0, 255) * a + Double(p >> 16 & 255) * ia
        let A = 255 * a + Double(p >> 24) * ia
        buf[i] = UInt32(Num.round(A)) << 24 | UInt32(Num.round(b)) << 16 | UInt32(Num.round(g)) << 8 | UInt32(Num.round(r))
    }
}

/// What a frame draws into: the GPU's shader inputs, sprite layers, palm poses and raindrops.
struct GPUFrame {
    var U: UnsafeMutablePointer<Float>
    var towels, under, mid, top, rain, lights: SpriteLayer
    /// the shadows of things that move: palm crowns as they sway, people, cars, birds and whatever's in the air
    var shade: SpriteLayer
    var palms: UnsafeMutablePointer<UInt8>, palmCapacity: Int
    var rainRecords: UnsafeMutablePointer<Float>, rainCapacity: Int
    var layers: [SpriteLayer] { [towels, under, mid, top, rain, lights, shade] }
}

/// The live wallpaper's inputs to a frame (from LiveScene.frame).
struct LiveInputs {
    var hour = 12.0, lights = 0.0, crowd = 1.0, walkers = 1.0, surfers = 1.0, tide = 0.0, wind = 0.0
    /// the month (1–12), for the animals that are only here part of the year; 0 when it isn't known (all are here)
    var month = 0
    /// the day of the week (Sunday 0); -1 when it isn't known
    var weekday = -1
    /// hours until tonight's fireworks (less than 0 once they've started; nan: none tonight)
    var showIn = Double.nan
    var fog = 0.0, clouds = 0.0, rain = 0.0, grey = 0.0, dark = 1.0
    var glint = 0.0, glintC = RGB(255, 255, 255), amt = 0.3, sv = RGB(0, 0, 0)
    /// the sky on the water: an all-over tint and the reflected path toward the sun (or moon), in glintC
    var sheenBase = 0.0, sheenPath = 0.0
    var gradeMul = RGB(1, 1, 1), gradeAdd = RGB(0, 0, 0)
    /// the light in shadow: the sky's, cooler than the sun's; and how strong shadows are in this weather
    var shadeMul = RGB(0.68, 0.74, 0.86), shadeAdd = RGB(0, 2, 8), shadeK = 1.0
    /// a low sun: the bright edge it puts on roofs and trees facing it, and the colour it (or the afterglow) puts on the clouds
    var rim = 0.0, warm = 0.0, warmC = RGB(255, 255, 255)
    /// a thunderstorm overhead (the day's weather plan at its height)
    var lightning = false
    var wshade: [UInt8] = []
}

/// The shape of each wave, as Windward.metal draws it (vn1, swellOff), for what has to keep to a crest: the surfers.
enum Swell {
    static func vn1(_ x: Double, _ row: Int, _ s: Int) -> Double {
        let xi = x.rounded(.down), f = x - xi, k = f * f * (3 - 2 * f)
        let a = Noise.hash2i(Int32(truncatingIfNeeded: Int(xi)), Int32(truncatingIfNeeded: row), Int32(truncatingIfNeeded: s))
        let b = Noise.hash2i(Int32(truncatingIfNeeded: Int(xi) + 1), Int32(truncatingIfNeeded: row), Int32(truncatingIfNeeded: s))
        return a + (b - a) * k
    }
    /// how far the crest of wave `set` sits off the even spacing at column x
    static func off(_ x: Double, _ set: Int, _ sd: Int, _ P: Double, _ surfAmp: Double) -> Double {
        let lim = (P - (2.4 + surfAmp * 1.2) * 1.3) * 0.5 - 0.5
        let shift = (Noise.hash2i(Int32(truncatingIfNeeded: set), 11, Int32(truncatingIfNeeded: sd + 63)) - 0.5) * 0.24 * P
        let bow = (vn1(x / 12, set, sd + 64) - 0.5) * 2.4 + (vn1(x / 45, set, sd + 65) - 0.5) * 2.4 + (vn1(x / 3, set, sd + 69) - 0.5) * 1.6
        return Colour.clamp(shift + bow, -lim, lim)
    }
}

/// The shader inputs, by name; Windward.metal gets a #define for each, so they're named in one place only.
enum GU: Int, CaseIterable {
    case W, H, sd, bio, surfZone, waveP, surfAmp, waveOff, waveSet, s09, s21, s26, tf2, sparkT, gcx, gcy, gdx, gdy, gia, gic,
         swT, wcOn, wcP, foamR, foamG, foamB, causR, causG, causB, cauPh, cauG, cauGW, tide22,
         wc0R, wc0G, wc0B, cloudAmt, fogAmt, cWind, fWind, svx, svy, cTW, ctw, cth, cpad, fTW, ftw, fth, fpad,
         gradeOn, grey, dark, m0, m1, m2, a0, a1, a2, lightning, crestGlow, fireworks,
         fogR, fogG, fogB, rainCount, rainA, sheenBase, sheenPath, sheenR, sheenG, sheenB,
         sm0, sm1, sm2, sa0, sa1, sa2, shadeK, illum, flick, rim, rimDx, rimDy, warm, warmR, warmG, warmB, leafT, leafAmt
    static var names: [String] { allCases.map { "\($0)" } }
}

/// each kind of bird's colours, by BirdPart: body, head, bill, wing, wingtip, tail
func birdLook(_ kind: String) -> [RGB] {
    switch kind {
    // ʻiwa: black all over, a pale grey hooked bill
    case "frigate": return [RGB(42, 40, 46), RGB(32, 30, 36), RGB(150, 150, 160), RGB(30, 30, 36), RGB(16, 16, 20), RGB(20, 20, 24)]
    // manu-o-Kū: pure white, the wings faintly grey toward the tips, a black bill
    case "tern": return [RGB(252, 252, 250), RGB(250, 250, 248), RGB(30, 30, 38), RGB(234, 238, 242), RGB(200, 208, 218), RGB(242, 244, 246)]
    // ʻewaʻewa: black above, a white forehead
    case "sootytern": return [RGB(32, 32, 38), RGB(214, 214, 210), RGB(20, 20, 24), RGB(36, 36, 42), RGB(22, 22, 26), RGB(40, 40, 46)]
    // noio kōhā: chocolate brown, a pale grey-white cap
    case "noddy": return [RGB(92, 74, 62), RGB(212, 210, 204), RGB(24, 22, 22), RGB(84, 66, 54), RGB(56, 44, 38), RGB(62, 50, 42)]
    // noio: sooty black, a white cap
    case "blacknoddy": return [RGB(44, 40, 42), RGB(236, 236, 234), RGB(20, 20, 20), RGB(40, 36, 38), RGB(24, 22, 24), RGB(34, 30, 32)]
    // ʻuaʻu kani: dusky brown above
    case "shearwater": return [RGB(110, 96, 84), RGB(100, 88, 78), RGB(150, 140, 140), RGB(96, 82, 72), RGB(66, 56, 50), RGB(80, 70, 62)]
    // mōlī: a white head and rump, the back and long wings dark, a pink bill
    case "albatross": return [RGB(232, 232, 228), RGB(248, 248, 246), RGB(226, 186, 150), RGB(58, 52, 50), RGB(40, 36, 36), RGB(70, 64, 60)]
    // koaʻe ʻula: all white, a red bill and red streamers
    case "tropicbird": return [RGB(250, 250, 248), RGB(250, 250, 248), RGB(222, 44, 40), RGB(244, 244, 242), RGB(150, 150, 156), RGB(214, 40, 40)]
    // koaʻe kea: white, black bars across the wings, a yellow bill, white streamers
    case "tropicbirdW": return [RGB(250, 250, 248), RGB(250, 250, 248), RGB(240, 192, 60), RGB(246, 246, 244), RGB(30, 30, 34), RGB(250, 250, 248)]
    case "parakeet": return [RGB(92, 182, 72), RGB(112, 198, 82), RGB(212, 40, 40), RGB(72, 162, 62), RGB(50, 122, 52), RGB(82, 172, 92)]
    case "pelican": return [RGB(150, 128, 104), RGB(236, 232, 220), RGB(226, 190, 110), RGB(120, 100, 80), RGB(56, 46, 38), RGB(110, 92, 74)]
    case "puffin": return [RGB(30, 30, 34), RGB(30, 30, 34), RGB(240, 120, 40), RGB(30, 30, 34), RGB(20, 20, 24), RGB(26, 26, 30)]
    case "macaw": return [RGB(222, 46, 40), RGB(222, 46, 40), RGB(230, 226, 214), RGB(222, 46, 40), RGB(40, 92, 210), RGB(40, 92, 210)]
    case "cormorant": return [RGB(38, 38, 42), RGB(34, 34, 38), RGB(214, 160, 70), RGB(38, 38, 42), RGB(20, 20, 24), RGB(26, 26, 30)]
    // a gull: white body, grey back, black wingtips, a yellow bill
    default: return [RGB(248, 248, 246), RGB(250, 250, 248), RGB(236, 196, 60), RGB(196, 202, 210), RGB(40, 40, 46), RGB(240, 240, 240)]
    }
}
let BOATLEN: [String: Double] = ["sailboat": 18, "yacht": 30, "catamaran": 32, "canoe": 28, "longtail": 24, "panga": 16, "caique": 14, "dhoni": 26,
    "rowboat": 9, "kayak": 9, "sup": 12, "jetski": 6, "rib": 8, "trawler": 22, "seaplane": 20, "seaplaneDock": 20, "ship": 60, "zodiac": 8,
    "windsurf": 8, "kitesurf": 5]

/// daily boat schedules for the live wallpaper (hours, local time)
func boatActive(_ type: String, _ h: Double) -> Bool {
    func inR(_ a: Double, _ b: Double) -> Bool { h >= a && h < b }
    switch type {
    case "trawler": return true
    case "panga", "longtail", "caique", "dhoni": return inR(5, 9.5) || inR(15, 19.5)
    case "catamaran", "ship", "canoe", "zodiac", "seaplane": return inR(8.5, 18.5)
    case "kayak", "sup": return inR(6.5, 18)
    case "windsurf", "kitesurf": return inR(10.5, 18.3)
    case "jetski", "rib": return inR(10, 17.5)
    default: return inR(8, 19.5)
    }
}

@inline(__always) private func sgn(_ v: Double) -> Double { v > 0 ? 1 : v < 0 ? -1 : 0 }

extension Scene {
    func wrapX(_ x: Double) -> Double { let span = Double(W) + 90; return Num.modP(x, span) - 45 }

    /// where swimmer i's head is at time t, as drawn
    func swimmerAt(_ i: Int, _ t: Double) -> P2 { let sw = swimmers[i]; return P2(sw.x + sin(t * 0.3 + sw.ph) * 3, sw.y + sin(t * 0.9 + sw.ph) * 1.2) }
    /// where snorkeler i's head is at time t, as drawn
    func snorkelerAt(_ i: Int, _ t: Double) -> P2 {
        let sn = snorkelers[i]
        return P2(sn.x + sin(t * 0.15 + sn.ph) * 4 + sin(t * 0.011 + sn.ph) * sn.drift * 8, sn.y + cos(t * 0.12 + sn.ph) * 2)
    }
    /// the nose of waiting surfer i's board at time t, as drawn (they sit a pixel behind it)
    func surferAt(_ i: Int, _ t: Double) -> P2 {
        let sf = surfers[i], x = sf.x0 + sin(t * 0.2 + sf.ph) * 6, d = sf.lineup + sin(t * 0.13 + sf.ph) * 4
        return P2(x, Double(shore[Int(Colour.clamp(Num.round(x), 0, Double(W) - 1))]) - d)
    }

    /// Is beach walker i (or their dog, a few steps behind) on screen at time t? (Somewhere their course can't
    /// be walked they aren't drawn, but they'll come out of it further on: that counts as on screen.)
    func walkerSeen(_ i: Int, _ t: Double) -> Bool {
        let x = wrapX(walkers[i].x0 + walkers[i].vx * t)
        return x >= -8 && x <= Double(W) + 8
    }
    /// Where a rider is in their go on a wave and back: the middle of their board (x, and d rows off the swell's
    /// shore), the way it points, the pose, how much they follow the real crest and carve (0..1), and the wave
    /// they last took off on (the scene's own wave number, for its offsets: see Swell.off).
    struct RiderState { var x, d, h: Double; var pose: SurferPose; var crest: Double; var wave: Int }
    /// how long a rider takes to kick out over the back of their wave, and to turn round and go for the next
    static let RIDE_KICK = 1.4, RIDE_TURN = 1.3

    /// Each rider takes off where the wave starts to break (top rows off the shore), rides it in to the middle of
    /// the surf (lo), kicks out over the back, sits up and drifts back out to the take-off spot, and turns round
    /// in time for a wave a few behind. It's all a function of the time, each rider on waves of their own (spaced so
    /// they keep their distance along the break: see the riders in SceneMoving), and they only go sideways while
    /// they're riding.
    /// The timing of every rider's goes: the swell's spacing P and speed V, the rows off the shore they take off at
    /// (top) and kick out at (lo), how long the ride lasts (R), every how many waves they go (K, so C seconds
    /// apart), and how many seconds' worth of riding speed each go takes them sideways (perGo).
    var rideTiming: (P: Double, V: Double, top: Double, lo: Double, R: Double, K: Int, C: Double, perGo: Double) {
        let a = (B["surf"].num ?? 0) * (WX["surf"].num ?? 1)
        let P = (11 + a * 3) * FQ, V = (4.5 + a * 1.5) * FQ, top = surfZone - 7, lo = surfZone * 0.45
        let kick = Scene.RIDE_KICK, turn = Scene.RIDE_TURN
        let R = max(0.5, (top - lo) / V), K = Int(((R + kick + turn + 3.5) / (P / V)).rounded(.up))
        // sideways only while riding: easing off through the kick-out and picking up through the turn
        return (P, V, top, lo, R, K, Double(K) * P / V, R + kick / 2 + turn / 2)
    }

    func rider(_ i: Int, _ t: Double) -> RiderState {
        let sf = surfers[i], (P, V, top, lo, R, K, C, perGo) = rideTiming
        let kick = Scene.RIDE_KICK, turn = Scene.RIDE_TURN
        // the last wave they went for: every Kth, the last of those to have reached the take-off spot (a rider
        // `go` waves on goes that many waves sooner, so they're that far further along their own go)
        let n0 = Int(((t * V + top) / P).rounded(.down)), m = n0 - (((n0 + sf.go) % K) + K) % K
        let tau = t - (Double(m) * P - top) / V
        var gone = 0.0, d = top, h = 0.0, pose = SurferPose.sit, crest = 0.0
        let dir = sgn(sf.speed), base = dir > 0 ? 0 : Double.pi, sea = -Double.pi / 2
        let bob = 0.12 * sin(t * 0.7 + sf.x0)
        if tau < R {
            gone = tau; d = top - tau * V; pose = .ride; h = base
            crest = LiveMath.smooth(0, 0.5, tau)
        } else if tau < R + kick {
            // up the face and over the back as the wave goes on in without them, then down to sit
            let k = (tau - R) / kick
            gone = R + kick * (k - k * k / 2)
            d = lo + 3 * LiveMath.smooth(0.15, 1, k)
            h = base - dir * Double.pi / 2 * LiveMath.smooth(0, 0.9, k) + bob * LiveMath.smooth(0.7, 1, k)
            pose = k < 0.75 ? .ride : .sit
            crest = 1 - LiveMath.smooth(0, 0.6, k)
        } else if tau < C - turn {
            // sitting up facing the sea, carried gently back out to where the waves start to break
            let r = (tau - R - kick) / (C - turn - R - kick)
            gone = R + kick / 2; d = lo + 3 + (top - lo - 3) * LiveMath.smooth(0, 1, r); h = sea + bob
        } else {
            // turning round to face the way the wave will take them, and getting going as it comes
            let c = (tau - (C - turn)) / turn
            gone = R + kick / 2 + turn * c * c / 2; d = top
            h = sea + dir * Double.pi / 2 * LiveMath.smooth(0, 1, c) + bob * (1 - LiveMath.smooth(0.6, 1, c))
        }
        let goes = Double((m + sf.go) / K)
        return RiderState(x: wrapX(sf.x0 + sf.speed * (goes * perGo + gone + sf.ph)), d: d, h: h, pose: pose, crest: crest, wave: m)
    }

    /// Surfers riding the waves only come or go while they're off the edge of the scene.
    func latchRiders(_ t: Double, _ want: Double) {
        if riderOn.count != surfers.count { riderOn = surfers.map { !($0.vis > want) }; return }
        for (i, sf) in surfers.enumerated() where sf.ride {
            let x = rider(i, t).x, w = !(sf.vis > want)
            if w != riderOn[i] && (x < -6 || x > Double(W) + 6) { riderOn[i] = w }
        }
    }
    /// The crowd says how many beach walkers are out; each one only comes or goes while they're off the edge
    /// of the scene, so they walk on and off it.
    func latchWalkers(_ t: Double, _ want: Double) {
        if walkerOn.count != walkers.count { walkerOn = walkers.map { !($0.vis > want) }; return }
        for i in walkers.indices {
            let w = !(walkers[i].vis > want)
            if w != walkerOn[i] && !walkerSeen(i, t) { walkerOn[i] = w }
        }
    }

    /// Draw the moving things of the frame at animation time t (seconds) into gp, and fill its shader inputs.
    /// How high things in the air fly, in the units shadows are measured in (a palm is about 3 to 5): a
    /// shadow falls that many times the sun's shadow vector away from what casts it.
    static let ALT = (bird: 6.0, soar: 13.0, kite: 7.0, chute: 12.0, heli: 16.0)
    /// how dark the shadow of something that high is (as a SHADOW overlay's opacity): the higher, the paler
    static func airShade(_ alt: Double) -> Double { 0.26 * (1 - min(0.55, alt / 30)) }
    /// a small blot of shadow on the ground under something alt high at (x, y), `spread` pixels across
    func airShadow(_ x: Double, _ y: Double, _ alt: Double, spread: Int = 2, _ put: (Double, Double, Double) -> Void) {
        let sv = liveSV, sx = Num.round(x + sv.x * alt), sy = Num.round(y + sv.y * alt), a = Scene.airShade(alt)
        for dx in -(spread / 2)...((spread - 1) / 2) { put(sx + Double(dx), sy, a); if spread > 2 { put(sx + Double(dx), sy + 1, a) } }
    }
    /// how much smaller than itself the shadow of something alt high is: the sun isn't a point, so a small
    /// thing's shadow blurs away from its edges, the more the higher it flies, leaving only its core on the ground
    static func airScale(_ alt: Double) -> Double { max(0.3, 0.7 - alt / 40) }
    /// The shadow of something flying, from its own pixels (`px`, around (x, y)): shrunk toward its middle and
    /// paler than a blot under it, so a bird's shadow reads as a faint smudge rather than a dark copy as big as
    /// the bird, which made it look enormous.
    func airShape(_ px: [(Int, Int)], _ x: Double, _ y: Double, _ alt: Double, _ put: (Double, Double, Double) -> Void) {
        let sv = liveSV, sx = Num.round(x + sv.x * alt), sy = Num.round(y + sv.y * alt)
        let k = Scene.airScale(alt), a = Scene.airShade(alt) * 0.55
        var seen: [Int] = []
        seen.reserveCapacity(px.count)
        for (dx, dy) in px {
            let ox = Num.round(Double(dx) * k), oy = Num.round(Double(dy) * k), key = Int(oy) * 256 + Int(ox)
            if seen.contains(key) { continue }
            seen.append(key)
            put(sx + ox, sy + oy, a)
        }
    }

    func draw(_ t: Double, _ live: LiveInputs, _ gp: GPUFrame) {
        let Wd = Double(W), Hd = Double(H), WHITE = Colour.WHITE, BLACK = Colour.BLACK, SHADOW = Colour.SHADOW, U = gp.U
        let AMT = live.amt, SVd = live.sv, WSH = live.wshade
        liveSV = SVd
        let night = live.lights > 0.8, lightsOn = live.lights > 0.35
        // things that happen now and then (SceneEvents), and the weather they bring (a squall passing over)
        if happenings == nil && opts.live && !towelsLive.isEmpty { happenings = Happenings(self) }
        let hp = happenings, hw = hp?.weather(t) ?? (clouds: 0, rain: 0, grey: 0, dark: 1)
        // nobody pops up or vanishes as the crowd changes: towels wait for their people, walkers to be out of sight
        hp?.latch(live)
        latchWalkers(t, live.walkers)
        let cloudAmt = max(live.clouds, hw.clouds), fogAmt = live.fog, rainAmt = max(live.rain, hw.rain)
        let foam = colFoam
        for l in gp.layers { l.clear() }
        func u(_ k: GU, _ v: Double) { U[k.rawValue] = Float(v) }
        // for tests: who's drawing now, and what they mustn't be drawn over (1: anything on the water, a structure
        // or land; 2: anything on the sand, something put down there or anything but sand)
        let ov = overlaps
        ov?.begin(t)
        var who = -1, whoMode = 0
        func own(_ name: @autoclosure () -> String, _ mode: Int = 1) { who = ov?.new(name()) ?? -1; whoMode = mode }

        // people on towels: those the crowd has brought (see Happenings.latch), lying on them unless they're up
        func set(_ X0: Double, _ Y0: Double, _ c: RGB) { let X = Num.round(X0), Y = Num.round(Y0); if X >= 0 && Y >= 0 && X < Wd && Y < Hd { gp.towels.put(Int(Y) * W + Int(X), c, 1) } }
        func into(_ l: SpriteLayer) -> (Double, Double, RGB, Double) -> Void {
            { x, y, c, a in let X = Num.round(x), Y = Num.round(y); if X >= 0 && Y >= 0 && X < Wd && Y < Hd { l.put(Int(Y) * self.W + Int(X), c, a) } }
        }
        let intoTowels = into(gp.towels), intoUnder = into(gp.under)
        for (k, tw) in towelsLive.enumerated() {
            let md = hp?.towelMode(k) ?? 0
            if md == 1 || (md == 0 && tw.vis > live.crowd) { continue }
            for yy in 0..<11 { for xx in 0..<5 { set(tw.x + Double(xx), tw.y + Double(yy), xx % 2 != 0 ? tw.fab[0] : tw.fab[1]) } }
            if (tw.r[0] < 0.8 || (hp?.lounging.contains(k) ?? false)) && md != 3 {
                let sk = SKIN[Int((tw.r[1] * Double(SKIN.count)).rounded(.down))], suit = CLOTH[Int((tw.r[2] * Double(CLOTH.count)).rounded(.down))]
                // (Scene.LYING stamped, cell by cell in the same order, without looking each one up by name)
                let look = [HAIR[Int((tw.r[3] * Double(HAIR.count)).rounded(.down))], sk, tw.r[3] < 0.5 ? suit : sk, suit], y0 = tw.y + 1
                for cell in Scene.LYING_CELLS { set(tw.x + cell.c, y0 + cell.r, look[cell.part]) }
            }
            // the umbrella, chair or surfboard they brought, up (unless their people are putting them up or taking them down)
            if (tw.umb != nil || tw.chair != nil || tw.board != nil) && !(hp?.gearBusy.contains(k) ?? false) {
                Outing.gear(tw, 1, P2(SVd.x, SVd.y), AMT, intoTowels, above: intoUnder)
            }
        }
        var LAY = gp.under
        func note(_ i: Int, _ c: RGB) {
            guard let ov, who >= 0, c != foam, c != SHADOW else { return }
            if whoMode == 1 && over[i] != 0 { ov.note(ov.names[who], "structure", i) }
            else if whoMode == 1 && T[i] != 0 { ov.note(ov.names[who], "land", i) }
            else if whoMode == 2 && (T[i] != 1 || occ[i] != 0) { ov.note(ov.names[who], T[i] != 1 ? "off the sand" : "something on the sand", i) }
            ov.touch(i, who)
        }
        func plot(_ x0: Double, _ y0: Double, _ c: RGB, _ a: Double = 1) {
            let x = Num.round(x0), y = Num.round(y0)
            if x < 0 || y < 0 || x >= Wd || y >= Hd { return }
            let i = Int(y) * W + Int(x)
            if ov != nil { note(i, c) }
            LAY.put(i, c, a)
        }
        // on the water: never over the land or a pier, a boardwalk or a villa (they stand above it)
        func plotW(_ x0: Double, _ y0: Double, _ c: RGB, _ a: Double = 1) {
            let x = Num.round(x0), y = Num.round(y0)
            if x < 0 || y < 0 || x >= Wd || y >= Hd { return }
            let i = Int(y) * W + Int(x)
            if ov != nil { note(i, c) }
            if T[i] != 0 || over[i] != 0 { return }
            LAY.put(i, c, a)
        }
        // foam and spray: only on open water, never over anyone already drawn there
        func plotF(_ x0: Double, _ y0: Double, _ c: RGB, _ a: Double = 1) {
            let x = Num.round(x0), y = Num.round(y0)
            if x < 0 || y < 0 || x >= Wd || y >= Hd { return }
            let i = Int(y) * W + Int(x)
            if T[i] != 0 || over[i] != 0 || LAY.buf[i] != 0 { return }
            LAY.put(i, c, a)
        }

        // --- water surface: the shader's inputs. Long-running phases are reduced here in double precision,
        // since the GPU's 32-bit floats would lose the fraction after a few hours.
        let surfAmp = (B["surf"].num ?? 0) * (WX["surf"].num ?? 1), waveP = (11 + surfAmp * 3) * FQ, waveV = (4.5 + surfAmp * 1.5) * FQ, surfZone = (18 + surfAmp * 16) * FS
        let swT = live.tide * 1.6, wcOn = WX["whitecaps"].truthy || live.wind > 0.6, wcP = WX["whitecaps"].truthy ? 0.012 : (live.wind - 0.6) * 0.02
        let tf2 = (t * 2).rounded(.down), TAU = Double.pi * 2
        let CPER = Double.pi * 2 / 0.8, CFRAMES = 48.0
        let wv = t * waveV, ck = Num.mod((Num.modP(t, CPER) / CPER * CFRAMES).rounded(.down), CFRAMES)
        u(.W, Wd); u(.H, Hd); u(.sd, sd); u(.bio, B["bio"].truthy ? 1 : 0); u(.surfZone, surfZone); u(.waveP, waveP); u(.surfAmp, surfAmp)
        u(.waveOff, Num.modP(wv, waveP)); u(.waveSet, (wv / waveP).rounded(.down))
        u(.s09, Num.modP(t * 0.9, TAU)); u(.s21, Num.modP(t * 2.1, TAU)); u(.s26, Num.modP(t * 2.6, TAU)); u(.tf2, tf2); u(.sparkT, Num.modP(t * 0.6, 65536))
        u(.swT, swT); u(.wcOn, wcOn ? 1 : 0); u(.wcP, wcP)
        // leaves stirring in the wind: always a little, more on a breezy day, none under snow
        u(.leafT, Num.modP(t, 65536)); u(.leafAmt, (WX["snowCover"].num ?? 0) > 0 ? 0 : 0.15 + 0.3 * Colour.clamp(live.wind, 0, 1))
        // the glitter path: sunlight (or moonlight) glitters where the water reflects it, a patch toward the
        // sun, round and overhead at midday, drawn out longer and narrower toward the sun as it sinks
        let svLen = (SVd.x * SVd.x + SVd.y * SVd.y).squareRoot(), low = Colour.clamp((svLen - 3) / 6.5, 0, 1)
        let gdx = svLen > 0.01 ? -SVd.x / svLen : 0, gdy = svLen > 0.01 ? -SVd.y / svLen : -1, gR = max(Wd, Hd) * 0.5
        let gcx = Colour.clamp(Wd / 2 + gdx * gR * (0.15 + 0.55 * low), Wd * 0.1, Wd * 0.9)
        let gcy = Colour.clamp(Hd / 2 + gdy * gR * (0.15 + 0.55 * low), Hd * 0.08, Hd * 0.92)
        let gsA = gR * (0.4 + 0.2 * low), gsC = gR * (0.32 - 0.2 * low)
        let gia = 1 / (2 * gsA * gsA), gic = 1 / (2 * gsC * gsC)
        u(.sheenBase, live.sheenBase); u(.sheenPath, live.sheenPath); u(.sheenR, live.glintC.x); u(.sheenG, live.glintC.y); u(.sheenB, live.glintC.z)
        u(.gcx, gcx); u(.gcy, gcy); u(.gdx, gdx); u(.gdy, gdy); u(.gia, gia); u(.gic, gic)
        func glitter(_ x: Double, _ y: Double) -> Double {
            let px = x - gcx, py = y - gcy, a = px * gdx + py * gdy, c = py * gdx - px * gdy
            return exp(-(a * a * gia + c * c * gic))
        }
        u(.foamR, foam.x); u(.foamG, foam.y); u(.foamB, foam.z); u(.causR, colCaustic.x); u(.causG, colCaustic.y); u(.causB, colCaustic.z)
        u(.cauPh, ck / CFRAMES * CPER * 0.8); u(.cauG, cg); u(.cauGW, Double(cgw))
        u(.tide22, live.tide * 2.2); u(.wc0R, WC[0].x); u(.wc0G, WC[0].y); u(.wc0B, WC[0].z)
        u(.fogR, Colour.FOGC.x); u(.fogG, Colour.FOGC.y); u(.fogB, Colour.FOGC.z)

        // --- underwater life ---
        for cr in critters {
            let th = cr.ph + t * cr.w
            own(cr.kind == "school" || cr.kind == "reef" ? "fish" : cr.kind)
            if cr.kind == "school" {
                for k in 0..<cr.n {
                    let a = th * 1.5 + Double(k) * 2.399, rr = cr.r * (0.4 + 0.6 * Num.mod(Double(k) * 0.618, 1))
                    plotW(cr.x + cos(a) * rr, cr.y + sin(a) * rr * 0.6, RGB(200, 215, 225), 0.55)
                }
                continue
            }
            // reef fish over the coral: yellow tang, schooling manini (convict tang), uhu (parrotfish) and the odd
            // humuhumunukunukuāpuaʻa, each school mostly one kind, milling about its own patch
            if cr.kind == "reef" {
                let kinds: [[RGB]] = [[RGB(252, 216, 40), RGB(240, 196, 30)], [RGB(226, 230, 214), RGB(150, 160, 150)],
                                      [RGB(70, 176, 168), RGB(112, 196, 120)], [RGB(236, 220, 160), RGB(60, 66, 80)]]
                let main = Int(Num.mod(cr.ph * 10, 4))
                for k in 0..<cr.n {
                    let a = th * 1.2 + Double(k) * 2.399 + sin(t * 0.7 + Double(k)) * 0.3, rr = cr.r * (0.3 + 0.7 * Num.mod(Double(k) * 0.618, 1))
                    let pal = kinds[k % 5 == 4 ? (main + 2) % 4 : main], c = pal[k % 3 == 0 ? 1 : 0]
                    plotW(cr.x + cos(a) * rr, cr.y + sin(a) * rr * 0.6, c, 0.78)
                }
                continue
            }
            let x = cr.x + cos(th) * cr.r, y = cr.y + sin(th) * cr.r * 0.6
            var hx = -sin(th) * sgn(cr.w), hy = cos(th) * 0.6 * sgn(cr.w)
            let hlh = Num.hypot(hx, hy), hl = hlh == 0 ? 1 : hlh
            hx /= hl; hy /= hl
            let rr = cr.kind == "manta" ? 9 : cr.kind == "shark" || cr.kind == "croc" ? 7 : 5
            for yy in -rr...rr { for xx in -rr...rr {
                let X = Double(xx), Y = Double(yy)
                let a = X * hx + Y * hy, b = -X * hy + Y * hx
                var c: RGB? = nil, al = 0.82
                switch cr.kind {
                case "turtle":
                    let stroke = sin(t * 2.5 + cr.ph) * 0.8, sh = (a / 2.6) * (a / 2.6) + (b / 2) * (b / 2)
                    if sh < 1 { c = sh < 0.3 ? RGB(150, 128, 70) : Num.mod(abs(a) + abs(b), 2) < 1 ? RGB(112, 92, 50) : RGB(92, 76, 42) }
                    else if a > 2.4 && a < 3.8 && abs(b) < 0.9 { c = RGB(140, 132, 96) }
                    else if abs(a - 1.2 - stroke) < 0.8 && abs(b) > 1.8 && abs(b) < 3.8 { c = RGB(130, 122, 88) }
                    else if abs(a + 2.2) < 0.6 && abs(b) > 1.2 && abs(b) < 2.4 { c = RGB(130, 122, 88) }
                case "manta":
                    let flap = 0.85 + 0.15 * sin(t * 2 + cr.ph), span = 8 * flap
                    if abs(b) <= span && a <= 3 - abs(b) * 0.55 && a >= -2 - (span - abs(b)) * 0.1 && a >= -1.5 + abs(b) * 0.15 - 2 { c = (abs(b) > span - 1.2 && a > 0) ? RGB(210, 214, 220) : RGB(36, 42, 56) }
                    if a < -2 && a > -7 && abs(b) < 0.5 { c = RGB(36, 42, 56) }
                    if a > 2.5 && a < 4 && abs(abs(b) - 1.5) < 0.6 { c = RGB(36, 42, 56) }
                    al = 0.7
                case "shark":
                    let wig = sin(t * 4 + a * 0.5 + cr.ph) * 0.6 * (a < 0 ? -a / 4 : 0)
                    let bb = b - wig, hw = a > 0 ? 1.2 * (1 - a / 6) : 1.2 * (1 + a / 7)
                    if a > -6 && a < 6 && abs(bb) < max(0.4, hw) { c = (a > 4.6 || a < -5) ? RGB(40, 44, 50) : RGB(104, 114, 124) }
                    if abs(a) < 1 && abs(bb) < 3.5 && abs(bb) > 1 { c = RGB(90, 100, 110) }
                    al = 0.55
                case "croc":
                    let tw = sin(t * 1.5 + a * 0.6 + cr.ph) * 0.4 * (a < 0 ? -a / 5 : 0), bb = b - tw
                    let hw = a > 3 ? 0.8 : a > -2 ? 1.3 : max(0.3, 1.3 + (a + 2) * 0.25)
                    if a > -7 && a < 5 && abs(bb) < hw { c = (abs(bb) < 0.5 && Num.mod(Num.round(a), 2) == 0) ? RGB(44, 52, 32) : RGB(70, 82, 50) }
                    if a > -1 && a < 1.5 && abs(bb) > 1 && abs(bb) < 2.4 { c = RGB(62, 72, 44) }
                    al = 0.9
                case "ray":
                    if a * a + b * b < 10 { c = (abs(a) + abs(b)) < 1.5 ? RGB(150, 130, 100) : RGB(118, 98, 78) }
                    else if a < -2.5 && a > -8 && abs(b) < 0.5 { c = RGB(100, 84, 66) }
                    al = 0.6
                default: break
                }
                if let c { plotW(x + X, y + Y, c, al) }
            } }
            // a turtle comes up for a breath now and then: its head breaks the surface in a ring of ripples
            if cr.kind == "turtle" && sin(t * 0.09 + cr.ph * 3) > 0.93 {
                let ax = x + hx * 3.2, ay = y + hy * 3.2
                plotW(ax, ay, RGB(156, 148, 112))
                for (dx, dy) in [(-1.0, -1.0), (1, -1), (-2, 0), (2, 0), (-1, 1), (1, 1)] { plotF(ax + dx, ay + dy, foam, 0.55) }
            }
        }
        // whales: submerged bodies first
        for w in whales {
            let K = w.K
            let cyc = Num.mod(t + w.ph, w.period) / w.period
            var alpha = 0.22, fluke = false, spout = 0.0
            if cyc < 0.3 { alpha = 1; if cyc > 0.04 && cyc < 0.2 { spout = (cyc - 0.04) / 0.16 } }
            else if cyc < 0.4 { alpha = 1 - (cyc - 0.3) / 0.1 * 0.6 }
            else if cyc < 0.52 { alpha = 0.22; fluke = K.fluke }
            // the group keeps its formation along its course, rising and falling together
            own("whale:\(w.kind)")
            let gx = wrapX(w.x0 + w.vx * t), x = gx + w.ox, cy = courses[w.course].at(gx) + w.oy + sin(t * 0.2 + w.bob) * 2
            let dir: Double = w.vx > 0 ? 1 : -1, L = K.L * w.size, Wdh = K.B * w.size
            var yy = (cy - Wdh).rounded(.down)
            while yy <= cy + Wdh {
                var xx = (x - L / 2 - 1).rounded(.down)
                while xx <= x + L / 2 + 1 {
                    defer { xx += 1 }
                    let uu = (xx - x) * dir, un = uu / (L / 2)
                    if un < -1 || un > 1 { continue }
                    let hw = Wdh / 2 * (un > 0 ? max(0, 1 - un * un).squareRoot() : max(0.15, 1 - un * un * 0.85))
                    let v = yy - cy
                    if abs(v) > hw { continue }
                    var c = v < -hw * 0.35 && alpha > 0.5 ? K.hi : K.c
                    if alpha > 0.5 {
                        if K.mottle && Noise.hash2(xx, yy, 5) < 0.18 { c = RGB(196, 200, 198) }
                        if K.callus && un > 0.6 && Noise.hash2(xx, yy, 6) < 0.35 { c = RGB(220, 214, 196) }
                        if K.orca {
                            if un > 0.25 && un < 0.55 && abs(v) > hw * 0.45 { c = RGB(236, 238, 240) }
                            if un < 0 && un > -0.35 && abs(v) < hw * 0.5 { c = RGB(110, 116, 124) }
                            if abs(un - 0.05) < 0.08 && abs(v) < 0.6 { c = RGB(8, 8, 10) }
                        }
                    }
                    plotW(xx, yy, c, alpha)
                    if alpha == 1 && abs(abs(v) - hw) < 0.8 && Noise.hash2(xx, yy, (t * 8).rounded(.down)) < 0.25 { plotW(xx, yy + sgn(v) * 1.5, foam, 0.7) }
                }
                yy += 1
            }
            if alpha > 0.15 {
                var k = 0.0
                while k < K.fin * w.size {
                    for sg in [-1.0, 1.0] { plotW(x + (L * 0.12 - k * 0.55) * dir, cy + sg * (Wdh * 0.4 + k * 0.75), alpha > 0.5 ? K.finC : K.c, alpha > 0.5 ? 1 : alpha) }
                    k += 0.5
                }
                k = 0
                while k < 4 * w.size { for sg in [-1.0, 1.0] { plotW(x - (L / 2 + k * 0.25) * dir, cy + sg * k, K.c, alpha) }; k += 0.5 }
            }
            if fluke {
                let f = (cyc - 0.4) / 0.12, size = 7 * w.size * (f < 0.5 ? 0.6 + f * 0.8 : 1), fx = x - L * 0.2 * dir, fy = cy
                var k = 0.0
                while k < size {
                    for sg in [-1.0, 1.0] {
                        var th = 0.0
                        while th < 2 { plotW(fx - (k * 0.35 + th) * dir, fy + sg * k, th < 0.7 ? K.hi : (k > size * 0.6 && w.kind == "humpback" ? K.finC : K.c)); th += 0.7 }
                    }
                    k += 0.5
                }
                for k in 0..<3 { plotW(fx + Double(k) * dir, fy, K.c) }
                for k in 0..<14 {
                    let a = Noise.hash2(Double(k), (t * 10).rounded(.down), Double(Num.i32(w.d))) * 6.28, r = 2 + Noise.hash2((t * 10).rounded(.down), Double(k), 3) * size * 0.9
                    plotW(fx + cos(a) * r, fy + sin(a) * r, foam, 0.8)
                }
            }
            if spout > 0 {
                let puffs: [Double] = K.blow == "v" || K.blow == "heart" ? [-1, 1] : [0]
                let rr0: Double = K.blow == "small" ? 2 : 4
                for pv in puffs {
                    let rr = (1 + spout * rr0) * w.size * (puffs.count > 1 ? 0.7 : 1), sx = x + L * 0.3 * dir + spout * 4, sy = cy - spout * 2 + pv * rr * 0.9
                    var y2 = -rr
                    while y2 <= rr {
                        var x2 = -rr
                        while x2 <= rr {
                            if x2 * x2 + y2 * y2 <= rr * rr && Colour.bay(Num.round(sx + x2), Num.round(sy + y2)) < (1 - spout) * 0.85 + 0.1 { plot(sx + x2, sy + y2, foam, 0.85) }
                            x2 += 1
                        }
                        y2 += 1
                    }
                }
            }
            if w.breacher && cyc > 0.7 && cyc < 0.82 {
                let f = (cyc - 0.7) / 0.12, rr = 3 + f * 12, bx = x + L * 0.6 * dir
                var a = 0.0
                while a < 6.28 {
                    let j = Noise.hash2(Num.round(a * 20), (t * 8).rounded(.down), 9) * 2
                    plotW(bx + cos(a) * (rr + j), cy + sin(a) * (rr + j) * 0.8, foam, 0.9 - f * 0.5)
                    a += 0.6 / rr
                }
                if f < 0.4 {
                    for k in 0..<30 {
                        let a = Noise.hash2(Double(k), 1, (t * 12).rounded(.down)) * 6.28, r = Noise.hash2(1, Double(k), (t * 12).rounded(.down)) * rr * 0.8
                        plotW(bx + cos(a) * r, cy + sin(a) * r * 0.8, foam)
                    }
                }
            }
        }

        // --- structures (a fixed layer in the shader), then what moves among them ---
        LAY = gp.mid
        if let op = oceanPool {
            for sw in poolSwimmers {
                own("pool swimmer", 0)
                let run = op.w - 6, pp = Num.mod(t * sw.speed + sw.ph, 2 * run), xx = op.x + 3 + (pp < run ? pp : 2 * run - pp), yy = op.y + 1 + Double(sw.lane) * 3 + 1
                plot(xx, yy, sw.cap); plot(xx + (pp < run ? -1 : 1), yy, SKIN[1])
                if Num.mod((t * 4).rounded(.down), 2) != 0 { plot(xx + (pp < run ? -2 : 2), yy, WHITE, 0.8) }
            }
        }
        // --- dolphins ---
        if let pod = dolphinPod {
            let cx = wrapX(pod.x0 + pod.vx * t), dir = sgn(pod.vx), cy = courses[pod.course].at(cx)
            for k in 0..<pod.n {
                own("dolphin")
                let cyc = Num.mod(t * 0.9 + Double(k) * 0.37 + pod.ph, 1.6) / 1.6
                let x = cx + pod.offs[k].x, y = cy + pod.offs[k].y
                if cyc < 0.35 {
                    var uu = -2.5
                    while uu <= 2.5 { plotW(x + uu * dir, y, RGB(92, 108, 122)); uu += 0.5 }
                    plotW(x, y - 0.5, RGB(60, 72, 84)); plotW(x - 3 * dir - dir, y, foam, 0.8)
                } else if cyc < 0.45 { plotW(x, y, foam, 0.7) } else { plotW(x, y, RGB(40, 60, 80), 0.15) }
            }
        }
        // --- pinnipeds ---
        for m in monks {
            own("monk seal", 0)
            let lift: Double = sin(t * 0.4) > 0.9 ? -1 : 0
            for uu in -5...5 {
                let w = abs(uu) < 3 ? 1.5 : abs(uu) < 5 ? 1 : 0
                var v = -w
                while v <= w { plot(m.x + Double(uu), m.y + v, v < 0 ? RGB(150, 148, 146) : abs(uu) < 2 && v > 0 ? RGB(176, 170, 160) : RGB(102, 102, 108)); v += 1 }
            }
            plot(m.x + 6, m.y + lift, RGB(92, 92, 98)); plot(m.x + 6, m.y + lift, RGB(92, 92, 98)); plot(m.x - 6, m.y - 1, RGB(80, 80, 86)); plot(m.x - 6, m.y + 1, RGB(80, 80, 86))
            plot(m.x - 1, m.y + 2, RGB(90, 90, 96)); plot(m.x + 2, m.y - 2, RGB(90, 90, 96))
        }
        for pn in pinnipeds {
            own(pn.kind, pn.on == "water" ? 1 : pn.on == "sand" ? 2 : 0)
            let c = pn.kind == "seal" ? RGB(118, 110, 100) : RGB(96, 70, 48), hi = pn.kind == "seal" ? RGB(160, 152, 140) : RGB(140, 104, 72)
            if pn.on == "water" {
                let x = pn.x + sin(t * 0.3 + pn.ph) * 4, y = pn.y + cos(t * 0.4 + pn.ph) * 2
                if sin(t * 0.7 + pn.ph) > -0.3 { plotW(x, y, c); plotW(x + 1, y, hi); plotW(x - 1, y + 1, foam, 0.6); plotW(x + 1, y + 1, foam, 0.6) }
                continue
            }
            let lift: Double = sin(t * 0.5 + pn.ph) > 0.85 ? -1 : 0
            for uu in -3...3 { let w = abs(uu) < 2 ? 1 : 0; for v in -w...w { plot(pn.x + Double(uu) * pn.dir, pn.y + Double(v), v < 0 ? hi : c) } }
            plot(pn.x + 4 * pn.dir, pn.y + lift, c); plot(pn.x - 4 * pn.dir, pn.y - 1, Colour.mix(c, BLACK, 0.2)); plot(pn.x - 4 * pn.dir, pn.y + 1, Colour.mix(c, BLACK, 0.2))
        }
        // --- swimmers, snorkelers, surfers ---
        // (those in the sea: they wade in from the sand and back out, see SceneBathers; with nobody coming and
        // going, as busy as the crowd says)
        let crowdV = live.crowd
        func visible(_ v: Double) -> Bool { v < crowdV }
        func inSea(_ kind: BathKind, _ i: Int, _ v: Double) -> Bool { hp.map { $0.bathShown(Bather(kind: kind, i: i)) } ?? (kind == .surfer ? !(v > live.surfers) : visible(v)) }
        // a swimmer: the parts above the water drawn whole, those just under it faint, and deeper down fainter still
        func drawSwim(_ pose: SwimPose, _ x: Double, _ y: Double, _ h: Double, _ frame: Int, skin: RGB, hair: RGB, suit: RGB = WHITE, board: RGB = WHITE) {
            let cx = Num.round(x), cy = Num.round(y)
            for (dx, dy, p) in swimLooks.pixels(pose, heading: h, frame: frame) {
                let (c, a) = SwimSprite.colour(p, skin: skin, hair: hair, suit: suit, board: board)
                plotW(cx + Double(dx), cy + Double(dy), c, a)
            }
        }
        for (ni, sn) in snorkelers.enumerated() where inSea(.snorkeler, ni, sn.vis) {
            own("snorkeler")
            // cruising face down the way they're drifting, fins kicking, now and then a splash off them
            let at = snorkelerAt(ni, t)
            let vx = 0.6 * cos(t * 0.15 + sn.ph) + 0.088 * sn.drift * cos(t * 0.011 + sn.ph), vy = -0.24 * sin(t * 0.12 + sn.ph)
            let h = atan2(vy, vx)
            drawSwim(.snorkel, at.x, at.y, h, Int((t * 4 + sn.ph).rounded(.down)), skin: sn.skin, hair: sn.skin, suit: sn.suit)
            if sin(t * 6 + sn.ph) > 0.7 { plotF(at.x - cos(h) * 5.5, at.y - sin(h) * 5.5, foam, 0.7) }
        }
        for (si, sw) in swimmers.enumerated() where inSea(.swimmer, si, sw.vis) && !(hp?.hides(swimmer: si) ?? false) {
            own("swimmer")
            // bobbing about facing the waves; when they move along the beach they swim it (or kick their board along)
            let at = swimmerAt(si, t), x = at.x, y = at.y
            // (someone in trouble treads water where they are, waving: see Rescue)
            let vx = 0.9 * cos(t * 0.3 + sw.ph), w = hp?.troubles(swimmer: si) ?? false ? 0 : Colour.clamp((abs(vx) - 0.55) / 0.25, 0, 1)
            let sea = -Double.pi / 2, h = sea + (vx > 0 ? 1 : -1) * Double.pi / 2 * w, fx = cos(h), fy = sin(h)
            if let bd = sw.board {
                let fr = Int((t * (w > 0.3 ? 4 : 1.5) + sw.ph).rounded(.down))
                drawSwim(.board, x, y, h, fr, skin: sw.skin, hair: sw.hair, board: bd)
                if w > 0.3 && fr & 1 == 0 { plotF(x - fx * 4.2, y - fy * 4.2, foam, 0.75) }
            } else if w > 0.5 {
                let fr = Int((t * 3 + sw.ph).rounded(.down))
                drawSwim(.crawl, x, y, h, fr, skin: sw.skin, hair: sw.hair)
                // the splash of the arm going in, and the kick
                if fr & 1 == 0 { let s: Double = fr & 2 == 0 ? 1 : -1; plotF(x + fx * 2.2 - fy * s * 0.6, y + fy * 2.2 + fx * s * 0.6, foam, 0.8) }
                plotF(x - fx * 3.8, y - fy * 3.8, foam, 0.6)
            } else {
                let fr = Int((t * 2 + sw.ph).rounded(.down))
                drawSwim(.tread, x, y, sea, fr, skin: sw.skin, hair: sw.hair)
                if fr & 3 == 1 { plotF(x + (fr & 4 == 0 ? -2.5 : 2.5), y, foam, 0.6) }
            }
        }
        func drawSurfer(_ sf: Surfer, _ x: Double, _ y: Double, _ h: Double, _ pose: SurferPose, _ frame: Int, _ lean: Double) {
            let cx = Num.round(x), cy = Num.round(y), suit = surferSuit(sf)
            for (dx, dy, p) in surferLooks.pixels(long: sf.long, heading: h, pose: pose, frame: frame, lean: lean) {
                let (c, a) = SurferSprite.colour(p, board: sf.board, suit: suit, skin: sf.skin, hair: sf.hair)
                plotW(cx + Double(dx), cy + Double(dy), c, a)
            }
        }
        latchRiders(t, live.surfers)
        for (fi, sf) in surfers.enumerated() where sf.ride ? riderOn[fi] : inSea(.surfer, fi, sf.vis) {
            own("surfer")
            if sf.ride {
                let rs = rider(fi, t), x = rs.x
                let xi = Int(Colour.clamp(Num.round(x), 0, Wd - 1))
                // only where the wave runs clear (not into a pier or the rocks)
                if !rideOK[xi] { continue }
                // on the wave they hold to its real crest, which sits off the even spacing (Swell.off)
                let dc = rs.d - rs.crest * Swell.off(Double(xi), rs.wave, Int(sd), waveP, surfAmp)
                // from the swell's distance back to rows off the shore (the shader's blend toward the smoothed shore)
                let sh = Double(shore[xi]), dS = Double(swellShore[xi]) - sh, half = surfZone * 0.5
                let dvert = dc - dS >= half ? dc - dS : dc / (1 + dS / half)
                // carving up and down the face as they go: the board swings toward the beach and back up
                let dir = sgn(sf.speed), phi = t * 0.8 + sf.x0 * 0.37, h = rs.h + rs.crest * dir * 0.28 * sin(phi)
                let y = sh - dvert + 0.5 - rs.crest * cos(phi) * 1.1
                // where they bodyboard the shorebreak ("bodyboard": the share of the riders), some ride it lying
                // on a bodyboard, kicking, in the whitewater (which and who's fixed by where they set off)
                let bb = B["bodyboard"].num ?? 0, boogie = bb > 0 && Noise.hash2(Double(fi), sf.x0, 77) < bb
                if rs.pose != .ride && !boogie {
                    drawSurfer(sf, x, y, h, .sit, Int((t * 0.8 + sf.x0).rounded(.down)), 1)
                    continue
                }
                if boogie {
                    let fr = Int((t * 4 + sf.x0).rounded(.down))
                    for (dx, dy, p) in swimLooks.pixels(.board, heading: h, frame: fr) {
                        let (c, a) = SwimSprite.colour(p, skin: sf.skin, hair: sf.hair, suit: sf.suit, board: sf.board)
                        plotW(Num.round(x) + Double(dx), Num.round(y) + Double(dy), c, a)
                    }
                    let tf = (t * 10).rounded(.down), fx = cos(h), fy = sin(h)
                    for k in 2..<7 {
                        let j = (Noise.hash2(Double(k), tf, 3) - 0.5) * (1 + Double(k) * 0.4)
                        if rs.pose == .ride { plotF(x - fx * Double(k) - fy * j, y - fy * Double(k) + fx * j, foam, (0.95 - Double(k) * 0.1) * (0.5 + 0.5 * rs.crest)) }
                    }
                    continue
                }
                drawSurfer(sf, x, y, h, .ride, Int((t * 2.5 + sf.x0).rounded(.down)), -dir)
                // whitewater off the tail, and a fan of spray thrown out of each hard turn
                let fx = cos(h), fy = sin(h), L = (sf.long ? SurferBoard.long : .short).len / 2, tx = x - fx * L, ty = y - fy * L
                let tf = (t * 10).rounded(.down), wash = 0.4 + 0.6 * rs.crest
                for k in 1..<7 {
                    let j = (Noise.hash2(Double(k), tf, 2) - 0.5) * (0.6 + Double(k) * 0.35)
                    plotF(tx - fx * Double(k) - fy * j, ty - fy * Double(k) + fx * j, foam, (0.95 - Double(k) * 0.1) * wash)
                }
                if rs.crest > 0.5 && abs(cos(phi)) > 0.75 {
                    let side = -dir * sgn(cos(phi))
                    for k in 0..<5 {
                        let r = 1.2 + Noise.hash2(Double(k), tf, 4) * 2.5, back = Noise.hash2(tf, Double(k), 5) * 2
                        plotF(tx - fx * back - fy * side * r, ty - fy * back + fx * side * r, foam, 0.85)
                    }
                }
            } else {
                // waiting beyond the break: sitting up facing the sea, and lying down to paddle when they move
                let at = surferAt(fi, t), pose = Lineup.pose(t * 0.2 + sf.ph, t * 0.13 + sf.ph, sin(t * 0.7 + sf.ph)), h = pose.h
                let L = (sf.long ? SurferBoard.long : .short).len / 2, fx = cos(h), fy = sin(h)
                let cx = at.x - fx * L, cy = at.y - fy * L
                if pose.paddle {
                    let fr = Int((t * 4 + sf.ph).rounded(.down))
                    drawSurfer(sf, cx, cy, h, .paddle, fr, 1)
                    // a splash where each hand goes in, and a little wake off the tail
                    if fr & 1 == 0 {
                        let s = fr & 2 == 0 ? -1.0 : 1.0, hu = L * 0.15 + 2.2
                        plotF(cx + fx * hu - fy * s * 2.2, cy + fy * hu + fx * s * 2.2, foam, 0.7)
                    }
                    plotF(cx - fx * (L + 1), cy - fy * (L + 1), foam, 0.5)
                } else {
                    drawSurfer(sf, cx, cy, h, .sit, Int((t * 0.8 + sf.ph).rounded(.down)), 1)
                }
            }
        }
        for pg in penguins where pg.swim {
            own("penguin")
            let x = pg.x + sin(t * 0.6 + pg.ph) * 10, y = pg.y + cos(t * 0.5 + pg.ph) * 3
            plotW(x, y, RGB(20, 22, 28)); plotW(x + 1, y, RGB(230, 230, 226)); plotW(x - 1, y, foam, 0.6); plotW(x - 2, y, foam, 0.4)
        }

        // --- boats ---
        func drawShape(_ cx: Double, _ cy: Double, _ ang: Double, _ rad: Double, _ onWater: Bool, _ colorAt: (Double, Double) -> RGB?) {
            let ca = cos(ang), sa = sin(ang)
            var yy = (cy - rad).rounded(.down)
            while yy <= cy + rad {
                var xx = (cx - rad).rounded(.down)
                while xx <= cx + rad {
                    let dx = xx - cx, dy = yy - cy, uu = dx * ca + dy * sa, v = -dx * sa + dy * ca
                    if let c = colorAt(uu, v) { if onWater { plotW(xx, yy, c) } else { plot(xx, yy, c) } }
                    xx += 1
                }
                yy += 1
            }
        }
        func hullW(_ uu: Double, _ L: Double, _ Bm: Double, _ bow: Double = 0.45) -> Double {
            let un = uu / (L / 2)
            if un < -1 || un > 1 { return -1 }
            let q = (un - bow) / (1 - bow)
            return Bm / 2 * (un > bow ? max(0, 1 - q * q).squareRoot() : (un < -0.9 ? 0.85 : 1))
        }
        func wake(_ x: Double, _ y: Double, _ ang: Double, _ L: Double, _ spread: Double = 0.28, _ len: Double = 26, beam: Double = 3) {
            let ca = cos(ang), sa = sin(ang)
            for sg in [-1.0, 1.0] {
                // the bow wave, peeling off either side of the stem
                for k in 0..<3 {
                    let K = Double(k), uu = L / 2 - 0.5 - K * 1.3, v = sg * (0.8 + K * 0.9 + beam * 0.1 * K)
                    if Noise.hash2(K + sg * 3, (t * 5).rounded(.down), 9) < 0.8 { plotF(x + uu * ca - v * sa, y + uu * sa + v * ca, foam, 0.75 - K * 0.15) }
                }
                var k = 0.0
                while k < len {
                    if Noise.hash2(Num.round(k * 3), (t * 6).rounded(.down), sg + 7) < 0.55 {
                        let uu = -L / 2 - k, v = sg * (max(1.5, beam * 0.4) + k * spread)
                        plotF(x + uu * ca - v * sa, y + uu * sa + v * ca, foam, 0.8 * (1 - k / len))
                    }
                    k += 0.7
                }
            }
            for k in 0..<8 {
                let uu = -L / 2 - Noise.hash2(Double(k), (t * 8).rounded(.down), 5) * 6, v = (Noise.hash2((t * 8).rounded(.down), Double(k), 6) - 0.5) * 2
                plotF(x + uu * ca - v * sa, y + uu * sa + v * ca, foam, 0.7)
            }
        }
        // a shadow on the open water, never over anything already drawn there (the boat casting it least of all)
        let boatShade = 0.3 * AMT / 0.4
        func plotS(_ x0: Double, _ y0: Double, _ a: Double) {
            let x = Num.round(x0), y = Num.round(y0)
            if x < 0 || y < 0 || x >= Wd || y >= Hd { return }
            let i = Int(y) * W + Int(x)
            if T[i] != 0 || over[i] != 0 || LAY.buf[i] != 0 { return }
            LAY.put(i, SHADOW, a)
        }
        // where the shadow of something h high falls (h in the units of the sun's shadow vector), kept to a
        // length that still reads as the boat's own when the sun is low
        func castBy(_ h: Double) -> P2 {
            let len = (SVd.x * SVd.x + SVd.y * SVd.y).squareRoot() * h, cap = 6 + h * 4
            let k = len > cap ? cap / len : 1
            return P2(SVd.x * h * k, SVd.y * h * k)
        }
        // every pixel inside the triangle a, b, c (sampled at pixel centres, a little generously so a thin one still shows)
        func fillTri(_ a: P2, _ b: P2, _ c: P2, _ put: (Double, Double) -> Void) {
            let d = (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
            if abs(d) < 0.01 { return }
            var yy = min(a.y, b.y, c.y).rounded(.down)
            while yy <= max(a.y, b.y, c.y).rounded(.up) {
                var xx = min(a.x, b.x, c.x).rounded(.down)
                while xx <= max(a.x, b.x, c.x).rounded(.up) {
                    let l1 = ((b.y - c.y) * (xx - c.x) + (c.x - b.x) * (yy - c.y)) / d
                    let l2 = ((c.y - a.y) * (xx - c.x) + (a.x - c.x) * (yy - c.y)) / d
                    if l1 >= -0.08 && l2 >= -0.08 && 1 - l1 - l2 >= -0.08 { put(xx, yy) }
                    xx += 1
                }
                yy += 1
            }
        }
        // the shadow of a bare mast at deck point (u, 0), h high
        func mastShadow(_ x: Double, _ y: Double, _ ang: Double, _ u: Double, _ h: Double) {
            let top = castBy(h), low = castBy(0.4), F = P2(x + u * cos(ang), y + u * sin(ang))
            var k = 0.0
            while k <= 1 { plotS(F.x + low.x + (top.x - low.x) * k, F.y + low.y + (top.y - low.y) * k, boatShade * 0.7); k += 0.06 }
        }
        /// A sail seen from above: a thin curve of cloth from the mast at deck point `foot` to the clew, bellied
        /// out to leeward (`side`), standing `h` high, so its shadow is a long triangle on the water. Points are
        /// on the boat's deck (u along it, v across).
        func sail(_ x: Double, _ y: Double, _ ang: Double, foot: P2, clew: P2, side: Double, h: Double, cloth: RGB, belly: Double = 0.24) {
            let ca = cos(ang), sa = sin(ang)
            func at(_ p: P2) -> P2 { P2(x + p.x * ca - p.y * sa, y + p.x * sa + p.y * ca) }
            let F = at(foot), C = at(clew)
            // the shadow: mast foot, masthead and clew, each where the sun puts it
            let top = castBy(h), low = castBy(0.35)
            fillTri(P2(F.x + low.x, F.y + low.y), P2(F.x + top.x, F.y + top.y), P2(C.x + low.x, C.y + low.y)) { plotS($0, $1, boatShade * 0.6) }
            // the cloth, curving out to leeward, lit along the luff and greying toward the leech
            let du = clew.x - foot.x, dv = clew.y - foot.y, chord = (du * du + dv * dv).squareRoot()
            if chord < 0.5 { return }
            var nu = -dv / chord, nv = du / chord
            if nv * side < 0 { nu = -nu; nv = -nv }
            // filled from the boom out to the belly: a crescent, lit on its windward face, its leeward edge in its
            // own shade (which is what shows the cloth standing up off a pale deck)
            let lit = Colour.mix(cloth, WHITE, 0.3), shade = Colour.mix(cloth, RGB(120, 132, 150), 0.42)
            var k = 0.0
            while k <= 1.0001 {
                let bow = 4 * k * (1 - k) * belly * chord * (k < 0.35 ? 1 : 1 - (k - 0.35) * 0.5)
                // the boom under its foot, the one dark line that sets the cloth off a pale deck
                if k > 0.08 { let B = at(P2(foot.x + du * k - nu * 0.5, foot.y + dv * k - nv * 0.5)); plotW(B.x, B.y, RGB(96, 100, 108)) }
                var w = 0.0
                while w <= bow + 0.9 {
                    let pu = foot.x + du * k + nu * w, pv = foot.y + dv * k + nv * w
                    let P = at(P2(pu, pv))
                    plotW(P.x, P.y, w > bow - 0.1 && k > 0.06 ? shade : w < 0.6 && k < 0.7 ? lit : k > 0.88 ? Colour.mix(cloth, shade, 0.5) : cloth)
                    w += 0.45
                }
                k += 0.4 / max(1, chord)
            }
            plotW(F.x, F.y, RGB(70, 72, 78))
        }
        /// someone standing on a board at deck point (u, 0), facing along it, and the shadow they cast
        func standUp(_ x: Double, _ y: Double, _ ang: Double, _ u: Double, shirt: RGB, skin: RGB, hair: RGB, tall: Double = 1) {
            let cx = Num.round(x + u * cos(ang)), cy = Num.round(y + u * sin(ang))
            for (dx, dy, p) in walkLooks.person(heading: ang, frame: 1, small: false, carrying: false) {
                plotW(cx + Double(dx), cy + Double(dy), p == .hair ? hair : p == .shirt ? shirt : skin)
            }
            Shadows.standing(cx, cy, sv: P2(SVd.x, SVd.y), amt: AMT, tall: tall) { plotS($0, $1, $3) }
        }
        var navLights: [(Double, Double, String)] = []
        for b in boats {
            if b.skip { continue }
            if !b.anchored {
                // boats keep a daily schedule; they only appear or leave while off screen
                let bx = wrapX(b.x0 + b.vx * t), offscreen = bx < -30 || bx > Wd + 30, want = boatActive(b.type, live.hour)
                if b.on == nil || offscreen { b.on = want }
                if b.on != true { continue }
            }
            var x: Double, y: Double, ang = b.ang, moving = false
            if b.anchored {
                x = b.x; y = b.y + (b.beached ? 0 : sin(t * 1.2 + b.ph) * 0.3)
                if !b.beached { ang = b.ang + sin(t * 0.3 + b.ph) * 0.05 }
            } else { x = wrapX(b.x0 + b.vx * t); y = courses[b.course].at(x); moving = true }
            let ty = b.type, onW = !b.beached
            own("boat:\(ty)", b.beached ? 0 : 1)
            if !moving && !b.beached && Noise.hash2((t * 2).rounded(.down), Double(Num.i32(b.ph * 100)), 1) < 0.3 {
                let L = BOATLEN[ty] ?? 10
                plotF(x + cos(ang) * L / 2, y + sin(ang) * L / 2, foam, 0.5)
            }
            let rad = (BOATLEN[ty] ?? 12) / 2 + 8
            let people = b.people
            var fn: ((Double, Double) -> RGB?)? = nil
            // what's drawn after the hull: the sails (with their shadows) and anyone standing up
            var after: (() -> Void)? = nil
            // how high the hull stands out of the water, for its shadow
            var freeboard = 0.3
            // the side the wind fills the sails from: one wind for the whole bay, so every boom swings the same way on screen
            let lee: Double = cos(ang) >= 0 ? 1 : -1
            switch ty {
            case "sailboat":
                let L = 18.0, Bm = 5.0
                freeboard = 0.5
                let mast = L * 0.15, swing = sin(t * 0.4 + b.ph) * 0.06
                after = {
                    if moving {
                        // main and jib, the boom well out
                        let boom = 0.72 + swing
                        sail(x, y, ang, foot: P2(mast, 0), clew: P2(mast - L * 0.4 * cos(boom), lee * L * 0.4 * sin(boom)), side: lee, h: 4.2, cloth: RGB(250, 249, 244), belly: 0.24)
                        sail(x, y, ang, foot: P2(L * 0.47, 0), clew: P2(mast - 0.8, lee * 1.8), side: lee, h: 3.2, cloth: RGB(244, 244, 240), belly: 0.26)
                    } else { mastShadow(x, y, ang, mast, 4.2) }
                }
                fn = { u, v in
                    // at anchor: the main furled along the boom under its blue cover
                    if !moving && u < L * 0.15 && u > -L * 0.32 && abs(v) < 0.6 { return u > L * 0.13 ? RGB(70, 72, 78) : RGB(40, 70, 120) }
                    let hw = hullW(u, L, Bm); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 { return v > 0 ? RGB(206, 210, 216) : RGB(246, 246, 242) }
                    if u > -L * 0.42 && u < -L * 0.2 { return RGB(120, 92, 64) }
                    if u > -L * 0.18 && u < L * 0.1 && abs(v) < hw - 1.4 { return abs(u) < 0.6 ? RGB(70, 90, 110) : RGB(238, 238, 234) }
                    if abs(u - L * 0.15) < 0.6 && abs(v) < 0.6 { return RGB(80, 80, 80) }
                    return RGB(198, 158, 108)
                }
            case "yacht":
                let L = 30.0, Bm = 8.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.35); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 { return v > 0 ? RGB(200, 204, 212) : RGB(248, 248, 246) }
                    if u > -L * 0.38 && u < L * 0.18 && abs(v) < hw - 1.5 {
                        if u > L * 0.08 { return RGB(40, 52, 66) }
                        if u < -L * 0.25 { return abs(v) < 1 ? RGB(60, 120, 180) : RGB(236, 236, 232) }
                        return abs(v) < hw - 2.5 ? RGB(228, 230, 232) : RGB(190, 196, 204)
                    }
                    if u <= -L * 0.38 { return RGB(190, 150, 104) }
                    return RGB(206, 168, 118)
                }
            case "catamaran":
                let L = 32.0, off = 4.0
                freeboard = 0.6
                let swing = sin(t * 0.35 + b.ph) * 0.5
                after = {
                    if moving {
                        sail(x, y, ang, foot: P2(L * 0.08, 0), clew: P2(L * 0.08 - L * 0.3, lee * (7.4 + swing)), side: lee, h: 6.5, cloth: RGB(250, 249, 244), belly: 0.2)
                        sail(x, y, ang, foot: P2(L * 0.4, 0), clew: P2(L * 0.14, lee * 3), side: lee, h: 5, cloth: RGB(246, 246, 242), belly: 0.26)
                    } else { mastShadow(x, y, ang, L * 0.08, 6.5) }
                }
                fn = { u, v in
                    if abs(u - L * 0.08) < 0.6 && abs(v) < 0.6 { return RGB(70, 72, 78) }
                    if !moving && u < L * 0.08 && u > -L * 0.34 && abs(v) < 0.6 { return RGB(214, 214, 208) }
                    // (each hull, left then right; this runs for every pixel, so no array to step through)
                    for sg in stride(from: -1.0, through: 1.0, by: 2.0) { let hw = hullW(u, L, 2.6, 0.6); if hw >= 0 && abs(v - sg * off) <= hw { return (v - sg * off) > hw * 0.3 ? RGB(200, 204, 210) : RGB(246, 246, 242) } }
                    if abs(u) > L / 2 || abs(v) >= off { return nil }
                    if u > 0 && u < L * 0.38 { return Num.mod(Num.round(u) + Num.round(v), 2) != 0 ? RGB(70, 82, 92) : RGB(110, 124, 134) }
                    if u <= 0 && u > -L * 0.42 {
                        let k = Num.round(u * 0.8) + Num.round(v)
                        return (abs(v) < off - 1 && abs(u + L * 0.2) < L * 0.18 && Num.mod(k, 5) == 0) ? people[Int(Num.mod(abs(k), Double(people.count)))] : RGB(234, 230, 222)
                    }
                    return nil
                }
            case "canoe":
                let L = 28.0, ama = -6.0
                fn = { u, v in
                    let un = u / (L / 2)
                    if abs(un) <= 1 {
                        let tp = 1 - un * un * un * un
                        if abs(v) <= tp * 1.2 {
                            for k in 0..<6 {
                                let pu = -L * 0.36 + Double(k) * L * 0.144
                                if abs(u - pu) < 0.6 && abs(v) < 0.6 { return HAIR[k % HAIR.count] }
                                if abs(u - pu + 1) < 0.6 && abs(v) < 0.6 { return people[k % people.count] }
                            }
                            return v < -0.4 * tp ? RGB(201, 162, 90) : RGB(138, 58, 38)
                        }
                    }
                    if abs(v - ama) < 0.6 && abs(u) < L * 0.3 { return RGB(233, 217, 176) }
                    if (abs(u - L * 0.18) < 0.5 || abs(u + L * 0.18) < 0.5) && v >= ama && v <= 0 { return RGB(107, 74, 46) }
                    return nil
                }
                if moving && sin(t * 5) > 0.4 {
                    for k in 0..<6 { let pu = -L * 0.36 + Double(k) * L * 0.144 - sin(t * 5) * 2; plotF(x + pu * cos(ang) - 2 * sin(ang), y + pu * sin(ang) + 2 * cos(ang), foam, 0.85) }
                }
            case "longtail":
                let L = 24.0, Bm = 3.6
                fn = { u, v in
                    if u < -L / 2 && u > -L / 2 - 6 && abs(v) < 0.6 { return RGB(60, 60, 60) }
                    let hw = hullW(u, L, Bm, 0.3)
                    if hw < 0 || abs(v) > hw {
                        if u > L / 2 - 1 && u < L / 2 + 2 && abs(v) < 1.5 && Noise.hash2(Num.round(u), Num.round(v), (t * 6).rounded(.down)) < 0.6 {
                            let pick = Int((Noise.hash2(Num.round(u), Num.round(v), 2) * 3).rounded(.down))
                            return pick == 0 ? b.c1 : pick == 1 ? b.c2 : RGB(250, 220, 60)
                        }
                        return nil
                    }
                    if u > -L * 0.25 && u < L * 0.15 { return Num.mod(Num.round(u), 3) == 0 ? Colour.mix(b.c3, BLACK, 0.2) : b.c3 }
                    return abs(v) > hw - 1 ? RGB(120, 82, 50) : RGB(160, 116, 72)
                }
                if moving { for k in 0..<6 { plotF(x - (L / 2 + 6 + Double(k)) * cos(ang) + (Noise.hash2(Double(k), (t * 10).rounded(.down), 1) - 0.5) * 2, y - (L / 2 + 6 + Double(k)) * sin(ang), foam, 0.8) } }
            case "panga":
                let L = 16.0, Bm = 5.0
                fn = { u, v in
                    if u < -L / 2 && u > -L / 2 - 2 && abs(v) < 1 { return RGB(40, 40, 44) }
                    let hw = hullW(u, L, Bm, 0.4); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 { return RGB(60, 110, 180) }
                    if Num.mod(abs(u), 4) < 0.7 { return RGB(230, 230, 226) }
                    if abs(u + L * 0.3) < 0.8 && abs(v) < 0.8 { return b.skin }
                    if abs(u + L * 0.3 + 1) < 0.8 && abs(v) < 0.8 { return people[0] }
                    return RGB(180, 214, 226)
                }
            case "caique":
                let L = 14.0, Bm = 5.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.35); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 { let pick = Int(Num.mod(b.ph * 10, 3).rounded(.down)); return pick == 0 ? b.c1 : pick == 1 ? RGB(44, 96, 182) : RGB(200, 50, 40) }
                    if u < -L * 0.15 && u > -L * 0.45 && abs(v) < hw - 1.2 { return RGB(244, 242, 236) }
                    return RGB(196, 150, 96)
                }
            case "dhoni":
                let L = 26.0, Bm = 6.0
                fn = { u, v in
                    if u > L / 2 && u < L / 2 + 4 && abs(v) < 0.5 { return RGB(130, 90, 50) }
                    let hw = hullW(u, L, Bm, 0.4); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 { return RGB(118, 80, 46) }
                    if u > -L * 0.4 && u < L * 0.25 { return abs(v) < 0.6 ? RGB(220, 216, 206) : RGB(246, 244, 238) }
                    return RGB(168, 124, 78)
                }
            case "rowboat":
                let L = 9.0, Bm = 4.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.3)
                    if hw < 0 || abs(v) > hw {
                        if abs(u) < 0.6 && abs(v) < hw + 4 && abs(v) > hw && sin(t * 2 + b.ph) > 0 { return RGB(150, 110, 70) }
                        return nil
                    }
                    if abs(v) > hw - 1 { return b.c1 * 0.8 }
                    if abs(u) < 0.6 && abs(v) < 0.6 { return b.skin }
                    return RGB(176, 132, 86)
                }
            case "kayak":
                let L = 9.0, Bm = 2.2
                let pside: Double = Num.mod((t * 1.2 + b.ph).rounded(.down), 2) != 0 ? 1 : -1
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.2)
                    // the paddle across them, rocking: the blade going in reaches forward, the other comes up behind
                    if abs(v) > max(0, hw) && abs(v) < 3.6 && abs(u - 0.3 - pside * v * 0.28) < 0.55 { return abs(v) > 2.5 ? Colour.mix(b.c2, BLACK, 0.2) : RGB(60, 60, 64) }
                    if hw < 0 || abs(v) > hw { return nil }
                    if abs(u) < 0.7 { return b.skin }
                    if abs(u + 1) < 0.7 { return people[0] }
                    return b.c1
                }
                if moving { plotF(x - pside * 3.5 * sin(ang), y + pside * 3.5 * cos(ang), foam, 0.8) }
            case "sup":
                let L = 12.0, Bm = 2.6
                let side: Double = Num.mod((t * 0.9 + b.ph).rounded(.down), 2) != 0 ? 1 : -1
                // the blade goes in ahead and is drawn back along the board
                let stroke = Num.mod(t * 0.9 + b.ph, 1), pu = 2.2 - stroke * 3.5
                fn = { u, v in
                    if moving && abs(u - pu) < 0.6 && v * side > 1.4 && v * side < 2.6 { return RGB(50, 44, 38) }
                    let hw = hullW(u, L, Bm, 0.3); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) < 0.5 && u > L * 0.3 { return b.c1 }
                    return abs(v) > hw - 0.6 ? RGB(214, 216, 220) : RGB(246, 246, 240)
                }
                after = { standUp(x, y, ang, -0.5, shirt: people[0], skin: b.skin, hair: HAIR[Int(Num.mod(b.ph * 7, Double(HAIR.count)))]) }
            case "jetski":
                let L = 6.0, Bm = 3.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.3); if hw < 0 || abs(v) > hw { return nil }
                    if abs(u) < 0.8 && abs(v) < 0.8 { return people[0] }
                    return u > 1 ? b.c1 : RGB(240, 240, 236)
                }
                if moving {
                    for k in 0..<14 {
                        let K = Double(k)
                        plotF(x - (4 + K) * cos(ang) + (Noise.hash2(K, (t * 12).rounded(.down), 3) - 0.5) * K * 0.3, y - (4 + K) * sin(ang) + (Noise.hash2((t * 12).rounded(.down), K, 4) - 0.5) * K * 0.3, foam, 0.9)
                    }
                }
            case "rib":
                let L = 8.0, Bm = 4.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.3); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 || u > L / 2 - 1.5 { return RGB(232, 90, 40) }
                    if abs(u) < 0.8 && abs(v) < 0.8 { return RGB(242, 200, 64) }
                    return RGB(50, 52, 58)
                }
            case "trawler":
                let L = 22.0, Bm = 7.0
                fn = { u, v in
                    if abs(u) < 0.6 && abs(v) < 10 && abs(v) > Bm / 2 { return RGB(70, 70, 70) }
                    let hw = hullW(u, L, Bm, 0.4); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 { return RGB(40, 70, 120) }
                    if u > -L * 0.05 && u < L * 0.25 && abs(v) < hw - 1.2 { return u > L * 0.18 ? RGB(40, 50, 60) : RGB(240, 240, 236) }
                    return RGB(150, 150, 140)
                }
            case "ship":
                let L = 60.0, Bm = 13.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.55); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1.2 { return RGB(150, 40, 34) }
                    if u > -L * 0.42 && u < L * 0.05 && abs(v) < hw - 2 {
                        if u > -L * 0.02 { return RGB(40, 50, 62) }
                        return (Num.mod(Num.round(u), 4) == 0 && abs(v) > hw - 3.5) ? RGB(60, 70, 84) : RGB(238, 238, 234)
                    }
                    if u > L * 0.05 && u < L * 0.4 && abs(v) < 1 { return RGB(200, 200, 196) }
                    return RGB(74, 84, 96)
                }
            case "zodiac":
                let L = 8.0, Bm = 4.0
                fn = { u, v in
                    let hw = hullW(u, L, Bm, 0.3); if hw < 0 || abs(v) > hw { return nil }
                    if abs(v) > hw - 1 || u > L / 2 - 1.5 { return RGB(70, 72, 78) }
                    if abs(u) < 2.5 && abs(v) < 1 { return Num.mod(Num.round(u), 2) != 0 ? RGB(240, 110, 40) : RGB(230, 90, 30) }
                    return RGB(40, 42, 46)
                }
            case "seaplane", "seaplaneDock":
                let L = 20.0
                fn = { u, v in
                    if abs(u - L * 0.1) < 1.6 && abs(v) < 13 { return abs(v) > 11 ? RGB(200, 50, 40) : RGB(244, 244, 240) }
                    if abs(u + L * 0.42) < 1 && abs(v) < 4 { return RGB(244, 244, 240) }
                    if abs(u) <= L / 2 && abs(v) < 1.3 * (u > L * 0.4 ? (L / 2 - u) / (L * 0.1) : 1) { return abs(v) < 0.5 ? RGB(44, 96, 182) : RGB(240, 240, 236) }
                    if abs(u) < L * 0.4 && abs(abs(v) - 4) < 0.8 { return RGB(200, 204, 210) }
                    if u > L / 2 && u < L / 2 + 1.5 && abs(v) < 3 && moving { return Colour.bay(Num.round(u * 3), Num.round(v * 3) + (t * 20).rounded(.down)) < 0.4 ? RGB(160, 160, 160) : nil }
                    return nil
                }
            case "windsurf":
                let L = 8.0, pump = sin(t * 1.3 + b.ph) * 0.5
                fn = { u, v in
                    let hw = hullW(u, L, 2, 0.3); if hw < 0 || abs(v) > hw { return nil }
                    return abs(v) < 0.5 && u > 1.5 ? b.c2 : RGB(246, 246, 242)
                }
                after = {
                    // the rider leans back on the boom, the sail raked back and filled out to leeward
                    sail(x, y, ang, foot: P2(1.2, 0), clew: P2(-3.4, lee * (2.2 + pump)), side: lee, h: 2.4, cloth: b.c1, belly: 0.3)
                    standUp(x, y, ang, -1.2, shirt: b.people[0], skin: b.skin, hair: HAIR[Int(Num.mod(b.ph * 7, Double(HAIR.count)))], tall: 0.9)
                }
                if moving { for k in 0..<8 { let K = Double(k); plotF(x - (4 + K) * cos(ang) + (Noise.hash2(K, (t * 10).rounded(.down), 5) - 0.5) * 1.5, y - (4 + K) * sin(ang), foam, 0.8) } }
            case "kitesurf":
                let L = 5.0
                fn = { u, v in
                    let hw = hullW(u, L, 1.6, 0.3); if hw < 0 || abs(v) > hw { return nil }
                    return b.c2
                }
                after = { standUp(x, y, ang, 0, shirt: b.people[0], skin: b.skin, hair: HAIR[Int(Num.mod(b.ph * 7, Double(HAIR.count)))], tall: 0.9) }
                if moving { for k in 0..<10 { let K = Double(k); plotF(x - (3 + K) * cos(ang) + (Noise.hash2(K, (t * 12).rounded(.down), 6) - 0.5) * K * 0.25, y - (3 + K) * sin(ang), foam, 0.85) } }
                // the kite flies up-wind and ahead, on two lines (in the air, over anything)
                let rider = who
                who = -1
                let kx = x + cos(ang) * 10 + sin(t * 0.8 + b.ph) * 3, ky = y - 22 + cos(t * 0.6 + b.ph) * 2
                for j in 1..<14 { plot(x + (kx - x) * Double(j) / 14, y + (ky - y) * Double(j) / 14, RGB(230, 230, 230), 0.35) }
                for a in -4...4 {
                    let yy = ky + Double(a * a) * 0.18
                    plot(kx + Double(a), yy, abs(a) > 2 ? b.c1 : Colour.mix(b.c1, WHITE, 0.3)); plot(kx + Double(a), yy - 1, Colour.mix(b.c1, BLACK, 0.2))
                }
                airShadow(kx, ky, Scene.ALT.kite) { plot($0, $1, SHADOW, $2) }
                who = rider
            default: break
            }
            guard let f = fn else { continue }
            drawShape(x, y, ang, rad, onW, f)
            if onW {
                // the hull's shadow on the water beside it, where the sun puts it
                let o = castBy(freeboard), ca = cos(ang), sa = sin(ang)
                if abs(o.x) + abs(o.y) >= 0.5 {
                    var yy = (y + o.y - rad).rounded(.down)
                    while yy <= y + o.y + rad {
                        var xx = (x + o.x - rad).rounded(.down)
                        while xx <= x + o.x + rad {
                            let dx = xx - o.x - x, dy = yy - o.y - y
                            if f(dx * ca + dy * sa, -dx * sa + dy * ca) != nil { plotS(xx, yy, boatShade) }
                            xx += 1
                        }
                        yy += 1
                    }
                }
            }
            after?()
            if moving && ty != "seaplane" {
                let beam: Double = ty == "catamaran" ? 10 : ty == "yacht" || ty == "trawler" ? 7 : ty == "sailboat" || ty == "panga" ? 5 : ty == "ship" ? 13 : 2.5
                wake(x, y, ang, BOATLEN[ty] ?? 10, ty == "jetski" || ty == "rib" ? 0.4 : 0.28, ty == "yacht" || ty == "ship" ? 34 : ty == "jetski" ? 18 : 22, beam: beam)
            }
            if lightsOn && !b.beached { let L = BOATLEN[ty] ?? 10; navLights.append((x + cos(ang) * L * 0.35, y + sin(ang) * L * 0.35, ty)) }
        }

        // --- land life ---
        let carVis = Colour.clamp(0.2 + live.crowd, 0.15, 1), nCars = cars.count
        // cars and strollers move on together, taking turns where their ways meet
        // (but for those the happenings have taken off the road, to park at the kerb)
        // (who wants to be out, worked out before the step: asked of each one inside it, it cost more than the step)
        if let tr = traffic {
            let walkersWant = live.walkers
            var want = [Bool](repeating: false, count: tr.agents.count)
            for i in want.indices { want[i] = (i < nCars ? !(cars[i].vis > carVis) : !(strollers[i - nCars].vis > walkersWant)) && !(hp?.holds(i) ?? false) }
            tr.step(t) { want[$0] }
        }
        for ci in 0..<cars.count {
            carState[ci].on = false
            let car = cars[ci]
            guard let tr = traffic, tr.agents[ci].active else { continue }
            own("car", 0)
            let (x, y, ux, uy) = tr.pose(of: ci)
            if x < -6 || y < -6 || x > Wd + 6 || y > Hd + 6 { continue }
            var uu = -3.0
            while uu <= 3 { plot(x + ux * uu + 1, y + uy * uu + 1, SHADOW, 0.25 * AMT / 0.4); uu += 0.5 }
            uu = -3
            while uu <= 3 {
                var v = -1.2
                while v <= 1.2 {
                    var c = car.c
                    if uu > 0.8 && uu < 1.9 { c = RGB(44, 54, 68) } else if uu < -1.7 && uu > -2.6 { c = RGB(58, 68, 82) } else if abs(v) < 0.4 && uu > -1.7 && uu <= 0.8 { c = Colour.mix(car.c, WHITE, 0.14) }
                    plot(x + ux * uu - uy * v, y + uy * uu + ux * v, c)
                    v += 0.6
                }
                uu += 0.5
            }
            carState[ci] = (true, x, y, ux, uy)
        }
        for (si, sp) in strollers.enumerated() {
            guard let tr = traffic, tr.agents[nCars + si].active else { continue }
            own("stroller", 0)
            let (x, y, _, _) = tr.pose(of: nCars + si)
            if x < 0 || y < 0 || x >= Wd || y >= Hd { continue }
            let step = Num.mod((t * 4 + sp.s0).rounded(.down), 2) != 0
            plot(x, y - 1, sp.hair); plot(x, y, sp.shirt); plot(x + (step ? -1 : 1), y, sp.skin, 0.8); plot(x, y + 1, sp.skin, step ? 1 : 0.6)
        }
        // things that happen now and then: people coming and going, their cars parking and pulling out
        // (whatever opacity a happening works out, it's kept to 0...1, and nothing's drawn at 0)
        let pens = Pens(plot: { if $3 > 0 { plot($0, $1, $2, min(1, $3)) } }, plotW: { if $3 > 0 { plotW($0, $1, $2, min(1, $3)) } },
                        towel: { x, y, c, a in let X = Num.round(x), Y = Num.round(y); if a > 0 && X >= 0 && Y >= 0 && X < Wd && Y < Hd { gp.towels.put(Int(Y) * self.W + Int(X), c, min(1, a)) } },
                        own: { own($0, 0) }, free: { who = -1 },
                        glow: { x, y, c, a in let X = Num.round(x), Y = Num.round(y); if a > 0 && X >= 0 && Y >= 0 && X < Wd && Y < Hd { gp.lights.put(Int(Y) * self.W + Int(X), c, min(1, a)) } })
        if let hp {
            hp.step(t, live)
            hp.draw(t, pens)
        }
        for (bi, tb) in baskers.enumerated() {
            own("basking turtle", 0)
            let ca = cos(tb.ang), sa = sin(tb.ang), breath = sin(t * 0.25 + tb.ph) > 0.92 ? 0.6 : 0
            for yy in -5...5 { for xx in -5...5 {
                let a = Double(xx) * ca + Double(yy) * sa, b2 = -Double(xx) * sa + Double(yy) * ca, sh = (a / 2.8) * (a / 2.8) + (b2 / 2.2) * (b2 / 2.2)
                var c: RGB? = nil
                if sh < 1 { c = sh < 0.25 ? RGB(150, 128, 78) : Num.mod(Num.round(a) + Num.round(b2), 2) != 0 ? RGB(116, 96, 58) : RGB(96, 80, 48) }
                else if a > 2.5 && a < 4.2 + breath && abs(b2) < 0.9 { c = RGB(150, 142, 108) }
                else if a > 0.3 && a < 1.8 && abs(b2) > 2 && abs(b2) < 3.8 { c = RGB(128, 120, 90) }
                else if a > -3.2 && a < -2 && abs(b2) > 1 && abs(b2) < 2.3 { c = RGB(128, 120, 90) }
                if let c { plot(tb.x + Double(xx), tb.y + Double(yy), c) }
            } }
            // the volunteer minding the rope (in the red shirt), by day
            if tb.rope && !night && live.crowd > 0.03 {
                plot(tb.x - 2, tb.y + 6, HAIR[Int(Num.mod(tb.ph * 10, Double(HAIR.count)))]); plot(tb.x - 2, tb.y + 7, RGB(204, 40, 40))
            }
            if let fans = tb.fans, hp?.visitShown(Visit(kind: 2, i: bi, k: 0)) ?? visible(fans.5) {
                let fx = tb.x + 7, fy = tb.y + 4
                plot(fx, fy, fans.2); plot(fx, fy + 1, fans.0); plot(fx + 3, fy + 1, HAIR[0]); plot(fx + 3, fy + 2, fans.3)
            }
        }
        // (those who come to the tents, the trucks and the turtles walk there: see SceneVisitors)
        for (ci, cp) in camps.enumerated() {
            // the tent, as far up as it is (it goes up when the family comes and down when they go)
            let up = hp?.tentUp(ci) ?? (visible(0.3) ? 1 : 0)
            if up > 0 {
                own("tent", 0)
                Scene.tent(cp.x, cp.y, cp.c, up, P2(SVd.x, SVd.y), AMT) { x, y, c, a in plot(x, y, c, a) }
            }
            own("campers", 0)
            for (k, p) in cp.ppl.enumerated() where hp?.visitShown(Visit(kind: 0, i: ci, k: k)) ?? visible(p.3) {
                let px = cp.x + [-2.0, 9, 3][k], py = cp.y + [3.0, 5, 9][k]
                plot(px, py, p.2); plot(px, py + 1, p.1); plot(px, py + 2, p.0)
            }
            if hp?.campOccupied(ci) ?? visible(0.3) {
                plot(cp.x + 9, cp.y + 1, cp.cooler); plot(cp.x + 10, cp.y + 1, cp.cooler)
                plot(cp.x + 9, cp.y + 2, Colour.mix(cp.cooler, BLACK, 0.2)); plot(cp.x + 10, cp.y + 2, Colour.mix(cp.cooler, BLACK, 0.2))
            }
        }
        // whoever's lying on the sun loungers
        for (si, st) in seats.enumerated() where hp?.visitShown(Visit(kind: 3, i: si, k: 0)) ?? (visible(st.vis) && !night) {
            own("sunbather", 0)
            let b = st.look
            plot(st.x + 1, st.y + 1, b.hair); plot(st.x + 1, st.y + 2, b.skin); plot(st.x + 1, st.y + 3, b.shirt); plot(st.x + 1, st.y + 4, b.skin); plot(st.x + 1, st.y + 5, b.skin)
        }
        for (ti, tr) in trucks.enumerated() {
            own("food truck queue", 0)
            for (k, p) in tr.q.enumerated() where (hp?.visitShown(Visit(kind: 1, i: ti, k: k)) ?? visible(p.3)) && !night {
                let px = tr.x + 7, py = tr.y + 4 + Double(k) * 2 + (k > 1 ? 1 : 0)
                let b = hp?.visitParty(Visit(kind: 1, i: ti, k: k)).first ?? Beachgoer(hair: p.2, skin: p.0, shirt: p.1)
                plot(px, py, b.hair); plot(px + 1, py, b.shirt)
            }
            // whoever's eating at the picnic table (they came from the queue, or brought theirs), and their food
            for k in 0..<2 where hp?.visitShown(Visit(kind: 4, i: ti, k: k)) ?? (visible(0.4) && !night) {
                own("diner", 0)
                let p = tr.q[k], b = hp?.visitParty(Visit(kind: 4, i: ti, k: k)).first ?? Beachgoer(hair: p.2, skin: p.0, shirt: p.1)
                let seat = Happenings.dinerSeat(tr, k), away = k == 0 ? -1.0 : 1.0
                plot(seat.x, seat.y + away, b.hair); plot(seat.x, seat.y, b.shirt)
                plot(seat.x + (k == 0 ? 1 : -1), seat.y - away, RGB(248, 246, 238))
            }
        }
        for ck in chickens where !night {
            own("chicken", 0)
            let peck: Double = sin(t * 3 + ck.ph) > 0.6 ? 1 : 0, x = ck.x + sin(t * 0.25 + ck.ph) * 3, y = ck.y + cos(t * 0.2 + ck.ph) * 2
            plot(x, y, ck.c); plot(x + 1, y, ck.c); plot(x - 1, y - 1, Colour.mix(ck.c, BLACK, 0.4)); plot(x + 2, y + peck, RGB(214, 40, 36))
        }
        drawFauna(t, live, plot: { plot($0, $1, $2, $3) }, plotW: { plotW($0, $1, $2, $3) }, own: { own($0, $1) }, free: { who = -1 })
        for (wi, wk) in walkers.enumerated() where walkerOn[wi] {
            let x = wrapX(wk.x0 + wk.vx * t), xi = Num.round(x)
            if xi < 0 || xi >= Wd { continue }
            // along the beach on its own course (where there's none, it's somewhere it can't be: not drawn)
            let y = wk.path ? wk.y : courses[wk.course].at(x)
            if y.isNaN { continue }
            let yi = Num.round(y)
            own("walker", wk.path ? 0 : 2)
            if yi < 0 || yi >= Hd { continue }
            if !wk.path && T[Int(yi) * W + Int(xi)] != 1 { continue }
            // facing along their course (up or down the sand with it), their dog trotting a few steps behind
            let dir = sgn(wk.vx)
            func along(_ x: Double) -> Double {
                if wk.path { return dir > 0 ? 0 : .pi }
                let a = courses[wk.course].at(x + dir), b = courses[wk.course].at(x - dir)
                return a.isNaN || b.isNaN ? (dir > 0 ? 0 : .pi) : atan2((a - b) / 2, dir)
            }
            let cx = Num.round(x), cy = Num.round(y) + 1
            // (a shadow isn't anything solid: nobody needs keeping out of it)
            who = -1
            Shadows.standing(cx, cy, sv: P2(SVd.x, SVd.y), amt: AMT) { plot($0, $1, $2, $3) }
            own("walker", wk.path ? 0 : 2)
            for (dx, dy, p) in walkLooks.person(heading: along(x), frame: Int((t * 5 + wk.x0).rounded(.down)), small: false, carrying: false) {
                plot(cx + Double(dx), cy + Double(dy), p == .hair ? wk.hair : p == .shirt ? wk.shirt : wk.skin)
            }
            if let dog = wk.dog {
                let gx = x - dir * 5 + sin(t * 3 + wk.x0) * 1.5, gy0 = wk.path ? wk.y : courses[wk.course].at(gx)
                let gy = (gy0.isNaN ? y : gy0) + 1, head = Colour.mix(dog, BLACK, 0.3)
                who = -1
                Shadows.standing(Num.round(gx), Num.round(gy), sv: P2(SVd.x, SVd.y), amt: AMT, tall: 0.45) { plot($0, $1, $2, $3) }
                own("walker", wk.path ? 0 : 2)
                for (dx, dy, p) in walkLooks.dog(heading: along(gx), wag: sin(t * 9 + wk.x0)) {
                    plot(Num.round(gx) + Double(dx), Num.round(gy) + Double(dy), p == .head ? head : dog)
                }
            }
        }
        for cb in crabs {
            own("crab", 2)
            let x = cb.x + sin(t * 0.8 + cb.ph) * 3, xi = Int(Colour.clamp(Num.round(x), 0, Wd - 1)), y = Double(shore[xi]) + cb.off
            let ri = Int(Num.round(y)) * W + xi
            if ri < 0 || ri >= N || T[ri] != 1 { continue }
            // ʻōhiki (ghost crabs): the colour of the sand, mostly in their burrows by day and out after dark
            if sin(t * 0.3 + cb.ph) > (live.lights > 0.3 ? -0.6 : 0.45) { plot(x, y, cb.c); plot(x + 1, y, Colour.mix(cb.c, BLACK, 0.18)) }
        }
        for pg in penguins where !pg.swim {
            own("penguin", 2)
            let x = pg.x + sin(t * 0.2 + pg.ph) * 3 * pg.vx, y = pg.y, w = Num.mod((t * 5 + pg.ph).rounded(.down), 2) != 0
            let xi = Int(Colour.clamp(Num.round(x), 0, Wd - 1)), yi = Int(Colour.clamp(Num.round(y), 0, Hd - 1))
            if T[yi * W + xi] == 0 { continue }
            plot(x, y, RGB(20, 22, 28)); plot(x, y + 1, RGB(20, 22, 28)); plot(x + 1, y, RGB(236, 236, 232)); plot(x + (w ? 1 : 0), y + 2, RGB(60, 60, 60))
        }
        for tt in tortoises {
            own("tortoise", 2)
            let x = tt.x + sin(t * 0.05 + tt.ph) * 6, y = tt.y
            for yy in -2...2 { for xx in -3...3 where Double(xx * xx) / 9 + Double(yy * yy) / 4 <= 1.1 {
                plot(x + Double(xx), y + Double(yy), (abs(xx) + abs(yy)) % 2 != 0 ? RGB(92, 80, 60) : RGB(120, 104, 78))
            } }
            plot(x + 4, y, RGB(130, 124, 108))
        }
        if let v = volley {
            own("volleyball", 0)
            for yy in 0..<12 { plot(v.x + 13, v.y + Double(yy), RGB(240, 240, 236)) }
            plot(v.x + 13, v.y - 1, RGB(80, 80, 80)); plot(v.x + 13, v.y + 12, RGB(80, 80, 80))
            let pos: [(Double, Double)] = [(4, 3), (6, 8), (20, 4), (22, 9)]
            for (k, p) in pos.enumerated() {
                let hop: Double = sin(t * 4 + Double(k)) > 0.7 ? -1 : 0
                plot(v.x + p.0, v.y + p.1 + hop, k < 2 ? v.cols[0] : v.cols[1]); plot(v.x + p.0, v.y + p.1 - 1 + hop, HAIR[k])
            }
            let bp = (sin(t * 1.5) + 1) / 2, bx = v.x + 5 + bp * 16, by = v.y + 6 - sin(bp * Double.pi) * 5
            plot(bx, by, RGB(250, 250, 240)); plot(bx + 2, by + 6, SHADOW, 0.3)
        }
        for f in flags {
            own("flag", 0)
            let fl = Num.mod((t * 6).rounded(.down), 2)
            plot(f.x + 1, f.y - 1 + fl * 0, RGB(214, 58, 48)); plot(f.x + 2, f.y - 1, RGB(214, 58, 48)); plot(f.x + 1, f.y, RGB(242, 200, 64)); plot(f.x + 2 + fl, f.y, RGB(242, 200, 64))
        }

        who = -1
        // --- canopy (a fixed layer in the shader); palm crowns from the shader's atlas: just each palm's pose ---
        LAY = gp.top
        for p in 0..<palms.count {
            let st = Int(Num.round(sin(t * 1.1 + palms[p].ph) * 3)) + 3
            // its crown's shadow, swaying with it
            for (i, s) in palmShadow(palms[p], st, SVd) { gp.shade.deepen(Int(i), Double(s)) }
            if p < gp.palmCapacity { gp.palms[p] = UInt8(st) }
            else {
                let (ids, cols) = palmSprite(palms[p], st)
                for k in 0..<ids.count { LAY.set(ids[k], cols[k]) }
                plot(palms[p].x, palms[p].y, RGB(120, 86, 46)); plot(palms[p].x + 1, palms[p].y, RGB(96, 70, 40))
            }
        }
        // --- air: canopies & kites & birds ---
        if !night {
            for ch in chutes {
                let f = Num.mod(t + ch.ph, ch.per) / ch.per
                if f > 0.85 { continue }
                let x = ch.x0 + ch.drift * f * 20 + sin(t * 0.3 + ch.ph) * 2, y = -6 + f * Hd * 0.7
                for a in -4...4 { for r in 0..<2 { plot(x + Double(a), y + Double(r) + Double(abs(a)) * 0.1, (a + 4) % 3 == 0 ? ch.c[1] : ch.c[0]) } }
                for j in 1..<4 { let J = Double(j); plot(x - 3 + J * 0.8, y + 2 + J, RGB(220, 220, 220), 0.4); plot(x + 3 - J * 0.8, y + 2 + J, RGB(220, 220, 220), 0.4) }
                plot(x, y + 6, RGB(30, 30, 34))
                airShadow(x, y, Scene.ALT.chute, spread: 4) { plot($0, $1, SHADOW, $2) }
            }
        }
        for k in kites where !night {
            let kx = k.x + sin(t * 0.7 + k.ph) * 4, ky = k.y - k.len + cos(t * 0.9 + k.ph) * 2
            own("kite flyer", 2)
            plot(k.x, k.y, RGB(40, 40, 40)); plot(k.x, k.y + 1, k.c[0])
            who = -1
            for j in 1..<10 { plot(k.x + (kx - k.x) * Double(j) / 10, k.y + (ky - k.y) * Double(j) / 10, RGB(240, 240, 240), 0.5) }
            plot(kx, ky - 1, k.c[0]); plot(kx - 1, ky, k.c[0]); plot(kx + 1, ky, k.c[1]); plot(kx, ky + 1, k.c[1]); plot(kx, ky, k.c[0])
            for j in 2..<6 { plot(kx + sin(t * 4 + Double(j)) * 1, ky + Double(j), j % 2 != 0 ? k.c[0] : k.c[1]) }
            airShadow(kx, ky, Scene.ALT.kite * 0.8) { plot($0, $1, SHADOW, $2) }
        }
        // seabirds: the ʻiwa soar, turning slow circles and only now and then beating their wings; terns flap
        // steadily. Each faces the way it's going, and its shadow falls on the sand or the sea below. At night they roost.
        for bd in birds {
            // the shearwaters come and go from the sea at dusk and dawn; the rest are about by day, and some only part of the year
            if bd.dusk ? !(live.lights > 0.03 && live.lights < 0.9) : night { continue }
            if !Scene.inSeason(bd.kind, live.month) { continue }
            var x: Double, y: Double, vx: Double, vy: Double, bank = 0.0
            if bd.circle {
                let a = t * 0.4 + bd.ph
                x = bd.x0 + cos(a) * bd.r; y = bd.y0 + sin(a) * bd.r * 0.6
                vx = -sin(a) * bd.r; vy = cos(a) * bd.r * 0.6; bank = 0.5
            } else {
                x = wrapX(bd.x0 + bd.vx * t); y = bd.y0 + sin(t * 0.5 + bd.ph) * 4 + bd.vy * t * 0.05
                vx = bd.vx; vy = cos(t * 0.5 + bd.ph) * 2 + bd.vy * 0.05
            }
            if y < -10 || y >= Hd + 10 { continue }
            let shape = BirdShape.of(bd.kind)
            var flap = 1.0
            switch bd.kind {
            case "frigate", "pelican": flap = sin(t * 0.23 + bd.ph * 3) > 0.7 ? 1 : 0   // a few slow beats, then a long glide
            case "tern", "sootytern", "noddy", "blacknoddy", "tropicbird", "tropicbirdW", "parakeet": flap = 1
            case "albatross": flap = 0                                                      // it never beats them
            case "shearwater": flap = sin(t * 0.6 + bd.ph * 3) > 0.55 ? 1 : 0             // a few stiff beats, then a long glide
            default: flap = sin(t * 0.31 + bd.ph * 2) > 0.45 ? 0 : 1
            }
            let px = birdLooks.pixels(bd.kind, heading: atan2(vy, vx), beat: t * shape.beat + bd.ph, flap: flap,
                                      bank: bank, fan: bd.circle ? 1 : 0.3)
            // how high it flies: the soaring ones high, the rest skimming lower, each its own height
            var alt = bd.circle ? Scene.ALT.soar * (0.75 + 0.5 * Num.mod(bd.ph, 1)) : Scene.ALT.bird * (0.6 + 0.8 * Num.mod(bd.ph * 3.7, 1))
            if bd.kind == "albatross" || bd.kind == "shearwater" { alt = Scene.ALT.bird * 0.35 }   // skimming the water
            let cx = Num.round(x), cy = Num.round(y)
            airShape(px.map { ($0.0, $0.1) }, cx, cy, alt) { plot($0, $1, SHADOW, $2) }
            let look = birdLook(bd.kind)
            for (dx, dy, part) in px { plot(cx + Double(dx), cy + Double(dy), look[part.rawValue]) }
        }

        who = -1
        drawAir(t, live) { plot($0, $1, $2, $3) }
        hp?.drawAir(t, pens)

        // --- weather: the shader draws clouds and fog; rain is worked out here and drawn by its own kernel ---
        u(.cloudAmt, 0); u(.fogAmt, 0); u(.rainCount, 0)
        let wind = 5 * FQ
        if cloudAmt > 0.01, let ct = cloudTex {
            u(.cloudAmt, min(1.4, cloudAmt * skyCover)); u(.cWind, Num.modP(t * wind * 0.4 * skyDrift, ct.TW)); u(.cTW, ct.TW); u(.ctw, Double(ct.tw)); u(.cth, Double(ct.th)); u(.cpad, ct.pad)
        }
        if fogAmt > 0.01, let ft = fogTex {
            u(.fogAmt, fogAmt); u(.fWind, Num.modP(t * wind * 0.4, ft.TW)); u(.fTW, ft.TW); u(.ftw, Double(ft.tw)); u(.fth, Double(ft.th)); u(.fpad, ft.pad)
        }
        u(.svx, SVd.x * 9 * FQ); u(.svy, SVd.y * 9 * FQ)
        LAY = gp.rain
        let fr = t
        if rainAmt > 0.01 {
            var rn = 0
            func rec(_ x: Double, _ y: Double, _ kind: Double, _ v: Double) -> Bool {
                if rn >= gp.rainCapacity { return false }
                let o = rn * 4; rn += 1
                gp.rainRecords[o] = Float(x); gp.rainRecords[o + 1] = Float(y); gp.rainRecords[o + 2] = Float(kind); gp.rainRecords[o + 3] = Float(v)
                return true
            }
            let nR = Int(Num.round(Wd * Hd / 260 * rainAmt)), len = rainAmt > 1.5 ? 4 : 3
            for k in 0..<nR {
                let K = Double(k), sp = 90 + Noise.hash2(K, 3, sd) * 60
                let x = Num.modP(Noise.hash2(K, 1, sd) * Wd - fr * sp * 0.25, Wd), y = Num.modP(Noise.hash2(K, 2, sd) * Hd + fr * sp, Hd)
                if !rec(x, y, 0, Double(len)) { for j in 0..<len { plot(x - Double(j) * 0.35, y - Double(j), RGB(210, 220, 228), 0.45) } }
            }
            let slot = (fr * 3).rounded(.down), ph = Num.mod(fr * 3, 1), rr = 1 + (ph * 2).rounded(.down)
            for k in 0..<Int(Num.round(Wd * Hd / 500 * rainAmt)) {
                let K = Double(k)
                let x = (Noise.hash2(K, slot, sd + 5) * Wd).rounded(.down), y = (Noise.hash2(slot, K, sd + 6) * Hd).rounded(.down), i = Int(y) * W + Int(x)
                if T[i] == 0 {
                    if !rec(x, y, 1, rr) { for (dx, dy) in [(rr, 0.0), (-rr, 0.0), (0.0, rr), (0.0, -rr)] { plotW(x + dx, y + dy, RGB(200, 215, 225), 0.5 * (1 - ph)) } }
                } else if !rec(x, y, 2, 0) { plot(x, y, RGB(190, 200, 208), 0.35) }
            }
            u(.rainCount, Double(rn)); u(.rainA, 0.5 * (1 - ph))
        }
        if WX["snow"].truthy {
            let n = Int(Num.round(Wd * Hd / 170))
            for k in 0..<n {
                let K = Double(k), big = Noise.hash2(K, 4, sd) < 0.2, sp: Double = big ? 14 : 8
                let x = Num.modP(Noise.hash2(K, 1, sd) * Wd + sin(fr * 0.8 + K) * 3 + fr * 3, Wd), y = Num.modP(Noise.hash2(K, 2, sd) * Hd + fr * sp, Hd)
                plot(x, y, RGB(250, 252, 255), big ? 1 : 0.8)
                if big { plot(x + 1, y, RGB(250, 252, 255), 0.7); plot(x, y + 1, RGB(250, 252, 255), 0.7) }
            }
        }

        // --- the light of the time of day and the weather ---
        let M = live.gradeMul, Ad = live.gradeAdd, gr = max(live.grey, hw.grey), dk = min(live.dark, hw.dark)
        u(.gradeOn, (gr != 0 || dk != 1 || M.x != 1 || M.y != 1 || M.z != 1 || Ad.x != 0 || Ad.y != 0 || Ad.z != 0) ? 1 : 0)
        u(.sm0, live.shadeMul.x); u(.sm1, live.shadeMul.y); u(.sm2, live.shadeMul.z); u(.sa0, live.shadeAdd.x); u(.sa1, live.shadeAdd.y); u(.sa2, live.shadeAdd.z)
        u(.shadeK, live.shadeK * (1 - min(1, hw.grey * 2.2)))
        let svl = Num.hypot(SVd.x, SVd.y)
        u(.rim, live.rim * (1 - min(1, gr * 2.5))); u(.rimDx, svl > 0.01 ? Num.round(-SVd.x / svl) : 0); u(.rimDy, svl > 0.01 ? Num.round(-SVd.y / svl) : 0)
        u(.warm, live.warm); u(.warmR, live.warmC.x); u(.warmG, live.warmC.y); u(.warmB, live.warmC.z)
        u(.grey, gr); u(.dark, dk); u(.m0, M.x); u(.m1, M.y); u(.m2, M.z); u(.a0, Ad.x); u(.a1, Ad.y); u(.a2, Ad.z)
        // a flash at an odd moment every seven seconds or so, sometimes a double one
        let lcyc = (t / 7.3).rounded(.down), lph = Num.mod(t, 7.3) - Noise.hash2(lcyc, 1, sd) * 6
        let flash = (lph >= 0 && lph < 0.14) || (Noise.hash2(lcyc, 2, sd) < 0.4 && lph >= 0.3 && lph < 0.38)
        u(.lightning, (WX["lightning"].truthy || live.lightning) && flash ? 1 : 0)

        // --- emissive light; lamps and fires light what's around them once it's dark enough to see it ---
        let dayLum = (M.x + M.y + M.z) / 3 * dk
        u(.illum, live.lights * Colour.clamp(1.25 - 1.3 * dayLum, 0, 1)); u(.flick, (t * 7).rounded(.down))
        LAY = gp.lights
        u(.crestGlow, lightsOn && night && B["bio"].truthy ? 1 : 0)
        // Sun glints: each one holds its spot for a while and swells in and out at part strength, out of step
        // with the others. They gather in the glitter path, brightest at its heart, and are rare outside it.
        let nGlint = Int(Num.round(live.glint * Wd * Hd / 57600))
        for k in 0..<max(0, nGlint) {
            let K = Double(k), life = 1.4 + Noise.hash2(K, 7, sd) * 1.2
            let age = t / life + Noise.hash2(K, 8, sd), cyc = age.rounded(.down)
            let n = Int((Noise.hash2(K, cyc, sd) * Double(waterIdx.count)).rounded(.down))
            let i = Int(waterIdx[n])
            if waterDn[n] < 14 || WSH[i] > 60 { continue }
            let w = glitter(Double(i % W), Double(i / W))
            if Noise.hash2(K, cyc, sd + 3) > max(0.04, w) { continue }
            LAY.put(i, live.glintC, 0.6 * (0.4 + 0.6 * w) * sin((age - cyc) * .pi))
        }
        func glow(_ x: Double, _ y: Double, _ c: RGB, _ r0: Double, _ a: Double) {
            let r = fogAmt > 0.2 || rainAmt > 0.2 ? Num.round(r0 * 1.8) : r0
            var dy = -r
            while dy <= r {
                var dx = -r
                while dx <= r {
                    let d = dx * dx + dy * dy
                    if d <= r * r && Colour.bay(x + dx, y + dy) < a * (1 - d / (r * r + 1)) { plot(x + dx, y + dy, c, 0.35) }
                    dx += 1
                }
                dy += 1
            }
        }
        func flame(_ x: Double, _ y: Double, _ big: Double = 1) {
            let f = Noise.hash2(x, y, (t * 10).rounded(.down))
            glow(x, y - 1, RGB(255, 170, 80), 2 + big, 0.9)
            plot(x, y - 1, f < 0.5 ? RGB(255, 210, 90) : RGB(255, 140, 50))
            plot(x, y - 2, f < 0.3 ? RGB(255, 240, 170) : RGB(255, 170, 70), f < 0.7 ? 1 : 0.5)
            if big > 1 { plot(x - 1, y - 1, RGB(255, 150, 60)); plot(x + 1, y - 1, RGB(255, 180, 70)) }
        }
        // a light's reflection on the water below it: short dashes that the ripples break up and sway
        let dusk = night ? 1.0 : 0.5, rf = (t * 3).rounded(.down)
        func reflect(_ x: Double, _ y: Double, _ c: RGB, _ len: Double, _ a: Double) {
            var k = 2.0
            while k < len * FQ {
                let h = Noise.hash2(x * 7 + k, y, rf)
                if h < 0.75 {
                    let sx = x + Num.round(sin(t * 1.7 + k * 0.8 + x) * (0.4 + k / (len * FQ)))
                    let aa = a * dusk * (1 - k / (len * FQ)) * (0.6 + 0.4 * h)
                    plotW(sx, y + k, c, aa); if h < 0.3 { plotW(sx + 1, y + k, c, aa * 0.6) }
                }
                k += 1
            }
        }
        // (the torches the diver lights at sunset burn from then on, before the rest of the lights come on)
        if torchCeremony && live.lights > 0.12 {
            for (k, p) in rockTorches.enumerated() { plot(p.x, p.y, RGB(90, 60, 34)); if k < torchLit { flame(p.x, p.y); reflect(p.x, p.y, RGB(255, 170, 80), 7, 0.5) } }
        }
        if lightsOn {
            for p in torches { flame(p.x, p.y) }
            if !torchCeremony { for p in rockTorches { plot(p.x, p.y, RGB(90, 60, 34)); flame(p.x, p.y) } }
            for p in firepits { flame(p.x, p.y, 2) }
            for p in torches + (torchCeremony ? [] : rockTorches) { reflect(p.x, p.y, RGB(255, 170, 80), 7, 0.5) }
            for p in streetLamps { plot(p.x, p.y, RGB(255, 236, 180)); glow(p.x, p.y, RGB(255, 214, 150), 2, night ? 0.7 : 0.35) }
            for l in villaLights {
                if l.window && !l.on { continue }
                if l.string { plot(l.x, l.y, [RGB(255, 200, 90), RGB(255, 120, 120), RGB(140, 220, 255)][(Int(l.x) >> 1) % 3]); continue }
                glow(l.x, l.y, RGB(255, 200, 120), 3, night ? 0.9 : 0.5); plot(l.x, l.y, RGB(255, 226, 150))
                reflect(l.x, l.y, RGB(255, 210, 130), 10, 0.55)
            }
            if night {
                for (x, y, ty) in navLights {
                    plot(x, y, RGB(255, 250, 230)); reflect(x, y, RGB(255, 236, 190), 8, 0.45)
                    if ty == "yacht" || ty == "trawler" || ty == "ship" { glow(Num.round(x), Num.round(y), RGB(255, 230, 170), 4, 0.6) }
                }
            }
            if let lh = lighthouse {
                let ang = t * 0.8, BL = 70 * FS
                var r = 3.0
                while r < BL {
                    var w = -r * 0.12
                    while w <= r * 0.12 {
                        let px = lh.x + cos(ang) * r - sin(ang) * w, py = lh.y + sin(ang) * r + cos(ang) * w
                        if Colour.bay(Num.round(px), Num.round(py)) < 0.55 * (1 - r / BL) { plot(px, py, RGB(255, 240, 190), 0.45) }
                        w += 0.7
                    }
                    r += 1
                }
                plot(lh.x, lh.y, RGB(255, 250, 210)); glow(lh.x, lh.y, RGB(255, 240, 190), 4, 1); reflect(lh.x, lh.y, RGB(255, 240, 190), 14, 0.5)
            }
            if let dv = diver, !torchCeremony {
                let cyc = Num.mod(t, 12)
                if cyc < 7 { plot(dv.x, dv.y, RGB(120, 70, 45)); plot(dv.x, dv.y - 1, RGB(30, 24, 20)) }
                else if cyc < 8 { plot(dv.x, dv.y - (cyc - 7) * 10, RGB(120, 70, 45)) }
                else if cyc < 10.5 {
                    let f = (cyc - 8) / 2.5, rr = 1 + f * 6
                    var a = 0.0
                    while a < 6.28 { plotW(dv.x + cos(a) * rr, dv.y - 10 + sin(a) * rr * 0.8, RGB(230, 220, 210), 1 - f * 0.7); a += 0.5 / rr }
                }
            }
            for ci in 0..<cars.count where carState[ci].on {
                let s = carState[ci], fx = s.x + s.ux * 3.5, fy = s.y + s.uy * 3.5
                if night { for k in 1..<6 { let K = Double(k); plot(fx + s.ux * K, fy + s.uy * K, RGB(255, 240, 190), 0.35 * (1 - K / 6)) } }
                plot(fx, fy, RGB(255, 250, 220)); plot(s.x - s.ux * 3.4, s.y - s.uy * 3.4, RGB(230, 40, 40))
            }
        }
    }
}
