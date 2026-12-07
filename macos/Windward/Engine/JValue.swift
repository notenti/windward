// The engine's data (Data/coasts.json, Data/sites.json): JSON values whose objects keep their key order
// (it decides seeds and weather picks), with reads that fall back to a default when a field is missing.

// The web build (web/) compiles these files to WebAssembly with FoundationEssentials: all of Foundation would
// bring ICU, most of the download
#if os(WASI)
import FoundationEssentials
import WASILibc
#else
import Foundation
#endif

indirect enum JValue {
    case null
    case bool(Bool)
    case num(Double)
    case str(String)
    case arr([JValue])
    case obj(keys: [String], values: [String: JValue])

    static let none = JValue.null

    subscript(_ key: String) -> JValue {
        if case .obj(_, let v) = self { return v[key] ?? .null }
        return .null
    }
    subscript(_ i: Int) -> JValue {
        if case .arr(let a) = self, i >= 0, i < a.count { return a[i] }
        return .null
    }
    /// present and not empty, zero or false
    var truthy: Bool {
        switch self {
        case .null: return false
        case .bool(let b): return b
        case .num(let n): return n != 0 && !n.isNaN
        case .str(let s): return !s.isEmpty
        case .arr, .obj: return true
        }
    }
    var exists: Bool { if case .null = self { return false }; return true }
    var num: Double? { if case .num(let n) = self { return n }; if case .bool(let b) = self { return b ? 1 : 0 }; return nil }
    /// `v || d` for numbers
    func or(_ d: Double) -> Double { truthy ? (num ?? d) : d }
    var str: String? { if case .str(let s) = self { return s }; return nil }
    var array: [JValue] { if case .arr(let a) = self { return a }; return [] }
    var count: Int { array.count }
    var keys: [String] { if case .obj(let k, _) = self { return k }; return [] }
    var nums: [Double] { array.compactMap(\.num) }
    var strs: [String] { array.compactMap(\.str) }
    var colours: [RGB] { strs.map(Colour.hex) }
    var rgb: RGB { let n = nums; return n.count >= 3 ? RGB(n[0], n[1], n[2]) : RGB(0, 0, 0) }

    // MARK: parsing (key order kept)

    static func parse(_ data: Data) throws -> JValue {
        var p = Parser(bytes: [UInt8](data))
        let v = try p.value()
        return v
    }

    struct ParseError: Error { let at: Int }

    private struct Parser {
        let bytes: [UInt8]
        var i = 0
        mutating func ws() { while i < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[i]) { i += 1 } }
        mutating func value() throws -> JValue {
            ws()
            guard i < bytes.count else { throw ParseError(at: i) }
            switch bytes[i] {
            case UInt8(ascii: "{"):
                i += 1; var keys: [String] = [], vals: [String: JValue] = [:]
                ws(); if bytes[i] == UInt8(ascii: "}") { i += 1; return .obj(keys: keys, values: vals) }
                while true {
                    ws(); let k = try string(); ws()
                    guard bytes[i] == UInt8(ascii: ":") else { throw ParseError(at: i) }
                    i += 1
                    let v = try value()
                    if vals[k] == nil { keys.append(k) }
                    vals[k] = v
                    ws()
                    if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                    if bytes[i] == UInt8(ascii: "}") { i += 1; return .obj(keys: keys, values: vals) }
                    throw ParseError(at: i)
                }
            case UInt8(ascii: "["):
                i += 1; var a: [JValue] = []
                ws(); if bytes[i] == UInt8(ascii: "]") { i += 1; return .arr(a) }
                while true {
                    a.append(try value()); ws()
                    if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                    if bytes[i] == UInt8(ascii: "]") { i += 1; return .arr(a) }
                    throw ParseError(at: i)
                }
            case UInt8(ascii: "\""): return .str(try string())
            case UInt8(ascii: "t"): i += 4; return .bool(true)
            case UInt8(ascii: "f"): i += 5; return .bool(false)
            case UInt8(ascii: "n"): i += 4; return .null
            default:
                let s = i
                while i < bytes.count, "+-0123456789.eE".utf8.contains(bytes[i]) { i += 1 }
                guard let d = Double(String(decoding: bytes[s..<i], as: UTF8.self)) else { throw ParseError(at: s) }
                return .num(d)
            }
        }
        mutating func string() throws -> String {
            guard bytes[i] == UInt8(ascii: "\"") else { throw ParseError(at: i) }
            i += 1
            var out = [UInt8]()
            while bytes[i] != UInt8(ascii: "\"") {
                if bytes[i] == UInt8(ascii: "\\") {
                    i += 1
                    switch bytes[i] {
                    case UInt8(ascii: "n"): out.append(0x0A)
                    case UInt8(ascii: "t"): out.append(0x09)
                    case UInt8(ascii: "r"): out.append(0x0D)
                    case UInt8(ascii: "b"): out.append(0x08)
                    case UInt8(ascii: "f"): out.append(0x0C)
                    case UInt8(ascii: "u"):
                        var code = UInt32(String(decoding: bytes[(i + 1)...(i + 4)], as: UTF8.self), radix: 16) ?? 63
                        i += 4
                        if (0xD800..<0xDC00).contains(code), bytes[i + 1] == UInt8(ascii: "\\"), bytes[i + 2] == UInt8(ascii: "u"),
                           let lo = UInt32(String(decoding: bytes[(i + 3)...(i + 6)], as: UTF8.self), radix: 16) {
                            code = 0x10000 + ((code - 0xD800) << 10) + (lo - 0xDC00); i += 6
                        }
                        out.append(contentsOf: Array(String(UnicodeScalar(code).map(Character.init) ?? "?").utf8))
                    default: out.append(bytes[i])
                    }
                    i += 1
                } else { out.append(bytes[i]); i += 1 }
            }
            i += 1
            return String(decoding: out, as: UTF8.self)
        }
    }
}

