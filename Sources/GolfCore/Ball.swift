import Foundation

public struct Club: Equatable {
    public let name: String, short: String, carry: Double      // metres, hit flat out
    let loft: Double, rpm: Double
    public var putter: Bool { carry == 0 }
    public static let bag: [Club] = [
        Club(name: "Driver", short: "DR", carry: 260 * yard, loft: 11.5, rpm: 2600), Club(name: "3 Wood", short: "3W", carry: 235 * yard, loft: 12.5, rpm: 3300), Club(name: "5 Wood", short: "5W", carry: 214 * yard, loft: 14.5, rpm: 4000),
        Club(name: "4 Iron", short: "4I", carry: 196 * yard, loft: 15.5, rpm: 4600), Club(name: "5 Iron", short: "5I", carry: 182 * yard, loft: 17, rpm: 5200), Club(name: "6 Iron", short: "6I", carry: 168 * yard, loft: 19, rpm: 5900),
        Club(name: "7 Iron", short: "7I", carry: 154 * yard, loft: 21.5, rpm: 6700), Club(name: "8 Iron", short: "8I", carry: 141 * yard, loft: 24.5, rpm: 7500), Club(name: "9 Iron", short: "9I", carry: 127 * yard, loft: 28, rpm: 8200),
        Club(name: "Pitching Wedge", short: "PW", carry: 111 * yard, loft: 32, rpm: 8800), Club(name: "Sand Wedge", short: "SW", carry: 84 * yard, loft: 39, rpm: 9200), Club(name: "Lob Wedge", short: "LW", carry: 58 * yard, loft: 47, rpm: 9200),
        Club(name: "Putter", short: "PT", carry: 0, loft: 0, rpm: 0),
    ]
    public static var putterIndex: Int { bag.count - 1 }
    /// How fast each club must send the ball to carry 5%, 10% ... 120% of its distance over flat ground. Past 100% is for better clubs. Worked out once by hitting them.
    static let speeds: [[Double]] = bag.map { c in
        guard !c.putter else { return [] }
        var low = 1.0; return (0...24).map { k in
            guard k > 0 else { return 0 }; var a = low, b = 95.0; let want = c.carry * Double(k) / 20
            for _ in 0..<15 { let m = (a + b) / 2; if Flight.carry(c, speed: m) < want { a = m } else { b = m } }; low = a; return (a + b) / 2
        }
    }
    static func speed(_ i: Int, _ power: Double) -> Double { let t = speeds[i], f = clamp(power, 0, 1.2) * 20, k = min(Int(f), 23); return lerp(t[k], t[k + 1], f - Double(k)) }
    static let top: [Double] = bag.indices.map { bag[$0].putter ? 0 : speeds[$0][20] }
}

public enum Style: Int, Codable, CaseIterable { case normal, bite, runner, punch, stinger, high, flop, chip
    public var name: String { ["Normal", "Backspin", "Runner", "Punch", "Stinger", "High", "Flop", "Chip and Run"][rawValue] }
    public var about: String { ["The full shot", "Stops, or comes back", "Lands and rolls on", "Low, under branches", "Low and long, beats wind", "Up over trees, lands soft", "Straight up, stops dead", "Short hop, long roll"][rawValue] }
    /// What it does to the loft, the spin and the speed.
    var way: (loft: Double, spin: Double, speed: Double) { [(1, 1, 1), (1.06, 1.45, 1), (0.94, 0.45, 0.99), (0.52, 0.75, 0.93), (0.58, 0.62, 1), (1.34, 1.05, 0.98), (1.48, 1.25, 0.95), (0.42, 0.30, 0.72)][rawValue] }
    /// The shots each club can play.
    public static func of(_ c: Int) -> [Style] { c >= Club.putterIndex ? [.normal] : c < 3 ? [.normal, .stinger, .high, .runner] : c < 9 ? [.normal, .punch, .bite, .high, .runner] : [.normal, .flop, .bite, .chip, .punch] }
    /// How much of the club's distance a full one carries.
    private static let shares: [[Double]] = Club.bag.indices.map { c in Style.allCases.map { s in c >= Club.putterIndex || s == .normal ? 1 : Flight.carry(Club.bag[c], speed: Club.top[c], style: s) / Club.bag[c].carry } }
    public func share(_ c: Int) -> Double { Style.shares[c][rawValue] }
}

