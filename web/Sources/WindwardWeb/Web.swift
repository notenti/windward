// The web's stand-in for Engine.swift: the same scene code fills the same buffers, and the page (site/live/)
// uploads them to WebGPU at the binding slots Windward.metal uses, numbered the same:
//
//   0 shader inputs (GU)     1–14 the place and its light      15–20 sprite layers   21 fireworks
//   22–25 palm atlas         26 palm poses                     28 lamplight          29 moving shadows
//   30 raindrops (the rain kernel draws them into slot 27, which lives only on the GPU)
//
// Every call happens on the page's one thread, between frames.

import FoundationEssentials

/// One buffer the page reads: where it is, how long, and a version that moves when its contents are replaced.
final class Slot {
    private(set) var ptr: UnsafeMutableRawPointer
    private(set) var len: Int
    private(set) var version = 0
    init(_ len: Int) {
        self.len = max(4, len)
        ptr = .allocate(byteCount: self.len, alignment: 16)
        ptr.initializeMemory(as: UInt8.self, repeating: 0, count: self.len)
    }
    deinit { ptr.deallocate() }
    func replace<T>(with a: [T]) {
        let n = a.count * MemoryLayout<T>.stride
        if n > len || max(4, n) < len / 2 { ptr.deallocate(); len = max(4, n); ptr = .allocate(byteCount: len, alignment: 16) }
        else { len = max(4, n) }
        a.withUnsafeBytes { if n > 0 { ptr.copyMemory(from: $0.baseAddress!, byteCount: n) } }
        version += 1
    }
}

private nonisolated(unsafe) var slots: [Int: Slot] = [:]
private nonisolated(unsafe) var live: LiveScene?
private nonisolated(unsafe) var gp: GPUFrame?
private nonisolated(unsafe) var layerOf: [Int: SpriteLayer] = [:]
private nonisolated(unsafe) var fireworksUsed = false, fireworksShown = false
private nonisolated(unsafe) var tAnim = 0.0, lastNow = -1.0
private nonisolated(unsafe) var keys: [Int: String] = [:]
/// each sprite layer's pixels that changed this frame, as [first, end): what was drawn last frame (cleared now)
/// and what's drawn this one
private nonisolated(unsafe) var spans: [Int: (Int, Int)] = [:], drawnBefore: [Int: (Int, Int)] = [:]
private let rainCapacity = 65_536

// MARK: - the page's side

private nonisolated(unsafe) var strBuf = [UInt8](repeating: 0, count: 256)
private nonisolated(unsafe) var fileBuf: UnsafeMutableRawPointer?
private func str(_ n: Int32) -> String { String(decoding: strBuf[0..<Int(min(256, max(0, n)))], as: UTF8.self) }

/// 256 bytes the page writes short strings into (a coast, a file name) before a call that takes their length.
@_expose(wasm, "ww_strbuf") @_cdecl("ww_strbuf")
func ww_strbuf() -> UnsafeMutableRawPointer { strBuf.withUnsafeMutableBytes { $0.baseAddress! } }

/// Room for a data file of n bytes, for ww_provide.
@_expose(wasm, "ww_alloc") @_cdecl("ww_alloc")
func ww_alloc(_ n: Int32) -> UnsafeMutableRawPointer {
    fileBuf?.deallocate()
    fileBuf = .allocate(byteCount: Int(max(1, n)), alignment: 16)
    return fileBuf!
}

/// The n bytes the page put in ww_alloc's room are the data file named in the string buffer (coasts.json, sites.json).
@_expose(wasm, "ww_provide") @_cdecl("ww_provide")
func ww_provide(_ nameLen: Int32, _ n: Int32) {
    guard let b = fileBuf else { return }
    EngineData.provided[str(nameLen)] = Data(bytes: b, count: Int(n))
}

