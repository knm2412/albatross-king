import Foundation

public enum Surface: Int, Codable {
    case tee, fairway, fringe, green, rough, deep, sand, waste, water, out
    public var name: String { ["Tee", "Fairway", "Fringe", "Green", "Rough", "Deep rough", "Bunker", "Sand", "Water", "Out of bounds"][rawValue] }
    /// How much of a full shot can be got from here. Lofted wedges dig out of sand far better than anything else.
    public func share(_ c: Club) -> Double {
        switch self { case .rough: return 0.89; case .deep: return 0.72; case .sand: return c.carry < 95 ? 0.86 : 0.58; case .waste: return 0.85; default: return 1 }
    }
    var spinShare: Double { switch self { case .rough: return 0.6; case .deep: return 0.4; case .sand, .waste: return 0.7; default: return 1 } }
    var bounce: Double { switch self { case .green: return 0.28; case .fringe: return 0.28; case .fairway, .tee: return 0.31; case .rough: return 0.22; case .deep: return 0.14; case .waste: return 0.26; default: return 0.04 } }
    var grip: Double { switch self { case .green, .fringe: return 0.26; case .fairway, .tee: return 0.34; case .rough: return 0.46; case .deep: return 0.6; case .waste: return 0.45; default: return 0.8 } }
    var bite: Double { switch self { case .green: return 0.62; case .fringe: return 0.58; case .fairway, .tee: return 0.58; default: return 0.03 } }
    /// Metres per second lost each second while rolling.
    var drag: Double { switch self { case .green: return Surface.greenDrag; case .fringe: return 1.5; case .fairway, .tee: return 3.6; case .rough: return 5; case .deep: return 8.5; case .waste: return 4; default: return 13 } }
    public static let greenDrag = 0.62
}

public struct Tree { public var x: Double, y: Double, z: Double, size: Double, kind: Int, turn: Double, tint: Double
    /// Trunk, and the leaves as an egg shape: middle, half width, half height.
    var trunk: Double { [0.24, 0.30, 0.20, 0.30, 0, 0][kind] * size }
    var leaf: (mid: Double, wide: Double, tall: Double) { let l = [(7.6, 2.3, 5.8), (6.6, 3.7, 3.4), (8.6, 2.6, 1.2), (0, 0, 0), (0.6, 0.9, 0.7), (0, 0, 0)][kind]; return (l.0 * size, l.1 * size, l.2 * size) }
    var tall: Double { [13, 5, 8.6, 4.6, 0, 0][kind] * size }
    var stone: Double { kind == 5 ? 0.95 * size : 0 }
}      // kinds: 0 pine, 1 broadleaf, 2 palm, 3 cactus, 4 bush, 5 boulder

/// A hole built up from its spec: the ground every metre, what grows where, the pin and the trees.
public final class Hole {
    public let spec: HoleSpec, theme: Theme, seed: Int
    public private(set) var line: [(p: V2, s: Double, h: Double)] = [], length = 0.0
    public private(set) var x0 = 0.0, z0 = 0.0, nx = 0, nz = 0
    public private(set) var ground: [Float] = [], slopeX: [Float] = [], slopeZ: [Float] = []
    public private(set) var water = -100.0, pin = V3(), tee = V3(), trees: [Tree] = []
    private var fields: [Field] = [], base = 0.0, spin = (c: 1.0, s: 0.0)      // for real holes: fairway, green, bunkers, tees, water, islands, woods
    private var buckets: [Int: [Int]] = [:], greenMid = V2(), greenH = 0.0, teeH = 0.0, tilt = V2(), salt = 0, wild = 0
    public static let cup = 0.068, cupDeep = 0.10
    public var center: V3 { V3(greenMid.x, greenH, greenMid.y) }
    public var yards: Int { Int((length / yard).rounded()) }