/// Everything about one stroke.
public struct Shot: Codable, Equatable {
    public var club = 0, power = 1.0, heading = 0.0, curve = 0.0, style = Style.normal
    /// Putter only: how far full power rolls on flat ground.
    public var range = 10.0
    /// How much farther than a plain one this club hits.
    public var boost = 1.0
    public init(club: Int = 0, power: Double = 1, heading: Double = 0, curve: Double = 0, style: Style = .normal, range: Double = 10, boost: Double = 1) { self.boost = boost; self.club = club; self.power = power; self.heading = heading; self.curve = curve; self.style = style; self.range = range }
}

public enum BallState: Int, Codable { case rest, air, roll, holed, water, out
    public var moving: Bool { self == .air || self == .roll } }
public enum BallEvent: Equatable { case bounce(Surface, Double), leaves, wood, pin, lip, drop(Double), holed, splash }

/// What sloping ground does to a shot. Uphill it flies higher and shorter, downhill lower. With the ball above the feet it bends left, below them right.
public struct Stance {
    public var loft = 0.0, curve = 0.0, up = 0.0, side = 0.0      // up: rise along the shot. side: rise to the right, which is where the ball is
    public init(_ slope: V2 = V2(), _ heading: Double = 0) { let d = way(heading); up = slope.x * d.x + slope.y * d.z; side = -slope.x * d.z + slope.y * d.x; loft = clamp(atan(up) * 0.7, -0.14, 0.14); curve = abs(side) < 0.02 ? 0 : clamp(-side * 2.4, -0.55, 0.55) }
    /// In a few words, when it is enough to matter.
    public var name: String { let a = abs(side) > 0.045, b = abs(up) > 0.06; return a && (!b || abs(side) > abs(up)) ? (side > 0 ? "ball above feet, goes left" : "ball below feet, goes right") : b ? (up > 0 ? "uphill, flies high" : "downhill, flies low") : "" }
}

/// A ball in play. It always moves in steps of the same size, so the same shot always ends in the same place.
public struct Flight {
    public static let dt = 1.0 / 120, radius = 0.02135, g = 9.81
    public private(set) var p: V3, v = V3(), state = BallState.rest, time = 0.0, events: [BallEvent] = [], apex = 0.0, from: V3
    public private(set) var landedAt: V3?, dry: V3
    private var back = 0.0, tilt = 0.0, lipped = false, inLeaves = -1, still = 0.0
    /// True from the moment the cup has the ball until it lies still at the bottom.
    public private(set) var inCup = false
    private var low = 0.0, cupTime = 0.0, landed = false
    public var wind = V3()
    /// Flies as if there were no trees, for planning where a shot is meant to land.
    public var clear = false
    /// The flag has been taken out, so there is nothing in the hole to hit.
    public var bare = false
    public init(at p: V3) { self.p = p; from = p; dry = p }

