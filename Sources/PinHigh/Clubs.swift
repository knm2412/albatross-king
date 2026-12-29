import simd
import GolfCore

/// What a set of clubs is made of.
struct Finish {
    var head: F3, trim: F3, metal: F3, shaft: F3, carbon = false, shiny = false       // shiny: the head itself is metal
    static let all: [Finish] = [
        Finish(head: F3(0.07, 0.075, 0.085), trim: F3(0.62, 0.64, 0.67), metal: F3(0.66, 0.67, 0.70), shaft: F3(0.70, 0.71, 0.74)),
        Finish(head: F3(0.94, 0.94, 0.94), trim: F3(0.80, 0.03, 0.06), metal: F3(0.68, 0.68, 0.70), shaft: F3(0.74, 0.03, 0.05)),
        Finish(head: F3(0.04, 0.16, 0.46), trim: F3(0.40, 0.78, 1.0), metal: F3(0.62, 0.67, 0.74), shaft: F3(0.05, 0.14, 0.34)),
        Finish(head: F3(0.045, 0.05, 0.055), trim: F3(0.05, 0.74, 0.70), metal: F3(0.50, 0.52, 0.54), shaft: F3(0.05, 0.05, 0.055)),
        Finish(head: F3(0.11, 0.12, 0.14), trim: F3(0.66, 0.96, 0.12), metal: F3(0.30, 0.31, 0.34), shaft: F3(0.06, 0.06, 0.07), carbon: true),
        Finish(head: F3(0.62, 0.02, 0.05), trim: F3(0.96, 0.96, 0.96), metal: F3(0.40, 0.40, 0.43), shaft: F3(0.45, 0.02, 0.04), carbon: true),
        Finish(head: F3(0.93, 0.96, 0.99), trim: F3(0.16, 0.66, 0.96), metal: F3(0.72, 0.78, 0.84), shaft: F3(0.88, 0.92, 0.96)),
        Finish(head: F3(0.07, 0.07, 0.075), trim: F3(0.88, 0.60, 0.25), metal: F3(0.86, 0.61, 0.30), shaft: F3(0.05, 0.05, 0.05), carbon: true),
        Finish(head: F3(0.20, 0.205, 0.22), trim: F3(0.94, 0.95, 0.97), metal: F3(0.84, 0.85, 0.87), shaft: F3(0.10, 0.10, 0.11), shiny: true)]
}

extension Mesh {
    /// A flat shape seen from the front, made solid. Each ring is the outline, drawn in and moved back; the last one is filled.
    mutating func solid(_ rings: [[F3]], front: Bool = true, back: Bool = true, style: (Int, inout Mesh) -> Void = { _, _ in }) {
        let n = rings[0].count, mid = rings.flatMap { $0 }.reduce(F3(), +) / Float(rings.count * n)
        func centre(_ r: [F3]) -> F3 { r.reduce(F3(), +) / Float(n) }
        func face(_ r: [F3], _ out: F3) { let c = r.reduce(F3(), +) / Float(n); var k = F3(); for i in 0..<n { k += cross(r[i] - c, r[(i + 1) % n] - c) }; k = normalize(k); if dot(k, out) < 0 { k = -k }; for i in 0..<n { add(c, k, F2(0, 0)); add(r[i], k, F2(1, 0)); add(r[(i + 1) % n], k, F2(1, 0)) } }
        if front { style(-1, &self); face(rings[0], rings[0].reduce(F3(), +) / Float(n) - mid) }
        for j in 0..<(rings.count - 1) { style(j, &self); let a = rings[j], b = rings[j + 1]; func side(_ i: Int) -> F3 { let p = (i + n - 1) % n, q = (i + 1) % n, k = cross(a[q] - a[p] + b[q] - b[p], b[i] - a[i]); return length(k) > 1e-12 ? normalize(k) : F3(0, 1, 0) }
            let s: Float = { var t: Float = 0; let c = a.reduce(F3(), +) / Float(n); for i in 0..<n { t += dot(side(i), a[i] - c) }; return t }(), out: Float = abs(s) < 1e-9 ? 1 : s < 0 ? -1 : 1
            for i in 0..<n { let k = (i + 1) % n; quad(a[i], a[k], b[k], b[i], [side(i) * out, side(k) * out, side(k) * out, side(i) * out]) } }
        if back { style(rings.count - 1, &self); let r = rings[rings.count - 1]; face(r, r.reduce(F3(), +) / Float(n) - mid) }
    }
}
/// A smooth closed line through points.
func looped(_ P: [F2], _ each: Int) -> [F2] { let n = P.count; return (0..<(n * each)).map { let i = $0 / each, t = Float($0 % each) / Float(each), a = P[(i + n - 1) % n], b = P[i], c = P[(i + 1) % n], d = P[(i + 2) % n]; let u: F2 = b * 2 + (c - a) * t; let v1: F2 = a * 2 - b * 5, v2: F2 = c * 4 - d; let w1: F2 = b * 3 - a, w2: F2 = d - c * 3; let v: F2 = (v1 + v2) * (t * t), w: F2 = (w1 + w2) * (t * t * t); return (u + v + w) * 0.5 } }

