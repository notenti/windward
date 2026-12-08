// The live wallpaper's day. It turns a clock time into a frame of a scene:
// which two times of day to blend, the day's weather plan hour by hour, how busy the beach is, the tide,
// the sea breeze, lights at dusk and fireworks on Friday and Saturday nights.
//
// A scene is built for each time of day the light passes through (blue hour, sunrise, morning, midday,
// golden, sunset, blue hour again, night); the first one built does all the drawing, the others give their lit ground and shadows. Upcoming
// ones are built on a background queue ahead of time, so changing light never stalls the animation.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

enum LiveMath {
    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : v > b ? b : v }
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }
    static func bump(_ h: Double, _ c: Double, _ w: Double) -> Double { exp(-((h - c) / w) * ((h - c) / w)) }
    static func hash(_ a: Double, _ b: Double) -> Double { Noise.hash2(a, b, 0) }
}

/// How one day's weather unfolds hour by hour.
struct WeatherPlan {
    var key: String
    var bursts: [(Double, Double)] = []
    struct At {
        var fog, clouds, rain, grey, dark, wind, crowd: Double
        /// The sky as it is at this hour, in a word or two and without a time of day ("Cloudy", not "Afternoon
        /// clouds"), for the conditions card. Lightning starts at rain 1.2 (see `frame`).
        var sky: String {
            if rain > 1.2 { return "Storm" }
            if rain > 0.15 { return "Rain" }
            if fog > 0.3 { return "Fog" }
            if grey >= 0.28 { return "Overcast" }
            if clouds >= 0.5 { return "Cloudy" }
            if clouds >= 0.15 { return "Partly cloudy" }
            return "Clear"
        }
    }
    static let names = ["clear": "Clear", "clouds": "Afternoon clouds", "marine": "Morning fog", "overcast": "Overcast", "showers": "Passing showers", "storm": "Afternoon storm"]
    static let fromWeather = ["clear": "clear", "clouds": "clouds", "overcast": "overcast", "fog": "marine", "rain": "showers", "storm": "storm", "snow": "overcast"]
    var name: String { WeatherPlan.names[key] ?? "Clear" }

    func at(_ h: Double) -> At {
        let s = LiveMath.smooth
        switch key {
        case "clouds": return At(fog: 0, clouds: 0.25 + 0.75 * s(10, 14, h) * (1 - 0.5 * s(18, 21, h)), rain: 0, grey: 0.08 * s(12, 15, h), dark: 1, wind: 0.1, crowd: 1)
        case "marine":
            let f = max(0.8 * (1 - s(8, 11.5, h)), 0.35 * s(20, 23, h))
            return At(fog: f, clouds: 0, rain: 0, grey: 0.15 * f, dark: 1 - 0.05 * f, wind: 0, crowd: 1 - 0.6 * f)
        case "overcast": return At(fog: 0, clouds: 0, rain: 0, grey: 0.32, dark: 0.88, wind: 0.15, crowd: 0.6)
        case "showers":
            var r = 0.0
            for (c, w) in bursts { r = max(r, s(c - w, c - w * 0.5, h) * (1 - s(c + w * 0.5, c + w, h))) }
            return At(fog: 0, clouds: 0.6, rain: r, grey: 0.18 + 0.2 * r, dark: 0.94 - 0.16 * r, wind: 0.3 + 0.3 * r, crowd: 0.7 - 0.55 * r)
        case "storm":
            let st = s(13, 15, h) * (1 - s(18.5, 20.5, h))
            return At(fog: 0, clouds: 0.8 * (1 - st), rain: 2.2 * st, grey: 0.15 + 0.33 * st, dark: 0.94 - 0.34 * st, wind: 0.4 + 0.6 * st, crowd: 0.9 - 0.88 * st)
        default: return At(fog: 0, clouds: 0, rain: 0, grey: 0, dark: 1, wind: 0, crowd: 1)
        }
    }

