// The scene engine, native: Engine/*.swift builds and animates the places, and Windward.metal draws every
// pixel of a frame on the GPU.
//
// There is one per display: it picks the place, builds a new one in
// the background while the old keeps animating, follows the clock and draws frames. Each frame the scene
// writes its moving things into sparse sprite layers in shared Metal buffers (no copies) plus a few dozen
// shader inputs, and one compute pass writes the whole picture into the display's Metal layer. A place's
// fixed data is uploaded once, the background only when the light moves on.

import Foundation
import CoreGraphics
import Metal
import QuartzCore
import ImageIO
import UniformTypeIdentifiers

final class Engine: @unchecked Sendable {
    /// Every engine runs here, one call at a time. Each task drains its own autorelease pool: Metal's
    /// drawables and command buffers are autoreleased, and a queue that never drains keeps them alive.
    static let queue = DispatchQueue(label: "windward.engine", qos: .utility, autoreleaseFrequency: .workItem)

    struct Frame {
        let width: Int, height: Int
        let hud: String?
        /// What's showing, for the menu: "Waimea Bay · North Shore · Oʻahu" and "Clear · Golden hour · Sunset 5:02 PM".
        var place = "", conditions = ""
        /// The highlights came round to the morning again: one whole day's highlights have played.
        var reelLooped = false
    }

    // MARK: - settings and the clock

    private var W = 0, H = 0, coast = "auto", seedSetting = "daily", weather = "auto", whales = true, fireworks = true
    private var hour: Double? = nil, sunrise: Double? = nil, sunset: Double? = nil
    private var clockReal = Date().timeIntervalSince1970, clockBase = Date().timeIntervalSince1970
    private func clock() -> Date { reel ? Date(timeIntervalSince1970: reelClock) : Date(timeIntervalSince1970: clockBase + (Date().timeIntervalSince1970 - clockReal)) }
    /// The highlights of a day: from six in the morning to half past nine at night, the clock races on while
    /// nothing's happening (faster still in the dark) and runs at its real pace while something is, so each
    /// happening plays out in full; then round again.
    private var reel = false, reelClock = 0.0
    static let REEL_DAY = 240.0, REEL_NIGHT = 1500.0
    private func reelStart() -> Double {
        let cal = Calendar.current, day = cal.startOfDay(for: Date())
        return (cal.date(byAdding: .hour, value: 6, to: day) ?? day).timeIntervalSince1970
    }

    private struct Current { var key: String; var W: Int; var H: Int; var live: LiveScene; var id: Int }
    private var cur: Current?, pending: Current?
    private var dayShown = -1.0, tAnim = 0.0, lastNow = -1.0, sceneCounter = 0

    /// Load the data (Data/coasts.json, Data/sites.json) and compile Windward.metal from `resources`. Call on `queue`.
    init?(resources dir: URL) {
        dispatchPrecondition(condition: .onQueue(Engine.queue))
        EngineData.directory = dir.appendingPathComponent("Data")
        guard EngineData.biomes.exists, Shader.shared(source: dir.appendingPathComponent("Windward.metal"), uniforms: GU.names, palms: Scene.GPU_PALMS) != nil else { return nil }
    }

    private func target() -> (key: String, W: Int, H: Int, seed: Double) {
        let seed = seedSetting == "daily" ? Daylight.dayKey(clock()) : (Double(seedSetting).map { $0 == 0 ? 1 : $0.rounded(.towardZero) } ?? 1)
        return ([String(W), String(H), String(seed), coast, weather, String(whales)].joined(separator: ":"), W, H, seed)
    }
    private func make(_ t: (key: String, W: Int, H: Int, seed: Double)) -> Current {
        let o = LiveScene.Options(seed: t.seed, biome: coast, W: t.W, H: t.H, weather: weather, sunrise: sunrise, sunset: sunset, whales: whales, fireworks: fireworks)
        sceneCounter += 1
        return Current(key: t.key, W: t.W, H: t.H, live: LiveScene(o, deliverOn: Engine.queue), id: sceneCounter)
    }
    private func install(_ n: Current) {
        cur = n
        setUpBuffers(width: n.W, height: n.H)
    }
    /// A new place, size or weather is built in the background while the old scene keeps animating.
    /// The very first scene is built in one go, since there is nothing to show yet.
    private func rebuild() {
        if W == 0 || H == 0 { return }
        let t = target()
        if let c = cur, t.key == c.key { pending = nil; return }
        if let p = pending, p.key == t.key { return }
        let n = make(t)
        if cur == nil { install(n); pending = nil } else { pending = n }
    }

