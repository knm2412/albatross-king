import AppKit
import Metal
import simd
import GolfCore

/// One corner of a triangle. The layout matches `Vert` in the shaders: 40 bytes.
struct Vert: Hashable { var x, y, z, nx, ny, nz, u, v: Float; var c: SIMD4<UInt8>; var m: Float }
enum Mat: Float { case matte = 0, bark, leaf, needle, frond, metal, gloss, ball, cloth, glow, rock, cactus, bush, outer, face, carbon, rubber }

struct Mesh {
    var v: [Vert] = [], mat = Mat.matte, col = F3(1, 1, 1), alpha: Float = 1
    mutating func style(_ m: Mat, _ c: F3, _ a: Float = 1) { mat = m; col = c; alpha = a }
    mutating func add(_ p: F3, _ n: F3, _ uv: F2 = F2(0, 0)) { let k = simd_clamp(col * 255, F3(repeating: 0), F3(repeating: 255)); v.append(Vert(x: p.x, y: p.y, z: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, c: SIMD4(UInt8(k.x), UInt8(k.y), UInt8(k.z), UInt8(min(max(alpha, 0), 1) * 255)), m: mat.rawValue)) }
    mutating func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ n: [F3], _ uv: [F2] = [F2(0, 1), F2(1, 1), F2(1, 0), F2(0, 0)]) { let p = [a, b, c, d]; for i in [0, 1, 2, 0, 2, 3] { add(p[i], n.count == 1 ? n[0] : n[i], uv[i]) } }
    /// A flat picture of leaves, with how much open sky each corner sees.
    mutating func card(_ p: [F3], _ n: [F3], _ ao: [Float]) { let uv = [F2(0, 1), F2(1, 1), F2(1, 0), F2(0, 0)]; for i in [0, 1, 2, 0, 2, 3] { alpha = ao[i]; add(p[i], n.count == 1 ? n[0] : n[i], uv[i]) }; alpha = 1 }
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
    /// A fir: whorls of hanging branches, close together, darker towards the trunk.
    static func pine(_ fine: Bool) -> Mesh {
        var m = Mesh(), r = RNG(4); func q(_ a: Float, _ b: Float) -> Float { Float(r.next(Double(a), Double(b))) }
        m.style(.bark, F3(0.30, 0.22, 0.16), 0.55); m.tube([F3(0, -0.4, 0), F3(0.05, 4, 0.03), F3(0, 12.6, 0)], [0.27, 0.19, 0.02], sides: fine ? 8 : 4, cap: false)
        let rows = fine ? 40 : 21
        for i in 0..<rows { let t = Float(i) / Float(rows - 1), y = 1.5 + 11.2 * t, reach = (0.42 + 2.35 * pow(1 - t, 0.78)) * (1 + 0.14 * sin(Float(i) * 2.3)), n = fine ? Int(mixf(10, 5, t)) : Int(mixf(7, 4, t)), a0 = q(0, 6), low = mixf(0.62, 1, t)
            for k in 0..<n { let a = a0 + (Float(k) + q(-0.35, 0.35)) / Float(n) * 2 * .pi, d = F3(cos(a), 0, sin(a)), s = F3(-d.z, 0, d.x), long = reach * q(0.70, 1.12), drop = long * (mixf(0.44, -0.25, t) + q(-0.10, 0.10)), w = long * (fine ? 0.30 : 0.42) + (fine ? 0.10 : 0.14)
                let base = F3(0, y + q(-0.14, 0.14), 0), tip = base + d * long - F3(0, drop, 0), mid = base + d * long * 0.55 - F3(0, drop * 0.30, 0), roll = q(-0.5, 0.5), x = s * cos(roll) + F3(0, 1, 0) * sin(roll), n0 = normalize(d * 0.5 + F3(0, 0.8, 0)), n1 = normalize(d + F3(0, 0.55, 0))
                m.style(.needle, F3(0.66, 0.74, 0.52) * mixf(0.80, 1.06, t) * q(0.80, 1.14)); let inner = 0.24 * low, half = 0.62 * low
                if fine {      // bent in the middle, with a second one across it
                    func part(_ a: F3, _ b: F3, _ u0: Float, _ u1: Float, _ o0: Float, _ o1: Float, _ x: F3) { let p = [a - x * w, a + x * w, b + x * w, b - x * w], uv = [F2(0, u0), F2(1, u0), F2(1, u1), F2(0, u1)], N = [n0, n0, n1, n1], o = [o0, o0, o1, o1]; for i in [0, 1, 2, 0, 2, 3] { m.alpha = o[i]; m.add(p[i], N[i], uv[i]) }; m.alpha = 1 }
                    part(base, mid, 1, 0.45, inner, half, x); part(mid, tip, 0.45, 0, half, low, x); let up = normalize(F3(0, 1, 0) + s * q(-0.5, 0.5)) * 0.72; part(base, tip, 1, 0, inner, low, up)
                } else { m.card([base - x * w, base + x * w, tip + x * w, tip - x * w], [n0, n0, n1, n1], [inner, inner, low, low]) } } }
        for k in 0..<3 { let a = Float(k) * 1.05, x = F3(cos(a), 0, sin(a)) * 0.34; m.style(.needle, F3(0.70, 0.80, 0.56)); m.card([F3(0, 11.9, 0) - x, F3(0, 11.9, 0) + x, F3(0, 13.0, 0) + x, F3(0, 13.0, 0) - x], [F3(0, 1, 0)], [1, 1, 1, 1]) }
        return m
    }
    /// A broad crown of many uneven clumps, with limbs showing between them.
    static func broad(_ fine: Bool) -> Mesh {
        var m = Mesh(), r = RNG(9); func q(_ a: Float, _ b: Float) -> Float { Float(r.next(Double(a), Double(b))) }
        let blobs: [(F3, F3)] = [(F3(0, 7.0, 0), F3(2.3, 2.1, 2.3)), (F3(2.0, 5.9, 0.6), F3(1.6, 1.25, 1.6)), (F3(-1.8, 6.1, 1.1), F3(1.7, 1.3, 1.6)), (F3(0.2, 5.6, -2.0), F3(1.7, 1.25, 1.5)), (F3(-0.5, 8.7, 0.3), F3(1.5, 1.2, 1.5)), (F3(1.3, 7.9, -0.9), F3(1.4, 1.1, 1.4)), (F3(-1.7, 7.5, -0.9), F3(1.4, 1.15, 1.4)), (F3(0.8, 5.5, 1.9), F3(1.5, 1.1, 1.3))]
        func open(_ p: F3) -> Float { var deep: Float = 0; for b in blobs { deep += max(0, 1 - simd_length((p - b.0) / b.1)) }; return min(max((1.06 - deep * 1.15) * mixf(0.58, 1.05, smoothf(4.6, 8.4, p.y)), 0.20), 1) }
        m.style(.bark, F3(0.33, 0.27, 0.22), 0.70); m.tube([F3(0, -0.4, 0), F3(0.06, 0.5, 0), F3(0.06, 1.6, 0), F3(0, 3.4, 0.05), F3(0.1, 6.4, 0)], [0.50, 0.31, 0.26, 0.22, 0.08], sides: fine ? 9 : 5, cap: false)
        if fine { for b in [blobs[1], blobs[2], blobs[3], blobs[7]] { m.style(.bark, F3(0.33, 0.27, 0.22), 0.45); m.tube([F3(0, 2.9, 0), F3(0, 3.6, 0) + (b.0 - F3(0, 3.6, 0)) * 0.55, b.0], [0.15, 0.09, 0.03], sides: 6, cap: false) } }
        for b in blobs { for _ in 0..<(fine ? 44 : 13) {
            let h = q(-0.85, 1), a = q(0, 6.283), w = (1 - h * h).squareRoot(), n = F3(w * cos(a), h, w * sin(a)), p = b.0 + n * b.1 * q(0.66, 1.10), s = (fine ? q(0.44, 0.74) : q(0.84, 1.18)), out = normalize(p - F3(0, 5.8, 0) + n * 2.0 + F3(0, 0.6, 0))
            let f = normalize(n + F3(q(-0.8, 0.8), q(-0.5, 0.8), q(-0.8, 0.8))), x = normalize(cross(f, F3(q(-1, 1), 1, q(-1, 1)))) * s, y = normalize(cross(x, f)) * s
            m.style(.leaf, F3(0.84, 0.87, 0.60) * q(0.84, 1.12)); let c = [p - x - y, p + x - y, p + x + y, p - x + y]; m.card(c, [out], c.map { (open($0) + open(p)) / 2 }) } }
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
            m.style(.bush, F3(0.80, 0.84, 0.62) * mixf(0.80, 1.08, h)); let c = [p - x - y, p + x - y, p + x + y, p - x + y]; m.card(c, [normalize(o + F3(0, 0.4, 0))], c.map { min(max(0.28 + 0.75 * $0.y, 0.25), 1) }) }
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
    /// The ground seen from close by, repeating. r: long grass, g: mown turf, b: grains of sand, a: dry stalks lying about.
    static func turf(_ d: MTLDevice, _ q: MTLCommandQueue) -> MTLTexture {
        let n = 1024, N = Double(n); nonisolated(unsafe) var all = [[UInt8]](repeating: [], count: 4); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 4) { k in var r = RNG(40 + k); var px = draw(n, n) { c in c.setFillColor(gray: k == 3 ? 0 : k == 2 ? 0.5 : 0.10, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: n, height: n)); c.setLineCap(.round)
            let count = [15000, 30000, 26000, 1300][k]
            for i in 0..<count { let t = Double(i) / Double(count), x = r.next(0, N), y = r.next(0, N), a = r.next(0, 2 * .pi), long = [r.next(26, 62), r.next(7, 17), r.next(1, 3), r.next(20, 70)][k], w = [r.next(2.2, 4.2), r.next(1.8, 3.2), r.next(1.6, 4.6), r.next(1.4, 2.6)][k], l = k == 2 ? r.next(0.22, 0.85) : k == 3 ? r.next(0.4, 1) : min((0.14 + 0.72 * t) * r.next(0.72, 1.22), 1)
                c.setStrokeColor(gray: l, alpha: 1); c.setLineWidth(w); let dx = cos(a) * long, dy = sin(a) * long, bow = r.next(-0.3, 0.3)
                for ox in (x < 70 ? [0, N] : x > N - 70 ? [0, -N] : [0]) { for oy in (y < 70 ? [0, N] : y > N - 70 ? [0, -N] : [0]) { c.move(to: CGPoint(x: x + ox, y: y + oy)); c.addQuadCurve(to: CGPoint(x: x + ox + dx, y: y + oy + dy), control: CGPoint(x: x + ox + dx * 0.5 - dy * bow, y: y + oy + dy * 0.5 + dx * bow)); c.strokePath() } } } }
            if k < 3 { var sum = 0; for i in 0..<(n * n) { sum += Int(px[i * 4]) }; let m = Double(sum) / Double(n * n); for i in 0..<(n * n) { px[i * 4] = UInt8(min(max(Double(px[i * 4]) * 128 / m, 0), 255)) } }      // the average is one half, so far away it changes nothing
            lock.lock(); all[k] = px; lock.unlock() }
        var px = [UInt8](repeating: 0, count: n * n * 4); px.withUnsafeMutableBufferPointer { p in for k in 0..<4 { all[k].withUnsafeBufferPointer { a in for i in 0..<(n * n) { p[i * 4 + k] = a[i * 4] } } } }
        return upload(d, q, n, n, px, srgb: false)
    }
    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: w * h * 4); px.withUnsafeMutableBytes { b in let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; body(c) }; return px
    }
    /// Four pictures side by side: a clump of leaves, a pine branch, a palm frond and a bush.
    static func leaves(_ d: MTLDevice, _ q: MTLCommandQueue) -> MTLTexture {
        let s = 1024; var px = draw(s * 4, s) { c in var r = RNG(12); c.scaleBy(x: 2, y: 2); let s = 512      // drawn on a 512 grid at twice the detail
            func green(_ k: Double, _ a: Double, _ b: Double) { c.setFillColor(CGColor(srgbRed: (0.30 + a) * k, green: (0.50 + b) * k, blue: 0.16 * k, alpha: 1)) }
            func leaf(_ x: Double, _ y: Double, _ long: Double, _ wide: Double, _ a: Double) { c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: a); c.move(to: .zero); c.addQuadCurve(to: CGPoint(x: long, y: 0), control: CGPoint(x: long * 0.45, y: wide)); c.addQuadCurve(to: .zero, control: CGPoint(x: long * 0.45, y: -wide)); c.fillPath(); c.restoreGState() }
            for _ in 0..<26 { let a = r.next(0, 2 * .pi), o = r.next(90, 205); c.setStrokeColor(CGColor(srgbRed: 0.20, green: 0.16, blue: 0.10, alpha: 1)); c.setLineWidth(2.5); c.move(to: CGPoint(x: 256, y: 256)); c.addLine(to: CGPoint(x: 256 + cos(a) * o, y: 256 + sin(a) * o)); c.strokePath() }
            for i in 0..<760 { let k = Double(i) / 760, a = r.next(0, 2 * .pi), o = r.next().squareRoot() * (200 + 30 * sin(a * 5)), x = 256 + cos(a) * o, y = 256 + sin(a) * o, long = r.next(17, 31), wide = r.next(8, 13), b = a + r.next(-1.2, 1.2), l = (0.42 + 0.80 * k) * r.next(0.78, 1.12), u = r.next(-0.03, 0.10), v = r.next(-0.03, 0.06); green(l * 0.62, u, v); leaf(x + 1.5, y - 2, long, wide, b); green(l, u, v); leaf(x, y, long, wide, b); green(l * 1.18, u, v); leaf(x + cos(b) * 2, y + sin(b) * 2, long * 0.8, wide * 0.35, b) }
            c.saveGState(); c.translateBy(x: CGFloat(s), y: 0)      // the branch grows upwards from the bottom edge: a stem, side twigs, and needles on each
            c.setLineCap(.round)
            for i in 0..<34 { let y = 6.0 + Double(i) * 13.9, e = i % 2 == 0 ? 1.0 : -1.0, t = y / 480, long = (1 - t * 0.84) * 222 * min(1, 0.42 + t * 3) * r.next(0.80, 1.06) + 12, lean = r.next(0.50, 0.72), base = CGPoint(x: 256, y: y)
                c.setStrokeColor(CGColor(srgbRed: 0.22, green: 0.17, blue: 0.10, alpha: 1)); c.setLineWidth(2.6); c.move(to: base); c.addLine(to: CGPoint(x: 256 + e * long * 0.92, y: y + long * lean * 0.92)); c.strokePath()
                let n = max(Int(long / 4.2), 4); for j in 0..<n { let u = Double(j) / Double(n - 1), bx = 256 + e * long * u, by = y + long * u * lean; for g in [-1.0, 1.0] { let k = r.next(0.55, 1.15) * (0.66 + 0.46 * u), nl = r.next(10, 17) * (1 - 0.35 * u), a = atan2(lean, e) + g * r.next(0.45, 0.95); c.setStrokeColor(CGColor(srgbRed: 0.25 * k, green: 0.41 * k, blue: 0.19 * k, alpha: 1)); c.setLineWidth(2.5); c.move(to: CGPoint(x: bx, y: by)); c.addLine(to: CGPoint(x: bx + cos(a) * nl, y: by + sin(a) * nl)); c.strokePath() } } }
            c.setStrokeColor(CGColor(srgbRed: 0.24, green: 0.17, blue: 0.10, alpha: 1)); c.setLineWidth(6); c.move(to: CGPoint(x: 256, y: 0)); c.addLine(to: CGPoint(x: 256, y: 470)); c.strokePath()
            c.restoreGState(); c.saveGState(); c.translateBy(x: CGFloat(s * 2), y: 0)      // the frond runs along x, with its rib in the middle
            for i in 0..<92 { let x = 8 + Double(i) * 5.3, t = x / 500, long = 238 * sin(min(1, 0.22 + t * 0.95) * .pi * 0.86).magnitude + 10; for e in [-1.0, 1.0] { green(r.next(0.72, 1.14), 0.04, 0.05); leaf(x, 256, long * r.next(0.86, 1.02), 7.5, e * (1.06 - t * 0.5)) } }
            c.setFillColor(CGColor(srgbRed: 0.55, green: 0.58, blue: 0.28, alpha: 1)); c.fill(CGRect(x: 0, y: 251, width: 500, height: 10)); c.restoreGState(); c.saveGState(); c.translateBy(x: CGFloat(s * 3), y: 0)
            for i in 0..<640 { let k = Double(i) / 640, a = r.next(0, 2 * .pi), o = r.next().squareRoot() * 205; green(0.62 + 0.58 * k * r.next(0.8, 1.1), 0.08, 0.02); leaf(256 + cos(a) * o, 256 + sin(a) * o, r.next(16, 30), r.next(6, 10), a + r.next(-1, 1)) }; c.restoreGState() }
        // The empty places take the average colour, so that edges do not turn dark in the distance.
        for k in 0..<4 { var sum = SIMD3<Int>(), n = 0; for y in stride(from: 0, to: s, by: 6) { for x in stride(from: 0, to: s, by: 6) { let i = (y * s * 4 + k * s + x) * 4; if px[i + 3] > 250 { sum &+= SIMD3(Int(px[i]), Int(px[i + 1]), Int(px[i + 2])); n += 1 } } }; for y in 0..<s { for x in 0..<s { let i = (y * s * 4 + k * s + x) * 4, a = Int(px[i + 3]); if a < 255 { for c in 0..<3 { px[i + c] = UInt8(min(Int(px[i + c]) + sum[c] / max(n, 1) * (255 - a) / 255, 255)) } } } } }
        return upload(d, q, s * 4, s, px, srgb: true)
    }
}