/// After the data's provided: how many shader inputs there are, or 0 if the data didn't load.
@_expose(wasm, "ww_init") @_cdecl("ww_init")
func ww_init() -> Int32 { EngineData.biomes.exists ? Int32(GU.allCases.count) : 0 }

private nonisolated(unsafe) var unames = Array(GU.names.joined(separator: ",").utf8)
/// The shader inputs' names, comma separated, in order (the page writes the shader's U_ constants from them).
@_expose(wasm, "ww_unames") @_cdecl("ww_unames")
func ww_unames() -> UnsafeMutableRawPointer { unames.withUnsafeMutableBytes { $0.baseAddress! } }
@_expose(wasm, "ww_unames_len") @_cdecl("ww_unames_len")
func ww_unames_len() -> Int32 { Int32(unames.count) }

/// The day's seed, as the app makes it for "a new beach every day": 20261207 for 7 December 2026 (UTC here).
@_expose(wasm, "ww_daykey") @_cdecl("ww_daykey")
func ww_daykey(_ unix: Double) -> Double { Daylight.dayKey(Date(timeIntervalSince1970: unix)) }

private nonisolated(unsafe) var weather = "auto"
/// The weather for scenes from now on, named in the string buffer ("auto": the day's own; "storm", …), for checks.
@_expose(wasm, "ww_weather") @_cdecl("ww_weather")
func ww_weather(_ len: Int32) { weather = len > 0 ? str(len) : "auto" }

/// A new scene: the coast named in the string buffer, from `seed`, W×H art pixels. Its first frame builds it.
@_expose(wasm, "ww_scene") @_cdecl("ww_scene")
func ww_scene(_ coastLen: Int32, _ seed: Double, _ W: Int32, _ H: Int32) {
    let w = Int(W), h = Int(H), n = w * h, bytes = n * 4
    queuedWork.removeAll()  // anything still building for the last scene
    live = LiveScene(.init(seed: seed, biome: str(coastLen), W: w, H: h, weather: weather), deliverOn: DispatchQueue(label: "windward.web"))
    slots = [:]
    slots[0] = Slot(GU.allCases.count * 4)
    for s in Array(15...21) + [29] { slots[s] = Slot(bytes) }
    slots[26] = Slot(Scene.GPU_PALMS)
    slots[30] = Slot(rainCapacity * 16)
    layerOf = [:]
    for s in Array(15...20) + [29] { layerOf[s] = SpriteLayer(slots[s]!.ptr.assumingMemoryBound(to: UInt32.self), count: n) }
    for s in 15...20 { layerOf[s]!.shade = layerOf[29] }
    gp = GPUFrame(U: slots[0]!.ptr.assumingMemoryBound(to: Float.self),
                  towels: layerOf[15]!, under: layerOf[16]!, mid: layerOf[17]!, top: layerOf[18]!, rain: layerOf[19]!, lights: layerOf[20]!,
                  shade: layerOf[29]!, palms: slots[26]!.ptr.assumingMemoryBound(to: UInt8.self), palmCapacity: Scene.GPU_PALMS,
                  rainRecords: slots[30]!.ptr.assumingMemoryBound(to: Float.self), rainCapacity: rainCapacity)
    keys = [:]; spans = [:]; drawnBefore = [:]
    tAnim = 0; lastNow = -1; fireworksUsed = false; fireworksShown = false
}