    static func forDay(biome: String, dayKey dk: Double, forced: String?) -> WeatherPlan {
        var key: String? = forced.flatMap { names[$0] != nil ? $0 : nil }
        if key == nil {
            let wx = EngineData.biomes[biome]["wx"]
            let w: [(String, Double)] = wx.exists ? wx.keys.map { ($0, wx[$0].num ?? 0) } : [("clear", 5), ("clouds", 3), ("overcast", 1), ("fog", 0.8), ("rain", 0.6)]
            let tot = w.reduce(0) { $0 + $1.1 }
            var r = LiveMath.hash(dk, 404) * tot
            key = "clear"
            for (k, v) in w { r -= v; if r <= 0 { key = fromWeather[k] ?? "clear"; break } }
        }
        var plan = WeatherPlan(key: key!)
        if plan.key == "showers" {
            let n = 2 + Int((LiveMath.hash(dk, 405) * 3).rounded(.down))
            for i in 0..<n { plan.bursts.append((7 + LiveMath.hash(dk, 410 + Double(i)) * 13, 0.5 + LiveMath.hash(dk, 420 + Double(i)) * 0.9)) }
        }
        return plan
    }
}

enum Daylight {
    /// latitude of each coast, so daylight follows the real season there
    static let LAT: [String: Double] = ["waikiki": 21.3, "hanauma": 21.3, "lanikai": 21.4, "kailua": 21.4, "makapuu": 21.3,
        "waimea": 21.6, "pipeline": 21.7, "laniakea": 21.6, "mokuleia": 21.6, "kaanapali": 20.9, "napili": 21.0, "makena": 20.6,
        "hookipa": 20.9, "waianapanapa": 20.8]

    /// approximate sunrise and sunset (local clock hours) for a latitude and date; polar days are kept drawable
    static func sunTimes(_ lat: Double, _ date: Date) -> (Double, Double) {
        let cal = Calendar.current
        let y = cal.component(.year, from: date)
        let jan0 = cal.date(from: DateComponents(year: y, month: 1, day: 0)) ?? date
        let doy = (date.timeIntervalSince(jan0) / 86400).rounded(.down)
        let decl = -23.44 * cos(2 * Double.pi * (doy + 10) / 365) * Double.pi / 180, phi = lat * Double.pi / 180
        let cosw = LiveMath.clamp(-tan(phi) * tan(decl), -1, 1), len = LiveMath.clamp(2 * acos(cosw) * 180 / Double.pi / 15, 4.5, 20.5), noon = 12.6
        return (max(1.4, noon - len / 2), min(22.6, noon + len / 2))
    }
    static func dayKey(_ d: Date) -> Double {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        let y: Int = c.year ?? 2026, m: Int = c.month ?? 1, day: Int = c.day ?? 1
        return Double(y * 10000 + m * 100 + day)
    }
    /// how much of the moon is lit on date (0 new, 1 full), from the mean synodic month
    static func moonLit(_ date: Date) -> Double {
        let days = (date.timeIntervalSince1970 - 947_182_440) / 86_400 // a new moon: 6 January 2000, 18:14 UTC
        let phase = Num.modP(days / 29.530589, 1)
        return (1 - cos(phase * 2 * Double.pi)) / 2
    }
    /// fireworks over the water: Friday and Saturday nights at nine (or when and where the coast says, its
    /// "fireworks": { "days": [0–6, Sunday 0], "at": hour, "for": hours, "x": where along the view they go up }),
    /// and New Year's midnight
    static func fireworksOn(_ date: Date, _ h: Double, _ spec: JValue = .null) -> Bool {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        let nye = (c.month == 12 && c.day == 31 && h >= 23.9) || (c.month == 1 && c.day == 1 && h < 0.3)
        if nye { return true }
        guard let until = showIn(date, h, spec) else { return false }
        return until <= 0 && -until < spec["for"].or(0.3)
    }
    /// hours until tonight's fireworks start (less than 0 once they have), if there are any today
    static func showIn(_ date: Date, _ h: Double, _ spec: JValue = .null) -> Double? {
        let dow = Calendar.current.component(.weekday, from: date) - 1 // Sunday is 0
        let listed = spec["days"].array.compactMap { $0.num.map { Int($0) } }, days = listed.isEmpty ? [5, 6] : listed
        guard days.contains(dow) else { return nil }
        return spec["at"].or(21) - h
    }
}