    /// Change settings: { W, H, coast, seed, weather, whales, fireworks, reel, hour, sunrise, sunset, date }.
    /// `date` (seconds since 1970) sets the clock to that moment, for checks and pictures.
    func set(_ s: [String: Any]) {
        var newScene = false
        func str(_ k: String) -> String? { s[k].map { "\($0)" } }
        if let v = str("coast"), v != coast { coast = v; newScene = true }
        if let v = str("seed"), v != seedSetting { seedSetting = v; newScene = true }
        if let v = str("weather"), v != weather { weather = v; newScene = true }
        if let v = s["W"] as? Int, v != W { W = v; newScene = true }
        if let v = s["H"] as? Int, v != H { H = v; newScene = true }
        if let v = s["whales"] as? Bool, v != whales { whales = v; newScene = true }
        if let v = (s["date"] as? NSNumber)?.doubleValue { clockBase = v; clockReal = Date().timeIntervalSince1970 }
        if s.keys.contains("hour") { hour = (s["hour"] as? NSNumber)?.doubleValue }
        if s.keys.contains("sunrise") { sunrise = (s["sunrise"] as? NSNumber)?.doubleValue }
        if s.keys.contains("sunset") { sunset = (s["sunset"] as? NSNumber)?.doubleValue }
        if let v = s["fireworks"] as? Bool { fireworks = v; cur?.live.opts.fireworks = v; pending?.live.opts.fireworks = v }
        if let v = s["reel"] as? Bool, v != reel {
            reel = v; Happenings.reelMode = v
            if v { reelClock = reelStart() } else { let now = Date().timeIntervalSince1970; clockBase = now; clockReal = now }
        }
        if newScene { rebuild() }
    }

    /// Background work: 0 nothing left, 1 waiting for a scene being built, 2 a new scene is ready (draw now).
    func work(budgetMs: Double) -> Int {
        guard let p = pending else { return 0 }
        if !p.live.warm(clock(), hour) { return 1 }
        pending = nil
        install(p)
        return 2
    }
    var busy: Bool { pending != nil }
    func resume() { lastNow = -1 }

