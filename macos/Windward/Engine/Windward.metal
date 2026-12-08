// Windward: every per-pixel effect of a live frame, in one compute kernel.
//
// It draws one pixel of the frame, in order: the background, towels, the water surface
// (caustics, surf, swash, rock foam, whitecaps, extra foam), the foam line on the sand, the
// sprite layers and the fixed structure and canopy layers between them, clouds and fog, rain, the light
// grade (sunlight, or the sky's light in shadow), lamplight on the ground, the low sun's haze, the sky on
// the water, lightning, lights, glowing wave crests and fireworks. Colours stay on the engine's 0–255 scale
// and are truncated after each step, as the engine's sprite layers are.
//
// The app compiles this at launch and puts `#define U_<name> <index>` lines in front, from the engine's
// list of shader inputs (GU in SceneDraw.swift), so they're named in one place only. It is a compute kernel rather than a
// render pass: on Apple GPUs a process that renders pays for the tiler's memory as well (about 70 MB more).

#include <metal_stdlib>
using namespace metal;

constant float BAYER[16] = { 0.5/16, 8.5/16, 2.5/16, 10.5/16, 12.5/16, 4.5/16, 14.5/16, 6.5/16,
                             3.5/16, 11.5/16, 1.5/16, 9.5/16, 15.5/16, 7.5/16, 13.5/16, 5.5/16 };

static inline float bay(int x, int y) { return BAYER[(y & 3) * 4 + (x & 3)]; }

// the engine's hash of three integers (Noise.hash2i), in the same 32-bit arithmetic
static inline float hash2(int x, int y, int s) {
    uint h = uint(x) * 374761393u + uint(y) * 668265263u + uint(s) * 2246822519u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return float(h ^ (h >> 16)) / 4294967296.0;
}

// smooth noise along a row: one row for each wave, so no two waves are alike (Swell.vn1 in SceneDraw.swift)
static inline float vn1(float x, int row, int s) {
    const float xi = floor(x), f = x - xi, k = f * f * (3.0 - 2.0 * f);
    const float a = hash2(int(xi), row, s), b = hash2(int(xi) + 1, row, s);
    return a + (b - a) * k;
}

// how far a wave's crest sits off the even spacing at column x: a little early or late as a whole, and
// bowed and chopped along its length in its own way, kept inside its own stretch of sea (Swell.off in SceneDraw.swift)
static inline float swellOff(float x, int set, int sd, float P, float lim) {
    const float shift = (hash2(set, 11, sd + 63) - 0.5) * 0.24 * P;
    const float bow = (vn1(x / 12.0, set, sd + 64) - 0.5) * 2.4 + (vn1(x / 45.0, set, sd + 65) - 0.5) * 2.4
                    + (vn1(x / 3.0, set, sd + 69) - 0.5) * 1.6;   // and a little chop along it
    return clamp(shift + bow, -lim, lim);
}

static inline float3 unpackc(uint v) { return float3(v & 255u, (v >> 8) & 255u, (v >> 16) & 255u); }
// blend toward a colour, then drop the fraction (Colour.mixP)
static inline float3 mixP(float3 v, float3 c, float a) { return floor(v * (1.0 - a) + c * a); }
static inline float3 packc(float3 c) { return floor(clamp(c, 0.0, 255.0)); }

// a premultiplied sprite layer over the frame
static inline float3 over(float3 c, uint p) {
    if (p == 0u) return c;
    float A = float(p >> 24) / 255.0;
    return floor(clamp(unpackc(p) + c * (1.0 - A), 0.0, 255.0));
}

// a lookup in the cloud or fog field
static inline float texAt(device const float* a, float u, float y, float TW, int tw, int th, float pad) {
    float uu = fmod(fmod(u, TW) + TW, TW);
    int tx = min(tw - 1, int(floor(uu / 2.0)));
    int ty = clamp(int(floor((y + pad) / 2.0)), 0, th - 1);
    return a[ty * tw + tx];
}