    public mutating func hit(_ s: Shot, on lie: Surface, slope: V2 = V2()) {
        let c = Club.bag[s.club], d = way(s.heading); from = p; dry = p; time = 0; landedAt = nil; apex = p.y; lipped = false; still = 0; events = []; inCup = false
        if c.putter { v = d * (2 * Surface.greenDrag * s.range * clamp(s.power, 0, 1)).squareRoot(); state = .roll; back = 0; tilt = 0; return }
        let speed = Club.speed(s.club, clamp(s.power, 0, 1.08) * lie.share(c) * s.boost); var loft = c.loft * .pi / 180, spin = c.rpm * lie.spinShare * (0.35 + 0.65 * speed / Club.top[s.club]), k = 1.0
        let y = s.style.way; spin *= y.spin; loft *= y.loft; k = y.speed; let stand = Stance(slope, s.heading); loft = clamp(loft + stand.loft, 0.06, 1.35)
        back = spin * 2 * .pi / 60; tilt = clamp(s.curve + stand.curve, -1.6, 1.6) * 0.62
        v = (d * cos(loft) + V3(0, sin(loft), 0)) * speed * k; state = .air; p.y += 0.03
    }
    private static let air = 0.5 * 1.2 * 0.001432 / 0.04593
    private static func push(_ v: V3, _ wind: V3, _ back: Double, _ tilt: Double) -> V3 {
        let r = v - wind, s = r.len; guard s > 0.1 else { return V3(0, -g, 0) }
        let k = back * radius / s, lift = min(0.10 + 1.1 * k, 0.29) * (back > 5 ? 1 : 0), drag = 0.225 + 0.12 * min(k, 0.6), d = r / s, right = V3(-d.z, 0, d.x), rl = max(right.len, 0.05), axis = right / rl * cos(tilt) - V3(0, sin(tilt), 0)
        let up = V3(axis.y * d.z - axis.z * d.y, axis.z * d.x - axis.x * d.z, axis.x * d.y - axis.y * d.x)
        return V3(0, -g, 0) - d * (air * drag * s * s) + up * (air * lift * s * s)
    }
    /// How far it flies over flat ground with no wind.
    static func carry(_ c: Club, speed: Double, style: Style = .normal) -> Double {
        let y = style.way, l = c.loft * y.loft * .pi / 180; var p = V3(), v = V3(0, sin(l), -cos(l)) * speed * y.speed; let top = c.carry / 3.1, spin = y.spin * c.rpm * 2 * .pi / 60 * (0.35 + 0.65 * min(speed / top, 1)); var b = spin
        repeat { v += push(v, V3(), b, 0) * dt; p += v * dt; b *= 1 - dt / 22 } while p.y > 0 || v.y > 0
        return -p.z
    }