    /// Times in the user's own format (12- or 24-hour, as set in System Settings). Only used on `queue`.
    private static let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; return f
    }()
    /// Every frame names a time (the sunset, for the menu), so each minute's text is kept once made. They're
    /// made afresh each hour (the day, and with it a change of clocks, may have turned) and whenever the
    /// user's region or clock settings change.
    private static var clockTexts: [Int: String] = [:], clockTextsHour = -1.0
    private static let localeWatch: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { _ in Engine.queue.async { Engine.clockTexts = [:] } }
    private static func clockText(_ h: Double) -> String {
        _ = localeWatch
        let minutes = Int((Num.mod(h, 24) * 60).rounded(.down))
        let hourNow = (Date().timeIntervalSince1970 / 3600).rounded(.down)
        if hourNow != clockTextsHour { clockTexts = [:]; clockTextsHour = hourNow }
        if let t = clockTexts[minutes] { return t }
        let t = timeFormat.string(from: Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minutes * 60)))
        clockTexts[minutes] = t
        return t
    }
    /// The time of day the light is nearest, by name ("Golden hour").
    private static var lightNames: [String: String] = [:]
    private static func lightName(_ i: LiveInfo) -> String {
        let k = i.f < 0.5 ? i.from : i.to
        if let n = lightNames[k] { return n }
        let n = EngineData.tods[k]["name"].str ?? k.capitalized
        lightNames[k] = n
        return n
    }

    private func hudText(_ i: LiveInfo) -> String {
        let tide = i.tide > 0.33 ? "High tide" : i.tide < -0.33 ? "Low tide" : "Mid tide"
        let crowd = i.crowd < 0.08 ? "Empty beach" : i.crowd < 0.35 ? "Quiet beach" : i.crowd < 0.7 ? "Busy beach" : "Packed beach"
        // the menu bar already shows the time; the scene's own clock only matters while the highlights play
        let clock = reel ? "\(Engine.clockText(i.hour))  ·  " : ""
        var lines = [
            "\(i.biomeName) · \(i.place)",
            "\(clock)\(Engine.lightName(i))  ·  \(i.weather)\(i.fireworks ? "  ·  Fireworks" : "")",
            "Sunrise \(Engine.clockText(i.sunrise))  ·  Sunset \(Engine.clockText(i.sunset))  ·  \(crowd)  ·  \(tide)",
        ]
        if reel { lines.append("Highlight: " + ((i.scene.happenings?.showing).flatMap { $0.isEmpty ? nil : $0 } ?? "waiting for the next one…")) }
        return lines.joined(separator: "\n")
    }

    // MARK: - GPU buffers

    /// Shared with the scene for the current place: shader inputs, sprite layers, fireworks, palm poses, rain.
    private var uniforms: MTLBuffer?, layerBufs: [MTLBuffer] = [], shadeBuf: MTLBuffer?, fireworksBuf: MTLBuffer?, palmPoses: MTLBuffer?, rainRecords: MTLBuffer?, rainLayer: MTLBuffer?
    private var gp: GPUFrame?
    private var fireworksUsed = false, rainLastFrame = false
    private static let rainCapacity = 65_536
    /// The place's fixed data, bound at buffers 1...14, 22...25 and 28 (see Windward.metal), and what it was made from.
    private var statics: [Int: MTLBuffer] = [:]
    private var keys: [Int: String] = [:]
    private var lastCommand: MTLCommandBuffer?
    private var lastSnapshotLook = -1e9
    /// For profiling: the last frame's CPU time and its GPU time, in milliseconds.
    private(set) var lastCPUMs = 0.0, lastGPUMs = 0.0

    private func setUpBuffers(width: Int, height: Int) {
        guard let sh = Shader.current else { return }
        lastCommand?.waitUntilCompleted()
        let n = width * height, bytes = n * 4
        func buf(_ len: Int) -> MTLBuffer? {
            guard let b = sh.device.makeBuffer(length: len, options: .storageModeShared) else { return nil }
            memset(b.contents(), 0, len)
            return b
        }
        uniforms = buf(sh.uniformCount * 4)
        layerBufs = (0..<6).compactMap { _ in buf(bytes) }
        shadeBuf = buf(bytes)
        fireworksBuf = buf(bytes); palmPoses = buf(sh.palmCount); rainRecords = buf(Engine.rainCapacity * 16); rainLayer = buf(bytes)
        fireworksUsed = false; rainLastFrame = false; keys = [:]
        guard let u = uniforms, layerBufs.count == 6, let sb = shadeBuf, let pp = palmPoses, let rr = rainRecords else { gp = nil; return }
        let L = layerBufs.map { SpriteLayer($0.contents().assumingMemoryBound(to: UInt32.self), count: n) }
        let shade = SpriteLayer(sb.contents().assumingMemoryBound(to: UInt32.self), count: n)
        for l in L { l.shade = shade }
        gp = GPUFrame(U: u.contents().assumingMemoryBound(to: Float.self), towels: L[0], under: L[1], mid: L[2], top: L[3], rain: L[4], lights: L[5], shade: shade,
                      palms: pp.contents().assumingMemoryBound(to: UInt8.self), palmCapacity: sh.palmCount,
                      rainRecords: rr.contents().assumingMemoryBound(to: Float.self), rainCapacity: Engine.rainCapacity)
    }

    private func upload<T>(_ a: [T], to slot: Int, device: MTLDevice) {
        statics[slot] = a.isEmpty ? device.makeBuffer(length: 4, options: .storageModeShared)
                                  : a.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
    }

    // MARK: - a frame

    /// Work out the frame at `nowMs` (a monotonic clock) and draw it into `target`, which gets the frame's
    /// size and returns where to draw (and the drawable to present, if any). Nil while there's no scene yet.
    func frame(nowMs: Double, wantHud: Bool, into target: (Int, Int) -> (texture: MTLTexture, present: MTLDrawable?)?) -> Frame? {
        guard let sh = Shader.current else { return nil }
        // the scene is about to rewrite the layers, so the GPU must have finished reading them
        if let last = lastCommand { last.waitUntilCompleted(); lastGPUMs = (last.gpuEndTime - last.gpuStartTime) * 1000 }
        guard let c = cur, let gp, let u = uniforms, let f = fireworksBuf, let rl = rainLayer else { return nil }
        let t0 = CACurrentMediaTime()
        let dt = lastNow < 0 ? 0 : min(0.25, (nowMs - lastNow) / 1000)
        lastNow = nowMs; tAnim += dt
        var reelLooped = false
        if reel {
            let busy = c.live.primary?.happenings?.busy ?? false
            let h = Calendar.current.dateComponents([.hour, .minute], from: clock())
            let hr = Double(h.hour ?? 12) + Double(h.minute ?? 0) / 60
            reelClock += dt * (busy ? 1 : hr >= 6.5 && hr < 20 ? Engine.REEL_DAY : Engine.REEL_NIGHT)
            if hr >= 21.5 { reelClock = reelStart(); reelLooped = true }
        }
        let date = clock()
        if seedSetting == "daily" && Daylight.dayKey(date) != dayShown { dayShown = Daylight.dayKey(date); rebuild() }
        let info = c.live.frame(date, tAnim, gp, fireworksBuf: f.contents().assumingMemoryBound(to: UInt32.self), fireworksUsed: &fireworksUsed, hourOverride: hour)
        let w = c.W, h = c.H

        // upload what changed: the place (fixed data and cloud and fog fields), the background, the water shadows
        let sceneKey = "\(c.id):\(ObjectIdentifier(info.scene).hashValue)"
        if keys[3] != sceneKey {
            let g = info.scene.gpuStatic(), d = sh.device
            upload(g.T, to: 2, device: d); upload(g.dn, to: 3, device: d); upload(g.flags, to: 4, device: d); upload(g.shore, to: 6, device: d)
            upload(g.breakN, to: 7, device: d); upload(g.cox, to: 8, device: d); upload(g.coy, to: 9, device: d); upload(g.cph, to: 10, device: d)
            upload(g.over, to: 11, device: d); upload(g.canopy, to: 12, device: d)
            upload(info.scene.cloudTex?.a ?? [], to: 13, device: d); upload(info.scene.fogTex?.a ?? [], to: 14, device: d)
            upload(g.palmStart, to: 22, device: d); upload(g.palmList, to: 23, device: d); upload(g.palmInfo, to: 24, device: d); upload(g.palmAtlas, to: 25, device: d)
            upload(g.lmap, to: 28, device: d)
            keys = [3: sceneKey]
        }
        if keys[4] != info.baseKey { upload(info.base, to: 1, device: sh.device); keys[4] = info.baseKey }
        if keys[5] != info.wshKey { upload(info.wshade, to: 5, device: sh.device); keys[5] = info.wshKey }
        lastCPUMs = (CACurrentMediaTime() - t0) * 1000

        guard let (texture, drawable) = target(w, h), let cb = sh.queue.makeCommandBuffer() else { return nil }
        // rain: clear last frame's drops, then draw this frame's
        let rainCount = Int(gp.U[GU.rainCount.rawValue])
        if rainCount > 0 || rainLastFrame, let blit = cb.makeBlitCommandEncoder() { blit.fill(buffer: rl, range: 0..<rl.length, value: 0); blit.endEncoding() }
        rainLastFrame = rainCount > 0
        if rainCount > 0, let enc = cb.makeComputeCommandEncoder() {
            enc.setComputePipelineState(sh.rainPipeline)
            enc.setBuffer(u, offset: 0, index: 0); enc.setBuffer(rainRecords, offset: 0, index: 1); enc.setBuffer(statics[2], offset: 0, index: 2); enc.setBuffer(rl, offset: 0, index: 3)
            enc.dispatchThreads(MTLSize(width: rainCount, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
            enc.endEncoding()
        }
        guard let enc = cb.makeComputeCommandEncoder() else { return nil }
        enc.setComputePipelineState(sh.pipeline)
        enc.setTexture(texture, index: 0)
        enc.setBuffer(u, offset: 0, index: 0)
        for slot in Array(1...14) + Array(22...25) + [28] { enc.setBuffer(statics[slot], offset: 0, index: slot) }
        for (k, b) in layerBufs.enumerated() { enc.setBuffer(b, offset: 0, index: 15 + k) }
        enc.setBuffer(f, offset: 0, index: 21)
        enc.setBuffer(palmPoses, offset: 0, index: 26)
        enc.setBuffer(rl, offset: 0, index: 27)
        enc.setBuffer(shadeBuf, offset: 0, index: 29)
        enc.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        enc.endEncoding()
        // `defaults write app.windward.wallpaper debugSnapshot /path/to.png` saves the next frame as drawn
        // (looked for once a second: reading the defaults every frame costs more than the rest of this)
        var snapshot: String? = nil
        if t0 - lastSnapshotLook >= 1 || t0 < lastSnapshotLook { lastSnapshotLook = t0; snapshot = UserDefaults.standard.string(forKey: "debugSnapshot") }
        if let path = snapshot,
           let copy = sh.device.makeBuffer(length: w * h * 4, options: .storageModeShared), let blit = cb.makeBlitCommandEncoder() {
            UserDefaults.standard.removeObject(forKey: "debugSnapshot")
            blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                      to: copy, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4)
            blit.endEncoding()
            cb.addCompletedHandler { _ in Engine.savePNG(copy, width: w, height: h, to: path) }
        }
        if let d = drawable { cb.present(d) }
        cb.commit()
        lastCommand = cb
        return Frame(width: w, height: h, hud: wantHud || reel ? hudText(info) : nil,
                     place: "\(info.biomeName) · \(info.place)",
                     conditions: "\(info.weather)  ·  \(Engine.lightName(info))  ·  Sunset \(Engine.clockText(info.sunset))",
                     reelLooped: reelLooped)
    }

    /// For checks: draw the frame into a texture and wait for it.
    func frame(nowMs: Double, wantHud: Bool, into texture: MTLTexture) -> Frame? {
        let f = frame(nowMs: nowMs, wantHud: wantHud, into: { _, _ in (texture, nil) })
        lastCommand?.waitUntilCompleted()
        return f
    }

    private static func savePNG(_ buf: MTLBuffer, width w: Int, height h: Int, to path: String) {
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) // B, G, R, A bytes
        guard let provider = CGDataProvider(data: Data(bytes: buf.contents(), count: w * h * 4) as CFData),
              let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: provider, decode: nil,
                                shouldInterpolate: false, intent: .defaultIntent),
              let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dst, img, nil)
        CGImageDestinationFinalize(dst)
    }
}

