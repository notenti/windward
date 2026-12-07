// The engine's arithmetic. A place is generated from a seed, and the same seed must give the same place on
// every Mac, so the generator sticks to a few exact rules: doubles everywhere, 32-bit wrapping integer
// conversions for hashing, rounding with halves up (also below zero), and a remainder that keeps the
// dividend's sign.

#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

enum Num {
    /// A double's integer part, wrapped to 32 bits.
    @inline(__always) static func i32(_ d: Double) -> Int32 {
        guard d.isFinite else { return 0 }
        let t = d.rounded(.towardZero)
        if abs(t) < 2_147_483_648 { return Int32(t) }
        var m = fmod(t, 4_294_967_296)          // exact for doubles
        if m < 0 { m += 4_294_967_296 }
        return Int32(bitPattern: UInt32(m))
    }
    /// The same, as an unsigned 32-bit value.
    @inline(__always) static func u32(_ d: Double) -> UInt32 { UInt32(bitPattern: i32(d)) }
    /// 32-bit wrapping multiply
    @inline(__always) static func imul(_ a: Int32, _ b: Int32) -> Int32 { a &* b }
    /// Round to the nearest integer, halves up (toward +infinity), also below zero.
    @inline(__always) static func round(_ d: Double) -> Double { let f = d.rounded(.down); return d - f >= 0.5 ? f + 1 : f }
    /// The length of (a, b), scaled by the larger value and summed with Kahan compensation. The engine's
    /// own, rather than C's hypot, so its last bit (which can flip a pixel on a threshold) never changes.
    @inline(__always) static func hypot(_ a: Double, _ b: Double) -> Double {
        let x = abs(a), y = abs(b), m = max(x, y)
        if m == .infinity { return .infinity }
        if m == 0 || x.isNaN || y.isNaN { return x.isNaN || y.isNaN ? .nan : 0 }
        var sum = 0.0, comp = 0.0
        for v in [x, y] {
            let n = v / m, summand = n * n - comp, prelim = sum + summand
            comp = (prelim - sum) - summand
            sum = prelim
        }
        return sum.squareRoot() * m
    }
    /// Remainder with the sign of the dividend. (fmod of something already smaller than the divisor is
    /// itself, exactly, so that common case skips the library call.)
    @inline(__always) static func mod(_ a: Double, _ b: Double) -> Double { abs(a) < abs(b) ? a : fmod(a, b) }
    /// The ((a % m) + m) % m idiom, bit for bit. After the first remainder, r + m lies in [0, 2m), where the
    /// second remainder is that or that less m, and the subtraction is exact (Sterbenz), so it needs no fmod.
    @inline(__always) static func modP(_ a: Double, _ m: Double) -> Double {
        guard m > 0 && m.isFinite else { return fmod(fmod(a, m) + m, m) }
        let s = mod(a, m) + m
        return s < m ? s : s < m + m ? s - m : fmod(s, m)
    }
}

/// mulberry32: the place's stream of random numbers, the same for the same seed.
struct Mulberry32 {
    private var a: Int32
    init(_ seed: UInt32) { a = Int32(bitPattern: seed) }
    mutating func next() -> Double {
        a = a &+ 0x6D2B79F5
        var t = Num.imul(a ^ Int32(bitPattern: UInt32(bitPattern: a) >> 15), 1 | a)
        t = (t &+ Num.imul(t ^ Int32(bitPattern: UInt32(bitPattern: t) >> 7), 61 | t)) ^ t
        return Double(UInt32(bitPattern: t ^ Int32(bitPattern: UInt32(bitPattern: t) >> 14))) / 4_294_967_296
    }
}

