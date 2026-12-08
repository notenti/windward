// The live beach, off the page's thread: Windward's own engine (engine.wasm, built from the app's Swift by
// web/build.sh) steps the scene at the app's 12 frames a second, and WebGPU draws it with the app's kernel
// (windward.wgsl, Windward.metal in WGSL) into the canvas the page handed over.
//
// The page says:  { canvas, W, H }  once, then  { coast }  to show a beach and  { visible }  as it hides and shows.
// It hears:       { ready: coast }  once a beach's first frame is up, or  { failed: why }.

const FPS = 12, FRAME = 1000 / FPS;
// Frames go out on the display's own refresh (a worker's requestAnimationFrame) at an even 12 a second, so each
// one is held for the same number of screen refreshes. Without it, setTimeout's frames land unevenly: choppy.
const raf = self.requestAnimationFrame?.bind(self);
let x, mem, nU, unames, device, pipe, rpipe, ctx, tex, Obuf, RG, W, H;
let coast = null, visible = true, timer = 0, failed = false, due = 0;

// just enough WASI for an engine that reads no files and prints nothing
const wasi = new Proxy({
  clock_time_get(id, _prec, out) {
    new DataView(mem.buffer).setBigUint64(out, BigInt(Math.round((id === 0 ? Date.now() : performance.now()) * 1e6)), true);
    return 0;
  },
  random_get(p, n) { crypto.getRandomValues(new Uint8Array(mem.buffer, p, n)); return 0; },
  args_sizes_get(a, b) { const v = new DataView(mem.buffer); v.setUint32(a, 0, true); v.setUint32(b, 0, true); return 0; },
  environ_sizes_get(a, b) { const v = new DataView(mem.buffer); v.setUint32(a, 0, true); v.setUint32(b, 0, true); return 0; },
  args_get: () => 0, environ_get: () => 0,
  fd_write(_fd, iovs, n, out) {
    const v = new DataView(mem.buffer); let t = 0;
    for (let k = 0; k < n; k++) t += v.getUint32(iovs + k * 8 + 4, true);
    v.setUint32(out, t, true); return 0;
  },
  fd_prestat_get: () => 8, // no preopened folders (EBADF ends the list)
  proc_exit(c) { throw new Error(`the engine exited (${c})`); },
}, { get: (o, k) => o[k] || (() => 52) }); // anything else: ENOSYS

const enc = new TextEncoder();
function str(s) { const b = enc.encode(s); new Uint8Array(mem.buffer, x.ww_strbuf(), 256).set(b.subarray(0, 256)); return Math.min(256, b.length); }
function fail(why) { if (failed) return; failed = true; stop(); postMessage({ failed: String(why) }); }

