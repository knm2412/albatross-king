import Foundation

/// The height of the land round a real course, in metres above the sea, on a grid of east and north.
public final class Land: Decodable {
    struct Grid: Decodable { var e0: Double, n0: Double, step: Double, w: Int, h: Int, cm: Data
        var v: [Float] { cm.withUnsafeBytes { p in (0..<(w * h)).map { Float(Int16(littleEndian: p.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self))) / 10 } } } }
    let fine: Grid, far: Grid; private let a: [Float], b: [Float]
    enum K: CodingKey { case fine, far }
    public init(from d: Decoder) throws { let c = try d.container(keyedBy: K.self); fine = try c.decode(Grid.self, forKey: .fine); far = try c.decode(Grid.self, forKey: .far)
        guard [fine, far].allSatisfy({ $0.w > 4 && $0.h > 4 && $0.cm.count == $0.w * $0.h * 2 }) else { throw DecodingError.dataCorruptedError(forKey: .fine, in: c, debugDescription: "short") }; a = fine.v; b = far.v }
    /// Smooth between the points, without corners.
    private static func at(_ g: Grid, _ v: [Float], _ e: Double, _ n: Double) -> Double {
        let x = clamp((e - g.e0) / g.step, 1, Double(g.w) - 2.001), y = clamp((n - g.n0) / g.step, 1, Double(g.h) - 2.001), i = Int(x), j = Int(y)
        func w(_ t: Double) -> (Double, Double, Double, Double) { let s = 1 - t; return (s * s * s / 6, (3 * t * t * t - 6 * t * t + 4) / 6, (3 * s * s * s - 6 * s * s + 4) / 6, t * t * t / 6) }
        let p = w(x - Double(i)), q = w(y - Double(j))
        return v.withUnsafeBufferPointer { v in func row(_ k: Int) -> Double { let o = k * g.w + i; return p.0 * Double(v[o - 1]) + p.1 * Double(v[o]) + p.2 * Double(v[o + 1]) + p.3 * Double(v[o + 2]) }; return q.0 * row(j - 1) + q.1 * row(j) + q.2 * row(j + 1) + q.3 * row(j + 2) }
    }
    func height(_ e: Double, _ n: Double) -> Double {
        let g = fine, m = min(min(e - g.e0, g.e0 + Double(g.w - 1) * g.step - e), min(n - g.n0, g.n0 + Double(g.h - 1) * g.step - n)), k = smooth(20, 90, m)
        if k <= 0 { return Self.at(far, b, e, n) }; let f = Self.at(g, a, e, n); return k >= 1 ? f : lerp(Self.at(far, b, e, n), f, k)
    }
}

/// One hole as it was surveyed. Shapes are closed outlines in tenths of a metre: right of the tee, then down the hole, again and again.
public struct RealHole: Decodable {
    var name: String, par: Int, at: [Double], turn: Double, path: [[Double]], green: [Int], fair: [[Int]], tees: [[Int]], bunkers: [[Int]], water: [[Int]], isles: [[Int]], woods: [[Int]], level: Double?
}
struct RealCourse: Decodable { var name: String, place: String, about: String, theme: Theme, trees: Double, sea: Bool, star: Int, land: Land, holes: [RealHole] }

/// Everything a hole needs to know about the real place.
public struct Site { let hole: RealHole, land: Land, sea: Bool, trees: Double, bend: Bend }

/// Real golf is harder than a swing on a trackpad, so the long holes turn a bit more than the real ones do. A par 4 over 500 yards is hard enough as it is.
struct Bend {
    var size = 0.0, long = 1.0, twice = false, start = 0.35
    init() {}
    init(_ h: RealHole) {
        guard h.par > 3, let e = h.path.last, e[1] > 200, h.par > 4 || e[1] < 455 else { return }; long = e[1]; let mid = h.path.map { $0[0] }, wide = mid.max()! - mid.min()!, salt = h.name.unicodeScalars.reduce(Int(e[1])) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        // A hole that turns already turns further the same way. A straight one gets a turn, a long straight one gets two.
        if wide > long * 0.12 { size = (e[0] + mid.min()! + mid.max()! >= 0 ? 1 : -1) * long * 0.09 } else { twice = h.par == 5 || salt % 5 == 0; size = (salt % 2 == 0 ? 1 : -1) * long * (twice ? 0.12 : 0.18) }
        // No two alike: some turn early and some late, some a lot and some a little.
        start = (twice ? 0.12 : 0.18) + (twice ? 0.18 : 0.34) * Double(salt / 3 % 97) / 96; size *= 0.6 + 0.75 * Double(salt / 293 % 89) / 88
        let most = long * (long > 560 ? 0.045 : long > 510 ? 0.075 : 0.22); size = clamp(size, -most, most)      // long enough already
    }
    /// How far aside the ground is at a place down the hole.
    func at(_ f: Double) -> Double {
        guard size != 0 else { return 0 }; if twice { let t = clamp((f / long - start) / (1 - start), 0, 1); return size * sin(t * 2 * .pi) * (1 - 0.25 * t) }
        let t = clamp((f / long - start) / (1.1 - start), 0, 1); return size * t * t * (2 - t)
    }
}