kernel void windwardKernel(texture2d<float, access::write> target [[texture(0)]],
                               uint2 gid [[thread_position_in_grid]],
                               device const float*  U       [[buffer(0)]],
                               device const uint*   base    [[buffer(1)]],
                               device const uchar*  T       [[buffer(2)]],
                               device const float*  dnA     [[buffer(3)]],
                               device const uchar*  flags   [[buffer(4)]],
                               device const uchar*  wsh     [[buffer(5)]],
                               device const float*  shore   [[buffer(6)]],
                               device const float*  swellS  [[buffer(7)]],
                               device const float*  cox     [[buffer(8)]],
                               device const float*  coy     [[buffer(9)]],
                               device const float*  cph     [[buffer(10)]],
                               device const uint*   overS   [[buffer(11)]],
                               device const uint*   canopy  [[buffer(12)]],
                               device const float*  cloudT  [[buffer(13)]],
                               device const float*  fogT    [[buffer(14)]],
                               device const uint*   Ltowels [[buffer(15)]],
                               device const uint*   Lunder  [[buffer(16)]],
                               device const uint*   Lmid    [[buffer(17)]],
                               device const uint*   Ltop    [[buffer(18)]],
                               device const uint*   Lrain   [[buffer(19)]],
                               device const uint*   Llights [[buffer(20)]],
                               device const uint*   Lfire   [[buffer(21)]],
                               device const uint*   palmStart [[buffer(22)]],
                               device const uint*   palmList  [[buffer(23)]],
                               device const uint*   palmInfo  [[buffer(24)]],
                               device const uint*   palmAtlas [[buffer(25)]],
                               device const uchar*  palmPose  [[buffer(26)]],
                               device const uint*   LrainGPU  [[buffer(27)]],
                               device const uint*   lmap      [[buffer(28)]],
                               device const uint*   Lshade    [[buffer(29)]])
{
    const int W = int(U[U_W]), H = int(U[U_H]);
    const int x = int(gid.x), y = int(gid.y);
    if (x >= W || y >= H || gid.x >= target.get_width() || gid.y >= target.get_height()) return;
    const int i = y * W + x;
    const float3 FOAM = float3(U[U_foamR], U[U_foamG], U[U_foamB]);
    const float surfZone = U[U_surfZone], surfAmp = U[U_surfAmp];
    const uchar fl = flags[i];

    float3 c = unpackc(base[i]);
    c = over(c, Ltowels[i]);

    // --- water surface ---
    bool crest = false;
    const float dn = dnA[i];
    if (dn >= 0.0) {
        if (fl & 1u) {
            // a soft sparkle: each pixel runs on its own clock (a low-discrepancy phase, cheaper than a hash),
            // so sparkles swell in and out out of step instead of all popping together
            const float st = U[U_sparkT] + fract(float(x) * 0.7548777 + float(y) * 0.5698403), sc = floor(st);
            // and they thin out away from the glitter path (worked out only for the few that pass the first test)
            const float h = hash2(x, y, int(sc));
            if (h < 0.004) {
                const float px = float(x) - U[U_gcx], py = float(y) - U[U_gcy];
                const float a = px * U[U_gdx] + py * U[U_gdy], q = py * U[U_gdx] - px * U[U_gdy];
                const float w = precise::exp(-(a * a * U[U_gia] + q * q * U[U_gic]));
                if (h < 0.004 * max(0.22, w)) c = mixP(c, float3(255), 0.24 * (0.6 + 0.4 * w) * precise::sin((st - sc) * M_PI_F));
            }
        } else {
            if (dn < 22.0) {
                // caustics: where a pixel sits on the edge between two cells of a drifting Voronoi pattern
                const float g = U[U_cauG];
                const int gw = int(U[U_cauGW]), ci = int(floor(float(x) / g)) + 1, cj = int(floor(float(y) / g)) + 1;
                float d1 = 1e9, d2 = 1e9;
                for (int dj = -1; dj <= 1; dj++) for (int di = -1; di <= 1; di++) {
                    const int k = (cj + dj) * gw + ci + di;
                    const float ph = cph[k] + U[U_cauPh];
                    const float px = float(ci + di - 1) * g + cox[k] + precise::cos(ph) * g * 0.3;
                    const float py = float(cj + dj - 1) * g + coy[k] + precise::sin(ph * 2.0) * g * 0.3;
                    const float dx = px - float(x), dy = py - float(y), d = dx * dx + dy * dy;
                    if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) d2 = d;
                }
                if (precise::sqrt(d2) - precise::sqrt(d1) < 1.05)
                    c = mixP(c, float3(U[U_causR], U[U_causG], U[U_causB]), 0.38 * (1.0 - dn / 22.0));
            }
            const float dvert = shore[x] - float(y);
            const bool rock = fl & 2u;
            // out at sea the waves run in on the smoothed shore, closing on the real one as they reach it
            const float dsw = dvert + (swellS[x] - shore[x]) * clamp(dvert / (surfZone * 0.5), 0.0, 1.0);
            const float dw = dvert > 0.0 && !rock ? dsw : (dvert > 0.0 ? max(dn, dsw) : 1e9);
            if (dw < surfZone) {
                // which wave this pixel belongs to: counted the same all the way in, and split halfway
                // between crests, so each wave can sit a little off the even spacing without being cut
                const float P = U[U_waveP], B = (2.4 + surfAmp * 1.2) * 1.3, lim = (P - B) * 0.5 - 0.5;
                const int sd = int(U[U_sd]);
                const float kc = floor((dw + U[U_waveOff]) / P + 0.5 - B / (2.0 * P));
                const int set = int(U[U_waveSet]) + int(kc);
                const float ph = dw + U[U_waveOff] - kc * P + swellOff(float(x), set, sd, P, lim);
                // the swell comes in sets: a few bigger waves, then a lull, and no two the same size
                const float size = 0.45 + 0.7 * vn1(float(set) / 5.0, 3, sd + 62) + 0.3 * (hash2(set, 7, sd + 61) - 0.5);
                // where along its length it breaks: patches of its own length, ragged at the edges, more of it
                // the bigger it is and the nearer in it gets
                const float near = 1.0 - dw / surfZone, Lb = 8.0 + 12.0 * hash2(set, 13, sd + 67);
                const float m = vn1(float(x) / Lb, set, sd + 66) * 0.75 + vn1(float(x) / 3.5, set, sd + 68) * 0.25;
                const float thr = 0.3 - near * 0.32 * min(1.4, surfAmp) - (size - 0.8) * 0.5;
                // and where the break ends, it thins away to nothing rather than stopping in a straight edge
                const float e = clamp((m - thr) / 0.14, 0.0, 1.0);
                if (e > 0.0 && ph >= 0.0) {
                    // it comes in out of the open sea gently rather than appearing at the edge of the surf
                    const float fade = clamp((surfZone - dw) / (surfZone * 0.2), 0.0, 1.0);
                    const float strength = (0.3 + near * 0.5) * min(1.25, 0.6 + surfAmp * 0.4) * (0.9 + 0.3 * size) * fade * (0.75 + 0.25 * e);
                    const float wide = clamp(size, 0.7, 1.3) * (0.3 + 0.7 * e);
                    if (ph < (1.0 + max(0.0, 0.7 - surfAmp) * 0.9 + surfAmp * 0.3) * wide) { c = mixP(c, FOAM, min(1.0, strength)); crest = U[U_bio] > 0.5; }
                    else if (ph < (2.4 + surfAmp * 1.2) * wide && bay(x, y) < 0.42 + surfAmp * 0.1) c = mixP(c, FOAM, strength * 0.5);
                }
            }
            const float swash = 2.2 + 1.6 * precise::sin(U[U_s09] + float(x) * 0.035) + U[U_swT];
            if (dn < swash) c = mixP(c, FOAM, dn < swash - 1.0 ? (bay(x, y) < 0.5 ? 0.55 : 0.2) : 0.75);
            if (rock && dn < 3.0 && precise::sin(U[U_s21] + float(x) * 0.35 + float(y) * 0.25) > 0.1) c = mixP(c, FOAM, 0.7);
            // whitecaps: each 2×2 patch runs on its own clock, breaking bright and quickly, then fading slowly
            // back into the sea, instead of all of them jumping to new places together
            if (U[U_wcOn] > 0.5 && dn > surfZone) {
                const int bx = x >> 1, by = y >> 1;
                const float wt = U[U_sparkT] * 0.4 + fract(float(bx) * 0.7548777 + float(by) * 0.5698403), wk = floor(wt);
                if (hash2(bx, by, int(wk) + int(U[U_sd])) < U[U_wcP]) {
                    const float f = wt - wk, e = f < 0.12 ? f / 0.12 : (1.0 - f) / 0.88;
                    c = mixP(c, FOAM, 0.7 * e * e);
                }
            }
            if ((fl & 4u) && precise::sin(U[U_s26] + float(x) * 0.4 + float(y) * 0.3) > 0.0) c = mixP(c, FOAM, 0.75);
        }
    } else if (T[i] == 1 && !(fl & 8u)) {
        // the wet line and foam where the swash runs up the sand
        const float run = 1.5 + 1.8 * precise::sin(U[U_s09] + float(x) * 0.035) + U[U_tide22];
        const float s = shore[x];
        if (run > 0.0 && float(y) >= ceil(s) && float(y) < s + run)
            c = float(y) >= s + run - 1.0 ? packc(FOAM) : mixP(c, float3(U[U_wc0R], U[U_wc0G], U[U_wc0B]), 0.5);
    }

    // the sky on the water: an all-over tint, and a path of light toward a low sun (or the moon) broken up
    // into short dashes by the ripples; wet sand at the water's edge shines a little too. Added after the
    // light of the time of day, so the sea keeps its colour under it.
    // how deep in shadow the ground (or the water) is here: lit by the sky instead of the sun, below
    float shadowK = float(wsh[i]) / 255.0;
    // on the water a shadow shows much less than on land (the surface mirrors the sky, which a shadow doesn't
    // touch), and less still where it deepens, so a tall building's long shadow doesn't read as a reef
    if (dn >= 0.0) shadowK *= 0.45 * (1.0 - 0.6 * min(1.0, dn / 30.0));
    float sheen = 0.0;
    const float sheenBase = U[U_sheenBase], sheenPath = U[U_sheenPath];
    if ((sheenBase > 0.0 || sheenPath > 0.0) && wsh[i] < 60) {
        const bool wetSand = dn < 0.0 && T[i] == 1 && float(y) < shore[x] + 5.0;
        if (dn >= 0.0 || wetSand) {
            const float px = float(x) - U[U_gcx], py = float(y) - U[U_gcy];
            const float a = px * U[U_gdx] + py * U[U_gdy], q = py * U[U_gdx] - px * U[U_gdy];
            // a calm, broad glow toward the sun, breathing slowly with the swell: there, but not something
            // the eye goes to (the glints on top of it are the engine's few sun glints)
            const float w = precise::exp(-(a * a * U[U_gia] + q * q * U[U_gic]) * 0.22);
            const float T = U[U_sparkT];
            const float sw = 0.5 + 0.25 * precise::sin(float(x) * 0.045 + float(y) * 0.11 + T * 0.25) + 0.25 * precise::sin(float(x) * 0.03 - float(y) * 0.07 - T * 0.18);
            const float env = w * (0.7 + 0.3 * sw);
            if (wetSand) sheen = (sheenBase + sheenPath * env * 0.5) * (1.0 - (float(y) - shore[x]) / 5.0);
            else sheen = sheenBase + sheenPath * env * 0.55;
        }
    }

    // --- things that move, between the fixed structures and the tree canopy ---
    c = over(c, Lunder[i]);
    if (Lunder[i]) sheen *= 1.0 - 0.7 * float(Lunder[i] >> 24) / 255.0;
    if (overS[i] || Lmid[i] || canopy[i] || Ltop[i]) sheen = 0.0;
    if (overS[i] || canopy[i]) shadowK = 0.0;
    if (overS[i]) c = unpackc(overS[i]);
    c = over(c, Lmid[i]);
    if (canopy[i]) {
        c = unpackc(canopy[i]);
        // the wind in the leaves: soft gusts roll across the trees, and where one passes a few leaves turn their
        // paler undersides up for a moment, each on its own clock, so the crowns stir without anything moving
        const float lt = U[U_leafT];
        const float gust = precise::sin(float(x) * 0.045 + float(y) * 0.02 - lt * 0.9) * 0.6 + precise::sin(float(x) * 0.013 - float(y) * 0.031 - lt * 0.37) * 0.4;
        const float ls = lt * 1.3 + fract(float(x) * 0.7548777 + float(y) * 0.5698403), lk = floor(ls);
        if (gust > 0.25 && hash2(x, y, int(lk) + 977) < U[U_leafAmt] * (gust - 0.25)) c = mixP(c, min(float3(255), c * 1.22 + float3(14, 16, 8)), 0.55 * precise::sin((ls - lk) * M_PI_F));
    }
    // palm crowns and trunks, in each palm's pose this frame, later palms on top
    for (uint k = palmStart[i]; k < palmStart[i + 1]; k++) {
        const uint p = palmList[k];
        device const uint* inf = palmInfo + p * 5;
        const int px = x - int(inf[0]), py = y - int(inf[1]), bw = int(inf[2]), bh = int(inf[3]);
        if (px < 0 || py < 0 || px >= bw || py >= bh) continue;
        const uint col = palmAtlas[inf[4] + uint(palmPose[p]) * uint(bw * bh) + uint(py * bw + px)];
        if (col) { c = unpackc(col); sheen = 0.0; shadowK = 0.0; }
    }
    // the shadows of things that move, which fall on roofs and crowns too; nothing that's on top is in shadow
    shadowK = max(shadowK, float(Lshade[i]) / 255.0);
    shadowK *= (1.0 - float(Lmid[i] >> 24) / 255.0) * (1.0 - float(Ltop[i] >> 24) / 255.0);
    c = over(c, Ltop[i]);

    // --- cloud shadows and fog ---
    // Only a cloud's shadow is drawn, not the cloud: the view is from below the clouds, close enough to see
    // people on their towels, and a cloud drawn over them would hide the place and read as a second layer
    // moving across it. The shadow drifting over sand, roofs and trees is enough to say the sky is there.
    const float cloudAmt = U[U_cloudAmt], fogAmt = U[U_fogAmt];
    if (cloudAmt > 0.01 || fogAmt > 0.01) {
        const float X = float(x & ~1), Y = float(y & ~1);
        const float bz = bay(x, y);
        if (cloudAmt > 0.01) {
            const float ct = (1.0 - cloudAmt) * 0.22, TW = U[U_cTW], pad = U[U_cpad];
            const int tw = int(U[U_ctw]), th = int(U[U_cth]);
            // on land only: here darker water already means deeper water or reef, so a cloud's shadow on the
            // sea reads as the seabed rather than a shadow. The sea is left as it is.
            if (dn < 0.0) {
                const float ns = texAt(cloudT, float(x) - U[U_svx] - U[U_cWind], float(y) - U[U_svy], TW, tw, th, pad);
                const float shade = ns > 0.57 + ct ? min(1.0, (ns - 0.57 - ct) * 8.0) : 0.0;
                // one flat shade a little lighter than a roof's (the sky still lights the ground under a cloud),
                // with one narrow dithered band at its edge, the way the shadows of things are drawn
                if (shade > 0.5 || (shade > 0.0 && shade * 2.0 > bz)) { shadowK = max(shadowK, 0.45); sheen *= 0.6; }
            }
        }
        if (fogAmt > 0.01) {
            const float n = texAt(fogT, X - U[U_fWind], Y, U[U_fTW], int(U[U_ftw]), int(U[U_fth]), U[U_fpad]);
            const float fog = clamp(fogAmt * 0.55 + (n - 0.45) * 1.4 * min(1.0, fogAmt * 1.8), 0.0, 0.92);
            sheen *= 1.0 - fog;
            const float f = floor(fog * (T[i] != 0 ? 0.75 : 1.0) * 6.0 + bz) / 6.0;
            if (f > 0.0) c = mixP(c, float3(U[U_fogR], U[U_fogG], U[U_fogB]), f);
        }
    }
    c = over(c, Lrain[i]);
    c = over(c, LrainGPU[i]);

    // --- the light of the time of day and the weather: sunlight where the sun reaches, the sky's cooler,
    // dimmer light in shadow (of things on the ground, or of the clouds) ---
    const float3 albedo = c;
    const float sk = shadowK * U[U_shadeK];
    if (U[U_gradeOn] > 0.5 || sk > 0.0) {
        const float gr = U[U_grey], dk = U[U_dark];
        if (gr != 0.0) { const float l = 0.3 * c.r + 0.59 * c.g + 0.11 * c.b; c += (l - c) * gr; }
        const float3 lit = c * dk * float3(U[U_m0], U[U_m1], U[U_m2]) + float3(U[U_a0], U[U_a1], U[U_a2]);
        // in shadow, a darker shade of what's there rather than a blue one: the sky's light keeps only a little
        // of its blue, and the colour stays as rich as the ground's own
        const float3 sm = float3(U[U_sm0], U[U_sm1], U[U_sm2]), smk = mix(float3(dot(sm, float3(0.3, 0.59, 0.11))), sm, 0.4);
        float3 sky = c * dk * smk + float3(U[U_sa0], U[U_sa1], U[U_sa2]) * 0.4;
        const float sl = dot(sky, float3(0.3, 0.59, 0.11));
        sky = sl + (sky - sl) * 1.15;
        c = floor(clamp(lit + (sky - lit) * sk, 0.0, 255.0));
    }
    // a low sun catches the edges of roofs and trees that face it
    if (U[U_rim] > 0.0 && (overS[i] || canopy[i] || T[i] == 7) && sk < 0.5) {
        const int ex = x + int(U[U_rimDx]), ey = y + int(U[U_rimDy]);
        if (ex >= 0 && ey >= 0 && ex < W && ey < H) {
            const int j = ey * W + ex;
            if (!overS[j] && !canopy[j] && T[j] != 7) c = mixP(c, float3(U[U_warmR], U[U_warmG], U[U_warmB]), U[U_rim]);
        }
    }
    // lamplight and firelight on what's around them, in its own colours; fires flicker
    const uint lm = lmap[i];
    if (lm != 0u && U[U_illum] > 0.0) {
        const float fire = float(lm >> 24) / 255.0;
        const float fl = 1.0 - fire * 0.3 * hash2(x >> 2, y >> 2, int(U[U_flick]));
        c = floor(min(float3(255), c + albedo * unpackc(lm) / 128.0 * U[U_illum] * fl));
    }
    // the low sun (or the moon) is off the picture, so its light comes in from that side as a faint haze over
    // land and sea alike, which gives the glow on the water somewhere to come from
    if (sheenPath > 0.0) {
        const float px = float(x) - U[U_gcx], py = float(y) - U[U_gcy];
        const float along = (px * U[U_gdx] + py * U[U_gdy]) / float(max(W, H));
        const float haze = clamp(along * 1.4 + 0.15, 0.0, 1.0) * sheenPath;
        if (haze > 0.0) c = mixP(c, float3(U[U_sheenR], U[U_sheenG], U[U_sheenB]), min(0.35, haze * 0.55));
    }
    if (sheen > 0.0) c = mixP(c, float3(U[U_sheenR], U[U_sheenG], U[U_sheenB]), min(0.5, sheen));
    // lightning lights up the clouds it's in, and the ground less
    if (U[U_lightning] > 0.5) c = floor(min(float3(255), c * 1.15 + float3(40, 42, 50)));

    // --- lights, glowing wave crests, fireworks ---
    c = over(c, Llights[i]);
    if (crest && U[U_crestGlow] > 0.5) c = packc(c + (float3(90, 240, 255) - c) * 0.85);
    if (U[U_fireworks] > 0.5 && Lfire[i]) c = floor(min(float3(255), c + unpackc(Lfire[i])));

    target.write(float4(c / 255.0, 1.0), gid);
}

