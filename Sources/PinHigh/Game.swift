import AppKit
import Metal
import simd
import GolfCore

/// The colours players can have.
let tints: [F3] = [F3(1.0, 0.80, 0.16), F3(0.20, 0.72, 1.0), F3(1.0, 0.32, 0.28), F3(0.36, 0.90, 0.42), F3(1.0, 0.50, 0.86), F3(1.0, 0.56, 0.14), F3(0.66, 0.50, 1.0), F3(0.94, 0.96, 1.0)]
let remarks = ["Nice shot!", "Ouch!", "So close!", "Your turn!"]

/// Little things that fly: grass, sand, water, confetti.
struct Bits {
    private var all: [(p: F3, v: F3, c: F3, life: Float, s: Float, g: Float)] = [], r = RNG(3)
    mutating func burst(_ p: F3, _ n: Int, _ c: [F3], speed: Float, up: Float, size: Float, life: Float = 0.9, fall: Float = 9.8) { for _ in 0..<n { let a = Float(r.next(0, 6.283)), k = Float(r.next(0.2, 1)) * speed; all.append((p, F3(cos(a) * k, Float(r.next(0.35, 1)) * up, sin(a) * k), c[Int(r.next() * Double(c.count))] * Float(r.next(0.75, 1.1)), Float(r.next(0.6, 1)) * life, Float(r.next(0.6, 1.3)) * size, fall)) } }
    mutating func step(_ dt: Float, _ h: Hole) { for i in all.indices { all[i].v.y -= all[i].g * dt; if all[i].g < 5 { all[i].v *= exp(-1.8 * dt) }; all[i].p += all[i].v * dt; all[i].life -= dt; let y = Float(h.height(Double(all[i].p.x), Double(all[i].p.z))); if all[i].p.y < y { all[i].p.y = y; all[i].v *= 0.2 } }; all.removeAll { $0.life <= 0 } }
    func add(to m: inout Mesh, eye: F3) { for b in all { let f = normalize(b.p - eye), x = normalize(cross(f, F3(0, 1, 0))), y = cross(x, f), a = b.life * 11 + b.p.x * 7, k = max(b.s, simd_distance(b.p, eye) * 0.0014), u = (x * cos(a) + y * sin(a)) * k, w = (y * cos(a) - x * sin(a)) * k; m.style(.glow, b.c, min(b.life * 4, 1)); m.quad(b.p - u - w, b.p + u - w, b.p + u + w, b.p - u + w, [f]) } }
}

/// One round being played, from the first tee to the last cup. It knows nothing about windows.
final class Game {
    enum Phase: Equatable { case loading, intro, aim, fly, rest, watch, board, over }
    let setup: Setup, link: Link?, tracker = SwingTracker(), renderer: Renderer, sound: Sound?
    private(set) var match: Match, phase = Phase.loading, clock = 0.0, since = 0.0, stage: Stage?, cur = 0, ball = Flight(at: V3())
    /// Space is down: anything already in the air, and anybody the Mac plays for, goes four times as fast.
    var fast = false
    /// Where the player wants the ball to land, as a distance, the power that takes, and whether it is being chosen from above.
    private(set) var want: Double?, wantPower = 1.0, planning = false, closeUp = false, pinned = false, above = Camera(), reachMax = 0.0
    /// The last swing against the gold line.
    private(set) var swung: (power: Double, want: Double, pace: Double)?
    /// How the finger went on the last swing, in millimetres from where it started. Empty for a bot.
    private(set) var path: [V2] = []; var cloth = 0
    var club = 0, heading = 0.0, style = Style.normal, range = 10.0, looking = false, power = 0.0
    private(set) var plan: (club: Int, heading: Double, target: V3, power: Double, shape: Shape) = (0, 0, V3(), 1, Shape()), wind = V3(), lie = Surface.tee, callout: (text: String, small: String, color: F3, at: Double)?, says: [Int: (Int, Double)] = [:]
    var helpGrid = true, helpRing = true, tap: ((NSHapticFeedbackManager.FeedbackPattern) -> Void)?, cam = Camera()
    private var coming: [Int: Stage] = [:], making = Set<Int>(), owed = 0.0, trail: [F3] = [], bits = Bits(), ghosts: [Int: (at: F3, to: F3)] = [:], swingBack: Float = 0, through: Float = -1, sent = 0.0, still = 0.0, clubM = float4x4(), clubKind = 0, ring: (V3, Double)?, arc: [F3] = [], roll: [F3] = [], run: [F3] = [], ringKey = "", wantKey = "", start = V3(), waitHole: Int?, notch = 0, first = true, swishing = false, dropped = false
    /// The shape of the last swing.
    private(set) var shape = Shape(), bag: [Int] = []
    /// On other Macs' games everyone plays at once, and this is who plays here.
    let mine: Int?
    var players: [Player] { match.players }
    var hole: Hole? { stage?.hole }
    /// The players nobody holds the trackpad for, and whether to hurry the one whose turn it is.
    private var bots: [Int: Bot] = [:], hurry = false
    var botTurn: Bool { bots[cur] != nil && link == nil && (phase == .aim || phase == .fly || phase == .rest) }
    var putting: Bool { Club.bag[club].putter }
    var shared: Bool { link == nil }

