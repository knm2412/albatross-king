import AppKit
import Metal
import simd
import GolfCore

/// One corner of a triangle. The layout matches `Vert` in the shaders: 40 bytes.
struct Vert { var x, y, z, nx, ny, nz, u, v: Float; var c: SIMD4<UInt8>; var m: Float }
enum Mat: Float { case matte = 0, bark, leaf, needle, frond, metal, gloss, ball, cloth, glow, rock, cactus, bush, outer }

struct Mesh {
    var v: [Vert] = [], mat = Mat.matte, col = F3(1, 1, 1), alpha: Float = 1
    mutating func style(_ m: Mat, _ c: F3, _ a: Float = 1) { mat = m; col = c; alpha = a }
    mutating func add(_ p: F3, _ n: F3, _ uv: F2 = F2(0, 0)) { let k = simd_clamp(col * 255, F3(repeating: 0), F3(repeating: 255)); v.append(Vert(x: p.x, y: p.y, z: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, c: SIMD4(UInt8(k.x), UInt8(k.y), UInt8(k.z), UInt8(min(max(alpha, 0), 1) * 255)), m: mat.rawValue)) }
    mutating func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ n: [F3], _ uv: [F2] = [F2(0, 1), F2(1, 1), F2(1, 0), F2(0, 0)]) { let p = [a, b, c, d]; for i in [0, 1, 2, 0, 2, 3] { add(p[i], n.count == 1 ? n[0] : n[i], uv[i]) } }
    /// A round bar through points, with a width at each.
    mutating func tube(_ P: [F3], _ R: [Float], sides: Int = 8, cap: Bool = true, rib: Float = 0) {
        var frame: [(F3, F3)] = []; for i in P.indices { let t = normalize(P[min(i + 1, P.count - 1)] - P[max(i - 1, 0)]), a = abs(t.y) < 0.9 ? F3(0, 1, 0) : F3(0, 0, 1), x = normalize(cross(a, t)); frame.append((x, cross(t, x))) }
        func at(_ i: Int, _ k: Int) -> (F3, F3) { let a = Float(k) / Float(sides) * 2 * .pi, n = frame[i].0 * cos(a) + frame[i].1 * sin(a); return (P[i] + n * R[i] * (1 + (k % 2 == 0 ? rib : -rib)), n) }
        for i in 0..<(P.count - 1) { for k in 0..<sides { let a = at(i, k), b = at(i, k + 1), c = at(i + 1, k + 1), d = at(i + 1, k); quad(a.0, b.0, c.0, d.0, [a.1, b.1, c.1, d.1], [F2(Float(k) / Float(sides), P[i].y), F2(Float(k + 1) / Float(sides), P[i].y), F2(Float(k + 1) / Float(sides), P[i + 1].y), F2(Float(k) / Float(sides), P[i + 1].y)]) } }
        if cap { for (i, s) in [(0, Float(-1)), (P.count - 1, 1)] { let n = normalize(P[min(i + 1, P.count - 1)] - P[max(i - 1, 0)]) * s; for k in 0..<sides { add(P[i], n); add(at(i, k).0, n); add(at(i, k + 1).0, n) } } }
    }
    mutating func globe(_ c: F3, _ r: F3, _ rings: Int, _ sides: Int, bump: ((F3) -> Float)? = nil) {
        func at(_ i: Int, _ k: Int) -> (F3, F3) { let a = Float(i) / Float(rings) * .pi, b = Float(k % sides) / Float(sides) * 2 * .pi, n = F3(sin(a) * cos(b), cos(a), sin(a) * sin(b)); return (c + n * r * (bump?(n) ?? 1), normalize(n / r)) }
        for i in 0..<rings { for k in 0..<sides { let a = at(i, k), b = at(i, k + 1), d = at(i + 1, k), e = at(i + 1, k + 1)
            if bump != nil { let n1 = -normalize(cross(b.0 - a.0 + F3(1e-6, 0, 0), e.0 - a.0)), n2 = -normalize(cross(e.0 - a.0, d.0 - a.0 + F3(1e-6, 0, 0))); let q1 = normalize(n1 + a.1), q2 = normalize(n2 + a.1); if i > 0 { add(a.0, q1); add(b.0, q1); add(e.0, q1) }; if i < rings - 1 { add(a.0, q2); add(e.0, q2); add(d.0, q2) } }
            else { quad(a.0, b.0, e.0, d.0, [a.1, b.1, e.1, d.1]) } } }
    }
}

