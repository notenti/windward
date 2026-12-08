// The scene builder, continued: the colours of the water and the land, into `base`.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

extension Scene {
    static let FIELDS: [RGB] = [RGB(118, 160, 72), RGB(134, 172, 80), RGB(100, 142, 62), RGB(150, 176, 90), RGB(196, 184, 112), RGB(164, 140, 98)]

    // MARK: - water colours

    func buildWaterColours() {
        base = [UInt32](repeating: 0, count: N)
        let depth = B["depth"].num ?? 1
        let TH = [0, 3, 12 * FQ, 26 * FS, 48 * FS, 80 * FS].map { $0 * depth }
        var maxD = 0.0
        var wIdx: [Int32] = [], wDn: [Float] = []
        let sbType = B["seabed"][0].str ?? "", sbC = Colour.hex(B["seabed"][1].str ?? "#000000"), sbAmt = B["seabed"][2].num ?? 0
        let WHITE = Colour.WHITE, BLACK = Colour.BLACK
        // how far each reef pixel is inside its reef, and each other one from the nearest reef
        let hasReef = isReef.contains(1)
        let reefIn = hasReef ? chamfer(isReef) : [], reefOut = hasReef ? chamfer(isReef.map { $0 == 0 ? 1 : 0 }) : []
        for y in 0..<H { for x in 0..<W {
            let i = y * W + x
            if T[i] != 0 { continue }
            let xd = Double(x), yd = Double(y)
            let dn = Double(dist[i]); if dn > maxD { maxD = dn }
            wIdx.append(Int32(i)); wDn.append(dist[i])
            let d2 = dn + (Noise.fbm(xd * 0.05 / FS, yd * 0.05 / FS, sd + 3) - 0.5) * 12 * depth * FS
            var k = 0; while k < TH.count - 2 && d2 >= TH[k + 1] { k += 1 }
            let f = Colour.clamp((d2 - TH[k]) / (TH[k + 1] - TH[k]), 0, 1)
            var c = Colour.clamp((f - 0.55) / 0.45, 0, 1) > Colour.bayI(x, y) ? WC[k + 1] : WC[k]
            if d2 > TH[5] { c = WC[5] }
            let r = Noise.fbm(xd * 0.045 / FQ, yd * 0.07 / FQ, sd + 5)
            let nr = nearRock[i] != 0
            if sbType == "kelp" {
                if dn > 10 * FQ && dn < 70 * FS && r > 0.7 - sbAmt * 0.1 {
                    let blob = Noise.vnoise(xd * 0.3 / FQ, yd * 0.3 / FQ, sd + 6)
                    if blob > 0.56 { c = Colour.mix(c, sbC, blob > 0.66 ? 0.6 : (Colour.bayI(x, y) < 0.5 ? 0.42 : 0.12)) }
                    if blob > 0.55 && Noise.hash2(xd, yd, sd + 7) < 0.02 { c = RGB(130, 120, 58) }
                }
            } else if dn > 4 && dn < 34 * depth * FS && (r > 0.66 - sbAmt * 0.08 || (nr && r > 0.5)) {
                let a = (r > 0.7 || (nr && r > 0.55)) ? 0.42 : (Colour.bayI(x, y) < 0.5 ? 0.42 : 0)
                c = Colour.mix(c, sbC, a * (sbType == "grass" ? 1.1 : 1) * (1 - dn / (44 * depth * FS)))
            } else if dn < 30 * FS && r < 0.28 { c = Colour.mix(c, WHITE, 0.1) }
            if let rv = river {
                if isRiv[i] != 0 {
                    let n2 = Noise.vnoise(xd * 0.25, yd * 0.06, sd + 88)
                    c = n2 > 0.66 ? rv.c[2] : (n2 < 0.3 ? rv.c[1] : rv.c[0])
                    if dn > 3 * FQ && Noise.hash2(xd, yd, sd + 93) < 0.015 { c = Colour.mix(c, WHITE, 0.25) }
                    if dn < 1.5 { c = Colour.mix(c, BLACK, 0.18) }
                } else {
                    let d = Num.hypot(xd - rv.mouthX, (yd - rv.mouthY) * 1.5) / (Double(H) * 0.32)
                    let a = Colour.clamp(1 - d, 0, 1)
                    if a > 0 && Noise.fbm(xd * 0.03 / FQ, yd * 0.05 / FQ, sd + 89) > 0.62 - a * 0.45 {
                        c = Colour.mix(c, rv.c[0], a * 0.7 > Colour.bayI(x, y) * 0.5 + 0.2 ? a * 0.75 : a * 0.35)
                    }
                }
            }
            if hasReef && isReef[i] != 0 {
                // a reef flat sits just under the surface: the water over it is shallower and brighter toward its
                // middle, with coral heads darker and greener in it, the odd sandy pocket, and a dithered edge
                // where it drops away to the deeper water around it
                let e = Colour.clamp(Double(reefIn[i]) / (6 * FQ), 0, 1), bz = Colour.bayI(x, y)
                let flat = e * 0.8 > bz ? Colour.mix(WC[3], WC[2], 0.45) : WC[3]
                let rn = Noise.vnoise(xd * 0.2 / FQ, yd * 0.2 / FQ, sd + 142) + (Noise.hash2(xd, yd, sd + 149) - 0.5) * 0.08
                var rf = rn > 0.56 ? Colour.mix(flat, sbC, 0.6) : rn > 0.42 ? Colour.mix(flat, sbC, bz < 0.5 ? 0.4 : 0.22) : flat
                if Noise.hash2(xd, yd, sd + 143) < 0.025 { rf = Colour.mix(rf, RGB(214, 200, 160), 0.3) }
                c = 0.35 + e > bz * 1.3 ? rf : Colour.mix(c, rf, 0.5)
            } else if hasReef && reefOut[i] < Float(4 * FQ) {
                // the water shelving up to it
                let k = 1 - Double(reefOut[i]) / (4 * FQ)
                if k * 0.8 > Colour.bayI(x, y) { c = Colour.mix(c, WC[3], 0.35) }
            }
            if site != nil && isRiv[i] != 0 {
                // fresh water: a stream or a pond, sandy and shallow at its banks and deeper down its middle,
                // with the odd slow ripple along it, and a little mud where it meets the land
                let FR = [RGB(128, 150, 112), RGB(92, 142, 124), RGB(66, 120, 116), RGB(52, 102, 106)]
                let f = Colour.clamp(Double(dist[i]) / (7 * FQ), 0, 2.99), lo = Int(f)
                c = f - Double(lo) > Colour.bayI(x, y) ? FR[lo + 1] : FR[lo]
                let rp = Noise.vnoise(xd * 0.12, yd * 0.45, sd + 144)
                if rp > 0.68 && Noise.hash2(xd, yd, sd + 148) < 0.35 { c = Colour.mix(c, WHITE, 0.14) }
                if dist[i] < 1.5 { c = Colour.mix(c, RGB(104, 92, 64), 0.35) }
            }
            if nearBerg[i] != 0 { c = Colour.mix(c, RGB(176, 226, 236), 0.45) }
            base[i] = Colour.pack(c)
        } }
        waterIdx = wIdx; waterDn = wDn
        deepCap = max(16, maxD - 6)
    }