/// One frame's summary, for the HUD and the GPU's uploads.
struct LiveInfo {
    var hour: Double, from: String, to: String, f: Double
    var biomeName: String, place: String, weather: String, sky: String, next: String
    var sunrise: Double, sunset: Double, fireworks: Bool, crowd: Double, tide: Double
    var baseKey: String, wshKey: String
    var base: [UInt32], wshade: [UInt8]
    var scene: Scene
}

final class LiveScene {
    struct Options { var seed: Double; var biome: String; var W: Int; var H: Int; var weather = "auto"; var sunrise: Double? = nil; var sunset: Double? = nil; var whales = true; var fireworks = true }
    var opts: Options
    let biome: String
    private var sunrise = 6.5, sunset = 19.25
    private var KF: [(Double, String)] = []
    private var cache: [String: Scene] = [:]
    private var building: Set<String> = []
    private(set) var primary: Scene?
    private var plan = WeatherPlan(key: "clear"), planDay = -1.0
    private var blendBuf: [UInt32] = [], blendKey = "", baseKey = ""
    private var shadeBuf: [UInt8] = [], shadeKey = ""
    /// Where upcoming scenes are built; they come back to `deliver` (Engine.queue) when done.
    static let buildQueue = DispatchQueue(label: "windward.build", qos: .utility)
    private let deliver: DispatchQueue

    init(_ opts: Options, deliverOn: DispatchQueue) {
        self.opts = opts
        biome = EngineData.resolve(opts.biome, opts.seed)
        sunrise = opts.sunrise ?? 6.5; sunset = opts.sunset ?? 19.25
        deliver = deliverOn
    }

    private func sceneOptions(_ tod: String) -> SceneOptions {
        var o = SceneOptions(); o.biome = biome; o.tod = tod; o.whales = opts.whales; o.weather = "clear"; o.live = true
        return o
    }
    private func buildNow(_ tod: String) -> Scene {
        let s = Scene(seed: opts.seed, W: opts.W, H: opts.H, opts: sceneOptions(tod))
        s.build()
        return s
    }
    /// Build a time of day's scene in the background, unless it's there or on its way.
    func want(_ tod: String) {
        if cache[tod] != nil || building.contains(tod) { return }
        building.insert(tod)
        let (seed, W, H, o) = (opts.seed, opts.W, opts.H, sceneOptions(tod))
        LiveScene.buildQueue.async { [weak self] in
            let s = Scene(seed: seed, W: W, H: H, opts: o)
            s.build()
            self?.deliver.async { [weak self] in
                guard let self, self.building.remove(tod) != nil else { return }
                self.cache[tod] = s
                if self.primary == nil { self.primary = s }
            }
        }
    }
    /// A time of day's scene now, building it here if it isn't ready.
    private func scene(_ tod: String) -> Scene {
        if let s = cache[tod] { if primary == nil { primary = s }; return s }
        building.remove(tod)
        let s = buildNow(tod)
        cache[tod] = s
        if primary == nil { primary = s }
        return s
    }
    var isBuilding: Bool { !building.isEmpty }