extension Gear {
    /// kind: 0 driver, 1 wood, 2 iron, 3 wedge, 4 putter. look: whose colours.
    static func club(_ kind: Int, _ look: Int = 0) -> Mesh {
        if kind == 5 { return crown() }; var m = Mesh(); let c = Finish.all[look], up = normalize(hands - heel), grip = hands - up * 0.27, steel = kind > 1 && look != 4 && look != 7 && look != 5
        func along(_ t: Float) -> F3 { heel + (grip - heel) * t }
        // The shaft: stepped steel for irons, painted for the rest.
        if steel { let col = look == 3 || look == 8 ? c.metal : F3(0.76, 0.77, 0.80); let n = 14; for i in 0..<n { let a = Float(i) / Float(n), b = Float(i + 1) / Float(n), r = mixf(0.0047, 0.0074, a); m.style(.metal, col); m.tube([along(a), along(b - 0.004), along(b)], [r, r, r + 0.00019], sides: 18, cap: false) } }
        else { m.style(.gloss, c.shaft); m.tube([along(0), along(0.55), along(1)], [0.0047, 0.0060, 0.0074], sides: 18, cap: false); for (a, b) in [(Float(0.10), Float(0.13)), (0.145, 0.153), (0.80, 0.94)] { let r = mixf(0.0047, 0.0074, a) + 0.00025; m.style(.gloss, c.trim); m.tube([along(a), along(b)], [r, r + (b - a) * 0.0027], sides: 18, cap: false) } }
        // The black collar with its rings, and the grip.
        m.style(.gloss, F3(0.03, 0.03, 0.035)); m.tube([heel + up * 0.012, heel + up * 0.030, heel + up * 0.038], [0.0071, 0.0066, 0.0050], sides: 20); m.style(.metal, c.trim); for t in [Float(0.015), 0.020] { m.tube([heel + up * t, heel + up * (t + 0.0018)], [0.00735, 0.0073], sides: 20) }
        m.style(.rubber, F3(0.05, 0.05, 0.055)); m.tube([grip, grip + up * 0.004, grip + up * 0.06, hands - up * 0.012, hands - up * 0.003, hands], [0.0092, 0.0106, 0.0114, 0.0134, 0.0134, 0.0115], sides: 24); m.style(.metal, c.trim); m.tube([grip - up * 0.006, grip], [0.0086, 0.0092], sides: 20); m.globe(hands, F3(repeating: 0.0062), 6, 14)
        switch kind { case 0, 1: wood(&m, c, kind == 0 ? 1 : 0.80, up); case 2, 3: iron(&m, c, kind == 3, up); default: putter(&m, c, up) }
        return m
    }
    /// A rounded crown over a flat sole, cut off flat at the front for the face. The colours meet along real edges, so they stay sharp.
    private static func wood(_ m: inout Mesh, _ c: Finish, _ s: Float, _ up: F3) {
        let around = 160, zf: Float = 0.030, mid = F3(0.002, 0.027 * s, zf + 0.050 * s)
        func dome(_ r: Float, _ back: Float, _ top: Bool) -> Float { if top { let h = pow(max(1 - pow(r, 2.4), 0), 0.62); return 0.031 * h * (1 - 0.30 * max(back, 0)) }; return -0.0215 * pow(max(1 - pow(r, 5), 0), 0.55) }
        func raw(_ k: Int, _ r: Float, _ top: Bool) -> F3 { let a = Float(k % around) / Float(around) * 2 * .pi, x = cos(a), z = sin(a); return mid + F3(x * 0.063 * (1 - 0.07 * z) * r, dome(r, z * r, top), z * (z < 0 ? 0.066 : 0.062) * r) * s }
        func front(_ p: F3) -> Float { p.z - (zf + (p.x - mid.x) * (p.x - mid.x) * 1.3 + (p.y - mid.y) * 0.17) }
        func normal(_ k: Int, _ r: Float, _ top: Bool) -> F3 { let q = min(max(r, 0.03), 0.985), u = raw(k, q + 0.012, top) - raw(k, q - 0.012, top), v = raw(k + 1, q, top) - raw(k + around - 1, q, top); var n = normalize(cross(v, u)); if (n.y < 0) == top { n = -n }; return n }
        // How far out each spoke goes before it meets the face.
        var ends: [[Float]] = []; for top in [true, false] { ends.append((0..<around).map { k in guard front(raw(k, 1, top)) < 0 else { return 1 }; var a: Float = 0, b: Float = 1; for _ in 0..<18 { let h = (a + b) / 2; if front(raw(k, h, top)) < 0 { b = h } else { a = h } }; return a }) }
        for (t, top) in [(0, true), (1, false)] {
            let e = ends[t], rows = top ? 22 : 14, band: [Float] = e.map { $0 - (top ? 0.052 : 0.03) }
            func strip(_ from: (Int) -> Float, _ to: (Int) -> Float) { for k in 0..<around { let j = (k + 1) % around, P = [(k, from(k)), (j, from(j)), (j, to(j)), (k, to(k))]; m.quad(raw(k, P[0].1, top), raw(j, P[1].1, top), raw(j, P[2].1, top), raw(k, P[3].1, top), P.map { normal($0.0, $0.1, top) }) } }
            if top { m.style(c.carbon ? .carbon : c.shiny ? .metal : .gloss, c.head) } else { m.style(.metal, F3(0.20, 0.205, 0.22)) }
            for i in 0..<rows { let a = Float(i) / Float(rows), b = Float(i + 1) / Float(rows); strip({ band[$0] * (1 - (1 - a) * (1 - a)) }, { band[$0] * (1 - (1 - b) * (1 - b)) }) }
            m.style(.metal, c.trim); for i in 0..<4 { let a = Float(i) / 4, b = Float(i + 1) / 4; strip({ mixf(band[$0], e[$0], a) }, { mixf(band[$0], e[$0], b) }) }
        }
        // The face, between where the crown and the sole were cut.
        let cutting = (0..<around).filter { ends[0][$0] < 1 || ends[1][$0] < 1 }, high = cutting.map { raw($0, ends[0][$0], true) }, low = cutting.map { raw($0, ends[1][$0], false) }; m.style(.face, c.metal * 0.72, 0.5)
        func out(_ p: F3) -> F3 { normalize(F3((p.x - mid.x) * 2.6, 0.17, -1)) }
        for i in 0..<(cutting.count - 1) { for j in 0..<6 { let a = Float(j) / 6, b = Float(j + 1) / 6; func at(_ i: Int, _ t: Float) -> F3 { var p = mix3(low[i], high[i], t); p.z -= front(p) + 0.0001; return p }; let P = [at(i, a), at(i + 1, a), at(i + 1, b), at(i, b)]; m.quad(P[0], P[1], P[2], P[3], P.map(out)) } }
        // An arrow on the crown to aim with, and a weight in the sole at the back.
        func crown(_ x: Float, _ z: Float) -> F3 { let q = z / (z < 0 ? 0.066 : 0.062), w = x / 0.063, r = min((q * q + w * w).squareRoot(), 1); return mid + F3(x, dome(r, q, true) + 0.0004, z) * s }
        m.style(.gloss, c.trim); for i in 0..<6 { let a = Float(i) / 6, b = Float(i + 1) / 6, z0: Float = -0.040; for e in [Float(-1), 1] { let p = crown(e * a * 0.009, z0 + a * 0.010), q = crown(e * b * 0.009, z0 + b * 0.010), p2 = crown(e * a * 0.009, z0 + a * 0.010 + 0.0028), q2 = crown(e * b * 0.009, z0 + b * 0.010 + 0.0028); m.quad(p, q, q2, p2, [F3(0, 1, -0.2)]) } }
        m.style(.metal, c.trim); m.tube([mid + F3(0, -0.012, 0.050) * s, mid + F3(0, -0.0135, 0.0585) * s], [0.0095 * s, 0.0085 * s], sides: 24)
        let base = F3(-0.040 * s, 0.032 * s, zf + 0.018 * s); m.style(c.carbon ? .gloss : c.shiny ? .metal : .gloss, c.head); m.tube([base, mix3(base, heel, 0.55), heel, heel + up * 0.013], [0.0135 * s, 0.0094, 0.0077, 0.0073], sides: 24, cap: false)
    }
    /// A blade drawn from the front, with a hollow back.
    private static func iron(_ m: inout Mesh, _ c: Finish, _ wedge: Bool, _ up: F3) {
        let P: [F2] = wedge ? [F2(-0.040, 0.0085), F2(-0.022, 0.0030), F2(0.004, 0.0015), F2(0.026, 0.0042), F2(0.0405, 0.0150), F2(0.0455, 0.0340), F2(0.0400, 0.0530), F2(0.0265, 0.0600), F2(0.0080, 0.0535), F2(-0.0140, 0.0420), F2(-0.0340, 0.0325), F2(-0.0435, 0.0230)]
            : [F2(-0.040, 0.0085), F2(-0.022, 0.0032), F2(0.004, 0.0018), F2(0.025, 0.0040), F2(0.0390, 0.0130), F2(0.0440, 0.0290), F2(0.0405, 0.0455), F2(0.0290, 0.0530), F2(0.0100, 0.0470), F2(-0.0130, 0.0375), F2(-0.0330, 0.0300), F2(-0.0430, 0.0215)]
        let L = looped(P, 7), lean: Float = wedge ? 0.86 : 0.47, z: Float = 0.0255, mid = L.reduce(F2(), +) / Float(L.count), tall: Float = wedge ? 0.060 : 0.053, fat: Float = wedge ? 0.019 : 0.0165
        // k: drawn in towards the middle. d: how deep, 0 at the face and 1 at the back.
        func ring(_ k: Float, _ d: Float, _ off: Float = 0) -> [F3] { L.map { p in let q = mid + (p - mid) * k, t = mixf(fat, 0.0046, min(max(q.y / tall, 0), 1)); return F3(q.x, q.y + (d * t + off) * 0.10, z + q.y * lean + d * t + off) } }
        let steel = c.metal, wide: Float = wedge ? 0.86 : 0.80
        m.solid([ring(0.955, 0), ring(0.99, 0.05), ring(1, 0.16), ring(1, 0.84), ring(0.985, 0.95), ring(0.94, 1), ring(wide, 1), ring(wide - 0.035, wedge ? 0.72 : 0.42)]) { i, m in
            switch i { case -1: m.style(.face, steel * 0.80); case 6: m.style(.metal, c.trim); case 7: if c.carbon { m.style(.carbon, c.head) } else { m.style(c.shiny ? .metal : .gloss, c.head) }; default: m.style(.metal, steel) } }
        // A bar across the hollow, and a small badge.
        func at(_ x: Float, _ y: Float, _ d: Float, _ o: Float = 0) -> F3 { let t = mixf(fat, 0.0046, min(max(y / tall, 0), 1)); return F3(x, y + (d * t + o) * 0.10, z + y * lean + d * t + o) }
        m.style(.metal, c.trim); let y0: Float = wedge ? 0.022 : 0.0165, h: Float = 0.0052, d: Float = wedge ? 0.76 : 0.50; m.quad(at(-0.024, y0, d), at(0.031, y0 + 0.004, d), at(0.031, y0 + 0.004 + h, d, 0.0006), at(-0.024, y0 + h, d, 0.0006), [normalize(F3(0, -lean, 1))])
        let foot = F3(-0.0385, 0.0150, z + 0.015 * lean + 0.0065); m.style(.metal, steel); m.tube([foot, mix3(foot, heel, 0.45) + F3(-0.0012, 0, 0), heel, heel + up * 0.013], [0.0062, 0.0072, 0.0073, 0.0072], sides: 24)
    }
    /// A mallet: a milled face, wings behind it and lines to aim with.
    private static func putter(_ m: inout Mesh, _ c: Finish, _ up: F3) {
        // Outlines from above, given a height and softened edges.
        func slab(_ P: [F2], _ y0: Float, _ y1: Float, _ e: Float, _ s: (inout Mesh) -> Void) { let q = P.reduce(F2(), +) / Float(P.count); func r(_ y: Float, _ inn: Float) -> [F3] { P.map { let d = $0 - q, l = max(length(d), 1e-5), v = q + d * (1 - inn / l); return F3(v.x, y, v.y) } }; s(&m); m.solid([r(y0, e), r(y0 + e, 0), r(y1 - e, 0), r(y1 - e * 0.3, e * 0.4), r(y1, e)]) }
        let box: [F2] = [F2(-0.053, 0.0245), F2(0.053, 0.0245), F2(0.053, 0.0375), F2(-0.053, 0.0375)]; let body: (inout Mesh) -> Void = { m in if c.carbon { m.style(.carbon, c.head) } else { m.style(c.shiny ? .metal : .gloss, c.head) } }
        slab(box, 0.0035, 0.0275, 0.0014) { $0.style(.metal, c.metal) }
        m.style(.face, c.metal * 0.80); m.quad(F3(-0.034, 0.0065, 0.02435), F3(0.034, 0.0065, 0.02435), F3(0.034, 0.0245, 0.02435), F3(-0.034, 0.0245, 0.02435), [F3(0, 0, -1)])
        var wing: [F2] = []; for i in 0...26 { let a = Float(i) / 26 * .pi, q = F2(cos(a) * 0.050, 0.0375 + pow(sin(a), 0.62) * 0.052); wing.append(q) }; slab(wing, 0.0035, 0.0150, 0.0014, body)
        slab([F2(-0.0125, 0.037), F2(0.0125, 0.037), F2(0.0125, 0.083), F2(-0.0125, 0.083)], 0.0148, 0.0245, 0.0012, body)
        for x in [Float(-0.046), 0.046] { m.style(.metal, c.trim); m.tube([F3(x * 0.72, 0.0145, 0.066), F3(x * 0.72, 0.0162, 0.066)], [0.0075, 0.0070], sides: 24) }
        for x in [Float(-0.0085), 0, 0.0085] { m.style(.gloss, x == 0 ? c.trim : F3(0.96, 0.96, 0.96)); m.quad(F3(x - 0.0008, 0.0247, 0.040), F3(x + 0.0008, 0.0247, 0.040), F3(x + 0.0008, 0.0247, 0.080), F3(x - 0.0008, 0.0247, 0.080), [F3(0, 1, 0)]) }
        m.style(.gloss, c.trim); m.quad(F3(-0.0008, 0.0277, 0.0255), F3(0.0008, 0.0277, 0.0255), F3(0.0008, 0.0277, 0.0365), F3(-0.0008, 0.0277, 0.0365), [F3(0, 1, 0)])
        m.style(.metal, c.metal); m.tube([F3(-0.043, 0.024, 0.032), F3(-0.0445, 0.036, 0.037), heel, heel + up * 0.013], [0.0060, 0.0064, 0.0070, 0.0072], sides: 24)
    }
    /// The king's crown, the size of a golf ball, for the app's icon. The middle of the ball is at 0.
    static func crown() -> Mesh {
        var m = Mesh(); let n = 160, y0: Float = 0.0110, points = 5; let shine = F3(1, 0.74, 0.24), paint = F3(1, 0.60, 0.05)
        func rim(_ k: Int) -> Float { let t = Float(k % n) / Float(n) * Float(points), f = abs(t - t.rounded(.down) - 0.5) * 2; return 0.0095 + 0.0135 * pow(f, 1.25) }
        func at(_ k: Int, _ h: Float, _ inn: Float) -> F3 { let a = Float(k % n) / Float(n) * 2 * .pi, r = 0.0192 + 0.0042 * (h / 0.023) - inn; return F3(sin(a) * r, y0 + h, cos(a) * r) }
        func out(_ k: Int) -> F3 { let a = Float(k % n) / Float(n) * 2 * .pi; return normalize(F3(sin(a), -0.15, cos(a))) }
        m.style(.gloss, paint); for k in 0..<n { for j in 0..<6 { let a = Float(j) / 6, b = Float(j + 1) / 6, g = rim(k), h = rim(k + 1); m.quad(at(k, g * a, 0), at(k + 1, h * a, 0), at(k + 1, h * b, 0), at(k, g * b, 0), [out(k), out(k + 1), out(k + 1), out(k)]); m.quad(at(k, g * a, 0.0011), at(k + 1, h * a, 0.0011), at(k + 1, h * b, 0.0011), at(k, g * b, 0.0011), [-out(k), -out(k + 1), -out(k + 1), -out(k)]) }
            m.quad(at(k, rim(k), 0), at(k + 1, rim(k + 1), 0), at(k + 1, rim(k + 1), 0.0011), at(k, rim(k), 0.0011), [out(k), out(k + 1), out(k + 1), out(k)]) }; m.style(.metal, shine)
        for h in [Float(0.0004), 0.0068] { let P = (0...n).map { at($0, h, -0.0003) }; m.tube(P, P.map { _ in 0.00075 }, sides: 10, cap: false) }
        for i in 0..<points { let k = i * n / points; m.style(.metal, shine); m.globe(at(k, rim(k) + 0.0012, 0.0005), F3(repeating: 0.0021), 14, 20)
            m.style(.gloss, i % 2 == 0 ? F3(0.80, 0.02, 0.06) : F3(0.02, 0.30, 0.75)); m.globe(at(k, 0.0036, -0.0004), F3(0.0021, 0.0021, 0.0021), 12, 18); m.style(.gloss, F3(0.95, 0.96, 0.98)); m.globe(at(k + n / points / 2, 0.0036, -0.0002), F3(repeating: 0.0013), 10, 14) }
        return m
    }
}
