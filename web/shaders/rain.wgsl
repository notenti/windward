// Windward.metal's rainKernel in WGSL: one thread per drop or splash, laid into the rain layer RG (slot 27).
// Kept in step with Windward.metal as windward.wgsl is (see there).
@group(0) @binding(0) var<storage, read> M: array<u32>;
@group(0) @binding(1) var<storage, read> O: array<u32, 32>;
@group(0) @binding(2) var<storage, read_write> RG: array<u32>;
fn U(k: u32) -> f32 { return bitcast<f32>(M[O[0] + k]); }
fn rec(i: u32) -> f32 { return bitcast<f32>(M[O[30] + i]); }
fn Tb(i: i32) -> u32 { let b = u32(i); return (M[O[2] + (b >> 2u)] >> ((b & 3u) * 8u)) & 255u; }
fn unpackc(v: u32) -> vec3f { return vec3f(f32(v & 255u), f32((v >> 8u) & 255u), f32((v >> 16u) & 255u)); }
fn roundHalfUp(v: f32) -> i32 { return i32(floor(v + 0.5)); }
fn putPx(W: i32, H: i32, x: i32, y: i32, c: vec3f, a: f32) {
    if (x < 0 || y < 0 || x >= W || y >= H) { return; }
    let i = y * W + x; let p = RG[i]; let ia = 1.0 - a;
    let v = clamp(c, vec3f(0.0), vec3f(255.0)) * a + unpackc(p) * ia;
    let A = 255.0 * a + f32(p >> 24u) * ia;
    // Metal's round() is half away from zero; these are never negative
    RG[i] = (u32(floor(A + 0.5)) << 24u) | (u32(floor(v.b + 0.5)) << 16u) | (u32(floor(v.g + 0.5)) << 8u) | u32(floor(v.r + 0.5));
}
@compute @workgroup_size(64)
fn rainKernel(@builtin(global_invocation_id) g: vec3u) {
    let gid = g.x;
    if (gid >= u32(U(U_rainCount))) { return; }
    let W = i32(U(U_W)); let H = i32(U(U_H));
    let x = rec(gid * 4u); let y = rec(gid * 4u + 1u); let kind = rec(gid * 4u + 2u); let v = rec(gid * 4u + 3u);
    if (kind < 0.5) {
        for (var j = 0; j < i32(v); j++) { putPx(W, H, roundHalfUp(x - f32(j) * 0.35), roundHalfUp(y - f32(j)), vec3f(210.0, 220.0, 228.0), 0.45); }
    } else if (kind < 1.5) {
        let r = i32(v); let cx = i32(x); let cy = i32(y);
        let off = array<vec2i, 4>(vec2i(r, 0), vec2i(-r, 0), vec2i(0, r), vec2i(0, -r));
        for (var k = 0; k < 4; k++) {
            let px = cx + off[k].x; let py = cy + off[k].y;
            if (px < 0 || py < 0 || px >= W || py >= H || Tb(py * W + px) != 0u) { continue; }
            putPx(W, H, px, py, vec3f(200.0, 215.0, 225.0), U(U_rainA));
        }
    } else {
        putPx(W, H, i32(x), i32(y), vec3f(190.0, 200.0, 208.0), 0.35);
    }
}