// --- rain: one thread per drop or splash, laid into the rain layer like any other sprite ---

// round with halves up, also below zero (Num.round)
static inline int roundHalfUp(float v) { return int(floor(v + 0.5)); }

static inline void putPx(device uint* L, int W, int H, int x, int y, float3 c, float a) {
    if (x < 0 || y < 0 || x >= W || y >= H) return;
    const int i = y * W + x;
    const uint p = L[i];
    const float ia = 1.0 - a;
    const float3 v = clamp(c, 0.0, 255.0) * a + unpackc(p) * ia;
    const float A = 255.0 * a + float(p >> 24) * ia;
    L[i] = (uint(round(A)) << 24) | (uint(round(v.b)) << 16) | (uint(round(v.g)) << 8) | uint(round(v.r));
}

// records from the engine: [x, y, kind, value]. kind 0: a falling streak `value` pixels long; 1: a ring of
// radius `value` where a drop hits water; 2: a dot where it hits land.
kernel void rainKernel(uint gid [[thread_position_in_grid]],
                       device const float* U    [[buffer(0)]],
                       device const float* recs [[buffer(1)]],
                       device const uchar* T    [[buffer(2)]],
                       device uint*        L    [[buffer(3)]])
{
    if (gid >= uint(U[U_rainCount])) return;
    const int W = int(U[U_W]), H = int(U[U_H]);
    const float x = recs[gid * 4], y = recs[gid * 4 + 1], kind = recs[gid * 4 + 2], v = recs[gid * 4 + 3];
    if (kind < 0.5) {
        for (int j = 0; j < int(v); j++) putPx(L, W, H, roundHalfUp(x - float(j) * 0.35), roundHalfUp(y - float(j)), float3(210, 220, 228), 0.45);
    } else if (kind < 1.5) {
        const int r = int(v), cx = int(x), cy = int(y);
        const int2 off[4] = { int2(r, 0), int2(-r, 0), int2(0, r), int2(0, -r) };
        for (int k = 0; k < 4; k++) {
            const int px = cx + off[k].x, py = cy + off[k].y;
            if (px < 0 || py < 0 || px >= W || py >= H || T[py * W + px] != 0) continue;
            putPx(L, W, H, px, py, float3(200, 215, 225), U[U_rainA]);
        }
    } else {
        putPx(L, W, H, int(x), int(y), float3(190, 200, 208), 0.35);
    }
}
