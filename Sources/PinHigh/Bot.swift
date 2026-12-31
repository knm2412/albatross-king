import Foundation
import GolfCore

/// A golfer who swings by itself, with pretend fingers on the same swing the player has. `error` is how unsteady its hands are.
final class Bot {
    private var t = 0.0, plan: (power: Double, slant: Double)?, wait = 0.8, r: RNG, now = 100.0; let error: Double, line: Bool; var shape = Shape()
    init(_ seed: Int, error: Double = 0.02, line: Bool = true) { r = RNG(seed); self.error = error; self.line = line }
    func step(_ g: Game, _ dt: Double) {
        now += dt; guard g.phase == .aim, let h = g.hole else { plan = nil; t = 0; g.tracker.update([], at: now); return }; t += dt; if t < wait { return }
        if plan == nil {
            var p = g.advice ?? 1; if g.putting { p = Caddie.putt(h, from: g.ball.p, range: g.range); if line { var best = (99.0, 0.0); for k in -12...12 { var f = Flight(at: g.ball.p); f.hit(Shot(club: g.club, power: p, heading: g.heading + Double(k) * 0.012, range: g.range), on: .green); while f.state.moving { f.step(h) }; let l = f.state == .holed ? 0 : flat(f.p, h.pin); if l < best.0 { best = (l, Double(k) * 0.012) } }; g.turn(by: best.1) } }
            let miss = error > 0.06 && !g.putting && r.next() < error ? 2.0 : 1; g.turn(by: r.next(-1, 1) * error * (g.putting ? 0.22 : 0.34) * miss); plan = (clamp(p * (1 + r.next(-1, 1) * error), 0.03, 1), r.next(-2, 2)); t = wait }
        let q = plan!, u = t - wait, back = q.power * SwingTracker.full, y0 = 55.0, s0 = g.putting ? Shape() : shape == Shape() ? g.hint : shape, bx = 60 + s0.back * back * 0.62, lean = g.putting ? q.slant / 60 : (60 + s0.through * Shape.side - bx) / (back + Shape.past) + q.slant / 60
        if u < 0.1 { g.tracker.update([Finger(id: 1, pos: V2(60, y0))], at: now) } else if u < 0.7 { g.tracker.update([Finger(id: 1, pos: V2(60 + (bx - 60) * (u - 0.1) / 0.6, y0 - back * (u - 0.1) / 0.6))], at: now) } else if u < 0.8 { g.tracker.update([Finger(id: 1, pos: V2(bx, y0 - back))], at: now) } else { let v = g.putting ? 160.0 : 480.0, s = (u - 0.8) * v; g.tracker.update([Finger(id: 1, pos: V2(bx + lean * s, y0 - back + s))], at: now); if s > back + 14 { g.tracker.update([], at: now); t = 0; plan = nil } }
    }
}