    init(_ s: Setup, _ p: [Player], renderer r: Renderer, sound: Sound?, link: Link? = nil) {
        setup = s; match = Match(s, p); renderer = r; self.sound = sound; self.link = link; mine = link.map { l in p.firstIndex { $0.id == l.me } ?? 0 }; for (i, q) in p.enumerated() where link == nil { if let b = q.bot { bots[i] = Bot(s.seed &+ i * 77, error: Player.skills[min(max(b, 0), 2)].error) } }; load(0)
    }
    private func fetch(_ k: Int) {
        guard k < match.count, coming[k] == nil, making.insert(k).inserted else { return }; let s = setup, d = renderer.device
        DispatchQueue.global(qos: .userInitiated).async { let g = Stage(s.build(k), d); DispatchQueue.main.async { [weak self] in self?.coming[k] = g; self?.making.remove(k) } }
    }
    private func go(_ p: Phase) { phase = p; since = clock }
    private func load(_ k: Int) { waitHole = k; go(.loading); fetch(k) }
    private func arrive(_ k: Int, _ s: Stage) {
        waitHole = nil; stage = s; coming[k] = nil; renderer.show(s); wind = setup.wind(k); bag = setup.bag(k); match.begin(k, tee: s.hole.tee, pin: s.hole.pin); ghosts = [:]; trail = []; callout = nil; fetch(k + 1); first = true
        if !shared { for i in match.players.indices where i != mine && !match.out(i, before: k) { let q = F3(s.hole.on(Double(i) * 0.5 - 1.2, 0.6)); ghosts[i] = (q, q) } }; pick(mine ?? match.next ?? 0); go(.intro); if setup.mode == .bag { say("Short Bag", bag.map { Club.bag[$0].short }.joined(separator: "  ")) } else if setup.mode == .storm { say("\(Int((wind.len * 2.237).rounded())) mph", "Hold on to your hat") }
    }
    /// Gives the ball to a player, with a club and a line to start from.
    private func pick(_ i: Int) {
        guard let h = hole else { return }; cur = i; hurry = false; dropped = false; let t = match.turns[i]; ball = Flight(at: t.ball); ball.wind = wind; ball.bare = !showFlag; lie = t.played ? h.surface(t.ball.x, t.ball.z) : .tee; ground = lie == .tee || lie == .green ? V2() : h.slope(t.ball.x, t.ball.z); plan = Caddie.plan(h, from: t.ball, tee: !t.played || setup.mode == .bullseye, bag: bag, boost: { [unowned self] in self.boost($0) })
        club = plan.club; heading = plan.heading; style = .normal; range = Caddie.range(flat(t.ball, h.pin)); tracker.cancel(); tracker.stroke = nil; tracker.turn = 0; tracker.clubs = 0; trail = []; through = -1; swingBack = 0; looking = false; notch = 0; start = t.ball; want = nil; planning = false; ringKey = ""; swung = nil; path = []; hint = putting ? Shape() : plan.shape; drift = lean(plan.power); if hint.curve == 0, botTurn { heading -= drift }
    }
    private var benched: Bool { mine.map { match.out($0, before: match.hole) } ?? false }
    private func ready() { if benched { go(match.finished ? .board : .watch); return }; go(.aim); if shared && players.count > 1 { say(players[cur].name, match.turns[cur].played ? "" : "On the tee", tints[players[cur].color]) } }
    /// The shot somebody is on: the one being lined up, or the one in the air.
    func shot(_ i: Int) -> Int { let t = match.turns[i], flying = ghosts[i].map { simd_distance($0.at, $0.to) > 0.3 } ?? false; return min(t.strokes + (flying && i != cur ? 0 : 1), match.most) }
    func say(_ t: String, _ small: String = "", _ c: F3 = F3(1, 1, 1)) { callout = (t, small, c, clock) }

    // MARK: numbers for the screen
    var left: Double { ball.inCup ? 0 : hole.map { flat(ball.p, $0.pin) } ?? 0 }
    /// How far the shot in the air has gone.
    var gone: Double { flat(ball.p, start) }
    var climb: Double { hole.map { $0.pin.y - ball.p.y } ?? 0 }
    var share: Double { lie.share(Club.bag[club]) }
    /// The clubs bought on this Mac: a look for each slot. People here play with them, bots and faraway friends do not.
    var kit = [0, 0, 0, 0, 0], earn: ((Int) -> Void)?
    var mortal: Bool { players.indices.contains(cur) && players[cur].bot == nil && (shared || cur == mine) }
    func look(_ c: Int) -> Item { Item(kit[Slot.of(c).rawValue], Slot.of(c)) }
    func boost(_ c: Int) -> Double { mortal && !Club.bag[c].putter ? 1 + look(c).rarity.far : 1 }
    func carry(_ c: Int) -> Double { Club.bag[c].carry * boost(c) }
    private func pay(_ n: Int) -> String { guard mortal, let earn else { return "" }; earn(n); return "+\(n) coins" }
    /// Where on the power scale the caddie would stop, with the club in hand.
    var advice: Double? {
        guard let h = hole, phase == .aim else { return nil }; if want != nil { return wantPower }; if club == plan.club, hint == plan.shape, hint.curve != 0 { return plan.power }; if putting { return min(left / range, 1) }
        let want = (flat(ball.p, plan.target) + (plan.target.y - ball.p.y) * 0.9) * (plan.target == h.pin ? 0.975 : 0.96), p = want / (carry(club) * share * style.share(club)); return p <= 1.02 ? min(p, 1) : nil
    }