/// The compiled kernels, shared by every display.
final class Shader: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState
    let rainPipeline: MTLComputePipelineState
    let uniformCount: Int
    let palmCount: Int
    private(set) static var current: Shader?

    static func shared(source: URL, uniforms: [String], palms: Int) -> Shader? {
        if let s = current { return s }
        current = Shader(source: source, uniforms: uniforms, palms: palms)
        return current
    }

    private init?(source: URL, uniforms: [String], palms: Int) {
        guard !uniforms.isEmpty, let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let src = try? String(contentsOf: source, encoding: .utf8) else { return nil }
        // the shader input names come from one list (GU), so they're defined in one place only
        let defines = uniforms.enumerated().map { "#define U_\($1) \($0)" }.joined(separator: "\n")
        let options = MTLCompileOptions()
        options.fastMathEnabled = false // keep the arithmetic close to the CPU's
        do {
            let lib = try device.makeLibrary(source: defines + "\n" + src, options: options)
            guard let fn = lib.makeFunction(name: "windwardKernel"), let rain = lib.makeFunction(name: "rainKernel") else { return nil }
            pipeline = try device.makeComputePipelineState(function: fn)
            rainPipeline = try device.makeComputePipelineState(function: rain)
        } catch {
            NSLog("Windward: couldn't build the shader: %@", "\(error)")
            return nil
        }
        self.device = device
        self.queue = queue
        uniformCount = uniforms.count
        palmCount = max(1, palms)
    }
}
