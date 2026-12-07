// The Coast menu's map: a small pixel map of the islands. It opens on all the
// islands; pick Oʻahu or Maui and it flies in, and a beach's pin picks that beach. The land is drawn from the
// OpenStreetMap coastlines (Resources/Data/islands.json, from tools/islands.py) and coloured like the scenes: sand at
// the water's edge, windward slopes green and leeward ones dry, reefs and deep water around them.

import Cocoa

// MARK: - The places

/// Where each beach really is, and its island (as on the site).
let MAP_PLACES: [String: (isle: String, lat: Double, lon: Double)] = [
    "mokuleia": ("oahu", 21.5801, -158.1523), "waimea": ("oahu", 21.6413, -158.0656),
    "laniakea": ("oahu", 21.6190, -158.0855), "pipeline": ("oahu", 21.6647, -158.0527),
    "lanikai": ("oahu", 21.3931, -157.7154), "kailua": ("oahu", 21.3973, -157.7260), "makapuu": ("oahu", 21.3107, -157.6603),
    "hanauma": ("oahu", 21.2690, -157.6938), "waikiki": ("oahu", 21.2766, -157.8270),
    "napili": ("maui", 20.9948, -156.6670), "kaanapali": ("maui", 20.9265, -156.6955),
    "makena": ("maui", 20.6318, -156.4458), "hookipa": ("maui", 20.9335, -156.3567),
    "waianapanapa": ("maui", 20.7871, -156.0024),
]

private struct MapBox { let lon0, lon1, lat0, lat1: Double }

/// The islands with beaches: where their chip sits on the whole map, and what flying in shows.
private let BEACH_ISLES: [(id: String, name: String, chip: (lat: Double, lon: Double), zoom: MapBox)] = [
    ("oahu", "Oʻahu", (21.80, -158.25), MapBox(lon0: -158.32, lon1: -157.62, lat0: 21.22, lat1: 21.73)),
    ("maui", "Maui", (21.22, -156.05), MapBox(lon0: -156.74, lon1: -155.96, lat0: 20.56, lat1: 21.05)),
]
/// The other islands, just named.
private let OTHER_ISLES: [(name: String, lat: Double, lon: Double)] = [
    ("Kauaʻi", 22.06, -159.53), ("Molokaʻi", 21.14, -157.02), ("Lānaʻi", 20.83, -156.93), ("Hawaiʻi", 19.62, -155.52),
]
private let ALL = MapBox(lon0: -160.35, lon1: -154.75, lat0: 18.85, lat1: 22.30)

// MARK: - The picture

/// Degrees, with longitude squeezed for the islands' latitude; y grows south.
private let K = cos(20.6 * Double.pi / 180)

/// Where the map looks: the projected point at the middle, and art pixels per degree.
private struct Cam: Equatable { var x, y, z: Double }

/// The islands' volcanoes and ridges as soft peaks (lat, lon, metres, spread in degrees).
private let PEAKS: [(lat: Double, lon: Double, m: Double, s: Double)] = [
    (22.07, -159.50, 1598, 0.16), (22.02, -159.62, 1100, 0.12),
    (21.47, -158.15, 1180, 0.06), (21.40, -158.10, 900, 0.05),
    (21.60, -157.93, 850, 0.045), (21.52, -157.86, 900, 0.045), (21.43, -157.79, 900, 0.045), (21.35, -157.73, 700, 0.04),
    (21.11, -156.88, 1480, 0.09), (21.13, -157.15, 420, 0.08),
    (20.81, -156.88, 1020, 0.08), (20.55, -156.60, 450, 0.06),
    (20.88, -156.59, 1760, 0.075), (20.71, -156.25, 3055, 0.2),
    (20.09, -155.72, 1670, 0.14), (19.82, -155.47, 4207, 0.27), (19.69, -155.87, 2521, 0.14), (19.475, -155.608, 4169, 0.34), (19.41, -155.28, 1247, 0.14),
]

private typealias MapRGB = (r: Double, g: Double, b: Double)
private func hex(_ v: UInt32) -> MapRGB { (Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255)) }
private let C = (
    abyss: hex(0x0a3260), deep: hex(0x0d4274), mid: hex(0x125a8c), near: hex(0x1a76a3), shoal: hex(0x2a9db3),
    reef: hex(0x4cc7bb), foam: hex(0xe9f7f1),
    sand: hex(0xecd8a0), sandD: hex(0xd7bb7f), black: hex(0x3a3634), blackD: hex(0x2a2726),
    grass: hex(0x7fae4a), green: hex(0x5f9a3c), forest: hex(0x3f7a31), forestD: hex(0x2f6229), dry: hex(0xb5a160),
    dryD: hex(0x9d8550), red: hex(0xa9714a), scrub: hex(0x7c7a45), rock: hex(0x8c7c68), rockD: hex(0x6f6253),
    high: hex(0xa69a8a), snow: hex(0xf1f2ef), lava: hex(0x2f2c2c), lavaD: hex(0x3f3936)
)
private let BAYER: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5].map { ($0 + 0.5) / 16 - 0.5 }