    /// `seed` moves the pin. The ground is always the same.
    public init(_ spec: HoleSpec, _ theme: Theme, seed: Int = 1) {
        self.spec = spec; self.theme = theme; self.seed = seed
        salt = spec.name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }; wild = salt; if let q = spec.site { wild = (q.hole.at + q.hole.path.joined()).reduce(salt) { ($0 &* 31 &+ Int(abs($1) * 1000)) & 0xFFFF } }      // "Hole 1" is not the same on every course
        // The middle of the hole: a smooth line through the points.
        let P = spec.path.map { V3($0.x, -$0.y, $0.z) }; var s = 0.0
        for i in 0..<(P.count - 1) {
            let a = P[max(i - 1, 0)], b = P[i], c = P[i + 1], d = P[min(i + 2, P.count - 1)], n = max(Int(((c - b) * V3(1, 1, 0)).len / 7), 3)
            for k in 0..<(i == P.count - 2 ? n + 1 : n) {
                let t = Double(k) / Double(n), q1 = b * 2.0, q2 = (c - a) * t, q3 = (a * 2.0 - b * 5.0 + c * 4.0 - d) * (t * t), q4 = (b * 3.0 - a - c * 3.0 + d) * (t * t * t), q = (q1 + q2 + q3 + q4) * 0.5
                let p = V2(q.x, q.y); if let l = line.last { s += hypot(p.x - l.p.x, p.y - l.p.y) }; line.append((p, s, q.z))
            }
        }
        if let q = spec.site { settle(q, s); return }
        length = s; greenMid = line.last!.p; greenH = line.last!.h + 0.9; teeH = line[0].h + 0.7
        var r = RNG(salt); let t = r.next(0, 2 * .pi), k = r.next(0.010, 0.021); tilt = V2(cos(t), sin(t)) * k
        if theme == .islands { water = 0 } else if !spec.ponds.isEmpty { water = spec.ponds.map { near(V2($0.x, -$0.f)).h }.min()! - 1.1 }
        let xs = line.map { $0.p.x }, zs = line.map { $0.p.y }
        x0 = (xs.min()! - 78).rounded(.down); z0 = (zs.min()! - 62).rounded(.down); nx = Int(((xs.max()! + 78 - x0) / 32).rounded(.up)) * 32 + 1; nz = Int(((38 - z0) / 32).rounded(.up)) * 32 + 1      // whole tiles of 32 for drawing
        bake(); tee = on(0, 0); choosePin(); plant()
    }
    /// Whether there is country to draw beyond the edges.
    public var outerLand: Bool { theme != .islands || spec.site != nil }
    public var sea: Bool { theme == .islands || spec.site?.sea ?? false }
    /// A real hole: its outlines and the true lie of the land.
    private func settle(_ q: Site, _ s: Double) {
        let h = q.hole; length = s; spin = (cos(h.turn), sin(h.turn)); let xs = line.map { $0.p.x }, zs = line.map { $0.p.y }
        x0 = (xs.min()! - 88).rounded(.down); z0 = (zs.min()! - 66).rounded(.down); nx = Int(((xs.max()! + 88 - x0) / 32).rounded(.up)) * 32 + 1; nz = Int(((42 - z0) / 32).rounded(.up)) * 32 + 1
        base = 0; let low = line.map { land(q, $0.p.x, $0.p.y) }.min()!; base = q.sea ? 0 : low; if q.sea { water = 0 } else if let l = h.level { water = l - low }
        for i in line.indices { line[i].h = land(q, line[i].p.x, line[i].p.y) }
        fields = [h.fair, [h.green], h.bunkers, h.tees, h.water, h.isles, h.woods].map { Field($0, q.bend, x0: x0, z0: z0, nx: nx, nz: nz) }
        // The middle of the green, near where the hole line ends: some greens are shared by two holes and very long.
        let end = line.last!.p; var sum = V2(), n = 0.0; for j in -18...18 { for i in -18...18 { let p = end + V2(Double(i), Double(j)); if edges(p.x, p.y, 0, 0).green < -2 { sum += p; n += 1 } } }; greenMid = n > 0 ? sum / n : end
        greenH = land(q, greenMid.x, greenMid.y) + 0.35; teeH = land(q, 0, 0) + 0.45; if water > -50 { greenH = max(greenH, water + 1.3); teeH = max(teeH, water + 1.4) }
        // The green leans the way the land does, as steep as a green can be.
        let e = 11.0, g = V2(land(q, greenMid.x + e, greenMid.y) - land(q, greenMid.x - e, greenMid.y), land(q, greenMid.x, greenMid.y + e) - land(q, greenMid.x, greenMid.y - e)) / (2 * e), k = hypot(g.x, g.y); var r = RNG(salt); let t = r.next(0, 2 * .pi); tilt = k > 0.004 ? g / k * clamp(k * 1.1, 0.016, 0.029) : V2(cos(t), sin(t)) * 0.018
        bake(); tee = on(0, 0); choosePin(); plant()
    }
    private func land(_ q: Site, _ x0: Double, _ z: Double) -> Double { let f = -z, x = x0 - q.bend.at(f), a = q.hole.at; return q.land.height(a[0] + x * spin.c + f * spin.s, a[1] - x * spin.s + f * spin.c) - base }

    // MARK: shape
    /// Distance from the middle line, how far along it, and the height the hole wants there.
    private func near(_ p: V2) -> (d: Double, s: Double, h: Double) {
        var best = Double.infinity, at = 0.0, sum = 0.0, all = 0.0
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1], e = b.p - a.p, q = p - a.p, t = clamp((q.x * e.x + q.y * e.y) / (e.x * e.x + e.y * e.y), 0, 1), o = q - e * t, dd = o.x * o.x + o.y * o.y
            if dd < best { best = dd; at = lerp(a.s, b.s, t) }
            let w = 1 / ((dd + 120) * (dd + 120)); sum += w * lerp(a.h, b.h, t); all += w
        }
        return (best.squareRoot(), at, sum / all)
    }
    private func half(_ s: Double) -> Double { spec.half * (0.9 + 0.16 * sin(s / 34 + Double(salt % 7))) }
    /// Signed distances to the edges of everything, in metres. Negative is inside.
    public struct Edges { public var fair = 99.0, green = 99.0, bunker = 99.0, tee = 99.0, pond = 99.0, land = -99.0, off = 0.0 }
    public func edges(_ x: Double, _ z: Double) -> Edges { if spec.site != nil { return edges(x, z, 99, 0) }; let n = near(V2(x, z)); return edges(x, z, n.d, n.s) }
    private func edges(_ x: Double, _ z: Double, _ d: Double, _ s: Double) -> Edges {
        var e = Edges(); e.off = d
        if spec.site != nil {
            guard x > x0, z > z0, x < x0 + Double(nx - 1), z < z0 + Double(nz - 1) else { return e }; let u = x - x0, w = z - z0, i = Int(u), j = Int(w), k = j * nx + i, a = u - Double(i), b = w - Double(j); func f(_ n: Int) -> Double { fields[n].at(k, nx, a, b) }
            e.fair = f(0) + (spec.par > 3 ? 1.6 : 0); e.green = f(1); e.bunker = f(2); e.tee = min(f(3), max(abs(x) - 4.5, abs(z - 1) - 6)); e.pond = f(4); if e.pond < 30 { e.pond = max(e.pond, -f(5), 4.5 - min(min(e.green, e.tee), min(e.bunker, e.fair + 1.5))) }; if e.bunker < 0 && e.green < 0 { e.bunker = -e.green }; return e
        }
        let start = spec.par == 3 ? length * 0.80 : 72.0, g = V2(x, z) - greenMid, wob = noise(x / 15, z / 15, salt)
        e.fair = max(d - half(s) + wob * 2.2, (start - s) * 0.8 + wob * 2)
        do { let c = cos(spec.green.turn), n = sin(spec.green.turn), u = (g.x * c - g.y * n) / spec.green.wide, v = (g.x * n + g.y * c) / spec.green.long, a = atan2(v, u), q = hypot(u, v) / (1 + 0.09 * sin(a * 3 + Double(salt % 5)) + 0.05 * sin(a * 2 + 1))
            e.green = (q - 1) * (spec.green.wide + spec.green.long) / 2 }
        for (i, b) in spec.bunkers.enumerated() { let u = V2(x - b.x, z + b.y), a = atan2(u.y, u.x), q = hypot(u.x, u.y * 1.15); e.bunker = min(e.bunker, q - b.z * (1 + 0.17 * sin(a * 3 + Double(i) * 1.7) + 0.10 * sin(a * 2 + Double(i)))) }
        for p in spec.ponds { let u = V2((x - p.x) / p.rx, (z + p.f) / p.rf), a = atan2(u.y, u.x); e.pond = min(e.pond, (hypot(u.x, u.y) / (1 + 0.08 * sin(a * 3 + 1) + 0.05 * sin(a * 5)) - 1) * min(p.rx, p.rf)) }
        e.tee = max(abs(x) - 4.5, abs(z - 1) - 6)
        if theme == .islands {
            e.land = d - half(s) - 13 + noise(x / 26, z / 26, salt + 3) * 6
            for q in spec.gaps { e.land = max(e.land, min(s - q.from, q.to - s) + noise(x / 14, z / 14, salt + 5) * 3) }
            e.land = min(e.land, e.green - 7, e.bunker - 5, e.tee - 6); e.fair = max(e.fair, e.land + 8.5 + wob)
        }
        return e
    }
    private var roll: Double { [1.6, 1.9, 0.9, 1.5][theme.rawValue] }
    /// The lie of the land, worked out exactly. Far from the hole it rises into the hills that close off the view.
    public func shape(_ x: Double, _ z: Double) -> Double {
        if let q = spec.site { return dress(natural(q, x, z), x, z, edges(x, z, 0, 0)) }
        let n = near(V2(x, z)), e = edges(x, z, n.d, n.s), w = spec.half, out = smooth(w, w + 38, n.d), far = n.d
        var h = n.h + roll * (noise(x / 58, z / 58, salt) + 0.45 * noise(x / 24, z / 24, salt + 1)) * (0.40 + 0.75 * out) + 0.10 * noise(x / 7, z / 7, salt + 2) * out
        switch theme {
        case .park: h += 3.2 * smooth(w + 8, w + 62, far) * (0.8 + noise(x / 70, z / 70, salt + 8)); h += 95 * smooth(90, 950, far) * (0.55 + 0.75 * abs(noise(x / 330, z / 330, 5)) + 0.18 * noise(x / 90, z / 90, 6))
        case .desert:
            h += 2.6 * smooth(w + 6, w + 50, far) * (0.7 + noise(x / 46, z / 46, salt + 8))
            // Flat-topped rock, in steps.
            let m = smooth(0.06, 0.20, noise(x / 210, z / 210, 11) + 0.10 * noise(x / 40, z / 40, 12)) * smooth(85, 190, far), step = smooth(0.0, 0.35, m) * 0.42 + smooth(0.5, 0.8, m) * 0.58
            h += (46 + 30 * noise(x / 400, z / 400, 14)) * step + 34 * smooth(250, 1100, far) * (0.6 + noise(x / 260, z / 260, 13))
        case .islands: h = lerp(max(h, 1.7), -5, smooth(-7, 11, e.land)) + (e.land > -2 ? 0.25 * noise(x / 9, z / 9, 4) : 0)
        case .links: break
        }
        return dress(h, x, z, e)
    }
    /// The surveyed land, with the small humps a survey is too coarse to see.
    private func natural(_ q: Site, _ x: Double, _ z: Double) -> Double {
        var h = land(q, x, z); if q.sea { h -= 3.5 * smooth(1.3, 0.1, h) }
        let k = theme == .links ? 1.0 : 0.45; h += k * (0.42 * noise(x / 31, z / 31, salt) + 0.20 * noise(x / 13, z / 13, salt + 1)) * (q.sea ? smooth(0.5, 3, h) : 1); return h
    }
    private var ponds: Bool { !spec.ponds.isEmpty || (spec.site.map { !$0.sea } ?? false) && water > -50 }
    /// Water, green, tee and bunkers cut into the land.
    private func dress(_ h0: Double, _ x: Double, _ z: Double, _ e: Edges) -> Double {
        var h = h0
        if ponds {
            let low = water + 0.55 + 0.25 * noise(x / 18, z / 18, 9); if h < low + 1 { h = low + 1 / (1 + exp(-(h - low) * 2)) * max(h - low, 0.6) }
            h = lerp(h, water - 1.9, smooth(3.5, -4, e.pond))
        }
        // By the sea the survey puts some fairways under water: mown grass stays dry.
        if sea, spec.site != nil, e.fair < 9 { h = lerp(h, max(h, water + 1.1), smooth(9, 1, e.fair) * smooth(0, 5, e.pond)) }
        if e.green < 14 {
            let g = V2(x, z) - greenMid, top = greenH + g.x * tilt.x + g.y * tilt.y + 0.20 * noise(x / 13, z / 13, salt + 20) + 0.05 * noise(x / 6, z / 6, salt + 21)
            h = lerp(h, top, smooth(13, 1.2, e.green))
        }
        if e.tee < 7 {        // on a real course the other tees near by keep the height of their own land
            let up = spec.site == nil ? teeH : lerp(water > -50 ? max(h + 0.25, water + 1.4) : h + 0.25, teeH, smooth(34, 14, hypot(x, z))); h = lerp(h, up, smooth(6, 0.3, e.tee))
        }
        if e.bunker < 3 { h += 0.30 * smooth(2.6, 0.5, e.bunker) * smooth(-0.8, 0.5, e.bunker) - 0.95 * smooth(0.4, -2.8, e.bunker); if (ponds || sea) && e.pond > 2 { h = max(h, water + 0.3) } }
        return h
    }
    private func bake() {
        let nx = self.nx, nz = self.nz; ground = .init(repeating: 0, count: nx * nz); slopeX = ground; slopeZ = ground
        ground.withUnsafeMutableBufferPointer { b in let p = b.baseAddress!; DispatchQueue.concurrentPerform(iterations: nz) { j in for i in 0..<nx { p[j * nx + i] = Float(self.shape(self.x0 + Double(i), self.z0 + Double(j))) } } }
        for j in 0..<nz { for i in 0..<nx {
            let a = max(i - 1, 0), b = min(i + 1, nx - 1), c = max(j - 1, 0), d = min(j + 1, nz - 1)
            slopeX[j * nx + i] = (ground[j * nx + b] - ground[j * nx + a]) / Float(b - a); slopeZ[j * nx + i] = (ground[d * nx + i] - ground[c * nx + i]) / Float(d - c)
        } }
    }

    // MARK: asking about a place
    private func cell(_ x: Double, _ z: Double) -> (Int, Double, Double) {
        let u = clamp(x - x0, 0, Double(nx) - 1.001), v = clamp(z - z0, 0, Double(nz) - 1.001), i = Int(u), j = Int(v); return (j * nx + i, u - Double(i), v - Double(j))
    }
    /// Exactly the ground that is drawn: two flat triangles in every square metre, cut from the low corner to the far one.
    public func height(_ x: Double, _ z: Double) -> Double {
        let (k, u, v) = cell(x, z), a = Double(ground[k]), b = Double(ground[k + 1]), c = Double(ground[k + nx]), d = Double(ground[k + nx + 1])
        return u > v ? a + (b - a) * u + (d - b) * v : a + (c - a) * v + (d - c) * u
    }
    public func slope(_ x: Double, _ z: Double) -> V2 {
        let (k, u, v) = cell(x, z); func at(_ s: [Float]) -> Double { lerp(lerp(Double(s[k]), Double(s[k + 1]), u), lerp(Double(s[k + nx]), Double(s[k + nx + 1]), u), v) }
        return V2(at(slopeX), at(slopeZ))
    }
    public func normal(_ x: Double, _ z: Double) -> V3 { let s = slope(x, z), l = (s.x * s.x + s.y * s.y + 1).squareRoot(); return V3(-s.x / l, 1 / l, -s.y / l) }
    public func on(_ x: Double, _ z: Double) -> V3 { V3(x, height(x, z), z) }
    public func inside(_ x: Double, _ z: Double) -> Bool { x > x0 + 6 && z > z0 + 6 && x < x0 + Double(nx) - 7 && z < z0 + Double(nz) - 7 }
    public func surface(_ x: Double, _ z: Double) -> Surface {
        guard inside(x, z) else { return .out }
        let h = height(x, z); if h < water { return .water }
        let e = edges(x, z)
        if e.bunker < 0 { return .sand }; if e.green < 0 { return .green }; if e.tee < 0 { return .tee }; if e.green < 1.6 { return .fringe }; if e.fair < 0 { return .fairway }
        if sea && h < water + 0.85 { return .waste }
        if theme == .desert && min(e.fair, e.green - 1, e.tee) > 6 { return .waste }
        return min(e.fair, e.green, e.tee) > 9 ? .deep : .rough
    }
    /// How far along the hole a place is.
    public func along(_ p: V3) -> Double { near(V2(p.x, p.z)).s }
    public func point(at s: Double) -> V3 {
        let i = line.firstIndex { $0.s >= s } ?? line.count - 1; guard i > 0 else { return on(line[0].p.x, line[0].p.y) }
        let a = line[i - 1], b = line[i], t = clamp((s - a.s) / (b.s - a.s), 0, 1), p = a.p + (b.p - a.p) * t; return on(p.x, p.y)
    }

    // MARK: pin and trees
    private func choosePin() {
        var r = RNG(salt &+ seed &* 977), best = (9.0, greenMid)
        for _ in 0..<24 {
            let a = r.next(0, 2 * .pi), k = r.next(0.1, 0.62), p = greenMid + V2(cos(a) * spec.green.wide, sin(a) * spec.green.long) * (spec.site == nil ? k : k * 1.5); guard edges(p.x, p.y).green < -2.8 else { continue }
            let s = slope(p.x, p.y), steep = hypot(s.x, s.y); if steep < 0.024 { best = (steep, p); break }; if steep < best.0 { best = (steep, p) }
        }
        pin = on(best.1.x, best.1.y)
    }
    private func plant() {
        var r = RNG(wild &+ 99); let gap = theme == .park ? 6.6 : theme == .desert ? 8.0 : theme == .links ? 5.5 : 7.0, real = spec.site != nil, mapped = spec.site.map { $0.hole.woods.count > 2 } ?? false
        for z in stride(from: z0 + 3, to: z0 + Double(nz) - 3, by: gap) { for x in stride(from: x0 + 3, to: x0 + Double(nx) - 3, by: gap) {
            let px = x + r.next(-0.42, 0.42) * gap, pz = z + r.next(-0.42, 0.42) * gap, a = r.next(), b = r.next(), size = r.next(0.72, 1.25), turn = r.next(0, 2 * .pi), tint = r.next(), e = edges(px, pz), h = height(px, pz); if real && near(V2(px, pz)).d < 15 { continue }
            guard e.fair > 5, e.green > 10, e.bunker > 2.5, e.tee > 5, h > water + 0.4, (real || e.off > min(spec.half, 11) + (pz > -70 ? 0 : 3)) else { continue }
            if real, let q = spec.site { let k = min(max(Int(pz - z0), 0), nz - 1) * nx + min(max(Int(px - x0), 0), nx - 1), deep = Double(fields[6].v[k]), lone = noise(px / 30, pz / 30, wild + 40), thick = mapped ? (deep < 0 ? 0.74 : 0.18 * q.trees * (lone > 0 ? 1.6 : 0.6)) : q.trees * clamp(0.42 + lone * 0.9, 0.08, 0.86); var kind = -1
                switch theme {
                case .park: if a < thick { kind = noise(px / 50, pz / 50, wild + 41) + (b - 0.5) * 0.5 > 0 ? 0 : 1 } else if a > 0.97 { kind = 4 }
                case .links: if a < thick * 0.6 { kind = b < 0.35 ? 0 : 1 } else if e.fair > 9 && lone > 0.12 && b < 0.62 { kind = 4 }
                case .desert: if a < 0.075 { kind = 3 } else if a < 0.36 { kind = 4 } else if a < 0.42 { kind = 5 } else if a > 1 - thick * 0.3 { kind = 1 }
                case .islands: if a < thick { kind = b < 0.45 ? 2 : b < 0.7 ? 0 : 1 } else if a > 0.9 { kind = 4 }
                }
                if kind >= 0 { trees.append(Tree(x: px, y: h, z: pz, size: size, kind: kind, turn: turn, tint: tint)) }; continue }
            let wood = noise(px / 38, pz / 38, wild + 40) + smooth(spec.half + 6, spec.half + 46, e.off) * 0.7; var kind = -1
            switch theme {
            case .park: if a < clamp(0.30 + wood * 0.85, 0.05, 0.92) * spec.trees { kind = noise(px / 50, pz / 50, wild + 41) + (b - 0.5) * 0.5 > 0 ? 0 : 1 } else if a > 0.95 { kind = 4 }
            case .desert: if e.off > spec.half + 8 { if a < 0.075 { kind = 3 } else if a < 0.36 { kind = 4 } else if a < 0.42 { kind = 5 } }
            case .islands: if a < 0.20 + wood * 0.25 { kind = 2 } else if a < 0.42 + wood * 0.2 { kind = 4 }
            case .links: break
            }
            if kind >= 0 { trees.append(Tree(x: px, y: h, z: pz, size: size, kind: kind, turn: turn, tint: tint)) }
        } }
        sort(); if spec.gate != 0 { guardTrees() }
    }
    private func sort() { buckets = [:]
        for (i, t) in trees.enumerated() { let c = Int((t.x - x0) / 8), d = Int((t.z - z0) / 8); for q in -1...1 { for w in -1...1 { buckets[(d + q) * 1000 + c + w, default: []].append(i) } } }
    }
    /// A drive that only gets there with a big slice or hook.
    public struct Gate { public let shape: Shape, club: Int, heading: Double, target: V3 }
    public private(set) var gate: Gate?
    /// A stand of tall trees across the straight way to the fairway, open on one side only. It is kept if the curve gets round it and nothing straight does.
    private func guardTrees() {
        let before = trees, want = spec.gate > 0 ? Shape(back: -1, through: -1) : Shape(back: 1, through: 1)
        func fly(_ c: Int, _ a: Double, _ s: Shape) -> (path: [V3], end: V3, hits: Bool, ok: Bool) {
            var f = Flight(at: tee), P: [V3] = [], n = 0, hits = false; f.hit(Shot(club: c, heading: a + s.push, curve: s.curve), on: .tee)
            while f.state.moving && n < 4000 { f.step(self); n += 1; if n % 6 == 0 { P.append(f.p) }; for e in f.events where e == .leaves || e == .wood { hits = true } }; return (P, f.p, hits, f.state != .water && f.state != .out) }
        // A wall of pines, a few giant broad trees, a wild wood, a slanting row or two groves one behind the other: whichever is this hole's own, if it works here.
        let own = wild / 7 % 5; for kind in [own, (own + 2) % 5, (own + 3) % 5] { for other in [want, Shape(back: -want.back, through: -want.through)] { for c in 0..<5 { for reach in [30.0, 48] {
            trees = []; sort(); var a = 0.0, t = V3(); let first = fly(c, 0, other), d = flat(tee, first.end); guard first.path.count > 20, d < length - 32 else { continue }
            t = point(at: d); a = heading(from: tee, to: t); for _ in 0..<2 { let e = fly(c, a, other).end; a += heading(from: tee, to: t) - heading(from: tee, to: e) }
            let curve = fly(c, a, other), e = curve.end, far = flat(tee, e); guard curve.ok, edges(e.x, e.z).fair < 3, surface(e.x, e.z) != .sand, far > 90 else { continue }
            let u = V2(e.x - tee.x, e.z - tee.z) / far, r = V2(-u.y, u.x); func spot(_ p: V3) -> (along: Double, side: Double) { let q = V2(p.x - tee.x, p.z - tee.z); return (q.x * u.x + q.y * u.y, q.x * r.x + q.y * r.y) }
            let S = curve.path.map(spot), top = S.max { abs($0.side) < abs($1.side) }!, open = top.side < 0 ? -1.0 : 1, wide = abs(top.side), straight = fly(c, heading(from: tee, to: e), Shape()).path
            func ground(_ along: Double, _ side: Double) -> V3 { let q = V2(tee.x, tee.z) + u * along + r * side; return on(q.x, q.y) }
            let over = (straight.min { abs(spot($0).along - top.along) < abs(spot($1).along - top.along) }?.y ?? 20) - ground(top.along, 0).y, broad = kind == 1, size = clamp((over + 4) / (broad ? 10 : 13.4), 1.6, broad ? 3.4 : 3.0), inner = wide - 9.5 - (broad ? 3.4 : 2.3) * size; guard inner > 3 else { continue }
            var r0 = RNG(wild &+ 501), new: [Tree] = []; func grow(_ along: Double, _ side: Double, _ k: Double, _ what: Int = 0) { let p = ground(along, side), g = edges(p.x, p.z); guard inside(p.x, p.z), p.y > water + 0.4, g.green > 8, g.bunker > 1.5, g.tee > 8 else { return }; new.append(Tree(x: p.x, y: p.y - 0.1, z: p.z, size: k, kind: what, turn: r0.next(0, 2 * .pi), tint: r0.next())) }
            switch kind {
            case 1: for row in 0..<2 { for side in stride(from: inner - Double(row) * size * 2.4, through: -reach, by: -size * 4.8) { grow(top.along - size * 2 + Double(row) * size * 4 + r0.next(-2, 2), side * open, size * r0.next(0.92, 1.1), 1) } }
            case 2: for _ in 0..<Int((inner + reach) * 0.95) { let k = r0.next(); grow(top.along + r0.next(-17, 17), r0.next(-reach, inner) * open, size * (k < 0.3 ? r0.next(1.05, 1.25) : r0.next(0.75, 1.1)), k < 0.3 ? 1 : 0) }
            case 3: for row in 0..<2 { for side in stride(from: inner - Double(row) * 2.5, through: -reach, by: -size * 2.5) { grow(top.along - 14 + (inner - side) * 0.55 + Double(row) * 7 + r0.next(-0.8, 0.8), side * open, size * r0.next(0.98, 1.12)) } }
            case 4: for (n, side) in stride(from: inner, through: -reach, by: -size * 2.6).enumerated() { let back = n / 4 % 2 == 1; for row in 0..<2 { grow(top.along + (back ? 16 : -16) + Double(row) * 7 + r0.next(-1.5, 1.5), side * open, size * r0.next(0.98, 1.14), row == 1 && n % 3 == 0 ? 1 : 0) } }
            default: for row in 0..<3 { for side in stride(from: inner - Double(row % 2) * 2.5, through: -reach, by: -size * 2.9) { grow(top.along - 6 + Double(row) * 6 + r0.next(-1, 1), side * open, size * r0.next(0.94, 1.08)) } }
            }
            // Whoever goes straight past the open side ends up in here.
            for along in stride(from: far * 0.84, through: far * 1.10, by: 7) { for side in stride(from: 25.0, through: 50, by: 7) { grow(along + r0.next(-2, 2), (side + r0.next(-2, 2)) * open, r0.next(1.0, 1.4), theme == .islands ? 2 : r0.next() < 0.5 ? 1 : 0) } }
            let whole = curve.path; func clear(_ t: Tree, _ room: Double) -> Bool { !whole.contains { p in p.y - t.y < t.tall + 2 && hypot(p.x - t.x, p.z - t.z) < max(2.6 * t.size, t.leaf.wide) + room } }
            trees = before.filter { $0.kind > 3 || clear($0, 4) } + new.filter { clear($0, 1.5) }; sort()
            let safe = [-0.045, -0.02, 0, 0.02, 0.045].allSatisfy { let f = fly(c, a + $0, other); return !f.hits && f.ok }, aim = heading(from: tee, to: e)
            let easy = (-18...18).contains { k in let f = fly(c, aim + Double(k) * 0.011, Shape()); return !f.hits && f.ok && edges(f.end.x, f.end.z).fair < 1 && flat(tee, f.end) > far * 0.8 }
            if safe && !easy { gate = Gate(shape: other, club: c, heading: a, target: e); return }
        } } } }
        trees = before; sort()
    }
    func treesNear(_ x: Double, _ z: Double) -> [Int] { buckets[Int((z - z0) / 8) * 1000 + Int((x - x0) / 8)] ?? [] }
}
extension SIMD3 where Scalar == Double { public var len: Double { (x * x + y * y + z * z).squareRoot() } }