    // MARK: things the player does
    func turn(by a: Double) { if phase == .aim { heading += a; if planning { hold() } } }
    func change(_ n: Int) { guard phase == .aim, n != 0 else { return }; let was = club, at = bag.firstIndex(of: club) ?? 0; club = bag[min(max(at + n, 0), bag.count - 1)]; if club != was { let l = line; if !Style.of(club).contains(style) { style = .normal }; sound?.play(.tick); tap?(.alignment); if putting { range = Caddie.range(left) }; if want != nil && (putting || Club.bag[was].putter) { want = nil }; settle(l) } }
    /// Takes a club out of the bag by name.
    func take(_ c: Int) { if let a = bag.firstIndex(of: c), let b = bag.firstIndex(of: club) { change(a - b) } }
    // The shot being planned: straight, or bent round something. The line to where it lands is not the way it starts.
    private(set) var hint = Shape(), drift = 0.0
    var line: Double { heading + drift }
    /// How the ground leans under the ball. A tee is flat.
    private(set) var ground = V2()
    var stance: Stance { Stance(ground, heading) }
    private func lean(_ p: Double) -> Double { guard !putting, hint.curve != 0 || hint.push != 0 || stance.curve != 0 else { return 0 }; let q = land(max(p, 0.2), heading) - ball.p; return remainder(atan2(q.x, -q.z) - heading, 2 * .pi) }
    /// Turns so that the shot lands on this line.
    private func point(_ l: Double) { drift = lean(want != nil ? wantPower : advice ?? 1); heading = l - drift; ringKey = "" }
    /// Plans with another of the nine shots, to the same place.
    func favour(_ s: Shape) { guard phase == .aim, !putting, !botTurn else { return }; let l = line; hint = s; settle(l); say(s.name, s.about) }
    /// How far away the player wants the ball to land. It outlives a club that cannot get there.
    private var goal = 0.0
    /// After another club or shot: the same place as before, with the power that now takes. The spot then stays put until the ground is clicked.
    private func settle(_ l: Double) {
        point(l); if want != nil { let d = goal; for _ in 0..<2 { aim(d); point(l) } } else if planning { spotFirst() }; if planning { hold(); lookDown() }
    }
    private func spotFirst() { let d = putting ? min(left, range) : flat(ball.p, land(clamp(advice ?? 1, 0.03, 1), heading)); want = d; goal = d; wantPower = solve(d) }
    /// Where the shot is meant to land, to come back to.
    var aimed: (line: Double, far: Double)? { planning && want != nil ? (line, goal) : nil }
    func back(_ a: (line: Double, far: Double)) { guard planning, !pinned else { return }; point(a.line); for _ in 0..<2 { aim(a.far); point(a.line) } }
    // The view from above.
    private func land(_ p: Double, _ a: Double) -> V3 {
        guard let h = hole else { return ball.p }; if putting { return ball.p + way(a) * (range * p) }
        var f = Flight(at: ball.p); f.clear = true; f.hit(Shot(club: club, power: p, heading: a + hint.push, curve: hint.curve, style: style, boost: boost(club)), on: lie, slope: ground); var n = 0; while f.state == .air && f.landedAt == nil && n < 1500 { f.step(h); n += 1 }; return f.landedAt ?? f.p
    }
    /// The power that lands this far away along the line, by trying.
    private func solve(_ d: Double) -> Double { if putting { return clamp(d / range, 0.03, 1) }; if flat(land(1, heading), ball.p) <= d { return 1 }; var a = 0.02, b = 1.0; for _ in 0..<14 { let m = (a + b) / 2; if flat(land(m, heading), ball.p) < d { a = m } else { b = m } }; return b }
    func plan(_ on: Bool) { guard on != planning, !on || (phase == .aim && !botTurn && hole != nil) else { return }; planning = on; closeUp = false; pinned = false; ringKey = ""; if on { looking = false; if want == nil { spotFirst() }; lookDown() } }
    /// Down to the landing spot, or back up to see the whole shot.
    func close(_ on: Bool) { guard planning else { return }; closeUp = on; lookDown() }
    /// Sets the power itself. The landing spot stays put after this until the ground is clicked.
    func strength(_ p: Double) { guard planning else { return }; wantPower = clamp(p, 0.04, 1); want = max(flat(land(wantPower, heading), ball.p), 0.1); goal = want!; point(line); hold() }
    func hold() { pinned = true; ringKey = ""; if closeUp { lookDown() } }
    func loosen() { pinned = false }
    /// The white line at 100% power can be hidden when it is in the way. The club still goes just as far.
    var showFull = true
    /// Whether the flag stands in the hole. Without it there is nothing to see from far off, and nothing for the ball to hit.
    var showFlag = true { didSet { ball.bare = !showFlag } }
    private func lookDown() {
        guard let h = hole else { return }; reachMax = putting ? range : flat(land(1, heading), ball.p); let far = max(reachMax * 1.12, min(left, reachMax * 1.35) + (putting ? 0.6 : 14)), d = F3(way(heading)), c = F3(ball.p) + d * Float(far * 0.5), y = Float(h.height(Double(c.x), Double(c.z))), up = Float(far) * 1.42 + (putting ? 1.0 : 6)
        if closeUp, let w = want {      // near enough to place it exactly, far enough to see what is round it
            let q = ball.p + way(line) * w, at = F3(Float(q.x), max(Float(h.height(q.x, q.z)), Float(h.water)), Float(q.z)), high = putting ? min(up * 0.45, 3.4) : min(max(up * 0.30, 26), 95)
            above = Camera(eye: at + F3(0, high, 0) - d * high * 0.22, look: at, fov: 46); return
        }
        above = Camera(eye: F3(c.x, y + up, c.z) - d * up * 0.10, look: F3(c.x, y, c.z), fov: 46)
    }
    /// Slides the close up along, right and ahead, as fast as it is high. Not past the longest shot.
    func pan(_ x: Double, _ y: Double, _ dt: Double) {
        guard planning, closeUp, !pinned, x != 0 || y != 0 else { return }; let d = F3(way(heading)), r = F3(-d.z, 0, d.x), by = (r * Float(x) + d * Float(y)) * (above.eye.y - above.look.y) * Float(dt), to = above.look + by, b = F3(ball.p)
        func far(_ p: F3) -> Float { simd_length(F3(p.x - b.x, 0, p.z - b.z)) }; if far(to) > Float(reachMax) && far(to) > far(above.look) { return }; above.look += by; above.eye += by
    }
    /// Lands the ball under the pointer: from 0 to 1 across the screen and up it. No further than full power goes.
    func place(_ u: Double, _ v: Double, aspect: Double) {
        guard planning, let h = hole else { return }; let f = normalize(above.look - above.eye), r = normalize(cross(f, F3(0, 1, 0))), up = cross(r, f), t = tan(above.fov * .pi / 360), d = f + r * Float((u * 2 - 1) * aspect) * t + up * Float(v * 2 - 1) * t; guard d.y < -0.05 else { return }
        var y = ball.p.y, q = V3(); for _ in 0..<5 { let k = (Double(above.eye.y) - y) / Double(-d.y); q = V3(Double(above.eye.x) + Double(d.x) * k, y, Double(above.eye.z) + Double(d.z) * k); y = h.height(q.x, q.z) }
        let g = q - ball.p; guard hypot(g.x, g.z) > (putting ? 0.05 : 1) else { return }; let l = atan2(g.x, -g.z); heading = l - drift; aim(hypot(g.x, g.z)); point(l)
    }
    private func aim(_ d: Double) { goal = d; want = d; wantPower = solve(d); if wantPower >= 1 { want = min(d, flat(land(1, heading), ball.p)) } else if wantPower < 0.04 { wantPower = 0.04 }; ringKey = "" }
    /// A little further or shorter, for the arrow keys.
    func nudge(_ n: Double) {
        guard phase == .aim, !botTurn, tracker.phase == .ready else { return }; if want == nil { if putting { spotFirst() } else { aim(flat(land(1, heading), ball.p)) } }; guard let w = want else { return }      // from where the ring is
        aim(max(w + n * (putting ? 0.02 : 0.5 * yard), putting ? 0.1 : 2)); hold() }
    /// To the side by the same small step on the ground, however far away the spot is.
    func sidle(_ n: Double) { guard planning, let w = want else { turn(by: n * 0.003); return }; turn(by: n * (putting ? 0.01 : 0.5 * yard) / max(w, putting ? 0.5 : 10)) }
    /// The pointer goes where the ring is, so nothing jumps.
    var target: F3? { want.map { let q = ball.p + way(line) * $0; return F3(Float(q.x), Float(hole?.height(q.x, q.z) ?? 0), Float(q.z)) } }
    func cycle() { guard phase == .aim, !putting, tracker.phase == .ready else { return }; let l = Style.of(club); play(l[((l.firstIndex(of: style) ?? 0) + 1) % l.count]) }
    func play(_ s: Style) { guard phase == .aim, Style.of(club).contains(s) else { return }; let l = line; style = s; settle(l); sound?.play(.click); say(s.name, s.about) }
    /// Space, a click or a tap of a finger moves on when there is nothing to hit.
    func skip() { if botTurn { hurry = true } else if phase == .intro && clock - since > 0.6 { ready() } else if phase == .board && clock - since > 1.2 && link?.role != .guest { onward() } }
    func remark(_ k: Int) { guard let l = link, let m = mine, remarks.indices.contains(k) else { return }; says[players[m].id] = (k, clock); l.send(.say(id: players[m].id, what: k)) }
    private func onward() { if match.hole + 1 < match.count && !match.decided { let k = match.hole + 1; link?.send(.next(k)); load(k) } else { link?.send(.finish); finish() } }
    private func finish() { go(.over); sound?.play(.big, 0.8) }