    // light keyframes through the day, rebuilt each day as sunrise and sunset move with the season
    private func setDay(_ date: Date) {
        if opts.sunrise == nil || opts.sunset == nil { (sunrise, sunset) = Daylight.sunTimes(Daylight.LAT[biome] ?? 30, date) }
        if let s = opts.sunrise { sunrise = s }
        if let s = opts.sunset { sunset = s }
        KF = [(sunrise - 1.2, "night"), (sunrise - 0.45, "dusk"), (sunrise + 0.25, "dawn"), (sunrise + 1.7, "morning"), (12.5, "midday"), (sunset - 1.6, "golden"),
              (sunset + 0.1, "sunset"), (sunset + 0.6, "dusk"), (sunset + 1.4, "night")]
    }
    func keyframes(_ h: Double) -> (String, String, Double) {
        if h < KF[0].0 || h >= KF[KF.count - 1].0 { return ("night", "night", 0) }
        for i in 0..<(KF.count - 1) where h < KF[i + 1].0 { return (KF[i].1, KF[i + 1].1, LiveMath.smooth(KF[i].0, KF[i + 1].0, h)) }
        return ("night", "night", 0)
    }
    private func blendBase(_ a: String, _ b: String, _ f: Double) -> [UInt32] {
        if a == b || f < 0.02 { baseKey = a; return cache[a]!.base }
        if f > 0.98 { baseKey = b; return cache[b]!.base }
        let key = a + b + "\(Int(Num.round(f * 48)))"
        baseKey = key
        if key == blendKey { return blendBuf }
        let A = cache[a]!.base, B = cache[b]!.base, fi = UInt32(Num.round(f * 256)), fa = 256 - fi
        if blendBuf.count != A.count { blendBuf = [UInt32](repeating: 0, count: A.count) }
        for i in 0..<A.count {
            let p = A[i], q = B[i]
            if p == q { blendBuf[i] = p; continue }
            let r = ((p & 255) * fa + (q & 255) * fi) >> 8, g = ((p >> 8 & 255) * fa + (q >> 8 & 255) * fi) >> 8, bl = ((p >> 16 & 255) * fa + (q >> 16 & 255) * fi) >> 8
            blendBuf[i] = 0xFF00_0000 | bl << 16 | g << 8 | r
        }
        blendKey = key
        return blendBuf
    }
    /// the shadows for where the sun is now, redrawn whenever it has moved a little: in the background, keeping
    /// the last ones until the new ones are ready (only the very first are drawn here and now)
    private var shadeJob = false
    private func shadows(_ s: Scene, _ sv: RGB) -> ([UInt8], String) {
        let qx = Num.round(sv.x * 16), qy = Num.round(sv.y * 16), key = "sv\(Int(qx)),\(Int(qy))"
        let q = RGB(qx / 16, qy / 16, 0)
        if shadeBuf.isEmpty { s.shadowMask(q, into: &shadeBuf); shadeKey = key }
        else if key != shadeKey && !shadeJob {
            shadeJob = true
            LiveScene.buildQueue.async { [weak self] in
                var m: [UInt8] = []
                s.shadowMask(q, into: &m)
                self?.deliver.async { [weak self] in
                    guard let self else { return }
                    self.shadeJob = false
                    if s === (self.primary ?? s) { self.shadeBuf = m; self.shadeKey = key }
                }
            }
        }
        return (shadeBuf, shadeKey)
    }
    /// the weather plan and daylight for date's day, and the clock hour to show
    func hourOf(_ date: Date, _ hourOverride: Double?) -> Double {
        let dk = Daylight.dayKey(date)
        if dk != planDay { plan = WeatherPlan.forDay(biome: biome, dayKey: dk, forced: opts.weather == "auto" ? nil : opts.weather); planDay = dk; setDay(date) }
        if let h = hourOverride { return h }
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }

    /// Start building the scenes a frame at this time needs; true once they're all ready.
    func warm(_ date: Date, _ hourOverride: Double?) -> Bool {
        let (a, b, _) = keyframes(hourOf(date, hourOverride))
        want(a); want(b)
        return cache[a] != nil && cache[b] != nil
    }

    private static let TODS = EngineData.tods
    typealias Tod = (mul: RGB, add: RGB, glint: Double, glintC: RGB, amt: Double, sv: RGB, sheen: RGB, shMul: RGB, shAdd: RGB, rim: Double, warm: Double, warmC: RGB)
    /// read out of the data once for each time of day, not twice a frame
    private static var tods: [String: Tod] = [:]
    private static func tod(_ k: String) -> Tod {
        if let t = tods[k] { return t }
        let t = readTod(k)
        tods[k] = t
        return t
    }
    private static func readTod(_ k: String) -> Tod {
        let t = TODS[k]
        let sv = t["sv"].nums, sh = t["sheen"].nums
        return (t["mul"].rgb, t["add"].rgb, t["glint"].num ?? 0, t["glintC"].rgb, t["amt"].num ?? 0.3, RGB(sv[0], sv[1], 0),
                RGB(sh.first ?? 0, sh.count > 1 ? sh[1] : 0, 0), t["shade"]["mul"].rgb, t["shade"]["add"].rgb,
                t["rim"].num ?? 0, t["warm"].num ?? 0, t["warmC"].nums.count >= 3 ? t["warmC"].rgb : RGB(255, 255, 255))
    }