/// Step the scene to nowMs (a monotonic clock), at the wall-clock moment `unix` and the hour of the day `hour`
/// (the visitor's own; WebAssembly here only knows UTC). 1 when the buffers hold a frame.
@_expose(wasm, "ww_frame") @_cdecl("ww_frame")
func ww_frame(_ nowMs: Double, _ unix: Double, _ hour: Double) -> Int32 {
    guard let live, let gp, let fw = slots[21] else { return 0 }
    let dt = lastNow < 0 ? 0 : min(0.25, (nowMs - lastNow) / 1000)
    lastNow = nowMs; tAnim += dt
    let info = live.frame(Date(timeIntervalSince1970: unix), tAnim, gp, fireworksBuf: fw.ptr.assumingMemoryBound(to: UInt32.self),
                          fireworksUsed: &fireworksUsed, hourOverride: hour)
    // the place's fixed data, its background and its water shadows, when they change (as Engine.frame)
    func put<T>(_ a: [T], _ s: Int) {
        if slots[s] == nil { slots[s] = Slot(4) }
        slots[s]!.replace(with: a)
    }
    let sceneKey = "\(ObjectIdentifier(info.scene).hashValue)"
    if keys[3] != sceneKey {
        let g = info.scene.gpuStatic()
        put(g.T, 2); put(g.dn, 3); put(g.flags, 4); put(g.shore, 6); put(g.swellShore, 7); put(g.cox, 8); put(g.coy, 9); put(g.cph, 10)
        put(g.over, 11); put(g.canopy, 12); put(info.scene.cloudTex?.a ?? [], 13); put(info.scene.fogTex?.a ?? [], 14)
        put(g.palmStart, 22); put(g.palmList, 23); put(g.palmInfo, 24); put(g.palmAtlas, 25); put(g.lmap, 28)
        keys = [3: sceneKey]
    }
    if keys[4] != info.baseKey { put(info.base, 1); keys[4] = info.baseKey }
    if keys[5] != info.wshKey { put(info.wshade, 5); keys[5] = info.wshKey }
    // what changed in each sprite layer: the layers are cleared and drawn again every frame, so every pixel
    // drawn this frame is in its list, and every pixel cleared was drawn the frame before
    for (s, L) in layerOf {
        var lo = Int.max, hi = 0
        for i in L.dirty { let i = Int(i); if i < lo { lo = i }; if i >= hi { hi = i + 1 } }
        let now = lo == .max ? (0, 0) : (lo, hi), before = drawnBefore[s] ?? (0, 0)
        spans[s] = now.1 == 0 ? before : before.1 == 0 ? now : (min(now.0, before.0), max(now.1, before.1))
        drawnBefore[s] = now
    }
    // the fireworks layer is redrawn whole while there are fireworks, and once more to clear it after
    spans[21] = fireworksUsed || fireworksShown ? (0, slots[21]!.len / 4) : (0, 0)
    fireworksShown = fireworksUsed
    return 1
}

/// Run up to `limit` queued background jobs (scenes for the next time of day, the sun's moved shadows).
@_expose(wasm, "ww_drain") @_cdecl("ww_drain")
func ww_drain(_ limit: Int32) -> Int32 { Int32(drainQueued(limit: Int(limit))) }

/// How many background jobs are waiting.
@_expose(wasm, "ww_queued") @_cdecl("ww_queued")
func ww_queued() -> Int32 { Int32(queuedWork.count) }

/// Slot s's address, length in bytes and version (-1: no such slot).
@_expose(wasm, "ww_ptr") @_cdecl("ww_ptr")
func ww_ptr(_ s: Int32) -> UnsafeMutableRawPointer? { slots[Int(s)]?.ptr }
@_expose(wasm, "ww_len") @_cdecl("ww_len")
func ww_len(_ s: Int32) -> Int32 { Int32(slots[Int(s)]?.len ?? 0) }
@_expose(wasm, "ww_ver") @_cdecl("ww_ver")
func ww_ver(_ s: Int32) -> Int32 { Int32(slots[Int(s)]?.version ?? -1) }

/// For a layer slot (15–21, 29): the 32-bit pixels that changed this frame, from ww_span_lo to ww_span_hi.
@_expose(wasm, "ww_span_lo") @_cdecl("ww_span_lo")
func ww_span_lo(_ s: Int32) -> Int32 { Int32(spans[Int(s)]?.0 ?? 0) }
@_expose(wasm, "ww_span_hi") @_cdecl("ww_span_hi")
func ww_span_hi(_ s: Int32) -> Int32 { Int32(spans[Int(s)]?.1 ?? 0) }
