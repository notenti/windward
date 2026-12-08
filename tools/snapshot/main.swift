// Renders a frame of a coast to a PNG with the app's own engine, for the README's pictures and for a look
// at a beach without running the app.
//
//   tools/snapshot/run.sh --coast waikiki --hour 16.5 --out waikiki.png
//   tools/snapshot/run.sh --coast pipeline --seed 12 --weather storm --hour 15 --size 864x559 --scale 2 --out storm.png
//   tools/snapshot/run.sh --coast hanauma --hours 7:10:0.25 --out frames/   (one PNG per hour, 0000.png on)
//   tools/snapshot/run.sh --coast maui --date 2026-12-24 --hour 22 --out full-moon.png   (a day other than today)
//   tools/snapshot/run.sh --coast waikiki --hours 6:21.75:0.04 --step-ms 83 --settle 0 --out frames/   (a smooth day: one
//     animation step per frame, so played at 12 fps everything moves at its real pace while the light runs on)
//   tools/snapshot/run.sh --coast waikiki --hours 12:12.025:0.0000231481 --step-ms 83 --settle 0 --sleep-ms 2 --out frames/
//     (90 seconds of the day at its real pace, light and all, at 12 fps)
//
// --size is the art grid (a 16" MacBook Pro's screen is 864×559 at the app's standard pixel size),
// --scale enlarges each art pixel to a block of that many pixels.

import Foundation
import Metal
import ImageIO
import UniformTypeIdentifiers

var opt: [String: String] = ["coast": "auto", "seed": "1", "weather": "auto", "hour": "13", "size": "864x559", "scale": "1", "out": "snapshot.png", "settle": "3", "step-ms": "100", "sleep-ms": "50"]
var args = CommandLine.arguments.dropFirst()
let resources = URL(fileURLWithPath: args.popFirst() ?? ".")
while let k = args.popFirst() {
    guard k.hasPrefix("--"), let v = args.popFirst() else { print("usage: snapshot <resources> [--coast id] [--seed n] [--weather w] [--hour h] [--size WxH] [--scale k] [--out file.png]"); exit(1) }
    opt[String(k.dropFirst(2))] = v
}
let dims = opt["size"]!.split(separator: "x").compactMap { Int($0) }
// --zoom z shows a real beach closer (or further off) than it is: z of the site across the view
if let z = opt["zoom"].flatMap(Double.init) { EngineData.zoomOverride = z }
guard dims.count == 2, let hour = Double(opt["hour"]!), let k = Int(opt["scale"]!), k >= 1 else { print("bad --size, --hour or --scale"); exit(1) }
let (W, H) = (dims[0], dims[1])
// --hours from:to:step renders a run of hours into the directory --out, the animation carrying on between them
var hours: [Double] = [hour]
if let hs = opt["hours"] {
    let p = hs.split(separator: ":").compactMap { Double($0) }
    guard p.count == 3, p[2] > 0 else { print("bad --hours, want from:to:step"); exit(1) }
    hours = stride(from: p[0], through: p[1] + 1e-9, by: p[2]).map { $0 }
    try? FileManager.default.createDirectory(atPath: opt["out"]!, withIntermediateDirectories: true)
}

guard let engine = Engine.queue.sync(execute: { Engine(resources: resources) }) else { print("couldn't load the engine from \(resources.path)"); exit(1) }
let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
desc.usage = [.shaderWrite, .shaderRead]; desc.storageMode = .shared
let tex = Shader.current!.device.makeTexture(descriptor: desc)!
var settings: [String: Any] = ["W": W, "H": H, "coast": opt["coast"]!, "seed": opt["seed"]!, "weather": opt["weather"]!, "hour": hour]
if let d = opt["date"] {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
    guard let date = f.date(from: d + " 12:00") else { print("bad --date, want YYYY-MM-DD"); exit(1) }
    settings["date"] = date.timeIntervalSince1970
}
Engine.queue.sync { engine.set(settings) }
// draw for a few seconds of animation, leaving the engine's queue free so the times of day the light blends
// between can finish building in the background
var now = 0.0, frame: Engine.Frame?
let stepMs = Double(opt["step-ms"]!) ?? 100
// a pause after each step, so the times of day the light blends between can build in the background (once
// they're built, a run of frames needs much less)
let sleepMs = Double(opt["sleep-ms"]!) ?? 50
func draw(_ seconds: Double) {
    for _ in 0..<max(1, Int(seconds * 1000 / stepMs)) {
        now += stepMs
        frame = Engine.queue.sync { _ = engine.work(budgetMs: 12); return engine.frame(nowMs: now, wantHud: true, into: tex) }
        Thread.sleep(forTimeInterval: (now <= 3000 ? 50 : sleepMs) / 1000)
    }
}
func save(_ path: String) {
    var px = [UInt8](repeating: 0, count: W * H * 4)
    tex.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
    // B, G, R, A to R, G, B, A, each art pixel a k×k block
    let OW = W * k, OH = H * k
    var big = [UInt8](repeating: 255, count: OW * OH * 4)
    for y in 0..<OH { for x in 0..<OW {
        let s = ((y / k) * W + x / k) * 4, d = (y * OW + x) * 4
        big[d] = px[s + 2]; big[d + 1] = px[s + 1]; big[d + 2] = px[s]
    } }
    let ctx = CGContext(data: &big, width: OW, height: OH, bitsPerComponent: 8, bytesPerRow: OW * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let url = URL(fileURLWithPath: path)
    guard let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { print("can't write \(url.path)"); exit(1) }
    CGImageDestinationAddImage(dst, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dst)
    print("\(url.path): \(frame.map { "\($0.place) · \($0.conditions)" } ?? "")")
}
let settle = Double(opt["settle"]!) ?? 3
// --trace 1 prints each happening as it starts and ends, with the frame it's in
var frameNo = 0
if opt["trace"] == "1" { Happenings.trace = { print(String(format: "frame %04d  ", frameNo) + $0) } }
for (n, h) in hours.enumerated() {
    frameNo = n
    Engine.queue.sync { engine.set(["hour": h]) }
    // --force kind: ask for one of that kind of happening at the start and every minute and a half of animation (for a look at it)
    if let f = opt["force"], n == 0 || Int(now / 90_000) != Int((now - stepMs) / 90_000) { Happenings.force = f }
    draw(n == 0 ? max(settle, 3) : min(settle, 0.6))
    save(opt["hours"] == nil ? opt["out"]! : (opt["out"]! as NSString).appendingPathComponent(String(format: "%04d.png", n)))
}
