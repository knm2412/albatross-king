import Foundation

/// One finger on the trackpad, in millimetres from the bottom-left corner.
public struct Finger { public var id: Int, pos: V2
    public init(id: Int, pos: V2) { self.id = id; self.pos = pos } }

/// The shape of a swing. The finger pulls back to A, B or C (left, middle, right) and pushes through to 1, 2 or 3.
/// The push says where the ball starts, and goes by the place the finger gets to just past the line, as the panel shows it. The curve comes from both: a pull and push along one straight line, like A3, flies straight that way.
public struct Shape: Equatable, Sendable {
    /// -1 is A or 1, 0 is B or 2, 1 is C or 3, and everything in between counts too.
    public var back = 0.0, through = 0.0
    public init(back: Double = 0, through: Double = 0) { self.back = back; self.through = through }
    public var curve: Double { let c = -(back + through) / 2; return abs(c) < 0.04 ? 0 : c }
    /// How far from the aim the ball starts, in radians.
    public var push: Double { through * 0.175 }
    public var row: Int { back < -0.4 ? 0 : back > 0.4 ? 2 : 1 }
    public var column: Int { through < -0.4 ? 0 : through > 0.4 ? 2 : 1 }
    public var name: String { ["A", "B", "C"][row] + ["1", "2", "3"][column] }
    public static let all: [Shape] = (0..<9).map { (n: Int) -> Shape in let r = n / 3 - 1, c = n % 3 - 1; return Shape(back: Double(r), through: Double(c)) }
    public var about: String { abs(curve) < 0.12 ? (abs(through) < 0.2 ? "Straight" : through > 0 ? "Straight right" : "Straight left") : (curve > 0 ? (curve > 0.7 ? "Slice" : "Fade") : (curve < -0.7 ? "Hook" : "Draw")) }
    /// From an angle to a place on the dial. Nobody is perfectly straight, so the first few degrees do nothing.
    /// How far past the line the push is read, and how far to the side 1, 2 and 3 are drawn, in millimetres.
    public static let past = 9.0, side = 21.0
    /// From a place past the line, sideways from the start, to 1, 2 or 3. A short swing needs less.
    static func reach(_ x: Double, _ pull: Double) -> Double { let k = lerp(0.6, 1, clamp(pull, 0, 1)), d = abs(x) / k; return (x < 0 ? -1 : 1) * clamp((d - 2.0) / 9.8, 0, 1) }
    static func dial(_ a: Double) -> Double { let d = abs(a) * 180 / .pi; return (a < 0 ? -1 : 1) * clamp((d - 3.3) / 21.5, 0, 1) }
}
public struct Stroke: Equatable { public var power: Double, curve: Double, push: Double, tempo: Double, shape = Shape(), pace = 1.0
    /// pace: how fast the push was for its length. Under 1 is too slow and loses power, over `fast` is too quick and gets wild.
    public static let fast = 2.1, wild = 3.1
    /// How much too fast, from 0 to 1.
    public static func rush(_ pace: Double) -> Double { clamp((pace - fast) / (wild - fast), 0, 1) }
}

/// Reads the swing. One finger pulls back, which sets the power, and pushes through where it started, which hits the ball.
/// Where it pulls to and where it pushes to shape the shot. Two fingers aim (sideways) and change club (up and down).
public final class SwingTracker {
    public enum Phase { case ready, back, through }
    public static let full = 40.0          // mm of pull for full power
    public var pad = V2(122, 74), putting = false
    public private(set) var phase = Phase.ready, pull = 0.0, shape = Shape(), finger: V2?, start = V2()
    /// Taken by the game each frame.
    public var stroke: Stroke?, turn = 0.0, clubs = 0, slow = false
    /// The path of this swing, for the meter.
    public private(set) var trail: [V2] = []
    private var id: Int?, top = V2(), deepest = 0.0, past: [(t: Double, p: V2)] = [], topAt = 0.0, pair: (V2, Double)?, blocked = false, axis = 0, moved = V2(), notch = 0.0, crossed: Double?, best = 0.0
    public init() {}