    /// The club coming down. Asked on every touch, so it does not wait for the next picture.
    func swish() { let down = tracker.phase == .through || tracker.stroke != nil; if down, !swishing, !putting, phase == .aim { sound?.play(.swing, 0.15 + 0.35 * (tracker.stroke?.power ?? tracker.pull)) }; swishing = down }
    func shoot(_ s: Stroke) {
        guard phase == .aim, let h = hole else { return }; let line = advice; power = s.power; shape = s.shape; start = ball.p; path = botTurn ? [] : tracker.trail.map { $0 - tracker.start }; let c = Club.bag[club]
        ball.hit(Shot(club: club, power: s.power, heading: heading + s.push * (c.putter && mortal ? 1 - look(club).rarity.steady : 1), curve: s.curve, style: style, range: range, boost: boost(club)), on: lie, slope: ground); trail = [F3(ball.p)]; through = 0; owed = 0; go(.fly); tap?(.levelChange)
        if c.putter { sound?.play(.putt, 0.35 + s.power * 0.6) } else { sound?.play(Sound.hit(wood: club < 3, side: s.shape.column, perfect: abs(s.power - (line ?? 1)) < 0.025), 0.45 + 0.55 * s.power)
            if lie == .sand || lie == .waste { sound?.play(.sand, 0.9); bits.burst(F3(start), 60, [sandy], speed: 1.8, up: 4.2, size: 0.012) } else if club > 2 { bits.burst(F3(start), 26, [F3(0.33, 0.52, 0.18), F3(0.24, 0.38, 0.12), F3(0.34, 0.24, 0.14)], speed: 1.5, up: 3.2, size: 0.014) } }
        if !botTurn {     // against the gold line, or full power when the target is out of reach
            let w = line ?? 1, d = s.power - w, n = Int((abs(d) * 100).rounded()); swung = (s.power, w, s.pace)
            if tracker.slow && d < -0.03 { say("Too slow", "\(n)% short. Push through faster", F3(1, 0.62, 0.35)) } else if !putting, Stroke.rush(s.pace) > 0.05 { say("Too fast", (n <= 2 ? "" : "\(n)% \(d > 0 ? "too much" : "short").  ") + "Fast swings go wild", F3(1, 0.42, 0.32)) } else if n <= 2 { say("Perfect", "\(Int((s.power * 100).rounded()))% power", F3(0.6, 1, 0.5)) } else if d > 0 { say("Overswing", "\(n)% too much", F3(1, 0.42, 0.32)) } else { say("Underswing", "\(n)% short", F3(1, 0.62, 0.35)) }
        }; planning = false; want = nil; _ = h
    }
    private var sandy: F3 { hole?.theme == .desert ? F3(0.88, 0.70, 0.50) : F3(0.93, 0.86, 0.72) }

    // MARK: news from other Macs
    func heard(_ m: Message) {
        func who(_ id: Int) -> Int? { let i = players.firstIndex { $0.id == id }; return i == mine ? nil : i }
        switch m {
        case .ball(let id, let k, let x, let y, let z, let state, let n): guard let i = who(id), k == match.hole, !match.out(i, before: k), let h = hole, abs(x) < 3000, abs(y) < 500, abs(z) < 3000 else { return }; let q = F3(Float(x), Float(y), Float(z)); if let g = ghosts[i], simd_distance(g.at, q) < 60 { ghosts[i]!.to = q } else { ghosts[i] = (q, q) }; match.watch(i, ball: V3(x, y, z), pin: h.pin, strokes: min(max(n, 0), 20), rest: !state.moving)
        case .done(let id, let k, let s, let l): guard let i = who(id), k == match.hole || k == match.hole + 1 else { return }; match.record(i, k, s, l); if k == match.hole { let done = l == 0 || setup.mode == .speed, t = setup.mode.landing ? match.result(i, k) : done ? Match.term(s, match.par) : "picks up"; if callout == nil || clock - callout!.at > 1.5 { say(players[i].name, t, tints[players[i].color]) }; if done && !setup.mode.landing && s < match.par { sound?.play(.cheer, 0.6) } }
        case .say(let id, let k): if let i = players.firstIndex(where: { $0.id == id }), remarks.indices.contains(k) { says[players[i].id] = (k, clock); sound?.play(.click) }
        case .left(let id): if let i = players.firstIndex(where: { $0.id == id }) { match.players[i].gone = true; ghosts[i] = nil; say(players[i].name, "has left") }
        case .next(let k): if link?.role == .guest, k == match.hole + 1, k < match.count { load(k) }
        case .finish: if link?.role == .guest, match.hole == match.count - 1 || match.decided { finish() }
        default: break
        }
    }