/// Distance to the edge of a set of outlines, on a grid one metre apart. Negative is inside. Kept to `most` metres.
struct Field {
    var v: [Float]; static let most: Float = 40
    init(_ shapes: [[Int]], _ bend: Bend = Bend(), x0: Double, z0: Double, nx: Int, nz: Int) {
        v = .init(repeating: Self.most, count: nx * nz)
        let all = shapes.map { s in stride(from: 0, to: s.count - 1, by: 2).map { SIMD2<Float>(Float(Double(s[$0]) / 10 + bend.at(Double(s[$0 + 1]) / 10) - x0), Float(-Double(s[$0 + 1]) / 10 - z0)) } }.filter { $0.count > 2 }
        v.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: nz) { j in
            let y = Float(j), row = b.baseAddress! + j * nx
            for p in all {
                var x1 = Float.infinity, x2 = -x1, y1 = x1, y2 = -x1; for q in p { x1 = min(x1, q.x); x2 = max(x2, q.x); y1 = min(y1, q.y); y2 = max(y2, q.y) }
                if y < y1 - Self.most || y > y2 + Self.most { continue }; let a = max(Int(x1 - Self.most), 0), e = min(Int(x2 + Self.most) + 1, nx - 1); if a > e { continue }
                for i in a...e {
                    let x = Float(i); var best = Float.infinity, inside = false, l = p[p.count - 1]
                    for c in p { let d = c - l, qx = x - l.x, qy = y - l.y, t = min(max((qx * d.x + qy * d.y) / max(d.x * d.x + d.y * d.y, 1e-6), 0), 1), ox = qx - d.x * t, oy = qy - d.y * t; best = min(best, ox * ox + oy * oy); if (c.y > y) != (l.y > y) && x < (l.x - c.x) * (y - c.y) / (l.y - c.y) + c.x { inside.toggle() }; l = c }
                    let s = best.squareRoot(); row[i] = min(row[i], inside ? -s : s)
                }
            }
        } }
    }
    func at(_ k: Int, _ nx: Int, _ u: Double, _ w: Double) -> Double { lerp(lerp(Double(v[k]), Double(v[k + 1]), u), lerp(Double(v[k + nx]), Double(v[k + nx + 1]), u), w) }
}

extension Site {
    /// The middle of the hole, with points enough to follow the bend.
    static func path(_ h: RealHole) -> [V3] {
        let b = Bend(h); if b.size == 0 { return h.path.map { V3($0[0], $0[1], 0) } }; var p = [V3(h.path[0][0], h.path[0][1], 0)]
        for i in 1..<h.path.count { let a = h.path[i - 1], c = h.path[i], n = max(Int(hypot(c[0] - a[0], c[1] - a[1]) / 45), 1); for k in 1...n { let t = Double(k) / Double(n), f = lerp(a[1], c[1], t); p.append(V3(lerp(a[0], c[0], t) + b.at(f), f, 0)) } }; return p
    }
}

extension Course {
    /// The real courses, from the files that tools/courses.py makes.
    static let real: [Course] = {
        let dir = Bundle.main.url(forResource: "courses", withExtension: nil) ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/courses")
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var got = [Course?](repeating: nil, count: files.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: files.count) { i in
            do { let c = try JSONDecoder().decode(RealCourse.self, from: Data(contentsOf: files[i]))
                var long = 0; let holes = c.holes.map { h -> HoleSpec in var s = HoleSpec(name: h.name, par: h.par, path: Site.path(h), half: 15, green: (14, 12, 0), bunkers: [], ponds: [], gaps: [], trees: c.trees, site: Site(hole: h, land: c.land, sea: c.sea, trees: c.trees, bend: Bend(h)))
                    // Every long hole wants a curve off the tee: the way the hole turns, or left and right by turns.
                    if h.par > 3 { long += 1; let e = s.path.last!; s.gate = abs(e.x) > e.y * 0.07 ? (e.x > 0 ? 1 : -1) : long % 2 == 1 ? 1 : -1 }; return s }
                let made = Course(name: c.name, about: c.about, theme: c.theme, star: min(max(c.star - 1, 0), c.holes.count - 1), holes: holes, place: c.place); lock.lock(); got[i] = made; lock.unlock()
            } catch { print("Skipped \(files[i].lastPathComponent): \(error)") }
        }
        return got.compactMap { $0 }
    }()
}
