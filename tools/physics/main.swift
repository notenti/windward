// Checks that nothing solid passes through anything else: builds coasts the way the live wallpaper does,
// runs their animation for a while and reports every pixel where two things (or a thing and a pier,
// the land, or something put down on the sand) were drawn over each other. No GPU needed.
//
//   tools/physics/run.sh                                     every coast, seeds 1-3, 10 minutes each
//   tools/physics/run.sh --coasts waikiki,napili --seeds 1-8 --minutes 30 --crowd 1
//   tools/physics/run.sh --coasts waikiki --hours 7-12 --step 0.5        a real morning, at the real pace
//
// With --hours the clock runs from one hour to the other in real time and the beach fills and empties as
// it does on the wallpaper; it also reports how many people just appeared or vanished (everyone should
// walk on and off).
//
// `--force gust` asks for that kind of happening every minute and a half, whatever the weather.
//
// It exits non-zero if anything overlapped.

import Foundation

var opt: [String: String] = ["coasts": "all", "seeds": "1-3", "minutes": "10", "size": "864x559", "step": "0.25", "hour": "12", "crowd": "cycle"]
var args = CommandLine.arguments.dropFirst()
let data = URL(fileURLWithPath: args.popFirst() ?? "macos/Windward/Data")
while let k = args.popFirst() {
    guard k.hasPrefix("--"), let v = args.popFirst() else { print("usage: physics <data> [--coasts a,b|all] [--seeds 1-3] [--minutes m] [--size WxH] [--step s] [--hour h] [--crowd cycle|0-1] [--hours h0-h1] [--trace 1] [--force kind]"); exit(1) }
    opt[String(k.dropFirst(2))] = v
}
EngineData.directory = data
// `--trace 1` prints each happening as it starts and ends (people arriving and leaving, bathers wading in...)
if opt["trace"] == "1" { Happenings.trace = { print("      " + $0) } }
let dims = opt["size"]!.split(separator: "x").compactMap { Int($0) }
let (W, H) = (dims[0], dims[1]), N = W * H
let coasts = opt["coasts"] == "all" ? EngineData.biomeKeys : opt["coasts"]!.split(separator: ",").map(String.init)
let sr = opt["seeds"]!.split(separator: "-").compactMap { Int($0) }
let seeds = sr.count == 2 ? Array(sr[0]...sr[1]) : sr
let hours = opt["hours"].map { $0.split(separator: "-").compactMap { Double($0) } }
let seconds = hours.map { ($0[1] - $0[0]) * 3600 } ?? (Double(opt["minutes"]!) ?? 10) * 60, step = Double(opt["step"]!) ?? 0.25

/// how busy the beach is at hour h, as the wallpaper has it on a clear day (Live.swift), sunrise 6:30, sunset 19:15
func crowdAt(_ h: Double) -> (crowd: Double, walkers: Double, surfers: Double, lights: Double) {
    let S = LiveMath.smooth, bump = LiveMath.bump, sunrise = 6.5, sunset = 19.25
    let day = S(max(7.5, sunrise + 0.8), max(11, sunrise + 3.5), h) * (1 - S(min(16.5, sunset - 2), min(19.5, sunset + 0.5), h))
    let lights = max(1 - S(sunrise - 0.6, sunrise + 0.4, h), S(sunset - 0.2, sunset + 0.9, h))
    let walkers = 0.12 + 0.88 * max(0.7 * day, bump(h, max(7.2, sunrise + 0.6), 1.1), bump(h, sunset - 0.2, 1.0))
    let surfers = max(bump(h, sunrise + 1.2, 1.3), bump(h, min(17, sunset - 1), 1.6), 0.35 * day)
    return (0.04 * (1 - lights) + 0.96 * day, walkers, surfers, lights)
}

// the frame's buffers, as the GPU would have them
func layer() -> SpriteLayer { SpriteLayer(UnsafeMutablePointer<UInt32>.allocate(capacity: N).initialized(0, N), count: N) }
extension UnsafeMutablePointer where Pointee == UInt32 { func initialized(_ v: UInt32, _ n: Int) -> Self { initialize(repeating: v, count: n); return self } }
let U = UnsafeMutablePointer<Float>.allocate(capacity: GU.allCases.count)
let palms = UnsafeMutablePointer<UInt8>.allocate(capacity: Scene.GPU_PALMS)
let rain = UnsafeMutablePointer<Float>.allocate(capacity: 65_536 * 4)
let gp = GPUFrame(U: U, towels: layer(), under: layer(), mid: layer(), top: layer(), rain: layer(), lights: layer(), shade: layer(),
                  palms: palms, palmCapacity: Scene.GPU_PALMS, rainRecords: rain, rainCapacity: 65_536)

var bad = 0
for coast in coasts {
    for seed in seeds {
        var o = SceneOptions(); o.biome = coast; o.tod = "midday"; o.weather = "clear"; o.live = true; o.whales = true
        let t0 = Date()
        let s = Scene(seed: Double(seed), W: W, H: H, opts: o)
        s.build()
        let built = Date().timeIntervalSince(t0)
        s.overlaps = Overlaps(W: W, H: H)
        // the beach fills and empties every two minutes (people and cars coming and going), or stays as busy as asked
        var live = LiveInputs(); live.hour = Double(opt["hour"]!) ?? 12; live.wshade = s.wshade
        let fixed = Double(opt["crowd"]!)
        var t = 0.0, stillest = 0.0
        while t < seconds {
            if let hs = hours {
                let h = hs[0] + t / 3600, c = crowdAt(h)
                live.hour = h; live.crowd = c.crowd; live.walkers = c.walkers; live.surfers = c.surfers; live.lights = c.lights
            } else {
                let c = fixed ?? 0.55 + 0.45 * sin(t / 120 * 2 * Double.pi)
                live.crowd = c; live.walkers = c; live.surfers = c
            }
            // --force kind: ask for one of that kind of happening every minute and a half (for a look at it)
            if let f = opt["force"], Int(t / 90) != Int((t - step) / 90) { Happenings.force = f }
            s.draw(t, live, gp)
            if let tr = s.traffic { for a in tr.agents where a.active { stillest = max(stillest, t - a.movedAt) } }
            t += step
        }
        let hits = s.overlaps!.hits
        let n = s.boats.count, travellers = s.courses.count
        print(String(format: "%-14@ seed %-3d %4.0f ms build  %3d boats %3d courses %3d cars %3d strollers  ", coast as NSString, seed, built * 1000, n, travellers, s.cars.count, s.strollers.count)
              + (hits.isEmpty ? "ok" : "OVERLAPS") + (hours != nil ? String(format: "   %d appeared or vanished on the spot", s.happenings?.popped ?? 0) : ""))
        for (k, v) in hits.sorted(by: { $0.value > $1.value }) { print("    \(v) px  \(k)   e.g. \(s.overlaps!.examples[k] ?? "")"); bad += 1 }
        // waiting at a junction is fine; standing there for long means the traffic has locked up
        if stillest > 30 { print(String(format: "    someone in traffic stood still for %.0f s", stillest)); bad += 1 }
    }
}
exit(bad == 0 ? 0 : 1)