async function start(canvas) {
  if (!navigator.gpu) throw new Error("no WebGPU");
  const url = (f) => new URL(f, import.meta.url);
  const adapterP = navigator.gpu.requestAdapter();
  const [{ instance }, coasts, sites, main, rain] = await Promise.all([
    WebAssembly.instantiateStreaming(fetch(url("engine.wasm")), { wasi_snapshot_preview1: wasi }),
    fetch(url("coasts.json")).then((r) => r.arrayBuffer()), fetch(url("sites.json")).then((r) => r.arrayBuffer()),
    fetch(url("windward.wgsl")).then((r) => r.text()), fetch(url("rain.wgsl")).then((r) => r.text()),
  ]);
  x = instance.exports; mem = x.memory;
  x._initialize();
  for (const [name, buf] of [["coasts.json", coasts], ["sites.json", sites]]) {
    const p = x.ww_alloc(buf.byteLength);
    new Uint8Array(mem.buffer, p, buf.byteLength).set(new Uint8Array(buf));
    x.ww_provide(str(name), buf.byteLength);
  }
  nU = x.ww_init();
  if (!nU) throw new Error("the engine's data didn't load");
  unames = new TextDecoder().decode(new Uint8Array(mem.buffer, x.ww_unames(), x.ww_unames_len())).split(",");

  const adapter = await adapterP;
  if (!adapter) throw new Error("no WebGPU adapter");
  device = await adapter.requestDevice({ requiredLimits: {
    maxStorageBufferBindingSize: adapter.limits.maxStorageBufferBindingSize, maxBufferSize: adapter.limits.maxBufferSize } });
  device.lost.then((info) => fail(`the GPU went away (${info.message})`));
  // the shader inputs' indices, as the app writes #defines in front of Windward.metal
  const defs = unames.map((n, k) => `const U_${n} = ${k}u;`).join("\n") + "\n";
  const compile = async (code, entryPoint) => {
    const module = device.createShaderModule({ code: defs + code });
    const errs = (await module.getCompilationInfo()).messages.filter((m) => m.type === "error");
    if (errs.length) throw new Error(`${entryPoint}: ${errs[0].lineNum - 1 - unames.length}: ${errs[0].message}`);
    return device.createComputePipelineAsync({ layout: "auto", compute: { module, entryPoint } });
  };
  [pipe, rpipe] = await Promise.all([compile(main, "windwardKernel"), compile(rain, "rainKernel")]);

  canvas.width = W; canvas.height = H;
  ctx = canvas.getContext("webgpu");
  ctx.configure({ device, format: "rgba8unorm", usage: GPUTextureUsage.COPY_DST | GPUTextureUsage.RENDER_ATTACHMENT, alphaMode: "opaque" });
  tex = device.createTexture({ size: [W, H], format: "rgba8unorm", usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.COPY_SRC });
  Obuf = device.createBuffer({ size: 128, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
  RG = device.createBuffer({ size: W * H * 4, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
}

// Every slot of Windward.metal (but 27, the rain the GPU draws) packed at 16-byte steps into one buffer, M, laid
// out again whenever a slot's size changes (a new scene). The fixed slots go up when their version moves; the
// sprite layers only where they changed.
const SLOTS = Array.from({ length: 31 }, (_, k) => k).filter((s) => s !== 27);
const LAYERS = new Set([15, 16, 17, 18, 19, 20, 21, 29]);
let Mbuf, layout = "", offs = new Uint32Array(32), vers = {}, bind, rbind;
function upload() {
  const lens = SLOTS.map((s) => x.ww_len(s)), key = lens.join(",");
  let all = false;
  if (key !== layout) {
    let at = 0;
    for (const [k, s] of SLOTS.entries()) { offs[s] = at / 4; at += Math.ceil(Math.max(4, lens[k]) / 16) * 16; }
    Mbuf?.destroy();
    Mbuf = device.createBuffer({ size: at, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
    device.queue.writeBuffer(Obuf, 0, offs);
    const buf = (b) => ({ buffer: b });
    bind = device.createBindGroup({ layout: pipe.getBindGroupLayout(0), entries: [
      { binding: 0, resource: buf(Mbuf) }, { binding: 1, resource: buf(Obuf) }, { binding: 2, resource: buf(RG) }, { binding: 3, resource: tex.createView() }] });
    rbind = device.createBindGroup({ layout: rpipe.getBindGroupLayout(0), entries: [
      { binding: 0, resource: buf(Mbuf) }, { binding: 1, resource: buf(Obuf) }, { binding: 2, resource: buf(RG) }] });
    layout = key; vers = {}; all = true;
  }
  const U = new Float32Array(mem.buffer, x.ww_ptr(0), nU), rainCount = U[unames.indexOf("rainCount")];
  for (const [k, s] of SLOTS.entries()) {
    const p = x.ww_ptr(s), n = lens[k] & ~3;
    if (!n) continue;
    if (LAYERS.has(s) && !all) {
      const lo = x.ww_span_lo(s) * 4, hi = Math.min(n, x.ww_span_hi(s) * 4);
      if (hi > lo) device.queue.writeBuffer(Mbuf, offs[s] * 4 + lo, mem.buffer, p + lo, hi - lo);
    } else if (s === 30) {
      const m = Math.min(n, rainCount * 16);
      if (m > 0) device.queue.writeBuffer(Mbuf, offs[s] * 4, mem.buffer, p, m);
    } else if (all || s === 0 || s === 26 || vers[s] !== x.ww_ver(s)) {
      vers[s] = x.ww_ver(s);
      device.queue.writeBuffer(Mbuf, offs[s] * 4, mem.buffer, p, n);
    }
  }
  return rainCount;
}

function draw() {
  const rainCount = upload();
  const cb = device.createCommandEncoder();
  cb.clearBuffer(RG);
  const pass = cb.beginComputePass();
  if (rainCount > 0) { pass.setPipeline(rpipe); pass.setBindGroup(0, rbind); pass.dispatchWorkgroups(Math.ceil(rainCount / 64)); }
  pass.setPipeline(pipe); pass.setBindGroup(0, bind); pass.dispatchWorkgroups(Math.ceil(W / 16), Math.ceil(H / 16));
  pass.end();
  cb.copyTextureToTexture({ texture: tex }, { texture: ctx.getCurrentTexture() }, [W, H]);
  device.queue.submit([cb.finish()]);
}

// the visitor's own time of day, as the app follows the Mac's clock
function step() {
  const d = new Date();
  const hour = d.getHours() + d.getMinutes() / 60 + d.getSeconds() / 3600 + d.getMilliseconds() / 3.6e6;
  if (!x.ww_frame(performance.now(), d.getTime() / 1000, hour)) return false;
  draw();
  return true;
}
function stop() { if (raf) cancelAnimationFrame(timer); else clearTimeout(timer); timer = 0; }
function run() { if (!timer && !failed && visible && coast) { due = 0; timer = raf ? raf(tick) : setTimeout(tick, 0); } }
function tick(now = performance.now()) {
  timer = 0;
  if (failed || !visible || !coast) return;
  try {
    if (raf && now < due - 2) { timer = raf(tick); return; } // not this refresh: the frame before is still showing
    step();
    due = due && now - due < FRAME ? due + FRAME : now + FRAME; // on the beat; after a stall, a new beat
    // then one background job (a scene for the next time of day, the sun's moved shadows) in the time before
    // the next frame, never in front of a frame
    if (x.ww_queued()) x.ww_drain(1);
    timer = raf ? raf(tick) : setTimeout(tick, Math.max(0, due - performance.now()));
  } catch (e) { fail(e); }
}

// Before a beach moves: the jobs a new scene queues (its shadows, its next scenes) are done all at once, so they
// don't hold up its first seconds' frames. The first beach is still hidden; a later one holds its first frame
// meanwhile (a tenth to a quarter of a second). A second and a half at most.
function warm() {
  const until = performance.now() + 1500;
  while (x.ww_queued() && performance.now() < until) x.ww_drain(1);
}

async function show(k) {
  coast = k;
  stop();
  // the day's beach, as the app picks it with "a new beach every day"
  x.ww_scene(str(k), x.ww_daykey(Date.now() / 1000), W, H);
  if (!step()) throw new Error("no frame");
  warm();
  if (!step()) throw new Error("no frame");
  await device.queue.onSubmittedWorkDone();
  if (coast === k) postMessage({ ready: k });
  run();
}

// For web/check: a frame made as tools/snapshot makes one (3 s of animation in 100 ms steps, the background work
// done between them, at a set moment, hour and weather), read back as RGBA bytes to set against the app's.
async function check({ coast: k, seed, unix, hour, weather }) {
  coast = null; stop();
  x.ww_weather(str(weather || ""));
  x.ww_scene(str(k), seed, W, H);
  // drawn every step, as the page does, so the last frame on the GPU is made of each frame's changes alone
  for (let now = 100; now <= 3000; now += 100) { while (x.ww_queued()) x.ww_drain(1); x.ww_frame(now, unix, hour); draw(); }
  const row = Math.ceil(W * 4 / 256) * 256, rb = device.createBuffer({ size: row * H, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ });
  const cb = device.createCommandEncoder();
  cb.copyTextureToBuffer({ texture: tex }, { buffer: rb, bytesPerRow: row }, [W, H]);
  device.queue.submit([cb.finish()]);
  await rb.mapAsync(GPUMapMode.READ);
  const all = new Uint8Array(rb.getMappedRange()), px = new Uint8Array(W * H * 4);
  for (let y = 0; y < H; y++) px.set(all.subarray(y * row, y * row + W * 4), y * W * 4);
  rb.destroy();
  return px;
}

let started = null, wanted = null;
onmessage = async ({ data }) => {
  try {
    if (data.canvas) { W = data.W; H = data.H; started = start(data.canvas); await started; return; }
    if (data.check) { await started; const px = await check(data.check); postMessage({ checked: px }, [px.buffer]); return; }
    if ("visible" in data) { visible = data.visible; if (visible) run(); else stop(); return; }
    if (data.coast && started) {
      wanted = data;
      await started;
      if (!failed && wanted === data) await show(data.coast);
    }
  } catch (e) { fail(e); }
};