    /// Draw the frame at `date` (wall clock) and `tAnim` (seconds of animation) into gp, plus fireworks.
    func frame(_ date: Date, _ tAnim: Double, _ gp: GPUFrame, fireworksBuf: UnsafeMutablePointer<UInt32>, fireworksUsed: inout Bool, hourOverride: Double? = nil) -> LiveInfo {
        let h = hourOf(date, hourOverride)
        var (a, b, f) = keyframes(h)
        want(a); want(b)
        // until a scene is ready, hold the light on whichever neighbour we have
        if cache[a] == nil && cache[b] == nil { _ = scene(f < 0.5 ? a : b) }
        if cache[a] == nil { a = b; f = 0 } else if cache[b] == nil { b = a; f = 0 }
        let TA = LiveScene.tod(a), TB = LiveScene.tod(b)
        let wx = plan.at(h)
        let S = LiveMath.smooth, lerp = LiveMath.lerp, clamp = LiveMath.clamp, bump = LiveMath.bump
        // the beach fills after the sun's well up and empties toward sunset, so a winter day is short, but even
        // on a long summer evening people head home for dinner
        let day = S(max(7.5, sunrise + 0.8), max(11, sunrise + 3.5), h) * (1 - S(min(16.5, sunset - 2), min(19.5, sunset + 0.5), h))
        let lights = max(1 - S(sunrise - 0.6, sunrise + 0.4, h), S(sunset - 0.2, sunset + 0.9, h))
        let absH = date.timeIntervalSince1970 * 1000 / 3.6e6
        func mix3(_ p: RGB, _ q: RGB, _ t: Double) -> RGB { RGB(lerp(p.x, q.x, t), lerp(p.y, q.y, t), lerp(p.z, q.z, t)) }
        func q(_ v: Double, _ steps: Double) -> Double { Num.round(v * steps) / steps }
        func q3(_ c: RGB, _ steps: Double) -> RGB { RGB(q(c.x, steps), q(c.y, steps), q(c.z, steps)) }
        let base = blendBase(a, b, f)
        var live = LiveInputs()
        live.hour = h
        live.month = Calendar.current.component(.month, from: date)
        live.weekday = Calendar.current.component(.weekday, from: date) - 1
        // tonight's fireworks, if any (for the people who come down to watch)
        let show = EngineData.biomes[biome]["fireworks"]
        live.showIn = opts.fireworks ? Daylight.showIn(date, h, show) ?? .nan : .nan
        // the light changes over minutes, so it moves in steps well under one colour level
        live.gradeMul = q3(mix3(TA.mul, TB.mul, f), 2048); live.gradeAdd = q3(mix3(TA.add, TB.add, f), 16)
        live.shadeMul = q3(mix3(TA.shMul, TB.shMul, f), 2048); live.shadeAdd = q3(mix3(TA.shAdd, TB.shAdd, f), 16)
        // nights follow the moon: brighter, with a moonlit path and moon shadows, when it's full; darker when it's new
        let nightW = (a == "night" ? 1 - f : 0) + (b == "night" ? f : 0), moon = Daylight.moonLit(date)
        let moonK = lerp(1, 0.72 + 0.5 * moon, nightW)
        live.gradeMul = q3(RGB(live.gradeMul.x * moonK, live.gradeMul.y * moonK, live.gradeMul.z * moonK), 2048)
        live.shadeMul = q3(RGB(live.shadeMul.x * moonK, live.shadeMul.y * moonK, live.shadeMul.z * moonK), 2048)
        live.rim = q(lerp(TA.rim, TB.rim, f), 2048); live.warm = q(lerp(TA.warm, TB.warm, f), 2048); live.warmC = q3(mix3(TA.warmC, TB.warmC, f), 16)
        // under a grey sky the light comes from everywhere, so shadows fade
        live.shadeK = q((1 - min(1, wx.grey * 2.2)) * lerp(1, moon, nightW), 2048)
        live.glint = lerp(TA.glint, TB.glint, f) * (1 - 0.8 * min(1, wx.grey * 2.5 + wx.rain)) * lerp(1, 0.2 + moon, nightW); live.glintC = mix3(TA.glintC, TB.glintC, f)
        // the sky on the water fades under cloud and rain like the glints do
        let sheenK = 1 - 0.85 * min(1, wx.grey * 2.5 + wx.rain)
        live.sheenBase = q(lerp(TA.sheen.x, TB.sheen.x, f) * sheenK, 2048); live.sheenPath = q(lerp(TA.sheen.y, TB.sheen.y, f) * sheenK * lerp(1, 1.3 * moon, nightW), 2048)
        live.lights = lights
        // a beach with opening hours ("hours": [opens, closes], "closed": days of the week, Sunday 0) has nobody
        // on it outside them: the last ones out in the half hour before it shuts
        let hrs = EngineData.biomes[biome]["hours"].array.compactMap { $0.num }
        let shutToday = EngineData.biomes[biome]["closed"].array.compactMap { $0.num.map { Int($0) } }.contains(live.weekday)
        let open = shutToday ? 0 : hrs.count == 2 ? S(hrs[0] - 0.1, hrs[0] + 0.5, h) * (1 - S(hrs[1] - 0.5, hrs[1], h)) : 1
        // (a few early birds once it's light, and nobody left on the sand after dark)
        live.crowd = clamp((0.04 * (1 - lights) + 0.96 * day) * wx.crowd * open, 0, 1)
        live.walkers = clamp((0.12 + 0.88 * max(0.7 * day, bump(h, max(7.2, sunrise + 0.6), 1.1), bump(h, sunset - 0.2, 1.0))) * max(0.3, wx.crowd) * max(open, hrs.count == 2 ? 0.05 : 1), 0, 1)
        live.surfers = clamp(max(bump(h, sunrise + 1.2, 1.3), bump(h, min(17, sunset - 1), 1.6), 0.35 * day) * max(0.2, wx.crowd), 0, 1)
        live.tide = sin(absH / 12.42 * Double.pi * 2 + LiveMath.hash(opts.seed, 7) * 6.28)
        live.wind = clamp(0.15 + 0.55 * S(11, 15, h) * (1 - S(18, 21, h)) + wx.wind, 0, 1)
        live.lightning = wx.rain > 1.2
        live.fog = wx.fog; live.clouds = wx.clouds; live.rain = wx.rain; live.grey = q(wx.grey, 2048); live.dark = q(wx.dark, 2048)
        let near = f < 0.5 ? cache[a]! : cache[b]!, s = primary ?? near
        live.amt = lerp(TA.amt, TB.amt, f)
        live.sv = RGB(lerp(TA.sv.x, TB.sv.x, f), lerp(TA.sv.y, TB.sv.y, f), 0)
        let (shadows, shKey) = self.shadows(s, live.sv)
        live.wshade = shadows
        s.draw(tAnim, live, gp)
        // fireworks add light, so they go into a layer the shader adds on top; cleared while they last
        let fw = opts.fireworks && Daylight.fireworksOn(date, h, show) && lights > 0.6
        let N = opts.W * opts.H
        if fireworksUsed { fireworksBuf.update(repeating: 0, count: N) }
        fireworksUsed = fw
        gp.U[GU.fireworks.rawValue] = fw ? 1 : 0
        if fw { LiveScene.fireworks(fireworksBuf, opts.W, opts.H, s.shore, tAnim, at: show["x"].num) }
        // keep only the scenes we need now and next, build the next one ahead of time
        let (ka, kb, _) = keyframes(h), next = keyframes(Num.mod(h + 1.2, 24)).1
        want(next)
        for k in Array(cache.keys) where k != ka && k != kb && k != next && cache[k] !== primary { cache.removeValue(forKey: k) }
        building = building.filter { $0 == ka || $0 == kb || $0 == next }
        return LiveInfo(hour: h, from: a, to: b, f: f, biomeName: s.B["name"].str ?? "", place: s.B["place"].str ?? "", weather: plan.name, sky: wx.sky, next: next,
                        sunrise: sunrise, sunset: sunset, fireworks: fw, crowd: live.crowd, tide: live.tide,
                        baseKey: baseKey, wshKey: shKey, base: base, wshade: shadows, scene: s)
    }