/// Everything that grows, as a detailed version and a light one for far away.
enum Plants {
    static func all() -> [[Mesh]] { [[pine(true), pine(false)], [broad(true), broad(false)], [palm(true), palm(false)], [cactus(12), cactus(7)], [bush(26), bush(9)], [boulder(9, 14), boulder(5, 8)]] }
    static func pine(_ fine: Bool) -> Mesh {
        var m = Mesh(), r = RNG(4); func q(_ a: Float, _ b: Float) -> Float { Float(r.next(Double(a), Double(b))) }
        m.style(.bark, F3(0.30, 0.22, 0.16)); m.tube([F3(0, -0.4, 0), F3(0.05, 4, 0.03), F3(0, 12.4, 0)], [0.27, 0.19, 0.03], sides: fine ? 8 : 4, cap: false)
        let rows = fine ? 36 : 12
        for i in 0..<rows { let t = Float(i) / Float(rows - 1), y = 1.6 + 11.3 * t, reach = mixf(2.6, 0.30, pow(t, 0.9)), n = fine ? Int(mixf(10, 5, t)) : Int(mixf(6, 4, t)), a0 = q(0, 6)
            for k in 0..<n { let a = a0 + (Float(k) + q(-0.35, 0.35)) / Float(n) * 2 * .pi, d = F3(cos(a), 0, sin(a)), s = F3(-d.z, 0, d.x), long = reach * q(0.62, 1.12), drop = long * (mixf(0.46, -0.45, t) + q(-0.10, 0.10)), w = long * (fine ? 0.33 : 0.64) + (fine ? 0.14 : 0.24)
                let base = F3(0, y + q(-0.15, 0.15), 0), tip = base + d * long - F3(0, drop, 0), roll = fine ? q(-0.75, 0.75) : (k % 2 == 0 ? 0.55 : -0.55), x = s * cos(roll) + F3(0, 1, 0) * sin(roll), n0 = normalize(d * 0.6 + F3(0, 0.7, 0)), n1 = normalize(d + F3(0, 0.45, 0)); m.style(.needle, F3(0.60, 0.72, 0.56) * mixf(0.74, 1.08, t) * q(0.78, 1.14))
                m.quad(base - x * w, base + x * w, tip + x * w, tip - x * w, [n0, n0, n1, n1])
                if fine { let up = normalize(F3(0, 1, 0) + s * q(-0.5, 0.5)) * w * 0.85; m.quad(base - up, base + up, tip + up, tip - up, [n0, n0, n1, n1]) } } }
        return m
    }
    static func broad(_ fine: Bool) -> Mesh {
        var m = Mesh(), r = RNG(9); func q(_ a: Float, _ b: Float) -> Float { Float(r.next(Double(a), Double(b))) }
        let blobs: [(F3, F3)] = [(F3(0, 7.2, 0), F3(2.7, 2.5, 2.7)), (F3(1.7, 5.9, 0.7), F3(2.0, 1.7, 2.0)), (F3(-1.6, 6.0, 0.9), F3(2.1, 1.8, 2.0)), (F3(0.1, 5.7, -1.8), F3(2.1, 1.7, 1.9)), (F3(-0.4, 8.6, 0.3), F3(1.7, 1.4, 1.7))]
        m.style(.bark, F3(0.33, 0.27, 0.22)); m.tube([F3(0, -0.4, 0), F3(0.06, 1.4, 0), F3(0, 3.4, 0.05), F3(0.1, 6.4, 0)], [0.40, 0.27, 0.23, 0.08], sides: fine ? 9 : 5, cap: false)
        if fine { for b in blobs[1...3] { m.tube([F3(0, 2.9, 0), F3(0, 3.6, 0) + (b.0 - F3(0, 3.6, 0)) * 0.55, b.0], [0.15, 0.10, 0.04], sides: 6, cap: false) } }
        for (i, b) in blobs.enumerated() { for _ in 0..<(fine ? 46 : 12) {
            let h = q(-0.85, 1), a = q(0, 6.283), w = (1 - h * h).squareRoot(), n = F3(w * cos(a), h, w * sin(a)), p = b.0 + n * b.1 * q(0.62, 1.0), s = (fine ? q(0.62, 0.95) : q(1.1, 1.5)), out = normalize(p - F3(0, 5.6, 0) + n * 1.2)
            let f = normalize(n + F3(q(-0.7, 0.7), q(-0.5, 0.7), q(-0.7, 0.7))), x = normalize(cross(f, F3(q(-1, 1), 1, q(-1, 1)))) * s, y = normalize(cross(x, f)) * s, inner = mixf(0.62, 1.05, smoothf(-0.7, 0.9, h)); _ = i
            m.style(.leaf, F3(0.80, 0.86, 0.60) * inner * q(0.86, 1.12)); m.quad(p - x - y, p + x - y, p + x + y, p - x + y, [out]) } }
        return m
    }
    static func palm(_ fine: Bool) -> Mesh {
        var m = Mesh(), r = RNG(21); func q(_ a: Float, _ b: Float) -> Float { Float(r.next(Double(a), Double(b))) }
        let n = fine ? 10 : 4, P = (0...n).map { i -> F3 in let t = Float(i) / Float(n); return F3(1.1 * t * t, -0.3 + 8.7 * t, 0.2 * sin(t * 3)) }, top = P.last!
        m.style(.bark, F3(0.52, 0.44, 0.35)); m.tube(P, (0...n).map { let t = Float($0) / Float(n); return mixf(0.21, 0.12, t) + (t < 0.05 ? 0.08 : 0) + (fine && $0 % 2 == 1 ? 0.012 : 0) }, sides: fine ? 9 : 5, cap: false)
        if fine { m.style(.matte, F3(0.36, 0.24, 0.12)); for k in 0..<5 { let a = Float(k) * 1.26; m.globe(top + F3(cos(a) * 0.2, -0.16, sin(a) * 0.2), F3(repeating: 0.13), 6, 8) } }
        for k in 0..<(fine ? 19 : 11) { let a = Float(k) * 2.399, up = q(-0.25, 0.95), d = F3(cos(a), 0, sin(a)), s = F3(-d.z, 0, d.x), long = q(2.5, 3.3), g = fine ? 7 : 3; var was: F3?, wasT: Float = 0; m.style(.frond, F3(0.78, 0.88, 0.52) * q(0.82, 1.1) * (up < 0 ? 0.85 : 1))
            for i in 0...g { let t = Float(i) / Float(g), p = top + d * long * (t * 0.95) + F3(0, up * long * t * 0.75 - long * t * t * (0.62 + up * 0.35), 0)
                if let w = was { for e in [Float(-1), 1] { let sag = F3(0, -0.24, 0), wide = s * e * 0.52, n = normalize(F3(0, 1, 0) + s * e * 0.45 + d * 0.3); m.quad(w, w + wide + sag, p + wide + sag, p, [n], [F2(wasT, 0.5), F2(wasT, e < 0 ? 0 : 1), F2(t, e < 0 ? 0 : 1), F2(t, 0.5)]) } }
                was = p; wasT = t } }
        return m
    }
    static func cactus(_ sides: Int) -> Mesh {
        var m = Mesh(); m.style(.cactus, F3(0.36, 0.50, 0.30)); func arm(_ P: [F3], _ r: Float) { var R = P.map { _ in r }; R[R.count - 1] = r * 0.45; m.tube(P, R, sides: sides * 2, rib: 0.07) }
        arm([F3(0, -0.3, 0), F3(0, 2, 0), F3(0.02, 4.2, 0), F3(0.02, 4.45, 0), F3(0.02, 4.58, 0)], 0.27)
        arm([F3(0.15, 1.7, 0), F3(0.62, 1.75, 0.05), F3(0.84, 2.0, 0.06), F3(0.88, 2.5, 0.06), F3(0.88, 3.4, 0.05), F3(0.88, 3.52, 0.05)], 0.165)
        arm([F3(-0.15, 2.3, 0), F3(-0.50, 2.36, -0.08), F3(-0.68, 2.6, -0.1), F3(-0.71, 3.0, -0.1), F3(-0.71, 3.62, -0.1), F3(-0.71, 3.74, -0.1)], 0.15); return m
    }
    static func bush(_ n: Int) -> Mesh {
        var m = Mesh(), r = RNG(33); func q(_ a: Float, _ b: Float) -> Float { Float(r.next(Double(a), Double(b))) }
        for _ in 0..<n { let a = q(0, 6.283), h = q(0.05, 1), w = (1 - h * h).squareRoot(), o = F3(w * cos(a), h, w * sin(a)), p = o * F3(0.75, 0.85, 0.75) * q(0.5, 1), s = n > 12 ? q(0.36, 0.5) : q(0.6, 0.8), f = normalize(o + F3(q(-0.6, 0.6), q(-0.2, 0.5), q(-0.6, 0.6))), x = normalize(cross(f, F3(0.1, 1, 0.2))) * s, y = normalize(cross(x, f)) * s
            m.style(.bush, F3(0.80, 0.84, 0.62) * mixf(0.62, 1.08, h)); m.quad(p - x - y, p + x - y, p + x + y, p - x + y, [normalize(o + F3(0, 0.4, 0))]) }
        return m
    }
    static func boulder(_ rings: Int, _ sides: Int) -> Mesh { var m = Mesh(); m.style(.rock, F3(0.62, 0.36, 0.24)); m.globe(F3(0, 0.15, 0), F3(1.0, 0.72, 0.92), rings, sides) { n in 0.90 + 0.16 * sin(n.x * 3.1 + 1) * cos(n.z * 3.7) + 0.10 * sin(n.y * 6 + n.x * 5) }; return m }
}