private func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : v > b ? b : v }
private func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double { let t = clamp((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }
private func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
    var h = UInt32(truncatingIfNeeded: x) &* 374761393 &+ UInt32(truncatingIfNeeded: y) &* 668265263 &+ UInt32(truncatingIfNeeded: s) &* 982451653
    h = (h ^ (h >> 13)) &* 1274126177
    return Double(h ^ (h >> 16)) / 4294967296
}
private func vnoise(_ x: Double, _ y: Double, _ s: Int) -> Double {
    let xi = Int(floor(x)), yi = Int(floor(y)), xf = x - floor(x), yf = y - floor(y)
    let u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf)
    let a = hash(xi, yi, s), b = hash(xi + 1, yi, s), c = hash(xi, yi + 1, s), d = hash(xi + 1, yi + 1, s)
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
private func fbm(_ x: Double, _ y: Double, _ s: Int) -> Double {
    vnoise(x, y, s) * 0.55 + vnoise(x * 2.1, y * 2.1, s + 7) * 0.3 + vnoise(x * 4.3, y * 4.3, s + 13) * 0.15
}

/// The coastlines, and the map drawn from them for a camera.
@MainActor
private enum IslandArt {
    /// Each island's outline, projected. Empty if the data is missing (the map is then all sea).
    static let rings: [[CGPoint]] = {
        guard let url = Bundle.main.url(forResource: "islands", withExtension: "json", subdirectory: "Data"),
              let data = try? Data(contentsOf: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = j["rings"] as? [[Int]] else { return [] }
        // the first point in 1e-4 degrees, then the steps from each point to the next
        return raw.map { a in
            var lon = 0, lat = 0, out: [CGPoint] = []
            out.reserveCapacity(a.count / 2)
            var i = 0
            while i + 1 < a.count {
                lon += a[i]; lat += a[i + 1]
                out.append(CGPoint(x: Double(lon) / 1e4 * K, y: -Double(lat) / 1e4))
                i += 2
            }
            return out
        }
    }()

    /// Distance in pixels to the nearest pixel that is (seedLand 1) or isn't (0) land.
    private static func chamfer(_ land: [UInt8], _ seed: UInt8, _ w: Int, _ h: Int) -> [Double] {
        var d = land.map { $0 == seed ? 0.0 : 1e6 }
        let r = 1.4142
        for y in 0..<h { for x in 0..<w {
            let i = y * w + x; var v = d[i]; if v == 0 { continue }
            if x > 0 { v = min(v, d[i - 1] + 1) }
            if y > 0 { v = min(v, d[i - w] + 1); if x > 0 { v = min(v, d[i - w - 1] + r) }; if x < w - 1 { v = min(v, d[i - w + 1] + r) } }
            d[i] = v
        } }
        for y in stride(from: h - 1, through: 0, by: -1) { for x in stride(from: w - 1, through: 0, by: -1) {
            let i = y * w + x; var v = d[i]; if v == 0 { continue }
            if x < w - 1 { v = min(v, d[i + 1] + 1) }
            if y < h - 1 { v = min(v, d[i + w] + 1); if x < w - 1 { v = min(v, d[i + w + 1] + r) }; if x > 0 { v = min(v, d[i + w - 1] + r) } }
            d[i] = v
        } }
        return d
    }

    /// The map at midday, one art pixel per pixel of the image.
    static func render(_ cam: Cam, w: Int, h: Int) -> CGImage? {
        let n = w * h
        // land: the outlines filled, then thresholded, as on the site
        var mask = [UInt8](repeating: 0, count: n)
        mask.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            // y down, then the camera
            ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
            ctx.translateBy(x: CGFloat(Double(w) / 2 - cam.x * cam.z), y: CGFloat(Double(h) / 2 - cam.y * cam.z))
            ctx.scaleBy(x: CGFloat(cam.z), y: CGFloat(cam.z))
            ctx.setFillColor(gray: 1, alpha: 1)
            for r in rings where r.count > 2 { ctx.addLines(between: r); ctx.closePath() }
            ctx.fillPath(using: .evenOdd)
        }
        let land = mask.map { $0 >= 110 ? UInt8(1) : 0 }
        let dSea = chamfer(land, 1, w, h), dLand = chamfer(land, 0, w, h)
        let km = 111 / cam.z
        let lonOf = { (x: Int) in ((Double(x) + 0.5 - Double(w) / 2) / cam.z + cam.x) / K }
        let latOf = { (y: Int) in -((Double(y) + 0.5 - Double(h) / 2) / cam.z + cam.y) }

        // elevation
        var elev = [Double](repeating: 0, count: n)
        for y in 0..<h { let lat = latOf(y); for x in 0..<w {
            let i = y * w + x; if land[i] == 0 { continue }
            let lon = lonOf(x)
            var e = 0.0
            for p in PEAKS { let dy = lat - p.lat, dx = (lon - p.lon) * K; e = max(e, p.m * exp(-(dx * dx + dy * dy) / (p.s * p.s))) }
            e *= 0.82 + 0.36 * fbm(lon * 22, lat * 22, 3)
            e *= pow(smooth(0, 2.2, dLand[i] * km), 0.6)
            elev[i] = e
        } }

        var px = [UInt8](repeating: 255, count: n * 4)
        for y in 0..<h { let lat = latOf(y); for x in 0..<w {
            let i = y * w + x, b = BAYER[(y & 3) * 4 + (x & 3)]
            var c: MapRGB, sh = 1.0
            if land[i] == 0 {
                let dk = dSea[i] * km, dd = dk + b * (dk < 2 ? 0.5 : 3)
                c = dSea[i] <= 1.01 ? (dk > 0.25 && (x + y) % 3 == 0 ? C.reef : C.foam)
                    : dd < 0.45 ? C.reef : dd < 1.6 ? C.shoal : dd < 5 ? C.near : dd < 14 ? C.mid : dd < 40 ? C.deep : C.abyss
            } else {
                let lon = lonOf(x), e = elev[i]
                // hillshade from the north-west
                let ex = x < w - 1 ? elev[i + 1] : e, ey = y < h - 1 ? elev[i + w] : e
                let exm = x > 0 ? elev[i - 1] : e, eym = y > 0 ? elev[i - w] : e
                let slope = ((exm - ex) + (eym - ey)) / (max(km, 0.05) * 1000) * 1.6
                // windward (north-east) green, leeward (south-west) dry
                var ws = 0.0, ww = 0.0
                for p in PEAKS {
                    let dy = lat - p.lat, dx = (lon - p.lon) * K, s = p.s * 1.8, wt = exp(-(dx * dx + dy * dy) / (s * s)) * p.m
                    let nn = max(hypot(dx, dy), 1e-9)
                    ws += wt * ((dy + dx) * 0.7071 / nn) * smooth(0, p.s * 0.6, nn); ww += wt
                }
                let wet = clamp(0.62 + (ww > 0 ? ws / ww : 0) * 0.42 + (e > 1300 ? 0.2 : 0), 0, 1)
                let bigIsle = lon > -156.1
                let lavaZone = bigIsle && lat < 19.72 && lon > -155.95 && lon < -155.0 && fbm(lon * 30, lat * 30, 9) > 0.52 - (lat < 19.5 ? 0.06 : 0)
                if dLand[i] <= 1 || dLand[i] * km < 0.07 {
                    let blackCoast = (bigIsle && lat < 19.8 && lon > -155.9) || (lon > -156.06 && lon < -155.98 && lat > 20.7 && lat < 20.82)
                    c = blackCoast ? (b > 0 ? C.black : C.blackD) : (b + hash(x, y, 5) * 0.4 > 0.2 ? C.sandD : C.sand)
                } else if e > 3750 && lat > 19.4 { c = C.snow }
                else if e > 2900 { c = b + (e - 2900) / 850 > 0.3 ? C.high : C.rockD }
                else if lavaZone && e < 3200 { c = b > 0 ? C.lava : C.lavaD }
                else if e > 1900 { c = b + wet * 0.6 > 0.35 ? C.rock : C.rockD }
                else {
                    let wv = wet + b * 0.35 + (fbm(lon * 40, lat * 40, 2) - 0.5) * 0.5
                    let kaho = lat < 20.62 && lat > 20.48 && lon > -156.72 && lon < -156.52
                    c = kaho ? (b > 0 ? C.red : C.dryD) : wv > 0.86 ? C.forestD : wv > 0.66 ? C.forest : wv > 0.48 ? C.green
                        : wv > 0.36 ? C.grass : wv > 0.22 ? C.scrub : (b > 0 ? C.dry : C.dryD)
                }
                sh = slope > 0.18 ? 1.12 : slope < -0.18 ? 0.8 : slope < -0.06 ? 0.9 : 1
            }
            px[i * 4] = UInt8(clamp(c.r * sh, 0, 255)); px[i * 4 + 1] = UInt8(clamp(c.g * sh, 0, 255)); px[i * 4 + 2] = UInt8(clamp(c.b * sh, 0, 255))
        } }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

// MARK: - The view

/// The map, in the panel the menu opens, with every beach listed beside it. `pick` gets a beach's id.
/// Drag to look around; scroll (a mouse wheel), pinch, double-click or the +/− buttons to zoom.
/// Far out, Oʻahu and Maui have chips that fly in; close in, every beach in view has its pin.
/// The list and the pins go together: pointing at a beach in either lights up both, and the map flies to it.
/// ↑ and ↓ step through the beaches, Return picks one.
@MainActor
final class MapPickerView: NSView {
    /// Points per art pixel, and the map's size in art pixels.
    private static let P: CGFloat = 2, artW = 184, artH = 152
    private static let pad: CGFloat = 12
    private var mapRect: NSRect { NSRect(x: Self.pad, y: Self.pad, width: CGFloat(Self.artW) * Self.P, height: CGFloat(Self.artH) * Self.P) }
    /// The beaches, by island, to the right of the map.
    private static let listW: CGFloat = 196, listGap: CGFloat = 10, rowH: CGFloat = 20
    private var listRect: NSRect { NSRect(x: mapRect.maxX + Self.listGap, y: mapRect.minY, width: Self.listW, height: mapRect.height) }
    private var infoY: CGFloat { mapRect.maxY + 10 }

    private static let sun = NSColor(srgbRed: 1, green: 0xc9 / 255.0, blue: 0x6b / 255.0, alpha: 1)
    private static let glass = NSColor(srgbRed: 6 / 255.0, green: 22 / 255.0, blue: 40 / 255.0, alpha: 0.72)
    private static let ink = NSColor(srgbRed: 0xfb / 255.0, green: 0xf6 / 255.0, blue: 0xea / 255.0, alpha: 1)

    /// The chosen coast ("auto" for any beach), and the beach showing today.
    private let chosen: String, today: String
    private let pick: (String) -> Void
    private let everyDay: (Bool) -> Void, shuffle: () -> Void
    /// Under the map: whether the beach changes every day, and a jump to another beach.
    private let everyDayBox = NSButton(checkboxWithTitle: "A new beach every day", target: nil, action: nil)
    private let shuffleButton = NSButton(title: "Shuffle", target: nil, action: nil)

    private var cam: Cam
    private var art: CGImage?
    private var artCam: Cam?
    private var flight: (from: Cam, to: Cam, start: CFTimeInterval)?
    private var timer: Timer?
    private enum Hover: Equatable { case none, isle(String), beach(String), back, zoomIn, zoomOut }
    private var hover = Hover.none { didSet { if hover != oldValue { needsDisplay = true } } }

    private static let home = camera(for: ALL, pad: 0.03)
    /// How far in, against the whole map: pins show from `close` on, and every name from `named`.
    private var zr: Double { cam.z / Self.home.z }
    private static let close = 2.3, named = 9.0, maxZ = 18.0, minZ = 0.8
    private var isClose: Bool { zr >= Self.close }

    init(chosen: String, today: String, pick: @escaping (String) -> Void,
         everyDay: @escaping (Bool) -> Void, shuffle: @escaping () -> Void) {
        self.chosen = chosen; self.today = today; self.pick = pick; self.everyDay = everyDay; self.shuffle = shuffle
        // open on the island of the beach that's showing, so its pins are there to pick straight away
        let isle = MAP_PLACES[chosen]?.isle ?? MAP_PLACES[today]?.isle
        cam = BEACH_ISLES.first { $0.id == isle }.map { Self.camera(for: $0.zoom, pad: 0.08) } ?? Self.home
        super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(Self.artW) * Self.P + Self.pad * 2 + Self.listGap + Self.listW,
                                 height: CGFloat(Self.artH) * Self.P + Self.pad + 10 + 43 + 12 + Self.footer))
        let y = frame.height - Self.footer + 8
        everyDayBox.state = chosen == "auto" ? .on : .off
        everyDayBox.target = self; everyDayBox.action = #selector(toggleEveryDay)
        everyDayBox.toolTip = "Windward picks a different beach each morning"
        everyDayBox.sizeToFit()
        everyDayBox.setFrameOrigin(NSPoint(x: Self.pad, y: y + (24 - everyDayBox.frame.height) / 2))
        shuffleButton.image = NSImage(systemSymbolName: "shuffle", accessibilityDescription: nil)
        shuffleButton.imagePosition = .imageLeading
        shuffleButton.bezelStyle = .rounded
        shuffleButton.target = self; shuffleButton.action = #selector(shuffleNow)
        shuffleButton.toolTip = "Go to another beach, picked at random"
        shuffleButton.sizeToFit()
        shuffleButton.setFrameOrigin(NSPoint(x: frame.width - Self.pad - shuffleButton.frame.width, y: y + (24 - shuffleButton.frame.height) / 2))
        addSubview(everyDayBox); addSubview(shuffleButton)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Map of the Hawaiian islands, and a list of the beaches. Up and down arrows step through them; Return picks one.")
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private static let footer: CGFloat = 40
    /// The panel sizes itself with Auto Layout, so the map says how big it is.
    override var intrinsicContentSize: NSSize { frame.size }
    @objc private func toggleEveryDay() { everyDay(everyDayBox.state == .on) }
    @objc private func shuffleNow() { shuffle() }

    // MARK: the list

    private enum Row { case isle(id: String, name: String), beach(id: String, name: String) }
    /// Each island with beaches, then its beaches in the menu's order.
    private static let rows: [Row] = BEACH_ISLES.flatMap { i in
        [Row.isle(id: i.id, name: i.name)] + COASTS.filter { MAP_PLACES[$0.id]?.isle == i.id }.map { Row.beach(id: $0.id, name: $0.name) }
    }
    private static let beachIDs: [String] = rows.compactMap { if case .beach(let id, _) = $0 { return id } else { return nil } }
    /// Each row's place in the list, top down, with a little room above each island after the first.
    private var rowRects: [(NSRect, Row)] {
        var y = listRect.minY, out: [(NSRect, Row)] = []
        for (n, row) in Self.rows.enumerated() {
            if case .isle = row, n > 0 { y += 6 }
            out.append((NSRect(x: listRect.minX, y: y, width: listRect.width, height: Self.rowH), row))
            y += Self.rowH
        }
        return out
    }

    private static func camera(for b: MapBox, pad: Double) -> Cam {
        let w = (b.lon1 - b.lon0) * K, h = b.lat1 - b.lat0
        let z = min(Double(artW) * (1 - 2 * pad) / w, Double(artH) * (1 - 2 * pad) / h)
        return Cam(x: (b.lon0 + b.lon1) / 2 * K, y: -(b.lat0 + b.lat1) / 2, z: z)
    }

    /// A place on the map, in this view's points.
    private func point(lat: Double, lon: Double) -> NSPoint {
        let ax = (lon * K - cam.x) * cam.z + Double(Self.artW) / 2, ay = (-lat - cam.y) * cam.z + Double(Self.artH) / 2
        return NSPoint(x: mapRect.minX + CGFloat(ax) * Self.P, y: mapRect.minY + CGFloat(ay) * Self.P)
    }
    /// A point in this view, in the map's projected coordinates.
    private func world(_ p: NSPoint) -> (x: Double, y: Double) {
        ((Double((p.x - mapRect.minX) / Self.P) - Double(Self.artW) / 2) / cam.z + cam.x,
         (Double((p.y - mapRect.minY) / Self.P) - Double(Self.artH) / 2) / cam.z + cam.y)
    }

    /// Kept in bounds: never further out than the whole chain, never past its edges.
    private static func clamped(_ c: Cam) -> Cam {
        let z = clamp(c.z, home.z * minZ, home.z * maxZ)
        let x0 = ALL.lon0 * K, x1 = ALL.lon1 * K, y0 = -ALL.lat1, y1 = -ALL.lat0
        return Cam(x: clamp(c.x, x0, x1), y: clamp(c.y, y0, y1), z: z)
    }

    // MARK: moving

    /// Zoom by f around a point in the view, which stays put under the pointer.
    private func zoom(by f: Double, at p: NSPoint) {
        flight = nil
        let w = world(p), z = clamp(cam.z * f, Self.home.z * Self.minZ, Self.home.z * Self.maxZ)
        let ax = Double((p.x - mapRect.minX) / Self.P) - Double(Self.artW) / 2, ay = Double((p.y - mapRect.minY) / Self.P) - Double(Self.artH) / 2
        cam = Self.clamped(Cam(x: w.x - ax / z, y: w.y - ay / z, z: z))
        needsDisplay = true
        updateHover()
    }

    private func pan(dx: CGFloat, dy: CGFloat) {
        flight = nil
        cam = Self.clamped(Cam(x: cam.x - Double(dx / Self.P) / cam.z, y: cam.y - Double(dy / Self.P) / cam.z, z: cam.z))
        needsDisplay = true
    }

    private func fly(to target: Cam, keepHover: Bool = false) {
        if !keepHover { hover = .none }
        flight = (cam, Self.clamped(target), CACurrentMediaTime())
        if timer == nil {
            // the menu tracks the mouse in its own run loop mode, so the timer runs in all common modes
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    private func step() {
        guard let f = flight else { timer?.invalidate(); timer = nil; return }
        let u = clamp((CACurrentMediaTime() - f.start) / 0.45, 0, 1)
        let e = u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
        // zoom in log space, so it's a dive rather than a slide
        cam = Cam(x: f.from.x + (f.to.x - f.from.x) * e, y: f.from.y + (f.to.y - f.from.y) * e,
                  z: exp(log(f.from.z) + (log(f.to.z) - log(f.from.z)) * e))
        // landed: what's under the pointer now, unless a beach was lit from the list or the keyboard
        if u >= 1 { cam = f.to; flight = nil; if let m = lastMouse, mapRect.contains(m) { updateHover() } }
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { timer?.invalidate(); timer = nil; flight = nil }
        else { window?.makeFirstResponder(self) } // for the arrow keys and Return
    }

    /// Bring a beach's pin into view, flying to its island if the map is elsewhere (or too far out to show pins).
    private func show(beach id: String) {
        guard let pl = MAP_PLACES[id], let isle = BEACH_ISLES.first(where: { $0.id == pl.isle }) else { return }
        let target = Self.clamped(Self.camera(for: isle.zoom, pad: 0.08))
        if let f = flight { if f.to == target { return } }
        else if isClose && mapRect.insetBy(dx: 14, dy: 14).contains(point(lat: pl.lat, lon: pl.lon)) { return }
        fly(to: target, keepHover: true)
    }

    // MARK: drawing

    private var backRect: NSRect { NSRect(x: mapRect.minX + 8, y: mapRect.minY + 8, width: 92, height: 22) }
    private var zoomInRect: NSRect { NSRect(x: mapRect.maxX - 30, y: mapRect.maxY - 56, width: 22, height: 22) }
    private var zoomOutRect: NSRect { NSRect(x: mapRect.maxX - 30, y: mapRect.maxY - 30, width: 22, height: 22) }

    private func chipRect(_ i: (id: String, name: String, chip: (lat: Double, lon: Double), zoom: MapBox)) -> NSRect {
        let c = point(lat: i.chip.lat, lon: i.chip.lon)
        let w = chipText(i.name, count(i.id)).size().width + 26
        return NSRect(x: c.x - w / 2, y: c.y - 11, width: w, height: 22)
    }
    private func count(_ isle: String) -> Int { MAP_PLACES.values.filter { $0.isle == isle }.count }
    private func chipText(_ name: String, _ n: Int) -> NSAttributedString {
        let s = NSMutableAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: Self.ink])
        s.append(NSAttributedString(string: "  \(n)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: Self.sun]))
        return s
    }
    private func button(_ r: NSRect, on: Bool) {
        (on ? Self.glass.withAlphaComponent(0.92) : Self.glass).setFill()
        NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current else { return }
        // the map
        g.saveGraphicsState()
        NSBezierPath(roundedRect: mapRect, xRadius: 5, yRadius: 5).addClip()
        if art == nil || artCam != cam { art = IslandArt.render(cam, w: Self.artW, h: Self.artH); artCam = cam }
        if let art {
            let cg = g.cgContext
            cg.saveGState()
            // CGContext draws images upright in an unflipped space
            cg.translateBy(x: mapRect.minX, y: mapRect.maxY); cg.scaleBy(x: 1, y: -1)
            cg.interpolationQuality = .none
            cg.draw(art, in: CGRect(origin: .zero, size: mapRect.size))
            cg.restoreGState()
        }
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.6); shadow.shadowBlurRadius = 3; shadow.shadowOffset = NSSize(width: 0, height: -1)

        if flight == nil {
            if isClose { drawPins(shadow) } else { drawIslands(shadow) }
        }
        drawControls()
        g.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        let edge = NSBezierPath(roundedRect: mapRect.insetBy(dx: 0.25, dy: 0.25), xRadius: 5, yRadius: 5)
        edge.lineWidth = 0.5; edge.stroke()
        drawList()
        drawInfo()
        // a line between the map and the choices under it
        NSColor.separatorColor.setFill()
        NSRect(x: Self.pad, y: bounds.height - Self.footer, width: bounds.width - Self.pad * 2, height: 1).fill()
    }

    private func drawControls() {
        let font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        for (r, s, h, enabled) in [(zoomInRect, "+", Hover.zoomIn, zr < Self.maxZ * 0.99), (zoomOutRect, "−", Hover.zoomOut, zr > Self.minZ * 1.01)] {
            button(r, on: hover == h)
            let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: enabled ? Self.ink : Self.ink.withAlphaComponent(0.35)])
            let sz = t.size()
            t.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2))
        }
        guard isClose || flight != nil else { return }
        // ← All islands
        button(backRect, on: hover == .back)
        let back = NSMutableAttributedString(string: "← ", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: Self.sun])
        back.append(NSAttributedString(string: "All islands", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: Self.ink]))
        back.draw(at: NSPoint(x: backRect.minX + 8, y: backRect.midY - back.size().height / 2))
    }

    private func drawIslands(_ shadow: NSShadow) {
        let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .medium),
                                                     .foregroundColor: Self.ink.withAlphaComponent(0.8), .shadow: shadow]
        for i in OTHER_ISLES {
            let s = NSAttributedString(string: i.name, attributes: label), sz = s.size(), p = point(lat: i.lat, lon: i.lon)
            s.draw(at: NSPoint(x: p.x - sz.width / 2, y: p.y - sz.height / 2))
        }
        for i in BEACH_ISLES {
            let on = hover == .isle(i.id), r = chipRect(i).offsetBy(dx: 0, dy: on ? -1 : 0)
            button(r, on: on)
            (on ? NSColor.white : Self.sun).setFill()
            NSRect(x: r.minX + 8, y: r.midY - 3, width: 6, height: 6).fill()
            let t = chipText(i.name, count(i.id))
            t.draw(at: NSPoint(x: r.minX + 19, y: r.midY - t.size().height / 2))
        }
    }

    private var marked: String { MAP_PLACES[chosen] != nil ? chosen : today }

    private func drawList() {
        let rowFont = NSFont.menuFont(ofSize: 13), small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        for (r, row) in rowRects {
            switch row {
            case .isle(let id, let name):
                let on = hover == .isle(id)
                let t = NSMutableAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold),
                                                                             .foregroundColor: on ? NSColor.labelColor : NSColor.secondaryLabelColor])
                if on { t.append(NSAttributedString(string: "  Show on map", attributes: [.font: small, .foregroundColor: NSColor.secondaryLabelColor])) }
                t.draw(at: NSPoint(x: r.minX + 8, y: r.midY - t.size().height / 2))
            case .beach(let id, let name):
                let on = hover == .beach(id)
                if on {
                    NSColor.selectedContentBackgroundColor.setFill()
                    NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
                }
                // the pin, as on the map
                (on ? NSColor.white : Self.sun).setFill()
                NSRect(x: r.minX + 9, y: r.midY - 3, width: 6, height: 6).fill()
                let ink = on ? NSColor.white : NSColor.labelColor
                let t = NSAttributedString(string: name, attributes: [.font: rowFont, .foregroundColor: ink])
                t.draw(at: NSPoint(x: r.minX + 22, y: r.midY - t.size().height / 2))
                // the beach that's on the desktop: a checkmark if you picked it, "today" if it's the day's
                if id == marked {
                    let mark = NSAttributedString(string: MAP_PLACES[chosen] != nil ? "✓" : "today",
                                                  attributes: [.font: small, .foregroundColor: on ? NSColor.white : NSColor.secondaryLabelColor])
                    let sz = mark.size()
                    mark.draw(at: NSPoint(x: r.maxX - 8 - sz.width, y: r.midY - sz.height / 2))
                }
            }
        }
    }

    private func drawPins(_ shadow: NSShadow) {
        let view = mapRect.insetBy(dx: -10, dy: -10)
        for (id, p) in MAP_PLACES {
            let c = point(lat: p.lat, lon: p.lon), on = hover == .beach(id)
            guard view.contains(c) else { continue }
            if id == marked {
                // a ring round the beach that's on the desktop
                Self.sun.setStroke()
                let ring = NSBezierPath(rect: NSRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16)); ring.lineWidth = 2; ring.stroke()
            }
            NSColor.black.withAlphaComponent(0.4).setFill()
            NSRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10).fill()
            (on ? NSColor.white : Self.sun).setFill()
            NSRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6).fill()
        }
        // names: far in, every beach in view; otherwise the one under the pointer, or the one showing
        var tagged: [String] = []
        if zr >= Self.named { tagged = MAP_PLACES.keys.filter { mapRect.contains(point(lat: MAP_PLACES[$0]!.lat, lon: MAP_PLACES[$0]!.lon)) } }
        if case .beach(let id) = hover { tagged.removeAll { $0 == id }; tagged.append(id) } // drawn last, on top
        else if tagged.isEmpty { tagged = [marked] }
        for id in tagged {
            guard let p = MAP_PLACES[id], let name = COASTS.first(where: { $0.id == id })?.name else { continue }
            let c = point(lat: p.lat, lon: p.lon)
            guard mapRect.contains(c) else { continue }
            let s = NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white, .shadow: shadow])
            let sz = s.size()
            var x = c.x + 13
            if x + sz.width > mapRect.maxX - 6 { x = c.x - 13 - sz.width }
            s.draw(at: NSPoint(x: x, y: c.y - sz.height / 2))
        }
    }

    /// Under the map: the beach or island under the pointer, otherwise what to do.
    private func drawInfo() {
        var image: NSImage?, title: String, sub: String
        switch hover {
        case .beach(let id):
            let c = COASTS.first { $0.id == id }
            image = Previews.coast(id); title = c?.name ?? id; sub = (c?.place ?? "") + (id == today ? " · showing today" : "")
        case .isle(let id):
            image = Previews.symbol("map"); title = BEACH_ISLES.first { $0.id == id }?.name ?? id; sub = "\(count(id)) beaches"
        case .back:
            image = Previews.symbol("map"); title = "All islands"; sub = "Oʻahu and Maui"
        case .zoomIn, .zoomOut:
            image = Previews.symbol("plus.magnifyingglass"); title = "Zoom"; sub = "or scroll, pinch or double-click the map"
        case .none:
            if isClose {
                image = Previews.symbol("mappin.and.ellipse"); title = "Pick a beach"; sub = "On the map or in the list · drag to look around"
            } else {
                image = Previews.symbol("map"); title = "Pick a beach"; sub = "From the list, or pick an island on the map"
            }
        }
        let y = infoY
        image?.draw(in: NSRect(x: Self.pad, y: y, width: Previews.size.width, height: Previews.size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let x = Self.pad + Previews.size.width + 10
        let t = NSAttributedString(string: title, attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.labelColor])
        let s = NSAttributedString(string: sub, attributes: [.font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor])
        t.draw(at: NSPoint(x: x, y: y + 4))
        s.draw(at: NSPoint(x: x, y: y + 4 + t.size().height + 1))
    }

    // MARK: the pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private var lastMouse: NSPoint?
    /// Where a press started, and whether it has since moved far enough to be a drag rather than a click.
    private var pressAt: NSPoint?, dragged = false

    /// What's under a point: a control, a beach's pin (the nearest, if close), or an island's chip.
    private func target(at p: NSPoint) -> Hover {
        if listRect.contains(p) {
            for (r, row) in rowRects where r.contains(p) {
                switch row { case .isle(let id, _): return .isle(id); case .beach(let id, _): return .beach(id) }
            }
            return .none
        }
        guard flight == nil, mapRect.contains(p) else { return .none }
        if zoomInRect.contains(p) { return .zoomIn }
        if zoomOutRect.contains(p) { return .zoomOut }
        if isClose {
            if backRect.contains(p) { return .back }
            var best: (String, CGFloat)?
            for (id, pl) in MAP_PLACES {
                let c = point(lat: pl.lat, lon: pl.lon), d = hypot(c.x - p.x, c.y - p.y)
                if d < 16 && d < (best?.1 ?? .infinity) { best = (id, d) }
            }
            return best.map { .beach($0.0) } ?? .none
        }
        // the chip, or anywhere on (or near) the island
        for i in BEACH_ISLES {
            if chipRect(i).insetBy(dx: -4, dy: -4).contains(p) { return .isle(i.id) }
            let a = point(lat: i.zoom.lat1, lon: i.zoom.lon0), b = point(lat: i.zoom.lat0, lon: i.zoom.lon1)
            if NSRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).contains(p) { return .isle(i.id) }
        }
        return .none
    }

    private func updateHover() { hover = dragged ? .none : lastMouse.map(target) ?? .none }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        lastMouse = p; updateHover()
        // pointing at a beach in the list shows it on the map
        if listRect.contains(p), case .beach(let id) = hover { show(beach: id) }
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { lastMouse = nil; hover = .none }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        pressAt = mapRect.contains(p) || listRect.contains(p) ? p : nil
        dragged = false
        if event.clickCount == 2, mapRect.contains(p), target(at: p) == .none { zoom(by: 2.2, at: p); pressAt = nil }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        lastMouse = p
        guard let start = pressAt, mapRect.contains(start) else { return }
        if !dragged && hypot(p.x - start.x, p.y - start.y) > 3 { dragged = true; hover = .none }
        if dragged { pan(dx: event.deltaX, dy: event.deltaY) }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        defer { pressAt = nil; dragged = false; lastMouse = p; updateHover() }
        guard pressAt != nil, !dragged, event.clickCount < 2 else { return }
        switch target(at: p) {
        case .isle(let id):
            if let i = BEACH_ISLES.first(where: { $0.id == id }) { fly(to: Self.camera(for: i.zoom, pad: 0.08)) }
        case .back: fly(to: Self.home)
        case .zoomIn: zoom(by: 1.6, at: NSPoint(x: mapRect.midX, y: mapRect.midY))
        case .zoomOut: zoom(by: 1 / 1.6, at: NSPoint(x: mapRect.midX, y: mapRect.midY))
        case .beach(let id):
            pick(id)
        case .none: break
        }
    }

    /// A trackpad's two-finger scroll looks around, as in Maps; a mouse wheel (or holding ⌘ or ⌥) zooms.
    override func scrollWheel(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard mapRect.contains(p) else { return super.scrollWheel(with: event) }
        lastMouse = p
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) && !event.modifierFlags.contains(.option) {
            pan(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
            updateHover()
        } else {
            let d = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.12
            zoom(by: exp(Double(d)), at: p)
        }
    }

    override func magnify(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard mapRect.contains(p) else { return }
        lastMouse = p
        zoom(by: exp(Double(event.magnification)), at: p)
    }

    override func smartMagnify(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard mapRect.contains(p) else { return }
        isClose ? fly(to: Self.home) : zoom(by: 3, at: p)
    }

    // MARK: the keyboard

    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) } // Escape goes on up to the panel
    override func moveDown(_ sender: Any?) { step(through: 1) }
    override func moveUp(_ sender: Any?) { step(through: -1) }
    override func insertNewline(_ sender: Any?) { if case .beach(let id) = hover { pick(id) } }

    /// The next or previous beach in the list, from the one lit up (or the one showing).
    private func step(through d: Int) {
        let ids = Self.beachIDs
        var current = marked
        if case .beach(let id) = hover { current = id }
        let i = ids.firstIndex(of: current).map { ($0 + d + ids.count) % ids.count } ?? 0
        hover = .beach(ids[i])
        show(beach: ids[i])
    }
}