    public func cancel() { phase = .ready; pull = 0; shape = Shape(); deepest = 0; id = nil; finger = nil; past = []; trail = []; crossed = nil; best = 0 }
    /// Call for every trackpad event, with every finger now touching.
    public func update(_ f: [Finger], at now: Double) {
        if f.count >= 2 {       // aiming. Nothing swings until every finger is off again.
            if !blocked { cancel(); blocked = true; pair = nil; axis = 0; moved = V2(); notch = 0 }
            guard f.count == 2 else { pair = nil; return }
            let m = (f[0].pos + f[1].pos) / 2
            if let (was, t) = pair {
                let d = m - was, dt = max(now - t, 0.001); moved += d
                if axis == 0 && max(abs(moved.x), abs(moved.y)) > 3 { axis = abs(moved.x) >= abs(moved.y) ? 1 : 2; if axis == 2 { notch = 0 } }
                if axis == 1 { let v = abs(d.x) / dt; turn += d.x * (putting ? 0.0011 + 0.0016 * smooth(20, 200, v) : 0.0018 + 0.0065 * smooth(20, 220, v)) }
                if axis == 2 { notch += d.y; while notch > 8 { notch -= 8; clubs += 1 }; while notch < -8 { notch += 8; clubs -= 1 } }
            }
            pair = (m, now); return
        }
        pair = nil
        guard let one = f.first else { let was = phase; if was == .through && !blocked { lift(now) }; if !blocked || was != .ready { cancel() }; blocked = false; return }
        if blocked { return }
        if id != one.id { cancel(); id = one.id; start = one.pos; top = one.pos; past = [(now, one.pos)]; finger = one.pos; trail = [one.pos]; return }
        finger = one.pos; past.append((now, one.pos)); past.removeAll { $0.t < now - 0.06 }; if let l = trail.last, hypot(l.x - one.pos.x, l.y - one.pos.y) > 0.4 { trail.append(one.pos) }
        let back = start.y - one.pos.y
        switch phase {
        case .ready:
            // Sliding up first only moves the starting point, so there is always room to pull back.
            if back < 0 { start = one.pos; trail = [one.pos] } else if back > 2.5 { phase = .back; fallthrough }
        case .back:
            if back > deepest { deepest = back; top = one.pos }; if back > deepest - 0.4 { topAt = now }
            pull = clamp(deepest / Self.full, 0, 1); shape = Shape(back: behind)
            if deepest - back > 2.2 {
                // A slow creep forward is changing your mind, not a hit: the power goes down with it.
                let quick = (deepest - back) / max(now - topAt, 0.001) > (putting ? 35 : 70)
                if !quick && now - topAt < 0.08 { return }
                if quick { phase = .through; crossed = nil; best = 0; push(back, one.pos, now) } else { deepest = back; top = one.pos; topAt = now; pull = clamp(deepest / Self.full, 0, 1); if deepest < 1.5 { let p = one.pos; cancel(); id = one.id; start = p; finger = p; trail = [p] } }
            }
        case .through:
            if crossed == nil, speed(now) < 12 && now - (past.first?.t ?? now) > 0.045 { phase = .back; deepest = max(back, 0); top = one.pos; return }      // stopped half way
            push(back, one.pos, now)
        }
    }
    /// On the way through. The ball goes a moment after the line, once it is clear whether the finger went to 1, 2 or 3.
    private func push(_ back: Double, _ p: V2, _ now: Double) {
        shape = Shape(back: behind, through: across(p)); best = max(best, speed(now)); guard back <= 1 else { return }
        if crossed == nil { crossed = now }; if putting || back <= -Shape.past || speed(now) < 60 || now - crossed! > 0.1 { hit(now) }
    }
    /// A finger that stops dead past the line sends no more news, so the game asks now and then.
    public func poll(_ now: Double) { if phase == .through, let c = crossed, now - c > 0.12 { hit(now) } }
    /// Where the finger is, or is heading, just past the line.
    private func across(_ p: V2) -> Double { let y = start.y + Shape.past, d = p - top, x = p.y >= y || d.y < 2 ? p.x : top.x + d.x / d.y * (y - top.y); return Shape.reach(x - start.x, deepest / Self.full) }
    private func speed(_ now: Double) -> Double { guard let a = past.first, let b = past.last, b.t > a.t else { return 0 }; return (b.p.y - a.p.y) / (b.t - a.t) }
    private func angle(_ p: V2) -> Double { let d = p - top; return d.y > 1 ? atan2(d.x, d.y) : 0 }
    /// Which way it was pulled: left is A.
    private var behind: Double { let d = top - start; return deepest > 4 ? Shape.dial(atan2(d.x, max(-d.y, 0.1))) : 0 }
    /// Lifting off early still hits, as long as most of the way was done: a flick.
    private func lift(_ now: Double) { if let p = finger, deepest > 0, crossed != nil || (p.y - top.y) / deepest > 0.45 { hit(now) } }
    private func hit(_ now: Double) {
        guard stroke == nil, id != nil, let p = finger else { return }
        let a = angle(p) * 180 / .pi, v = max(speed(now), best), power = clamp(deepest / Self.full, 0.02, 1), need = 138 + 202 * power
        let dead = 2.4, bent = a > 0 ? max(a - dead, 0) : min(a + dead, 0), tempo = putting ? 1 : clamp(v / need, 0.55, 1)
        slow = tempo < 0.9
        let pace = v / need, rush = putting ? 0 : Stroke.rush(pace); var s = putting ? Shape() : Shape(back: behind, through: across(p)); shape = s
        // A rushed swing goes a little further, and whatever was crooked about it counts for more.
        let lean = clamp(a / 14, -1, 1); s.back = clamp(s.back + rush * (s.back * 0.4 - lean * 0.35), -1.4, 1.4); s.through = clamp(s.through + rush * (s.through * 0.4 + lean * 0.35), -1.4, 1.4)
        stroke = Stroke(power: power * tempo * (1 + 0.08 * rush), curve: s.curve, push: putting ? clamp(bent, -30, 30) * .pi / 180 * 0.14 : s.push, tempo: tempo, shape: shape, pace: pace)
        blocked = true; phase = .ready; id = nil; past = []; crossed = nil; best = 0
    }
}