    static let FW: [RGB] = [RGB(255, 90, 90), RGB(255, 210, 90), RGB(120, 220, 255), RGB(190, 130, 255), RGB(140, 255, 160), RGB(255, 255, 255), RGB(255, 150, 60)]
    /// bursts of light, added on top of the frame
    /// (all along the view, or, `at` a place along it, from a barge off the shore there)
    static func fireworks(_ out: UnsafeMutablePointer<UInt32>, _ W: Int, _ H: Int, _ shore: [Float], _ tAnim: Double, at: Double? = nil) {
        let Wd = Double(W), Hd = Double(H)
        func add(_ x0: Double, _ y0: Double, _ c: RGB, _ a: Double) {
            let x = Num.round(x0), y = Num.round(y0)
            if x < 0 || y < 0 || x >= Wd || y >= Hd { return }
            let i = Int(y) * W + Int(x), v = out[i]
            let r = min(255, Double(v & 255) + c.x * a), g = min(255, Double(v >> 8 & 255) + c.y * a), b = min(255, Double(v >> 16 & 255) + c.z * a)
            out[i] = 0xFF00_0000 | UInt32(b) << 16 | UInt32(g) << 8 | UInt32(r)
        }
        let hash = LiveMath.hash, sc = Hd / 300, period = 1.1
        for back in 0..<3 {
            let slot = (tAnim / period).rounded(.down) - Double(back), age = (tAnim / period - slot) / 2.6
            if age > 1 { continue }
            for j in 0..<2 {
                let J = Double(j)
                if hash(slot, 50 + J) < 0.35 && j == 1 { continue }
                let x = (at.map { $0 - 0.1 + 0.2 * hash(slot, 60 + J) } ?? (0.08 + 0.84 * hash(slot, 60 + J))) * Wd, sy = Double(shore[Int(max(0, min(Wd - 1, Num.round(x))))]), y = sy - Hd * (0.08 + 0.2 * hash(slot, 70 + J))
                let c = FW[Int((hash(slot, 80 + J) * Double(FW.count)).rounded(.down))], c2 = FW[Int((hash(slot, 90 + J) * Double(FW.count)).rounded(.down))]
                let R = (20 + 18 * hash(slot, 100 + J)) * sc
                let e = 1 - pow(1 - age, 3), fade = 1 - pow(age, 1.6), n = 40
                if age < 0.08 { for dy in -2...2 { for dx in -2...2 { add(x + Double(dx), y + Double(dy), RGB(255, 250, 230), 0.6 * (1 - age / 0.08)) } } }
                for k in 0..<n {
                    let K = Double(k)
                    let a = K / Double(n) * Double.pi * 2 + hash(slot, K) * 0.2, rr = R * e * (0.85 + 0.3 * hash(K, slot + J))
                    let px = x + cos(a) * rr, py = y + sin(a) * rr * 0.9 + age * age * 4 * sc
                    let cc = k % 3 != 0 ? c : c2
                    add(px, py, cc, fade); add(px + 1, py, cc, fade * 0.7); add(px, py + 1, cc, fade * 0.7)
                    for s in 1...3 { add(px - cos(a) * Double(s) * 1.6, py - sin(a) * Double(s) * 1.6, c, fade * 0.5 / Double(s)) }
                    if hash(K, (tAnim * 12).rounded(.down)) < 0.3 { add(px, py, RGB(255, 255, 255), fade * 0.6) }
                }
                // soft coloured glow lighting the water around the burst
                let gr = Int(Num.round(R * 1.5 * e))
                if gr >= 0 {
                    for dy in -gr...gr { for dx in -gr...gr {
                        let d = Double(dx * dx + dy * dy) / Double(gr * gr + 1)
                        if d > 1 || ((dx + dy) & 1) != 0 { continue }
                        add(x + Double(dx), y + Double(dy), c, 0.16 * fade * (1 - d))
                    } }
                }
            }
        }
    }
}
