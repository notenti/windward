// Windward.metal's windwardKernel in WGSL, for the live beach on windward.day (site/live/). Every buffer the
// Metal kernel binds separately lives in one storage buffer M, at the word offsets in O (slot numbers as in
// Windward.metal); byte arrays are packed four to a word. The page prepends `const U_<name> = <index>u;` lines,
// as the app prepends #defines.
//
// Ported line for line, and it must stay so: change Windward.metal, change this (and rain.wgsl) to match, then
// run web/check.sh, which compares the two pixel for pixel, and set the hash below to the new Windward.metal's.
// CI fails while it names an older one.
//
// ported-from Windward.metal sha256 8899367c1ae7ed3109f264a0ba9ed9b87ac66c0395c4b958a1b3a1cd05fa4927

@group(0) @binding(0) var<storage, read> M: array<u32>;
@group(0) @binding(1) var<storage, read> O: array<u32, 32>;
@group(0) @binding(2) var<storage, read> RG: array<u32>;
@group(0) @binding(3) var outTex: texture_storage_2d<rgba8unorm, write>;

const PI = 3.14159265358979;
const BAYER = array<f32, 16>(0.5/16, 8.5/16, 2.5/16, 10.5/16, 12.5/16, 4.5/16, 14.5/16, 6.5/16,
                             3.5/16, 11.5/16, 1.5/16, 9.5/16, 15.5/16, 7.5/16, 13.5/16, 5.5/16);

fn U(k: u32) -> f32 { return bitcast<f32>(M[O[0] + k]); }
fn w(s: u32, i: i32) -> u32 { return M[O[s] + u32(i)]; }
fn wu(s: u32, i: u32) -> u32 { return M[O[s] + i]; }
fn fl32(s: u32, i: i32) -> f32 { return bitcast<f32>(M[O[s] + u32(i)]); }
fn by(s: u32, i: i32) -> u32 { let b = u32(i); return (M[O[s] + (b >> 2u)] >> ((b & 3u) * 8u)) & 255u; }

fn bay(x: i32, y: i32) -> f32 { return BAYER[(y & 3) * 4 + (x & 3)]; }

fn hash2(x: i32, y: i32, s: i32) -> f32 {
    var h = bitcast<u32>(x) * 374761393u + bitcast<u32>(y) * 668265263u + bitcast<u32>(s) * 2246822519u;
    h = (h ^ (h >> 13u)) * 1274126177u;
    return f32(h ^ (h >> 16u)) / 4294967296.0;
}
fn vn1(x: f32, row: i32, s: i32) -> f32 {
    let xi = floor(x); let f = x - xi; let k = f * f * (3.0 - 2.0 * f);
    let a = hash2(i32(xi), row, s); let b = hash2(i32(xi) + 1, row, s);
    return a + (b - a) * k;
}
fn swellOff(x: f32, wset: i32, sd: i32, P: f32, lim: f32) -> f32 {
    let shift = (hash2(wset, 11, sd + 63) - 0.5) * 0.24 * P;
    let bow = (vn1(x / 12.0, wset, sd + 64) - 0.5) * 2.4 + (vn1(x / 45.0, wset, sd + 65) - 0.5) * 2.4
            + (vn1(x / 3.0, wset, sd + 69) - 0.5) * 1.6;
    return clamp(shift + bow, -lim, lim);
}
fn unpackc(v: u32) -> vec3f { return vec3f(f32(v & 255u), f32((v >> 8u) & 255u), f32((v >> 16u) & 255u)); }
fn mixP(v: vec3f, c: vec3f, a: f32) -> vec3f { return floor(v * (1.0 - a) + c * a); }
fn packc(c: vec3f) -> vec3f { return floor(clamp(c, vec3f(0.0), vec3f(255.0))); }
fn over(c: vec3f, p: u32) -> vec3f {
    if (p == 0u) { return c; }
    let A = f32(p >> 24u) / 255.0;
    return floor(clamp(unpackc(p) + c * (1.0 - A), vec3f(0.0), vec3f(255.0)));
}
fn texAt(s: u32, u: f32, y: f32, TW: f32, tw: i32, th: i32, pad: f32) -> f32 {
    let uu = ((u % TW) + TW) % TW;
    let tx = min(tw - 1, i32(floor(uu / 2.0)));
    let ty = clamp(i32(floor((y + pad) / 2.0)), 0, th - 1);
    return fl32(s, ty * tw + tx);
}