/// The coasts, times of day and weather (Data/coasts.json) and the real beaches (Data/sites.json), loaded once.
enum EngineData {
    nonisolated(unsafe) private static var coasts: JValue?
    nonisolated(unsafe) private static var siteData: JValue?
    /// The folder holding coasts.json and sites.json (the app's Resources/Data unless set).
    nonisolated(unsafe) static var directory: URL?
    /// for a look at a beach shown closer or further off than it is (tools/sizes): the share of the site across the view
    nonisolated(unsafe) static var zoomOverride: Double?

    /// The files themselves, for the web build, which has no files to read (web/Sources/WindwardWeb/Web.swift).
    nonisolated(unsafe) static var provided: [String: Data] = [:]

    private static func load(_ name: String) -> JValue {
        if let d = provided[name] { return (try? JValue.parse(d)) ?? .null }
        #if os(WASI)
        guard let dir = directory else { return .null }
        #else
        let dir = directory ?? Bundle.main.resourceURL!.appendingPathComponent("Data")
        #endif
        return (try? JValue.parse(Data(contentsOf: dir.appendingPathComponent(name)))) ?? .null
    }
    static var all: JValue { if let c = coasts { return c }; let c = load("coasts.json"); coasts = c; return c }
    static var biomes: JValue { all["biomes"] }
    static var tods: JValue { all["tods"] }
    static var weather: JValue { all["weather"] }
    static var sites: JValue { if let s = siteData { return s }; let s = load("sites.json"); siteData = s; return s }
    static var biomeKeys: [String] { biomes.keys }
    static func biomeFor(_ seed: Double, among k: [String] = biomeKeys) -> String {
        k[Int((Noise.hash2(seed, 77, 13) * Double(k.count)).rounded(.down))]
    }
    /// The coast a setting means for a seed: "auto" picks any beach, and anything else is a beach's own id.
    static func resolve(_ biome: String, _ seed: Double) -> String {
        return biome != "auto" && !biome.isEmpty ? biome : biomeFor(seed)
    }
    static func weatherFor(_ seed: Double, _ B: JValue) -> String {
        let w: [(String, Double)] = B["wx"].exists ? B["wx"].keys.map { ($0, B["wx"][$0].num ?? 0) }
            : [("clear", 5), ("clouds", 3), ("overcast", 1), ("fog", 0.6), ("rain", 0.6)]
        let tot = w.reduce(0) { $0 + $1.1 }
        var r = Noise.hash2(seed, 91, 17) * tot
        for (k, v) in w { r -= v; if r <= 0 { return k } }
        return w[0].0
    }
}