    // MARK: every frame
    func step(_ dt: Double) { for k in 0..<5 { let more = (hurry && botTurn) || (fast && k < 4 && rushed); if k > 0 && !more { break }; once(dt) } }
    /// Whether there is anything Space can speed up.
    var rushed: Bool { botTurn || phase == .fly || phase == .rest }
    private func once(_ dt: Double) {
        clock += dt; for (k, v) in says where clock - v.1 > 3 { says[k] = nil }
        if phase == .loading { if let k = waitHole, let s = coming[k] { arrive(k, s) } else { return } }
        guard let h = hole else { return }; tracker.putting = putting
        for (i, g) in ghosts { ghosts[i]!.at = g.at + (g.to - g.at) * easing(link?.far == true ? 7 : 11, Float(dt)) }
        switch phase {
        case .intro: if clock - since > 5.2 { ready() }; if tracker.stroke != nil { tracker.stroke = nil }
        case .aim:
            if let b = bots[cur] { b.step(self, dt) }
            if setup.mode == .speed { match.tick(cur, dt) }; heading += tracker.turn; let n = tracker.clubs; tracker.turn = 0; tracker.clubs = 0; if n != 0 { change(n) }
            let k = Int(tracker.pull * 20); if tracker.phase == .back && k != notch { if k % 5 == 0 && k > notch { tap?(.alignment) }; notch = k }
            swish()
            if let s = tracker.stroke { tracker.stroke = nil; shoot(s) }
        case .fly: fly(dt, h)
        case .rest: if clock - since > (ball.state == .holed ? 2.3 : putting ? 0.8 : 1.5) { settle(h) }
        case .watch: if match.finished { board() }
        case .board: if clock - since > (shared ? 14 : 8) && link?.role != .guest { onward() }
        default: break
        }
        if phase != .aim { tracker.turn = 0; tracker.clubs = 0; tracker.stroke = nil }
        bits.step(Float(dt), h); moveClub(Float(dt)); moveCamera(Float(dt), h); aimRing(h)
        // Others see this ball about 20 times a second while it moves, and now and then when it does not.
        if let l = link, let m = mine, phase != .board, phase != .over, clock - sent > (ball.state.moving ? (l.far ? 0.12 : 0.05) : 1), !benched { _ = m; shareBall() }
    }
    func shareBall() { guard let l = link, let m = mine else { return }; sent = clock; let t = match.turns[m]; l.send(.ball(id: players[m].id, hole: match.hole, x: ball.p.x, y: ball.p.y, z: ball.p.z, state: ball.state, strokes: t.strokes + (phase == .fly || phase == .rest ? 1 : 0))) }
    private func fly(_ dt: Double, _ h: Hole) {
        owed += min(dt, 0.1) * (ball.inCup && !hurry && !fast ? 0.62 : 1); while owed >= Flight.dt && ball.state.moving {
            owed -= Flight.dt; ball.step(h); let p = F3(ball.p)
            for e in ball.events { switch e {
                case .bounce(let s, let v): if s == .sand || s == .waste { sound?.play(.sand, v / 14); bits.burst(p, Int(v * 2.2), [sandy], speed: 1.3, up: Float(v) * 0.16, size: 0.016) } else { sound?.play(.bounce, v / 16); if v > 6 && s != .green { bits.burst(p, 10, [F3(0.33, 0.52, 0.18), F3(0.24, 0.38, 0.12)], speed: 1, up: 2, size: 0.014) } }
                case .splash: sound?.play(.splash); bits.burst(p, 110, [F3(0.90, 0.96, 1), F3(0.70, 0.86, 0.94)], speed: 2.4, up: 7.5, size: 0.035, life: 1.3)
                case .leaves: sound?.play(.leaves, 0.8); bits.burst(p, 14, [F3(0.36, 0.52, 0.18), F3(0.50, 0.60, 0.22)], speed: 1.2, up: 1, size: 0.05, life: 1.8, fall: 2)
                case .wood: sound?.play(.wood); case .pin: sound?.play(.pin); say("Off the stick!"); case .lip: sound?.play(.lip, 0.25); say("Lipped out", "", F3(1, 0.8, 0.5)); case .drop: if !dropped { dropped = true; sound?.play(.cup) }; case .holed: break
            } }
            if !ball.inCup, ball.state != .holed, let l = trail.last, simd_distance(l, p) > (putting ? 0.05 : 0.7) { trail.append(p) }
        }
        if !ball.state.moving { rested(h) }
    }
    private func rested(_ h: Hole) {
        go(.rest); let n = match.turns[cur].strokes + 1, far = flat(ball.p, start)
        switch ball.state {
        case .holed: let d = n - match.par, paid = pay(Shop.coins(strokes: n, par: match.par)); say(setup.mode.landing || n == 1 ? "Hole in One!" : Match.term(n, match.par), [n == 1 ? "" : "\(n) strokes", paid].filter { !$0.isEmpty }.joined(separator: "   "), d < 0 ? F3(1, 0.82, 0.25) : F3(1, 1, 1)); if d < 0 { sound?.play(d < -1 || n == 1 ? .big : .cheer); bits.burst(F3(h.pin) + F3(0, 0.3, 0), 160, tints, speed: 3.4, up: 8, size: 0.035, life: 3.2, fall: 3.2) } else { sound?.play(.cheer, d == 0 ? 0.55 : 0.25) }
        case .water: say("Splash", setup.mode.landing ? "" : "+1 stroke", F3(0.45, 0.80, 1)); sound?.play(.aww); case .out: say("Out of Bounds", setup.mode.landing ? "" : "+1 stroke", F3(1, 0.5, 0.4)); sound?.play(.aww)
        default:
            let s = h.surface(ball.p.x, ball.p.z), l = flat(ball.p, h.pin)
            if putting { if l < 0.5 { say("So close", feet(l)); sound?.play(.aww, 0.6) } else { callout = nil } }
            else if setup.mode == .bullseye { let p = Setup.rings.first { l <= $0.metres }?.points ?? 0; say(p > 0 ? "+\(p)" : "Miss", feet(l), p > 0 ? F3(1, 0.82, 0.25) : F3(1, 1, 1)); sound?.play(p >= 50 ? .big : p > 0 ? .cheer : .aww, 0.8) }
            else if setup.mode == .drive { let ok = counts(s); say("\(Int((far / yard).rounded())) yards", ok ? "" : s.name + ", no good", ok ? F3(1, 0.82, 0.25) : F3(1, 0.5, 0.4)); sound?.play(ok ? (far > 245 ? .big : .cheer) : .aww, 0.8) }
            else if setup.mode == .closest { say(feet(l), "to the pin", F3(1, 0.82, 0.25)); sound?.play(l < 5 ? .cheer : .aww, 0.8) }
            else if s == .green && lie != .green { say(l < 2 ? "Stiff!" : "On the Green", feet(l) + " left", F3(0.6, 1, 0.5)); if l < 5 { sound?.play(.cheer, 0.7) } }
            else if lie == .tee || club < 3 { say("\(Int((far / yard).rounded())) yards", s.name) } else { say(s.name, "\(Int((l / yard).rounded())) yards left") }
        }
    }
    /// Long Drive only takes the short grass.
    private func counts(_ s: Surface) -> Bool { [.fairway, .green, .fringe, .tee].contains(s) }
    /// The ball has stopped and everyone has seen it: write it down and pass the turn.
    private func settle(_ h: Hole) {
        let holed = ball.state == .holed, off = ball.state == .water || ball.state == .out, at = off ? ball.drop(h) : ball.p; match.played(cur, ball: at, pin: h.pin, holed: holed, penalty: off ? 1 : 0, off: off, drive: counts(h.surface(at.x, at.z)) ? flat(at, h.tee) : 0); if setup.mode == .bullseye { match.place(cur, h.tee) }; let t = match.turns[cur]
        if let l = link, let m = mine { if t.done { ghosts[m] = nil; l.send(.done(id: players[m].id, hole: match.hole, strokes: match.card[m][match.hole] ?? t.strokes, left: match.near[m][match.hole] ?? 0)); if !holed && !setup.mode.landing { say("Pick it up", "That's enough on this one") }; if match.finished { board() } else { go(.watch) } } else { pick(m); go(.aim) }; return }
        if t.done && !holed && !setup.mode.landing { say("Pick it up", "That's enough on this one") }
        if let n = match.next { let same = n == cur; pick(n); if same { go(.aim) } else { first = true; ready() } } else { board() }
    }
    private func board() { go(.board); looking = false; guard players.count > 1 else { return }; let k = match.hole
        switch setup.mode {
        case .stroke, .bag, .storm, .points, .speed: break
        case .knockout: if let i = players.indices.first(where: { match.out($0, before: k + 1) && !match.out($0, before: k) }) { say(players[i].name, "is out", tints[players[i].color]); sound?.play(.aww) } else { say("Nobody out", "The worst score was a tie") }
        default: if let w = match.winner(k) { say(players[w].name, (setup.mode == .skins ? (match.stake(k) > 1 ? "takes \(match.stake(k)) skins" : "takes the skin") : setup.mode == .closest ? "is closest" : setup.mode == .drive ? "hit it longest" : match.stake(k) > 1 ? "wins \(match.stake(k)) holes" : "wins the hole") + (match.tally(w).map { ", \($0)" } ?? ""), tints[players[w].color]) } else { say("Tied", match.carries && k + 1 < match.count ? "The next hole is worth \(match.stake(k + 1))" : "") } }
    }