enum Noise {
    /// A hash of three integers (each wrapped to 32 bits first) to [0, 1).
    @inline(__always) static func hash2(_ x: Double, _ y: Double, _ s: Double) -> Double {
        hash2i(Num.i32(x), Num.i32(y), Num.i32(s))
    }
    @inline(__always) static func hash2i(_ x: Int32, _ y: Int32, _ s: Int32) -> Double {
        // the three products are summed with wrapping adds
        var h = Num.imul(x, 374761393) &+ Num.imul(y, 668265263) &+ Num.imul(s, Int32(bitPattern: 2246822519))
        h = Num.imul(h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 13), 1274126177)
        return Double(UInt32(bitPattern: h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 16))) / 4_294_967_296
    }
    static func vnoise(_ x: Double, _ y: Double, _ sd: Double) -> Double {
        let xi = x.rounded(.down), yi = y.rounded(.down), fx = x - xi, fy = y - yi
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let a = hash2(xi, yi, sd), b = hash2(xi + 1, yi, sd), c = hash2(xi, yi + 1, sd), d = hash2(xi + 1, yi + 1, sd)
        return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy
    }
    static func fbm(_ x: Double, _ y: Double, _ sd: Double) -> Double {
        vnoise(x, y, sd) * 0.55 + vnoise(x * 2.03, y * 2.03, sd + 1) * 0.3 + vnoise(x * 4.1, y * 4.1, sd + 2) * 0.15
    }
    /// value noise that repeats every P units in x
    static func vnoiseP(_ x: Double, _ y: Double, _ sd: Double, _ P: Double) -> Double {
        let xi = x.rounded(.down), yi = y.rounded(.down), fx = x - xi, fy = y - yi
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let x0 = Num.modP(xi, P), x1 = Num.mod(x0 + 1, P)
        let a = hash2(x0, yi, sd), b = hash2(x1, yi, sd), c = hash2(x0, yi + 1, sd), d = hash2(x1, yi + 1, sd)
        return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy
    }
    static func fbmP(_ x: Double, _ y: Double, _ sd: Double, _ P: Double) -> Double {
        vnoiseP(x, y, sd, P) * 0.55 + vnoiseP(x * 2, y * 2, sd + 1, P * 2) * 0.3 + vnoiseP(x * 4, y * 4, sd + 2, P * 4) * 0.15
    }
}

/// Colours as the engine keeps them: three doubles, 0–255, packed to R, G, B, A bytes.
typealias RGB = SIMD3<Double>

enum Colour {
    static let BAYER: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { ($0 + 0.5) / 16 }
    @inline(__always) static func bay(_ x: Double, _ y: Double) -> Double {
        BAYER[Int((Num.i32(y) & 3) * 4 + (Num.i32(x) & 3))]
    }
    @inline(__always) static func bayI(_ x: Int, _ y: Int) -> Double { BAYER[(y & 3) * 4 + (x & 3)] }
    static func hex(_ h: String) -> RGB {
        let n = Int(h.dropFirst(), radix: 16) ?? 0
        return RGB(Double(n >> 16 & 255), Double(n >> 8 & 255), Double(n & 255))
    }
    @inline(__always) static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { a + (b - a) * t }
    @inline(__always) static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : (v > b ? b : v) }
    /// pack: clamp each channel to 0–255 and drop the fraction
    @inline(__always) static func pack(_ c: RGB) -> UInt32 {
        let r = UInt32(clamp(c.x, 0, 255)), g = UInt32(clamp(c.y, 0, 255)), b = UInt32(clamp(c.z, 0, 255))
        return 0xFF00_0000 | b << 16 | g << 8 | r
    }
    @inline(__always) static func unpack(_ v: UInt32) -> RGB { RGB(Double(v & 255), Double(v >> 8 & 255), Double(v >> 16 & 255)) }
    /// mixP: blend a packed pixel toward r, g, b by a, dropping each channel's fraction
    @inline(__always) static func mixP(_ v: UInt32, _ r: Double, _ g: Double, _ b: Double, _ a: Double) -> UInt32 {
        let ia = 1 - a
        let R = UInt32(Num.i32(Double(v & 255) * ia + r * a)) & 0xFF
        let G = UInt32(Num.i32(Double(v >> 8 & 255) * ia + g * a)) & 0xFF
        let B = UInt32(Num.i32(Double(v >> 16 & 255) * ia + b * a)) & 0xFF
        return 0xFF00_0000 | B << 16 | G << 8 | R
    }
    static let WHITE = RGB(255, 255, 255), BLACK = RGB(0, 0, 0)
    static let ICEC = [RGB(228, 241, 247), RGB(252, 254, 255), RGB(158, 200, 222)]
    static let SHADOW = RGB(30, 56, 92), FOGC = RGB(222, 228, 232)
}