/// The things a golfer brings.
enum Gear {
    static func ball() -> Mesh { var m = Mesh(); m.style(.ball, F3(1, 1, 1)); m.globe(F3(0, 0, 0), F3(repeating: 1), 24, 36); return m }
    static func pole() -> Mesh { var m = Mesh(); for i in 0..<6 { m.style(.gloss, i % 2 == 0 ? F3(0.95, 0.95, 0.93) : F3(0.86, 0.12, 0.10)); let y = Float(i) * 0.37 - 0.05; m.tube([F3(0, y, 0), F3(0, y + 0.37, 0)], [0.011, 0.011], sides: 10) }; m.style(.gloss, F3(0.95, 0.78, 0.25)); m.globe(F3(0, 2.19, 0), F3(repeating: 0.024), 8, 10); return m }
    static func flag() -> Mesh { var m = Mesh(); m.style(.cloth, F3(1, 1, 1)); let n = 14; for i in 0..<n { let a = Float(i) / Float(n), b = Float(i + 1) / Float(n); func p(_ t: Float, _ y: Float) -> F3 { F3(t * 0.62, 1.70 + (y * 0.42 + (1 - y) * 0.0) * 1, 0) }; m.quad(p(a, 0), p(b, 0), p(b, 1), p(a, 1), [F3(0, 0, 1)], [F2(a, 1), F2(b, 1), F2(b, 0), F2(a, 0)]) }; return m }
    static func marker() -> Mesh { var m = Mesh(); m.style(.gloss, F3(0.90, 0.72, 0.16)); m.globe(F3(0, 0.07, 0), F3(0.085, 0.085, 0.085), 12, 16); return m }
    /// The grip's end, where the head sits behind the ball, and the pivot between the shoulders. The ball is at 0 and the target is along -z.
    static let hands = F3(-0.56, 0.90, 0.02), heel = F3(-0.045, 0.045, 0.045), pivot = F3(-0.80, 1.42, 0.02)
    /// kind: 0 driver, 1 wood, 2 iron, 3 wedge, 4 putter.
    static func club(_ kind: Int) -> Mesh {
        var m = Mesh(); let up = normalize(hands - heel), grip = hands - up * 0.27
        m.style(.metal, kind < 2 ? F3(0.10, 0.10, 0.12) : F3(0.72, 0.73, 0.76)); m.tube([heel, grip], [0.0048, 0.0072], sides: 12); m.style(.matte, F3(0.045, 0.045, 0.05)); m.tube([grip, grip + up * 0.05, hands], [0.0105, 0.0118, 0.0135], sides: 14); m.style(.gloss, F3(0.95, 0.70, 0.15)); m.tube([grip - up * 0.012, grip], [0.0098, 0.0104], sides: 12); m.style(.matte, F3(0.03, 0.03, 0.03)); m.tube([heel, heel + up * 0.05], [0.0074, 0.0066], sides: 12)
        if kind < 2 {
            let s: Float = kind == 0 ? 1 : 0.78, c = F3(0.0, 0.030 * s, 0.075 * s + 0.028); m.style(.gloss, kind == 0 ? F3(0.055, 0.055, 0.065) : F3(0.30, 0.03, 0.04))
            m.globe(c, F3(0.058, 0.030, 0.056) * s, 16, 28) { n in 1 - 0.10 * max(n.z, 0) + (n.z < -0.55 ? 0.02 : 0) }; m.style(.gloss, F3(0.95, 0.70, 0.15)); m.quad(c + F3(-0.0025, 0.0305 * s, -0.045 * s), c + F3(0.0025, 0.0305 * s, -0.045 * s), c + F3(0.0025, 0.0318 * s, 0.010 * s), c + F3(-0.0025, 0.0318 * s, 0.010 * s), [F3(0, 1, 0)])
            m.style(.metal, F3(0.80, 0.80, 0.82)); let f = c.z - 0.053 * s; m.quad(F3(-0.044 * s, 0.008, f + 0.004), F3(0.044 * s, 0.008, f + 0.004), F3(0.040 * s, 0.054 * s, f + 0.013), F3(-0.040 * s, 0.054 * s, f + 0.013), [F3(0, 0.15, -1)])
        } else if kind < 4 {
            let lean: Float = kind == 2 ? 0.024 : 0.046, tall: Float = kind == 2 ? 0.052 : 0.062, z: Float = 0.026; m.style(.metal, F3(0.80, 0.81, 0.84))
            let a = F3(-0.045, 0.004, z), b = F3(0.040, 0.004, z), c = F3(0.044, tall, z + lean), d = F3(-0.045, tall * 0.55, z + lean * 0.55), t = F3(0, 0, 0.017), t2 = F3(0, 0, 0.006); let n = normalize(cross(b - a, c - a))
            m.quad(a, b, c, d, [-n.z > 0 ? n : -n]); m.quad(a + t, b + t, c + t2, d + t2, [F3(0, 0.3, 1)]); m.quad(d, c, c + t2, d + t2, [F3(0, 1, 0)]); m.quad(a, b, b + t, a + t, [F3(0, -1, 0)]); m.quad(b, b + t, c + t2, c, [F3(1, 0, 0)]); m.quad(a, a + t, d + t2, d, [F3(-1, 0, 0)])
        } else {
            m.style(.metal, F3(0.62, 0.63, 0.66)); func box(_ a: F3, _ b: F3) { let c = (0..<8).map { F3($0 & 1 == 0 ? a.x : b.x, $0 & 2 == 0 ? a.y : b.y, $0 & 4 == 0 ? a.z : b.z) }; for (i, n) in [([0, 1, 3, 2], F3(0, 0, -1)), ([4, 5, 7, 6], F3(0, 0, 1)), ([0, 1, 5, 4], F3(0, -1, 0)), ([2, 3, 7, 6], F3(0, 1, 0)), ([0, 2, 6, 4], F3(-1, 0, 0)), ([1, 3, 7, 5], F3(1, 0, 0))] { m.quad(c[i[0]], c[i[1]], c[i[2]], c[i[3]], [n]) } }
            box(F3(-0.055, 0.004, 0.026), F3(0.055, 0.028, 0.036)); box(F3(-0.050, 0.004, 0.036), F3(0.050, 0.011, 0.062)); m.style(.gloss, F3(0.95, 0.70, 0.15)); box(F3(-0.0012, 0.0285, 0.026), F3(0.0012, 0.0290, 0.036)); box(F3(-0.0012, 0.011, 0.036), F3(0.0012, 0.0116, 0.062))
        }
        return m
    }
}