    /// One step. What happened in it is in `events`.
    public mutating func step(_ h: Hole) {
        events.removeAll(keepingCapacity: true); guard state.moving else { return }
        let dt = Flight.dt; time += dt
        if inCup { cup(h, dt); return }; if state == .air { fly(h, dt) } else { roll(h, dt) }
        guard state.moving, !inCup else { return }
        apex = max(apex, p.y)
        if !h.inside(p.x, p.z) { state = .out; return }
        let g = h.height(p.x, p.z)
        if g > h.water + 0.2 { dry = V3(p.x, g, p.z) } else if g < h.water && p.y < h.water { state = .water; p.y = h.water; events.append(.splash) }
        if time > 45 { state = .rest; p.y = g }
    }
    private mutating func fly(_ h: Hole, _ dt: Double) {
        // The wind is weaker near the ground.
        let up = clamp((p.y - h.height(p.x, p.z)) / 18, 0.25, 1); v += Flight.push(v, wind * up, back, tilt) * dt; let was = p; p += v * dt; back *= 1 - dt / 22
        hitTrees(h, was)
        let off = hypot(p.x - h.pin.x, p.z - h.pin.z)
        if !bare, off < 0.05 + v.len * dt * 0.5, off < 0.16 && p.y < h.pin.y + 2.2 && p.y > h.pin.y + 0.1 && !lipped { lipped = true; events.append(.pin); let k = (hash(Int(p.x * 1e4), Int(p.z * 1e4)) - 0.5) * 2; v = V3(-v.x * 0.10 + v.z * 0.06 * k, v.y * 0.3, -v.z * 0.10 - v.x * 0.06 * k); back *= 0.2 }
        let g = h.height(p.x, p.z); guard p.y <= g, g >= h.water else { return }
        p.y = g; if landedAt == nil { landedAt = p }
        let kind = h.surface(p.x, p.z), n = h.normal(p.x, p.z), into = v.x * n.x + v.y * n.y + v.z * n.z
        if hypot(p.x - h.pin.x, p.z - h.pin.z) < Hole.cup * 1.1 && v.len < 28 { let q = hypot(v.x, v.z), k = q > 0.01 ? min(q * 0.12, 0.7) / q : 0; take(V3(v.x * k, -min(abs(v.y) * 0.3, 2), v.z * k)); return }
        guard into < 0 else { state = .roll; return }
        var t = v - n * into; let along = t.len
        events.append(.bounce(kind, -into))
        t *= 1 - kind.grip * min(1, 0.4 - into / 12)
        if along > 0.01 { let bite = back * Flight.radius * kind.bite * min(-into / 9, 1); t -= (v - n * into) / along * bite }
        back *= 0.42; tilt *= 0.5; let e = kind.bounce * (1 - 0.35 * smooth(6, 30, -into))
        let away = -into * e; if away < 0.55 { v = t; state = .roll } else { v = t + n * away }
    }
    private mutating func roll(_ h: Hole, _ dt: Double) {
        let kind = h.surface(p.x, p.z), s = h.slope(p.x, p.z), f = 1 + s.x * s.x + s.y * s.y, pull = V2(-s.x, -s.y) * (Flight.g * 5 / 7 / f); var u = V2(v.x, v.z); let speed = hypot(u.x, u.y)
        let drag = kind.drag, steep = hypot(pull.x, pull.y)
        if speed < 0.05 && steep < drag { u = V2(); still += dt; if still > 0.05 { v = V3(); state = .rest; p.y = h.height(p.x, p.z); return } }
        else { still = 0; u += pull * dt; let q = hypot(u.x, u.y); if q > 0 { u *= max(q - drag * dt, 0) / q } }
        let was = p; p.x += u.x * dt; p.z += u.y * dt; let y = h.height(p.x, p.z); v = V3(u.x, (y - p.y) / dt, u.y); p.y = y
        hitTrees(h, was); if state != .roll { return }
        // The cup: a slow ball drops, a fast one runs over, and one that catches the edge swings round it.
        let o = V2(p.x - h.pin.x, p.z - h.pin.z), off = hypot(o.x, o.y), q = hypot(u.x, u.y); guard off < Hole.cup else { if off > 0.4 { lipped = false }; return }
        let side = q > 0.01 ? abs(o.x * u.y - o.y * u.x) / q / Hole.cup : 0
        if q < 1.95 * (1 - side * side) + 0.25 { take(V3(u.x, 0, u.y)) }
        else if !lipped { lipped = true; events.append(.lip); let turn = (o.x * u.y - o.y * u.x > 0 ? -1.0 : 1.0) * 0.55 * side; v.x = (u.x * cos(turn) - u.y * sin(turn)) * 0.78; v.z = (u.x * sin(turn) + u.y * cos(turn)) * 0.78 }
    }
    private mutating func take(_ u: V3) { inCup = true; state = .roll; v = u; low = 0; cupTime = 0; landed = false }
    /// The ball in the cup: it rides the rim while it has the speed to, drops, knocks about on the wall and settles.
    private mutating func cup(_ h: Hole, _ dt: Double) {
        let R = Hole.cup, r = Flight.radius, n = 8, t = dt / Double(n); cupTime += dt
        var o = V2(p.x - h.pin.x, p.z - h.pin.z), u = V2(v.x, v.z), w = v.y, y = low
        for _ in 0..<n {
            var off = hypot(o.x, o.y), e = off > 1e-6 ? o / off : V2(1, 0); let round = abs(e.x * u.y - e.y * u.x), rim = off > R - r && y > -r
            // On the rim the edge carries a ball that is running round it, and lets it down as it slows.
            w -= Flight.g * (rim ? 1 - 0.96 * smooth(0.18, 0.42, round) : 1) * t; o += u * t; y += w * t
            off = hypot(o.x, o.y); e = off > 1e-6 ? o / off : V2(1, 0); let c = y + r
            if y > 0 { y = 0; w = min(w, 0) }
            if c > 0 {
                let most = R * 0.90; if off > most { o = e * most; off = most; let out = u.x * e.x + u.y * e.y; if out > 0 { u -= e * out } }
                let gap = R - off, d = hypot(gap, c); if d < r, d > 1e-6 { let k = gap / d, up = c / d, deep = r - d, into = -(u.x * e.x + u.y * e.y) * k + w * up; o -= e * (k * deep); y += up * deep; if into < 0 { u += e * (k * into * 1.05); w -= up * into * 1.05 }; u *= exp(-0.55 * t) }
            } else if off > R - r { o = e * (R - r); let out = u.x * e.x + u.y * e.y; if out > 0 { u -= e * (out * 1.45); if out > 0.25 { events.append(.drop(out * 0.5)) } }; u *= exp(-1.2 * t) }
            if y < -Hole.cupDeep { y = -Hole.cupDeep; if w < -0.3 { events.append(.drop(-w)) }; if !landed { landed = true; cupTime = 0 }; w = w < -0.3 ? -w * 0.32 : 0; u *= 0.9 }
            if y < -Hole.cupDeep + 0.001 { u *= exp(-3.5 * t) }
        }
        low = y; p = V3(h.pin.x + o.x, h.pin.y + y, h.pin.z + o.y); v = V3(u.x, w, u.y)
        if landed && (cupTime > 1.2 || cupTime > 0.12 && hypot(u.x, u.y) < 0.05 && abs(w) < 0.1) || cupTime > 6 { p.y = h.pin.y - Hole.cupDeep; v = V3(); state = .holed; events.append(.holed) }
    }
    private mutating func hitTrees(_ h: Hole, _ was: V3) { if clear { return };
        for i in h.treesNear(p.x, p.z) {
            let t = h.trees[i], dx = p.x - t.x, dz = p.z - t.z, d = hypot(dx, dz), y = p.y - t.y
            let solid = t.stone > 0 ? (y < t.stone * 0.8 ? (t.stone * t.stone - y * y).squareRoot() : 0) : y < t.tall ? t.trunk : 0
            if d < solid + Flight.radius && d > 1e-6 {
                let n = V2(dx, dz) / d, into = v.x * n.x + v.z * n.y; p.x = t.x + n.x * (solid + Flight.radius + 0.005); p.z = t.z + n.y * (solid + Flight.radius + 0.005)
                if into < 0 { v.x -= n.x * into * 1.42; v.z -= n.y * into * 1.42; v *= 0.7; back *= 0.3; if into < -0.8 { events.append(.wood) } }
                if state == .roll { p.y = h.height(p.x, p.z) }
            }
            let l = t.leaf; guard l.wide > 0 else { continue }; let k = (d / l.wide) * (d / l.wide) + ((y - l.mid) / l.tall) * ((y - l.mid) / l.tall)
            if k < 1 {
                let far = (p - was).len; v *= exp(-far * 0.26); back *= exp(-far * 0.5)
                if inLeaves != i { inLeaves = i; events.append(.leaves); let a = (hash(i, Int(p.y * 1000), 3) - 0.5) * 0.7, x = v.x; v.x = x * cos(a) - v.z * sin(a); v.z = x * sin(a) + v.z * cos(a); v.y *= 0.8 }
            } else if inLeaves == i && k > 1.2 { inLeaves = -1 }
        }
    }

    /// Where to drop after the water or going out of bounds: the last dry place it passed, moved back until the ball can sit there.
    public func drop(_ h: Hole) -> V3 {
        let gap = flat(dry, from), d = gap > 0.1 ? V2(from.x - dry.x, from.z - dry.z) / gap : V2()
        for k in stride(from: 2.0, to: max(gap, 2), by: 1) {
            let x = dry.x + d.x * k, z = dry.z + d.y * k, s = h.surface(x, z), n = h.normal(x, z); if h.height(x, z) > h.water + 0.4 && s != .sand && s != .out && n.y > 0.965 && !h.treesNear(x, z).contains(where: { hypot(h.trees[$0].x - x, h.trees[$0].z - z) < 1.6 }) { return h.on(x, z) }
        }
        return from
    }
}