    // MARK: - land colours

    func buildLandColours() {
        vegC = B["veg"]["c"].colours; backC = B["back"]["c"].colours
        let pathC: [RGB] = B["path"].str == "boardwalk" ? [RGB(176, 132, 88), RGB(148, 106, 68), RGB(120, 86, 54)]
                                                        : [RGB(221, 212, 196), RGB(189, 178, 160), RGB(205, 196, 180)]
        let rv: RGB? = B["rock"].truthy && B["rock"]["veg"].str != nil ? Colour.hex(B["rock"]["veg"].str!) : nil
        func rh(_ i: Int) -> Double { Double(min(rd[i], 14)).squareRoot() }
        let WHITE = Colour.WHITE, BLACK = Colour.BLACK
        let sandTex = B["sandTex"].str, vegStyle = B["veg"]["style"].str ?? "", backStyle = B["back"]["style"].str ?? ""
        let snowCover = WX["snowCover"].num ?? 0, wet = WX["wet"].truthy
        let rockStyle = B["rock"]["style"].str ?? "", lichen = B["rock"]["lichen"].truthy
        let boardwalk = B["path"].str == "boardwalk"
        for y in 0..<H { for x in 0..<W {
            let i = y * W + x, t = T[i]
            if t == 0 { continue }
            let xd = Double(x), yd = Double(y)
            var c: RGB
            if t == 1 {
                let ld = yd - Double(shore[x]), hh = Noise.hash2(xd, yd, sd + 8)
                if ld < 3 || (ld < 5 && Colour.bayI(x, y) < (5 - ld) / 2.5) { c = colWet }
                else if sandTex == "pebbles" {
                    let h2 = Noise.hash2(Double(x >> 1), Double(y >> 1), sd + 9)
                    c = h2 < 0.2 ? colSandDark : h2 < 0.45 ? Colour.mix(colSand, colSandDark, 0.5) : h2 > 0.9 ? colSandLight : colSand
                    if hh < 0.08 { c = colSandLight }
                } else { c = hh < 0.05 ? colSandDark : hh > 0.975 ? colSandLight : colSand }
                if ld >= 5 && ld < 7 && hh < 0.18 { c = Colour.mix(colSand, colWet, 0.5) }
                if wet { c = Colour.mix(c, colWet, 0.4) }
            } else if t == 2 {
                let shp: RockShape? = shapeOf[i] >= 0 ? shapes[Int(shapeOf[i])] : nil
                let st = shp?.style ?? rockStyle
                let RC = st == "ice" ? Colour.ICEC : (rockC ?? Colour.ICEC)
                let edge = rd[i] <= 1
                let L = (x > 0 && y > 0 ? rh(i - W - 1) : 0) - (x < W - 1 && y < H - 1 ? rh(i + W + 1) : 0)
                let n = Noise.fbm(xd * 0.25, yd * 0.25, sd + 30)
                c = RC[0]
                if st == "lava" { c = n > 0.62 ? RC[1] : n < 0.32 ? RC[2] : RC[0] }
                else if st == "basalt" {
                    c = ((x + ((y >> 1) & 1) * 2) % 4 == 0 || y % 3 == 0) ? Colour.mix(RC[0], RC[2], 0.4) : RC[0]
                    if L > 0.2 { c = RC[1] } else if L < -0.2 { c = RC[2] }
                } else if st == "sandstone" {
                    let band = Num.mod((Double(rd[i]) * 0.6 + n * 3).rounded(.down), 2)
                    c = band != 0 ? RC[0] : Colour.mix(RC[0], RC[1], 0.6)
                    if L > 0.25 { c = RC[1] } else if L < -0.25 { c = RC[2] }
                } else if st == "karst" {
                    c = Noise.vnoise(xd * 0.8, yd * 0.12, sd + 33) > 0.7 ? RGB(176, 122, 74) : n > 0.6 ? RC[1] : RC[0]
                    if L < -0.2 { c = RC[2] }
                } else if st == "ironshore" {
                    c = Noise.hash2(xd, yd, sd + 34) < 0.3 ? RC[2] : n > 0.55 ? RC[1] : RC[0]
                } else if st == "ice" {
                    if L > 0.16 { c = RC[1] } else if L < -0.16 { c = RC[2] }
                    if abs(Noise.vnoise(xd * 0.18, yd * 0.18, sd + 38) - 0.5) < 0.02 { c = Colour.mix(c, RC[2], 0.5) }
                } else { // granite / limestone
                    if L > 0.22 { c = RC[1] } else if L < -0.22 { c = RC[2] }
                    if abs(Noise.vnoise(xd * 0.12, yd * 0.12, sd + 35) - 0.5) < 0.025 { c = Colour.mix(c, RC[2], 0.7) }
                    if lichen && Noise.hash2(xd, yd, sd + 36) < 0.03 { c = RGB(214, 150, 60) }
                }
                let vegDepth: Float = st == "karst" ? 3 : st == "limestone" ? 5 : st == "granite" ? 9 : 6
                if let rv, rd[i] > vegDepth, n > (st == "karst" ? 0.3 : 0.5), st != "ironshore", st != "ice" {
                    c = n > 0.62 ? Colour.mix(rv, WHITE, 0.15) : (Noise.hash2(xd, yd, sd + 37) < 0.3 ? Colour.mix(rv, BLACK, 0.25) : rv)
                }
                if edge { c = st == "ice" ? RGB(120, 176, 204) : Colour.mix(RC[2], BLACK, 0.2) }
            } else if t == 3 && site != nil && yd - Double(sandEnd[x]) > 8 {
                // inland scrub on a real site: kiawe and grass, no beach-hedge flowers
                let n = Noise.vnoise(xd * 0.3, yd * 0.3, sd + 20) + Noise.hash2(xd, yd, sd + 21) * 0.2, d = Noise.vnoise(xd * 0.08, yd * 0.08, sd + 157)
                c = n < 0.45 ? vegC[0] : n < 0.95 ? vegC[1] : vegC[2]
                // drier ground showing through, thinning into the green over a dithered band rather than a hard edge
                let dry = Colour.clamp((0.38 - d) / 0.08, 0, 1)
                if dry > Colour.bayI(x, y) && Noise.hash2(xd, yd, sd + 158) > 0.18 { c = Colour.mix(c, backC[0], 0.2 + 0.2 * dry) }
            } else if t == 3 {
                let st = vegStyle
                let n = Noise.vnoise(xd * 0.5, yd * 0.5, sd + 20) + Noise.hash2(xd, yd, sd + 21) * 0.25
                if st == "dunegrass" {
                    c = (n > 0.7 && Noise.hash2(xd, yd, sd + 22) > 0.3) ? vegC[Int((Noise.hash2(xd, yd, sd + 23) * 3).rounded(.down))] : colSand
                } else if st == "scrub" || st == "fynbos" {
                    c = n < 0.45 ? vegC[0] : n < 0.9 ? vegC[1] : vegC[2]
                    if Noise.vnoise(xd * 0.3, yd * 0.3, sd + 24) < 0.25 { c = Colour.mix(colSand, vegC[2], 0.3) }
                    if st == "fynbos" && Noise.hash2(xd, yd, sd + 25) < 0.04 { c = Noise.hash2(xd, yd, 9) < 0.5 ? RGB(228, 120, 150) : RGB(240, 200, 80) }
                } else {
                    c = n < 0.4 ? vegC[0] : n < 0.95 ? vegC[1] : vegC[2]
                    if st == "naupaka" && Noise.hash2(xd, yd, sd + 22) < 0.035 { c = RGB(245, 241, 230) }
                }
            } else if t == 4 && sub[i] != 0 && sub[i] != 2 {
                let k = sub[i], hh = Noise.hash2(xd, yd, sd + 145)
                if k == 1 {
                    c = Num.mod(((xd * 0.35 + yd) / 6).rounded(.down), 2) != 0 ? RGB(96, 170, 78) : RGB(106, 180, 86)
                    if hh < 0.04 { c = RGB(80, 150, 66) }
                } else if k == 3 { c = hh < 0.07 ? RGB(92, 94, 98) : hh > 0.97 ? RGB(60, 62, 66) : RGB(80, 82, 86) }
                else {
                    let row = y >> 1
                    c = (x + (row & 1) * 2) % 4 == 0 || (y & 1) != 0 ? RGB(210, 204, 192) : RGB(222, 216, 204)
                    if hh < 0.05 { c = RGB(196, 190, 178) }
                }
            } else if t == 4 {
                let st = backStyle
                if st == "urban" {
                    let n = Noise.vnoise(xd * 0.16, yd * 0.16, sd + 29), hh = Noise.hash2(xd, yd, sd + 146)
                    // planted green and bare ground, meeting over a dithered band
                    let g = Colour.clamp((n - 0.4) / 0.1, 0, 1)
                    c = g > Colour.bayI(x, y) ? (hh < 0.35 ? backC[2] : backC[1]) : (hh < 0.06 ? Colour.mix(backC[0], BLACK, 0.08) : backC[0])
                    if g > 0 && g < 1 && hh > 0.5 { c = Colour.mix(c, backC[1], 0.3) }
                } else if st == "yards" {
                    let n = Noise.vnoise(xd * 0.28, yd * 0.28, sd + 29)
                    c = n < 0.33 ? backC[2] : n < 0.72 ? backC[0] : backC[1]
                    if Noise.hash2(xd, yd, sd + 147) < 0.03 { c = Colour.mix(c, BLACK, 0.1) }
                } else if st == "lawn" {
                    c = Num.mod(((xd * 0.35 + yd) / 6).rounded(.down), 2) != 0 ? backC[0] : backC[1]
                    if Noise.hash2(xd, yd, sd + 23) < 0.03 { c = backC[2] }
                } else if st == "fields" {
                    let sk = 0.12, xr = xd + yd * sk, yr = yd - xd * sk * 0.6, rhh = 26 * FQ, row = (yr / rhh).rounded(.down)
                    let cw = (34 + 26 * Noise.hash2(row, 1, sd + 80)) * FQ
                    let xo = xr + Noise.hash2(row, 2, sd + 80) * cw, col2 = (xo / cw).rounded(.down)
                    let fy = Num.modP(yr, rhh), fx = Num.modP(xo, cw)
                    let id = row * 7919 + col2, hedge = fy < 1.6 * FQ || fx < 1.6 * FQ
                    if hedge { c = Noise.hash2(xd, yd, sd + 82) < 0.5 ? RGB(52, 78, 40) : RGB(66, 94, 48) }
                    else {
                        let k = Int((Noise.hash2(id, 3, sd + 83) * Double(Scene.FIELDS.count)).rounded(.down))
                        c = Scene.FIELDS[k]
                        if k >= 4 && Num.mod(fy.rounded(.down), 3) == 0 { c = Colour.mix(c, BLACK, 0.12) }
                        else if Noise.hash2(xd, yd, sd + 84) < 0.04 { c = Colour.mix(c, BLACK, 0.08) }
                    }
                } else if st == "dunes" {
                    func hgt(_ a: Double, _ b: Double) -> Double {
                        Noise.fbm(a * 0.005 / FQ + b * 0.003, b * 0.04 / FQ, sd + 85) + 0.25 * Noise.vnoise(a * 0.02 / FQ, b * 0.09 / FQ, sd + 86)
                    }
                    let L = hgt(xd, yd - 1) - hgt(xd, yd + 1)
                    c = L > 0.012 ? backC[1] : L < -0.016 ? backC[2] : backC[0]
                    if L < -0.016 && hgt(xd, yd - 2) - hgt(xd, yd) > 0.012 { c = Colour.mix(backC[1], WHITE, 0.25) }
                    if Num.mod(xd * 0.15 + yd * 1.6 + hgt(xd, yd) * 40, 5) < 0.8 { c = Colour.mix(c, backC[2], 0.18) }
                } else if st == "desert" {
                    c = Noise.hash2(xd, yd, sd + 26) < 0.06 ? backC[1] : backC[0]
                    if Noise.vnoise(xd * 0.4, yd * 0.4, sd + 27) > 0.82 && Noise.hash2(xd, yd, sd + 28) < 0.5 { c = backC[2] }
                } else if st == "village" {
                    let n = Noise.vnoise(xd * 0.12, yd * 0.12, sd + 29)
                    c = n > 0.74 ? Colour.mix(backC[0], backC[2], 0.55) : (Noise.hash2(xd, yd, sd + 29) < 0.07 ? backC[1] : backC[0])
                    if n > 0.82 && Noise.hash2(xd, yd, sd + 31) < 0.4 { c = backC[2] }
                } else {
                    let n = Noise.vnoise(xd * 0.35, yd * 0.35, sd + 30)
                    c = n < 0.4 ? backC[2] : n < 0.75 ? backC[0] : backC[1]
                }
            } else {
                let ry = yd - pathY
                if boardwalk {
                    c = x % 3 == 0 ? pathC[1] : pathC[0]
                    if ry == 0 || ry == pathH - 1 { c = pathC[2] }
                } else {
                    let row = (ry / 3).rounded(.down)
                    let joint = Num.mod(xd + (Num.mod(row, 2) != 0 ? 4 : 0), 8) == 0 || Num.mod(ry, 3) == 0
                    c = (ry == 0 || ry == pathH - 1) ? pathC[1] : joint ? Colour.mix(pathC[0], pathC[1], 0.6) : pathC[0]
                }
            }
            if snowCover != 0 && t != 5 { c = Colour.mix(c, RGB(238, 242, 246), snowCover * (0.55 + 0.45 * Noise.vnoise(xd * 0.2, yd * 0.2, sd + 87))) }
            base[i] = Colour.pack(c)
        } }
    }
}