@compute @workgroup_size(16, 16)
fn windwardKernel(@builtin(global_invocation_id) gid: vec3u) {
    let W = i32(U(U_W)); let H = i32(U(U_H));
    let x = i32(gid.x); let y = i32(gid.y);
    if (x >= W || y >= H) { return; }
    let i = y * W + x;
    let FOAM = vec3f(U(U_foamR), U(U_foamG), U(U_foamB));
    let surfZone = U(U_surfZone); let surfAmp = U(U_surfAmp);
    let fl = by(4u, i);
    let Ti = by(2u, i);
    let shoreX = fl32(6u, x);

    var c = unpackc(w(1u, i));
    c = over(c, w(15u, i));

    var crest = false;
    let dn = fl32(3u, i);
    if (dn >= 0.0) {
        if ((fl & 1u) != 0u) {
            let st = U(U_sparkT) + fract(f32(x) * 0.7548777 + f32(y) * 0.5698403); let sc = floor(st);
            let h = hash2(x, y, i32(sc));
            if (h < 0.004) {
                let px = f32(x) - U(U_gcx); let py = f32(y) - U(U_gcy);
                let a = px * U(U_gdx) + py * U(U_gdy); let q = py * U(U_gdx) - px * U(U_gdy);
                let ww = exp(-(a * a * U(U_gia) + q * q * U(U_gic)));
                if (h < 0.004 * max(0.22, ww)) { c = mixP(c, vec3f(255.0), 0.24 * (0.6 + 0.4 * ww) * sin((st - sc) * PI)); }
            }
        } else {
            if (dn < 22.0) {
                let g = U(U_cauG);
                let gw = i32(U(U_cauGW)); let ci = i32(floor(f32(x) / g)) + 1; let cj = i32(floor(f32(y) / g)) + 1;
                var d1 = 1e9; var d2 = 1e9;
                for (var dj = -1; dj <= 1; dj++) { for (var di = -1; di <= 1; di++) {
                    let k = (cj + dj) * gw + ci + di;
                    let ph = fl32(10u, k) + U(U_cauPh);
                    let px = f32(ci + di - 1) * g + fl32(8u, k) + cos(ph) * g * 0.3;
                    let py = f32(cj + dj - 1) * g + fl32(9u, k) + sin(ph * 2.0) * g * 0.3;
                    let dx = px - f32(x); let dy = py - f32(y); let d = dx * dx + dy * dy;
                    if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
                } }
                if (sqrt(d2) - sqrt(d1) < 1.05) {
                    c = mixP(c, vec3f(U(U_causR), U(U_causG), U(U_causB)), 0.38 * (1.0 - dn / 22.0));
                }
            }
            let dvert = shoreX - f32(y);
            let rock = (fl & 2u) != 0u;
            let dsw = dvert + (fl32(7u, x) - shoreX) * clamp(dvert / (surfZone * 0.5), 0.0, 1.0);
            let dw = select(select(1e9, max(dn, dsw), dvert > 0.0), dsw, dvert > 0.0 && !rock);
            if (dw < surfZone) {
                let P = U(U_waveP); let B = (2.4 + surfAmp * 1.2) * 1.3; let lim = (P - B) * 0.5 - 0.5;
                let sd = i32(U(U_sd));
                let kc = floor((dw + U(U_waveOff)) / P + 0.5 - B / (2.0 * P));
                let wset = i32(U(U_waveSet)) + i32(kc);
                let ph = dw + U(U_waveOff) - kc * P + swellOff(f32(x), wset, sd, P, lim);
                let size = 0.45 + 0.7 * vn1(f32(wset) / 5.0, 3, sd + 62) + 0.3 * (hash2(wset, 7, sd + 61) - 0.5);
                let near = 1.0 - dw / surfZone; let Lb = 8.0 + 12.0 * hash2(wset, 13, sd + 67);
                let m = vn1(f32(x) / Lb, wset, sd + 66) * 0.75 + vn1(f32(x) / 3.5, wset, sd + 68) * 0.25;
                let thr = 0.3 - near * 0.32 * min(1.4, surfAmp) - (size - 0.8) * 0.5;
                let e = clamp((m - thr) / 0.14, 0.0, 1.0);
                if (e > 0.0 && ph >= 0.0) {
                    let fade = clamp((surfZone - dw) / (surfZone * 0.2), 0.0, 1.0);
                    let strength = (0.3 + near * 0.5) * min(1.25, 0.6 + surfAmp * 0.4) * (0.9 + 0.3 * size) * fade * (0.75 + 0.25 * e);
                    let wide = clamp(size, 0.7, 1.3) * (0.3 + 0.7 * e);
                    if (ph < (1.0 + max(0.0, 0.7 - surfAmp) * 0.9 + surfAmp * 0.3) * wide) { c = mixP(c, FOAM, min(1.0, strength)); crest = U(U_bio) > 0.5; }
                    else if (ph < (2.4 + surfAmp * 1.2) * wide && bay(x, y) < 0.42 + surfAmp * 0.1) { c = mixP(c, FOAM, strength * 0.5); }
                }
            }
            let swash = 2.2 + 1.6 * sin(U(U_s09) + f32(x) * 0.035) + U(U_swT);
            if (dn < swash) { c = mixP(c, FOAM, select(0.75, select(0.2, 0.55, bay(x, y) < 0.5), dn < swash - 1.0)); }
            if (rock && dn < 3.0 && sin(U(U_s21) + f32(x) * 0.35 + f32(y) * 0.25) > 0.1) { c = mixP(c, FOAM, 0.7); }
            if (U(U_wcOn) > 0.5 && dn > surfZone) {
                let bx = x >> 1u; let byy = y >> 1u;
                let wt = U(U_sparkT) * 0.4 + fract(f32(bx) * 0.7548777 + f32(byy) * 0.5698403); let wk = floor(wt);
                if (hash2(bx, byy, i32(wk) + i32(U(U_sd))) < U(U_wcP)) {
                    let f = wt - wk; let e = select((1.0 - f) / 0.88, f / 0.12, f < 0.12);
                    c = mixP(c, FOAM, 0.7 * e * e);
                }
            }
            if ((fl & 4u) != 0u && sin(U(U_s26) + f32(x) * 0.4 + f32(y) * 0.3) > 0.0) { c = mixP(c, FOAM, 0.75); }
        }
    } else if (Ti == 1u && (fl & 8u) == 0u) {
        let run = 1.5 + 1.8 * sin(U(U_s09) + f32(x) * 0.035) + U(U_tide22);
        let s = shoreX;
        if (run > 0.0 && f32(y) >= ceil(s) && f32(y) < s + run) {
            c = select(mixP(c, vec3f(U(U_wc0R), U(U_wc0G), U(U_wc0B)), 0.5), packc(FOAM), f32(y) >= s + run - 1.0);
        }
    }

    let wshI = by(5u, i);
    var shadowK = f32(wshI) / 255.0;
    if (dn >= 0.0) { shadowK *= 0.45 * (1.0 - 0.6 * min(1.0, dn / 30.0)); }
    var sheen = 0.0;
    let sheenBase = U(U_sheenBase); let sheenPath = U(U_sheenPath);
    if ((sheenBase > 0.0 || sheenPath > 0.0) && wshI < 60u) {
        let wetSand = dn < 0.0 && Ti == 1u && f32(y) < shoreX + 5.0;
        if (dn >= 0.0 || wetSand) {
            let px = f32(x) - U(U_gcx); let py = f32(y) - U(U_gcy);
            let a = px * U(U_gdx) + py * U(U_gdy); let q = py * U(U_gdx) - px * U(U_gdy);
            let ww = exp(-(a * a * U(U_gia) + q * q * U(U_gic)) * 0.22);
            let T = U(U_sparkT);
            let sw = 0.5 + 0.25 * sin(f32(x) * 0.045 + f32(y) * 0.11 + T * 0.25) + 0.25 * sin(f32(x) * 0.03 - f32(y) * 0.07 - T * 0.18);
            let env = ww * (0.7 + 0.3 * sw);
            if (wetSand) { sheen = (sheenBase + sheenPath * env * 0.5) * (1.0 - (f32(y) - shoreX) / 5.0); }
            else { sheen = sheenBase + sheenPath * env * 0.55; }
        }
    }

    let Lunder = w(16u, i); let Lmid = w(17u, i); let Ltop = w(18u, i);
    let overS = w(11u, i); let canopy = w(12u, i);
    c = over(c, Lunder);
    if (Lunder != 0u) { sheen *= 1.0 - 0.7 * f32(Lunder >> 24u) / 255.0; }
    if (overS != 0u || Lmid != 0u || canopy != 0u || Ltop != 0u) { sheen = 0.0; }
    if (overS != 0u || canopy != 0u) { shadowK = 0.0; }
    if (overS != 0u) { c = unpackc(overS); }
    c = over(c, Lmid);
    if (canopy != 0u) {
        c = unpackc(canopy);
        let lt = U(U_leafT);
        let gust = sin(f32(x) * 0.045 + f32(y) * 0.02 - lt * 0.9) * 0.6 + sin(f32(x) * 0.013 - f32(y) * 0.031 - lt * 0.37) * 0.4;
        let ls = lt * 1.3 + fract(f32(x) * 0.7548777 + f32(y) * 0.5698403); let lk = floor(ls);
        if (gust > 0.25 && hash2(x, y, i32(lk) + 977) < U(U_leafAmt) * (gust - 0.25)) { c = mixP(c, min(vec3f(255.0), c * 1.22 + vec3f(14.0, 16.0, 8.0)), 0.55 * sin((ls - lk) * PI)); }
    }
    for (var k = w(22u, i); k < w(22u, i + 1); k++) {
        let p = wu(23u, k);
        let ib = p * 5u;
        let px = x - i32(wu(24u, ib)); let py = y - i32(wu(24u, ib + 1u)); let bw = i32(wu(24u, ib + 2u)); let bh = i32(wu(24u, ib + 3u));
        if (px < 0 || py < 0 || px >= bw || py >= bh) { continue; }
        let col = wu(25u, wu(24u, ib + 4u) + by(26u, i32(p)) * u32(bw * bh) + u32(py * bw + px));
        if (col != 0u) { c = unpackc(col); sheen = 0.0; shadowK = 0.0; }
    }
    shadowK = max(shadowK, f32(w(29u, i)) / 255.0);
    shadowK *= (1.0 - f32(Lmid >> 24u) / 255.0) * (1.0 - f32(Ltop >> 24u) / 255.0);
    c = over(c, Ltop);

    let cloudAmt = U(U_cloudAmt); let fogAmt = U(U_fogAmt);
    if (cloudAmt > 0.01 || fogAmt > 0.01) {
        let X = f32(x & ~1); let Y = f32(y & ~1);
        let bz = bay(x, y);
        if (cloudAmt > 0.01) {
            let ct = (1.0 - cloudAmt) * 0.22; let TW = U(U_cTW); let pad = U(U_cpad);
            let tw = i32(U(U_ctw)); let th = i32(U(U_cth));
            if (dn < 0.0) {
                let ns = texAt(13u, f32(x) - U(U_svx) - U(U_cWind), f32(y) - U(U_svy), TW, tw, th, pad);
                let shade = select(0.0, min(1.0, (ns - 0.57 - ct) * 8.0), ns > 0.57 + ct);
                if (shade > 0.5 || (shade > 0.0 && shade * 2.0 > bz)) { shadowK = max(shadowK, 0.45); sheen *= 0.6; }
            }
        }
        if (fogAmt > 0.01) {
            let n = texAt(14u, X - U(U_fWind), Y, U(U_fTW), i32(U(U_ftw)), i32(U(U_fth)), U(U_fpad));
            let fog = clamp(fogAmt * 0.55 + (n - 0.45) * 1.4 * min(1.0, fogAmt * 1.8), 0.0, 0.92);
            sheen *= 1.0 - fog;
            let f = floor(fog * select(1.0, 0.75, Ti != 0u) * 6.0 + bz) / 6.0;
            if (f > 0.0) { c = mixP(c, vec3f(U(U_fogR), U(U_fogG), U(U_fogB)), f); }
        }
    }
    c = over(c, w(19u, i));
    c = over(c, RG[i]);

    let albedo = c;
    let sk = shadowK * U(U_shadeK);
    if (U(U_gradeOn) > 0.5 || sk > 0.0) {
        let gr = U(U_grey); let dk = U(U_dark);
        if (gr != 0.0) { let l = 0.3 * c.r + 0.59 * c.g + 0.11 * c.b; c += (l - c) * gr; }
        let lit = c * dk * vec3f(U(U_m0), U(U_m1), U(U_m2)) + vec3f(U(U_a0), U(U_a1), U(U_a2));
        let sm = vec3f(U(U_sm0), U(U_sm1), U(U_sm2)); let smk = mix(vec3f(dot(sm, vec3f(0.3, 0.59, 0.11))), sm, 0.4);
        var sky = c * dk * smk + vec3f(U(U_sa0), U(U_sa1), U(U_sa2)) * 0.4;
        let sl = dot(sky, vec3f(0.3, 0.59, 0.11));
        sky = sl + (sky - sl) * 1.15;
        c = floor(clamp(lit + (sky - lit) * sk, vec3f(0.0), vec3f(255.0)));
    }
    if (U(U_rim) > 0.0 && (overS != 0u || canopy != 0u || Ti == 7u) && sk < 0.5) {
        let ex = x + i32(U(U_rimDx)); let ey = y + i32(U(U_rimDy));
        if (ex >= 0 && ey >= 0 && ex < W && ey < H) {
            let j = ey * W + ex;
            if (w(11u, j) == 0u && w(12u, j) == 0u && by(2u, j) != 7u) { c = mixP(c, vec3f(U(U_warmR), U(U_warmG), U(U_warmB)), U(U_rim)); }
        }
    }
    let lm = w(28u, i);
    if (lm != 0u && U(U_illum) > 0.0) {
        let fire = f32(lm >> 24u) / 255.0;
        let flk = 1.0 - fire * 0.3 * hash2(x >> 2u, y >> 2u, i32(U(U_flick)));
        c = floor(min(vec3f(255.0), c + albedo * unpackc(lm) / 128.0 * U(U_illum) * flk));
    }
    if (sheenPath > 0.0) {
        let px = f32(x) - U(U_gcx); let py = f32(y) - U(U_gcy);
        let along = (px * U(U_gdx) + py * U(U_gdy)) / f32(max(W, H));
        let haze = clamp(along * 1.4 + 0.15, 0.0, 1.0) * sheenPath;
        if (haze > 0.0) { c = mixP(c, vec3f(U(U_sheenR), U(U_sheenG), U(U_sheenB)), min(0.35, haze * 0.55)); }
    }
    if (sheen > 0.0) { c = mixP(c, vec3f(U(U_sheenR), U(U_sheenG), U(U_sheenB)), min(0.5, sheen)); }
    if (U(U_lightning) > 0.5) { c = floor(min(vec3f(255.0), c * 1.15 + vec3f(40.0, 42.0, 50.0))); }

    c = over(c, w(20u, i));
    if (crest && U(U_crestGlow) > 0.5) { c = packc(c + (vec3f(90.0, 240.0, 255.0) - c) * 0.85); }
    let Lf = w(21u, i);
    if (U(U_fireworks) > 0.5 && Lf != 0u) { c = floor(min(vec3f(255.0), c + unpackc(Lf))); }

    textureStore(outTex, vec2i(x, y), vec4f(c / 255.0, 1.0));
}