/// Pictures made in code: noise that repeats, leaves, and the flag.
enum Paint {
    static func upload(_ d: MTLDevice, _ q: MTLCommandQueue, _ w: Int, _ h: Int, _ px: [UInt8], srgb: Bool) -> MTLTexture {
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: srgb ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h, mipmapped: true); t.usage = .shaderRead; let x = d.makeTexture(descriptor: t)!; x.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        let c = q.makeCommandBuffer()!, b = c.makeBlitCommandEncoder()!; b.generateMipmaps(for: x); b.endEncoding(); c.commit(); return x
    }
    /// r, g: soft clouds of two sizes. b: ridges. a: fine grain.
    static func noise(_ d: MTLDevice, _ q: MTLCommandQueue) -> MTLTexture {
        let n = 256; var px = [UInt8](repeating: 0, count: n * n * 4); var grids: [Int: [Float]] = [:]
        for f in [4, 8, 16, 32, 64, 128] { var r = RNG(f); grids[f] = (0..<(f * f)).map { _ in Float(r.next()) } }
        func at(_ f: Int, _ x: Int, _ y: Int) -> Float { let g = grids[f]!, u = Float(x) * Float(f) / Float(n), v = Float(y) * Float(f) / Float(n), i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j), s = a * a * (3 - 2 * a), t = b * b * (3 - 2 * b); func c(_ i: Int, _ j: Int) -> Float { g[(j % f) * f + i % f] }; return mixf(mixf(c(i, j), c(i + 1, j), s), mixf(c(i, j + 1), c(i + 1, j + 1), s), t) }
        px.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: n) { y in for x in 0..<n {
            let a = at(4, x, y) * 0.5 + at(8, x, y) * 0.25 + at(16, x, y) * 0.15 + at(32, x, y) * 0.1, c = at(32, x, y) * 0.5 + at(64, x, y) * 0.3 + at(128, x, y) * 0.2, e = abs(at(8, x, y) - 0.5) * 1.2 + abs(at(16, x, y) - 0.5) * 0.6, k = (y * n + x) * 4
            let p = b.baseAddress!; func put(_ i: Int, _ v: Float) { p[k + i] = UInt8(min(max(v, 0), 1) * 255) }; put(0, (a - 0.5) * 1.7 + 0.5); put(1, (c - 0.5) * 1.6 + 0.5); put(2, e); put(3, at(128, x, y)) } } }
        return upload(d, q, n, n, px, srgb: false)
    }
    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: w * h * 4); px.withUnsafeMutableBytes { b in let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; body(c) }; return px
    }
    /// Four pictures side by side: a clump of leaves, a pine branch, a palm frond and a bush.
    static func leaves(_ d: MTLDevice, _ q: MTLCommandQueue) -> MTLTexture {
        let s = 512; var px = draw(s * 4, s) { c in var r = RNG(12)
            func green(_ k: Double, _ a: Double, _ b: Double) { c.setFillColor(CGColor(srgbRed: (0.30 + a) * k, green: (0.50 + b) * k, blue: 0.16 * k, alpha: 1)) }
            func leaf(_ x: Double, _ y: Double, _ long: Double, _ wide: Double, _ a: Double) { c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: a); c.move(to: .zero); c.addQuadCurve(to: CGPoint(x: long, y: 0), control: CGPoint(x: long * 0.45, y: wide)); c.addQuadCurve(to: .zero, control: CGPoint(x: long * 0.45, y: -wide)); c.fillPath(); c.restoreGState() }
            for i in 0..<300 { let k = Double(i) / 300, a = r.next(0, 2 * .pi), o = r.next().squareRoot() * 196; green(0.62 + 0.62 * k * r.next(0.75, 1.1), r.next(-0.03, 0.10), r.next(-0.03, 0.06)); leaf(256 + cos(a) * o, 256 + sin(a) * o, r.next(34, 54), r.next(13, 21), a + r.next(-1.1, 1.1)) }
            c.saveGState(); c.translateBy(x: CGFloat(s), y: 0)      // the branch grows upwards from the bottom edge
            c.setStrokeColor(CGColor(srgbRed: 0.24, green: 0.17, blue: 0.10, alpha: 1)); c.setLineWidth(9); c.move(to: CGPoint(x: 256, y: 0)); c.addLine(to: CGPoint(x: 256, y: 480)); c.strokePath()
            for i in 0..<26 { let y = 14.0 + Double(i) * 17.8, e = i % 2 == 0 ? 1.0 : -1.0, t = y / 480, long = (1 - t * 0.80) * 215 * min(1, 0.45 + t * 3) + 14
                for j in 0..<19 { let u = Double(j) / 18, bx = 256 + e * long * u, by = y + long * u * 0.55; for g in [-1.0, 1.0, 0.2] { let k = r.next(0.62, 1.12) * (0.75 + 0.35 * u); c.setStrokeColor(CGColor(srgbRed: 0.24 * k, green: 0.42 * k, blue: 0.20 * k, alpha: 1)); c.setLineWidth(4.2); c.move(to: CGPoint(x: bx, y: by)); c.addLine(to: CGPoint(x: bx + e * r.next(10, 20) + g * 8, y: by + 14 + g * 11)); c.strokePath() } } }
            c.restoreGState(); c.saveGState(); c.translateBy(x: CGFloat(s * 2), y: 0)      // the frond runs along x, with its rib in the middle
            for i in 0..<92 { let x = 8 + Double(i) * 5.3, t = x / 500, long = 238 * sin(min(1, 0.22 + t * 0.95) * .pi * 0.86).magnitude + 10; for e in [-1.0, 1.0] { green(r.next(0.72, 1.14), 0.04, 0.05); leaf(x, 256, long * r.next(0.86, 1.02), 7.5, e * (1.06 - t * 0.5)) } }
            c.setFillColor(CGColor(srgbRed: 0.55, green: 0.58, blue: 0.28, alpha: 1)); c.fill(CGRect(x: 0, y: 251, width: 500, height: 10)); c.restoreGState(); c.saveGState(); c.translateBy(x: CGFloat(s * 3), y: 0)
            for i in 0..<420 { let k = Double(i) / 420, a = r.next(0, 2 * .pi), o = r.next().squareRoot() * 205; green(0.62 + 0.58 * k * r.next(0.8, 1.1), 0.08, 0.02); leaf(256 + cos(a) * o, 256 + sin(a) * o, r.next(22, 38), r.next(7, 11), a + r.next(-1, 1)) }; c.restoreGState() }
        // The empty places take the average colour, so that edges do not turn dark in the distance.
        for k in 0..<4 { var sum = SIMD3<Int>(), n = 0; for y in stride(from: 0, to: s, by: 3) { for x in stride(from: 0, to: s, by: 3) { let i = (y * s * 4 + k * s + x) * 4; if px[i + 3] > 250 { sum &+= SIMD3(Int(px[i]), Int(px[i + 1]), Int(px[i + 2])); n += 1 } } }; for y in 0..<s { for x in 0..<s { let i = (y * s * 4 + k * s + x) * 4, a = Int(px[i + 3]); if a < 255 { for c in 0..<3 { px[i + c] = UInt8(min(Int(px[i + c]) + sum[c] / max(n, 1) * (255 - a) / 255, 255)) } } } } }
        return upload(d, q, s * 4, s, px, srgb: true)
    }
}