    // MARK: what it looks like
    private func moveClub(_ dt: Float) {
        guard phase == .aim || through >= 0 else { return }; let full: Float = putting ? 0.42 : 1.9; var want: Float = 0
        if phase == .aim { let start = tracker.start.y, y = tracker.finger?.y ?? start; want = tracker.phase == .ready ? 0 : Float(clamp((start - y) / SwingTracker.full, -0.1, 1)) * full; swingBack += (want - swingBack) * easing(30, dt) }
        else { through += dt; swingBack = -(putting ? 0.5 * Float(max(power, 0.25)) : 2.3) * (1 - exp(-through * (putting ? 5 : 11))) }
        let k = Club.bag[club]; clubKind = k.putter ? 4 : club == 0 ? 0 : club < 3 ? 1 : club < 9 ? 2 : 3
        let base = phase == .aim ? F3(ball.p) : F3(start), axis = normalize(cross(Gear.heel - Gear.pivot, F3(0, 0, -1))); clubM = move(base) * GolfTurn(-Float(phase == .aim ? heading : heading), F3(0, 1, 0)) * move(Gear.pivot) * GolfTurn(-swingBack, axis) * move(-Gear.pivot)
    }
    private func aimRing(_ h: Hole) {
        guard phase == .aim else { ring = nil; arc = []; roll = []; ringKey = ""; return }
        if putting {        // the way the ball will roll, slope and all, as far as an eye can read it
            let p = tracker.phase == .ready ? (want != nil ? wantPower : min(left / range, 1)) : max(tracker.pull, 0.02), key = "p \(Int(p * 200)) \(Int(heading * 4000)) \(ball.p.x) \(ball.p.z)"; ring = nil; arc = []; guard key != ringKey else { return }; ringKey = key
            var f = Flight(at: ball.p); f.hit(Shot(club: club, power: p, heading: heading, range: range), on: lie); var P = [F3(ball.p)], n = 0; let most = max(range * p * 0.62, 1.2); while f.state == .roll && n < 1400 && flat(f.p, ball.p) < most { f.step(h); n += 1; if simd_distance(P.last!, F3(f.p)) > 0.16 { P.append(F3(f.p)) } }; roll = P; return
        }
        roll = []; if want != nil && tracker.phase == .ready { let k = "w \(club) \(style) \(heading)"; if wantKey != k { wantKey = k; wantPower = max(solve(want!), 0.04) } }; guard helpRing || planning else { ring = nil; arc = []; ringKey = ""; return }
        // While the finger is back, pushing through along the same line is what comes naturally.
        let s = tracker.phase == .ready ? hint : tracker.phase == .back ? Shape(back: tracker.shape.back, through: -tracker.shape.back) : tracker.shape
        let p = tracker.phase == .ready ? (want != nil ? wantPower : 1.0) : max(tracker.pull, 0.03), key = "\(planning) \(Int(s.back * 40)) \(Int(s.through * 40)) \(club) \(style) \(Int(p * 200)) \(Int(heading * 2000)) \(ball.p.x)"; guard key != ringKey else { return }; ringKey = key
        var f = Flight(at: ball.p); f.hit(Shot(club: club, power: p, heading: heading + s.push, curve: s.curve, style: style, boost: boost(club)), on: lie, slope: ground); f.bare = !showFlag; var n = 0; arc = []; while f.state == .air && f.landedAt == nil && n < 1500 { f.step(h); n += 1; if n % 14 == 0 { arc.append(F3(f.p)) } }; if tracker.phase == .ready && !planning { arc = [] }; let q = f.landedAt ?? f.p; ring = (h.on(q.x, q.z), p)
        // From there it bounces and rolls on until it lies still.
        func low(_ p: V3) -> F3 { F3(Float(p.x), max(Float(h.height(p.x, p.z)), Float(h.water)), Float(p.z)) }
        run = [low(q)]; n = 0; while f.state.moving && n < 5000 { f.step(h); n += 1; let g = low(f.p); if simd_distance(run.last!, g) > 0.4 { run.append(g) } }; run.append(low(f.p))
    }
    /// Where the camera stands behind a ball.
    private func behind(_ p: V3, _ a: Double, _ h: Hole, putt: Bool) -> Camera {
        let d = F3(way(a)), r = F3(-d.z, 0, d.x), b = F3(p); var c = Camera()
        if putt { let l = Float(flat(p, h.pin)), k = min(max(l * 0.16, 1.4), 3.4); c = Camera(eye: b - d * (k + 0.4) + r * 0.18 + F3(0, 0.72 + k * 0.30, 0), look: b + d * min(max(l * 0.32, 0.9), 2.7), fov: 48) } else { c = Camera(eye: b - d * 2.75 + r * 0.34 + F3(0, 1.30, 0), look: b + d * 14 + r * 0.1 + F3(0, -0.42, 0), fov: 52) }
        c.eye.y = max(c.eye.y, Float(h.height(Double(c.eye.x), Double(c.eye.z))) + 0.45); return c
    }
    private func moveCamera(_ dt: Float, _ h: Hole) {
        var to = cam, k: Float = 5, kl: Float = 7; let t = clock - since
        switch phase {
        case .intro:
            // Starts over the green and flies back to the tee.
            let u = smooth(1.3, 4.9, t), pin = F3(h.pin), s = lerp(h.length - 26, -2, u), here = F3(h.point(at: max(s, 0))), ahead = F3(h.point(at: min(max(s, 0) + 60, h.length))), high = Float(lerp(9, 17, sin(u * .pi)) + (1 - u) * 2), side = Float((1 - u) * 14 * sin(t * 0.25 + 0.6)), d = normalize(pin - here + F3(0, 0, -0.01)); var eye = here + F3(side * -d.z, high, side * d.x); eye.y = max(eye.y, Float(h.height(Double(eye.x), Double(eye.z))) + 6); let a = behind(ball.p, heading, h, putt: false), e = Float(smooth(3.6, 5.1, t))
            cam = Camera(eye: mix3(eye, a.eye, e), look: mix3(mix3(ahead, pin, Float(1 - u * 0.4)), a.look, e), fov: mixf(48, a.fov, e)); return
        case .aim:
            if planning { to = above; k = 7; kl = 9 } else if looking { let d = F3(way(heading)), q = putting ? F3(h.pin) : F3(ring?.0 ?? plan.target); to = Camera(eye: q - d * (putting ? 5 : 48) + F3(0, putting ? 3.2 : 24, 0), look: q + d * (putting ? 0 : 6), fov: 50); k = 4 } else { to = behind(ball.p, heading, h, putt: putting); k = 9; kl = 9 }
            if first { cam = to; first = false; return }
        case .fly, .rest:
            let p = F3(ball.p), pin = F3(h.pin), near = Float(flat(ball.p, h.pin)), slow = ball.v.len < 2.4
            // Close to the cup: right down beside it, to watch the ball go round and in.
            if ball.inCup || ball.state == .holed || (putting && near < 0.75 && slow && phase == .fly) { var d = F3(pin.x - cam.eye.x, 0, pin.z - cam.eye.z); d = simd_length(d) > 0.05 ? normalize(d) : F3(way(heading)); let gone = ball.inCup || ball.state == .holed; to.eye = pin - d * (gone ? 0.42 : 0.62) + F3(0, gone ? 0.86 : 0.66, 0); to.look = mix3(pin, F3(p.x, pin.y, p.z), 0.35); to.fov = 40; k = ball.inCup || ball.state == .holed ? 5.5 : 4; kl = 7 }
            else if putting { let l = simd_distance(p, F3(start)); to = cam; let b = behind(start, heading, h, putt: true); to.eye = b.eye + (p - F3(start)) * min(0.75, l * 0.12); to.look = mix3(p, F3(h.pin), 0.35); k = 2.5; kl = 4 }
            else { var v = F3(Float(ball.v.x), 0, Float(ball.v.z)); if simd_length(v) < 0.6 || ball.state != .air { v = p - F3(start); v.y = 0 }; let along = simd_length(v) > 0.3 ? normalize(v) : F3(way(heading)), d = normalize(mix3(F3(way(heading)), along, ball.landedAt != nil ? 0.6 : 0.22)), high = p.y - Float(h.height(Double(p.x), Double(p.z))), landed = ball.landedAt != nil, back: Float = landed ? 6.5 : 11
                to.eye = p - d * back + F3(0, landed ? 2.6 : 2.4 - min(high * 0.10, 3), 0); to.look = p + d * (landed ? 1.2 : 2) + F3(0, landed ? 0.2 : -min(high * 0.12, 5), 0); to.fov = 52; k = landed ? 2.6 : min(0.55 + Float(clock - since) * 1.5, 3.4); kl = 9; if phase == .rest { k = 1.4 } }
        case .watch: if let i = match.players.indices.first(where: { !match.turns[$0].done && !match.players[$0].gone && $0 != mine }), let g = ghosts[i] { let d = normalize(F3(h.pin) - g.at + F3(0, 0, -0.01)), f = normalize(F3(d.x, 0, d.z)); to = Camera(eye: g.at - f * 7 + F3(0, 3, 0), look: g.at + f * 3, fov: 50); k = 2.2; kl = 4 } else { fallthrough }
        case .board, .over: let a = Float(clock) * 0.12, p = F3(h.pin); to = Camera(eye: p + F3(sin(a) * 15, 6.5, cos(a) * 15), look: p + F3(0, 0.8, 0), fov: 48); k = 1.6; kl = 2.5
        case .loading: return
        }
        cam.eye += (to.eye - cam.eye) * easing(k, dt); cam.look += (to.look - cam.look) * easing(kl, dt); cam.fov += (to.fov - cam.fov) * easing(4, dt)
        cam.eye.y = max(cam.eye.y, max(Float(h.height(Double(cam.eye.x), Double(cam.eye.z))), Float(h.water)) + 0.35)
    }
    /// A line on the ground, `w` wide, as thin strips that follow it.
    private func strip(_ m: inout Mesh, _ P: [F3], _ w: Float, up: Float = 0.015) { guard P.count > 1 else { return }; for i in 0..<(P.count - 1) { let a = P[i], b = P[i + 1], d = b - a, s = normalize(F3(-d.z, 0, d.x) + F3(1e-6, 0, 0)), l = F3(0, up, 0), wa = max(w, simd_distance(a, cam.eye) * 0.0016), wb = max(w, simd_distance(b, cam.eye) * 0.0016); m.quad(a - s * wa + l, a + s * wa + l, b + s * wb + l, b - s * wb + l, [F3(0, 1, 0)]) } }
    func frame() -> Frame {
        var f = Frame(); f.camera = cam; f.time = Float(clock); f.wind = F3(wind); f.focus = F3(ball.p); f.cloth = cloth; f.flag = showFlag && !(putting && phase != .intro && left < 6 && phase != .board); guard let h = hole else { return f }
        for (i, g) in ghosts where i != mine { f.balls.append((g.at, tints[players[i].color])) }
        if shared { for i in players.indices where i != cur && match.turns[i].played && !match.turns[i].done { f.balls.append((F3(match.turns[i].ball), tints[players[i].color])) } }
        if phase != .watch && phase != .board && phase != .over && !(ball.state == .water) { f.balls.append((F3(ball.p), F3(1, 1, 1))) }
        if planning { f.blades = false; f.focus = F3(ball.p) }; if (phase == .aim && !looking && !planning) || (through >= 0 && through < (putting ? 1.2 : 0.35)) { f.club = (clubKind, mortal ? look(club).look : 0, clubM); if phase != .aim { f.focus = F3(start) } }
        f.grid = helpGrid && putting && !ball.inCup && !(phase == .fly && left < 0.75) && (phase == .aim || phase == .fly) ? Float(min((clock - (phase == .aim ? since : 0)) * 2, 1)) : 0
        var m = Mesh(); let c = tints[players[cur].color], eye = cam.eye
        if phase == .aim && !putting, let (q, _) = ring {        // where a straight shot lands
            let r = max(2.2, simd_distance(F3(q), eye) * 0.016); for (k, w, a) in [(r, r * 0.09, Float(0.95)), (r * 0.18, r * 0.09, 0.95)] { m.style(.glow, c, a); let n = 40; strip(&m, (0...n).map { let a = Float($0) / Float(n) * 2 * .pi, x = q.x + Double(cos(a) * k), z = q.z + Double(sin(a) * k); return F3(Float(x), max(Float(h.height(x, z)), Float(h.water)), Float(z)) }, w, up: 0.12) }
            // and the way it bounces and rolls from there, with a dot where it stops
            let end = run.last ?? F3(q), w = max(0.10, simd_distance(end, eye) * 0.0022); if run.count > 2 { m.style(.glow, c, 0.8); strip(&m, run, w, up: 0.14) }
            m.style(.glow, F3(1, 1, 1), 0.95); let e = w * 2.8; for (k, t) in [(e, w * 0.7), (w * 0.5, w)] { strip(&m, (0...24).map { let a = Float($0) / 24 * 2 * .pi; return end + F3(cos(a) * k, 0, sin(a) * k) }, t, up: 0.16) }
        }
        if planning, !putting, showFull {      // as far as this club goes
            let a0 = heading; m.style(.glow, F3(1, 1, 1), 0.5); strip(&m, (-24...24).map { let q = ball.p + way(a0 + Double($0) * 0.02) * reachMax; return F3(Float(q.x), max(Float(h.height(q.x, q.z)), Float(h.water)), Float(q.z)) }, 0.4, up: 0.3)
        }
        if phase == .aim && putting {       // the line, as long as the putt would roll on flat grass
            let n = roll.count; if n > 1 { for i in 0..<(n - 1) { let k = Float(i) / Float(n); m.style(.glow, mix3(F3(1, 1, 1), c, 0.55), (tracker.phase == .ready ? 0.75 : 1) * (1 - k * k)); strip(&m, [roll[i], roll[i + 1]], 0.016 * (1 - 0.35 * k), up: 0.010) } }
        }
        if phase == .aim, arc.count > 2 {       // the flight this swing would give
            for i in 0..<(arc.count - 1) where i % 2 == 0 { let a = arc[i], b = arc[i + 1], s = normalize(cross(b - a, a - eye) + F3(1e-6, 0, 0)), w = max(0.012, simd_distance(a, eye) * 0.0013); m.style(.glow, c, 0.75); m.quad(a - s * w, a + s * w, b + s * w, b - s * w, [F3(0, 1, 0)]) }
        }
        if setup.mode == .bullseye, phase != .loading {
            let cols = [F3(1, 0.25, 0.18), F3(1, 0.80, 0.20), F3(0.25, 0.70, 1), F3(0.95, 0.97, 1)]; for (k, r) in Setup.rings.enumerated() { let n = 64, far = simd_distance(F3(h.pin), eye); m.style(.glow, cols[k], 0.85); strip(&m, (0...n).map { let a = Double($0) / Double(n) * 2 * .pi, x = h.pin.x + cos(a) * r.metres, z = h.pin.z + sin(a) * r.metres; return F3(Float(x), max(Float(h.height(x, z)), Float(h.water)), Float(z)) }, max(0.10, far * 0.0014), up: 0.05) }
        }
        if phase == .fly || phase == .rest, trail.count > 1 {        // the way the ball went
            let n = trail.count; for i in 0..<(n - 1) { let a = trail[i], b = trail[i + 1], s = normalize(cross(b - a, a - eye) + F3(1e-6, 0, 0)), k = Float(i) / Float(n), w = max(putting ? 0.010 : 0.012, simd_distance(a, eye) * 0.0014); m.style(.glow, mix3(c, F3(1, 1, 1), 0.25 * k), (0.04 + 0.80 * k * k) * (phase == .rest ? 0.6 : 1)); m.quad(a - s * w, a + s * w, b + s * w, b - s * w, [F3(0, 1, 0)]) }
        }
        for b in f.balls.dropLast(phase == .aim || phase == .fly ? 1 : 0) where simd_distance(b.p, eye) > 1 { m.style(.glow, b.c, 0.9); let r = max(0.09, simd_distance(b.p, eye) * 0.008); strip(&m, (0...20).map { let a = Float($0) / 20 * 2 * .pi; return b.p + F3(cos(a) * r, 0.01, sin(a) * r) }, r * 0.14) }
        bits.add(to: &m, eye: eye); f.lines = m.v; return f
    }
    /// Where a place in the world is on the screen, from 0 to 1, if it is in front of the camera.
    func spot(_ p: F3, aspect: Float, from c: Camera? = nil) -> F2? { let cam = c ?? self.cam; let f = normalize(cam.look - cam.eye), r = normalize(cross(f, F3(0, 1, 0))), u = cross(r, f), d = p - cam.eye, z = dot(d, f); guard z > 0.3 else { return nil }; let t = tan(cam.fov * .pi / 360); return F2(dot(d, r) / z / t / aspect * 0.5 + 0.5, dot(d, u) / z / t * 0.5 + 0.5) }
    var ringSpot: V3? { ring?.0 }
    var others: [(i: Int, at: F3, to: F3)] { ghosts.filter { $0.key != mine }.map { ($0.key, $0.value.at, $0.value.to) }.sorted { $0.0 < $1.0 } }
}
func GolfTurn(_ a: Float, _ axis: F3) -> float4x4 { float4x4(simd_quatf(angle: a, axis: axis)) }
func feet(_ m: Double) -> String { Match.feet(m) }
