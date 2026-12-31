import Foundation
import GolfCore

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL  \(what)") } }

/// Plays one shot to its end.
func play(_ f: inout Flight, _ s: Shot, _ h: Hole) { f.hit(s, on: h.surface(f.p.x, f.p.z)); while f.state.moving { f.step(h) } }
/// Plays a hole as the caddie says, with hands that are off by `error`.
func round(_ h: Hole, error: Double, wind: V3, _ r: inout RNG) -> (strokes: Int, putts: Int, wet: Int) {
    var f = Flight(at: h.tee), n = 0, putts = 0, wet = 0; f.wind = wind
    while n < 14 {
        let plan = Caddie.plan(h, from: f.p, tee: n == 0); var s = Shot(club: plan.club, power: plan.power, heading: plan.heading + plan.shape.push, curve: plan.shape.curve)
        if Club.bag[plan.club].putter {
            putts += 1; s.range = Caddie.range(flat(f.p, h.pin)); s.power = Caddie.putt(h, from: f.p, range: s.range)
            // Reads the break by trying a few lines, as a player does by eye.
            var best = (99.0, s.heading); for k in -14...14 { var q = s, g = f; q.heading += Double(k) * 0.012; play(&g, q, h); let l = g.state == .holed ? 0 : flat(g.p, h.pin); if l < best.0 || (l == best.0 && abs(k) < 3) { best = (l, q.heading) } }; s.heading = best.1
            s.power *= 1 + r.next(-1, 1) * error; s.heading += r.next(-1, 1) * error * 0.25
        } else { s.power = clamp(s.power * (1 + r.next(-1, 1) * error), 0.02, 1); s.heading += r.next(-1, 1) * error * 0.4; s.curve += r.next(-1, 1) * error * 3 }
        play(&f, s, h); n += 1
        if f.state == .holed { return (n, putts, wet) }
        if f.state == .water || f.state == .out { n += 1; wet += 1; let d = f.drop(h); let w = f.wind; f = Flight(at: d); f.wind = w }
    }
    return (n, putts, wet)
}

let only = CommandLine.arguments.dropFirst().first
if only == nil || only == "clubs" {
    let h = Hole(Course.practice.holes[0], .park)
    for (i, c) in Club.bag.enumerated() where !c.putter {
        // Off a high tee over nothing: the carry and the bend of a full and a half shot.
        var out: [String] = []
        for (p, curve) in [(1.0, 0.0), (0.5, 0.0), (1.0, 1.0), (1.0, 0.5)] { var f = Flight(at: h.tee); play(&f, Shot(club: i, power: p, curve: curve), h); let l = f.landedAt ?? f.p; out.append(String(format: "%3.0f yd carry, %3.0f total, %+4.0f side, top %2.0f m", -l.z / yard, -f.p.z / yard, l.x / yard, f.apex - h.tee.y)); if curve == 0 && p == 1 { check(abs(-l.z - c.carry) < c.carry * 0.12 + 6, "\(c.name) carries about \(Int(c.carry / yard)) yd, got \(Int(-l.z / yard))") }; if curve == 1 { check(l.x > 2.5, "\(c.name) bends right") } }
        print(c.short, out.joined(separator: " | "))
    }
    // Bought clubs hit exactly as much farther as they say, and plain ones are untouched.
    for (i, c) in Club.bag.enumerated() where !c.putter { func far(_ b: Double) -> Double { var f = Flight(at: h.tee); f.hit(Shot(club: i, boost: b), on: .tee); while f.state == .air && f.landedAt == nil { f.step(h) }; return hypot((f.landedAt ?? f.p).x - h.tee.x, (f.landedAt ?? f.p).z - h.tee.z) }; let plain = far(1); for r in [Rarity.common, .rare, .epic, .legendary] { let k = far(1 + r.far) / plain; check(abs(k - 1 - r.far) < 0.015, "\(c.name) \(r.name) goes \(k) times as far") } }
}
if only == nil || only == "holes" {
    // Every hole there is, or one part of them: holes 0/4, 1/4 ...
    let part = CommandLine.arguments.dropFirst(2).first.map { $0.split(separator: "/").map { Int($0)! } } ?? [0, 1], jobs = Course.all.indices.flatMap { c in Course.all[c].holes.indices.map { (c, $0) } }.enumerated().filter { $0.offset % part[1] == part[0] }.map(\.element)
    for c in Course.all { check(Course.scores[c.name] != nil, "\(c.name) has a difficulty") }; check(Set(Course.all.map(\.name)).count == Course.all.count, "no two courses share a name")
    check(Course.all.count >= 57, "all the courses are there: \(Course.all.count)")
    let t0 = Date(), total = jobs.count; var lines = [String](repeating: "", count: total), bad = [[String]](repeating: [], count: total); let lock = NSLock(); nonisolated(unsafe) var wanted = 0, slices = 0, hooks = 0
    DispatchQueue.concurrentPerform(iterations: total) { k in
        let (cn, hn) = jobs[k], c = Course.all[cn], spec = c.holes[hn], real = true, h = Hole(spec, c.theme, seed: 3); var b: [String] = []; func want(_ ok: Bool, _ s: String) { if !ok { b.append("\(spec.name): \(s)") } }
        want(h.surface(0, 0) == .tee, "tee is \(h.surface(0, 0))"); want(h.surface(h.pin.x, h.pin.z) == .green, "pin on \(h.surface(h.pin.x, h.pin.z))"); let s = h.slope(h.pin.x, h.pin.z); want(hypot(s.x, s.y) < 0.04, "pin on a slope of \(hypot(s.x, s.y))")
        let y = h.yards; want(real ? (80...690).contains(y) : spec.par == 3 ? (110...215).contains(y) : spec.par == 4 ? (270...460).contains(y) : (460...600).contains(y), "\(y) yards for a par \(spec.par)")
        for q in spec.bunkers { want(h.surface(q.x, -q.y) == .sand, "bunker at \(q.x), \(q.y) is \(h.surface(q.x, -q.y))"); want(h.edges(q.x, -q.y).green > q.z * 0.6, "bunker at \(q.x), \(q.y) cuts into the green") }
        for q in spec.ponds { want(h.surface(q.x, -q.f) == .water, "pond at \(q.x), \(q.f) is dry") }
        if spec.gate != 0 { lock.lock(); wanted += 1; if let g = h.gate { if g.shape.curve > 0 { slices += 1 } else { hooks += 1 } }; lock.unlock() }
        var r = RNG(k + 1), good = 0, fair = 0, wet = 0, putts = 0; let n = Int(ProcessInfo.processInfo.environment["ROUNDS"] ?? "") ?? 6
        var played = 0; func go(_ to: Int) { while played < to { let i = played; let w = Setup(course: cn, count: 18, seed: i + 1).wind(hn); let a = round(h, error: 0.01, wind: V3(), &r), e = round(h, error: 0.08, wind: w, &r); good += a.strokes; fair += e.strokes; wet += e.wet; putts += e.putts; played += 1 } }
        // A few rounds can be unlucky, so a hole that looks too hard is judged on many more.
        let most = 1.3 + max(Double(y) - 500, 0) / 80 * (spec.par == 4 ? 1 : 0); go(n); if Double(good) / Double(n) - Double(spec.par) >= most || Double(fair) / Double(n) - Double(spec.par) >= 4 { go(60) }
        let g = Double(good) / Double(played) - Double(spec.par), f = Double(fair) / Double(played) - Double(spec.par)
        want(g < (real ? 1.3 + max(Double(y) - 500, 0) / 80 * (spec.par == 4 ? 1 : 0) : 0.8), "even a steady hand averages \(g) over par"); want(f < (real ? 4 : 3), "a shaky hand averages \(f) over par")
        lock.lock(); bad[k] = b; lines[k] = String(format: "%@ %d %@ par %d %3d yd  steady %+.1f  shaky %+.1f  putts %.1f  wet %.2f  trees %d", c.name, hn + 1, spec.name as NSString, spec.par, h.yards, g, f, Double(putts) / Double(played), Double(wet) / Double(played), h.trees.count); lock.unlock()
    }
    print("drives round trees: \(slices) slices and \(hooks) hooks of \(wanted) wanted"); check(slices > wanted / 5 && hooks > wanted / 5, "too few drives need a curve")
    lines.forEach { print($0) }; for b in bad.flatMap({ $0 }) { check(false, b) }; passed += total; print(String(format: "holes took %.1f s", Date().timeIntervalSince(t0)))
}
if only == nil || only == "rules" {
    // The shop: six different ones a day, the right kinds, and everything comes round.
    for start in [-40, 0, 9490, 12345] { var seen = Set<Int>(); for d in start..<(start + 20) { let t = Shop.today(d); seen.formUnion(t.map(\.id)); check(t.count == 6 && Set(t.map(\.id)).count == 6 && Set(t.map(\.slot)).count == 5 && t.map(\.rarity) == [.legendary, .epic, .rare, .rare, .common, .common] && t == Shop.today(d), "the shop on day \(d): \(t.map(\.name))") }; check(seen.count == 40, "only \(seen.count) of 40 in twenty days") }
    do { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; func at(_ m: Int, _ d: Int, _ h: Int, _ n: Int) -> Date { c.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: n))! }
        check(Shop.day(at(12, 29, 0, 0), c) == Shop.day(at(12, 29, 23, 59), c) && Shop.day(at(12, 30, 0, 0), c) == Shop.day(at(12, 29, 23, 59), c) + 1, "the shop changes at midnight"); check(Shop.wait(at(12, 29, 23, 30), c) == 30 && Shop.wait(at(3, 8, 0, 0), c) == 23 * 60, "minutes to midnight"); check(Shop.day(at(3, 9, 0, 0), c) == Shop.day(at(3, 8, 0, 0), c) + 1, "one day over the clock change") }
    check(Shop.coins(strokes: 1, par: 3) == 250 && Shop.coins(strokes: 2, par: 5) == 200 && Shop.coins(strokes: 3, par: 4) == 2 * Shop.coins(strokes: 4, par: 4) && Shop.coins(strokes: 9, par: 4) == 5, "what holes pay")
    // Sloping ground bends a shot and lifts it, and flat ground leaves it alone.
    do { let h = Hole(Course.practice.holes[0], .park); func end(_ s: V2) -> (V3, Double) { var f = Flight(at: h.tee); f.hit(Shot(club: 6), on: .fairway, slope: s); while f.state == .air && f.landedAt == nil { f.step(h) }; return (f.landedAt ?? f.p, f.apex) }
        let flat = end(V2()), above = end(V2(0.12, 0)), below = end(V2(-0.12, 0)), up = end(V2(0, -0.12)), down = end(V2(0, 0.12)); check(above.0.x < flat.0.x - 3 && below.0.x > flat.0.x + 3, "a ball above the feet goes left: \(above.0.x), \(flat.0.x), \(below.0.x)"); check(up.1 > flat.1 + 1 && down.1 < flat.1 - 1, "uphill flies higher: \(up.1), \(flat.1), \(down.1)"); check(Stance(V2(0.12, 0)).name.contains("above") && Stance(V2(0, -0.12)).name.contains("uphill") && Stance().name == "", "what the stance is called") }
    // The same shot always ends in the same place.
    let h = Hole(Course.practice.holes[1], .park); var a = Flight(at: h.tee), b = Flight(at: h.tee); play(&a, Shot(club: 6, power: 0.9, curve: 0.3), h); play(&b, Shot(club: 6, power: 0.9, curve: 0.3), h); check(a.p == b.p, "a shot repeats exactly")
    // Every shot type does what it says, for every club that has it.
    for c in 0..<Club.putterIndex { func hit(_ s: Style) -> (carry: Double, top: Double, run: Double, on: Surface) { var f = Flight(at: h.tee); play(&f, Shot(club: c, style: s), h); let l = f.landedAt ?? f.p; return (-l.z, f.apex - h.tee.y, flat(l, f.p), h.surface(l.x, l.z)) }; let n = hit(.normal), k = Club.bag[c].name
        for s in Style.of(c) where s != .normal { let q = hit(s); switch s { case .punch, .stinger, .chip: check(q.top < n.top * 0.75, "\(k) \(s.name) stays low: \(q.top) against \(n.top)"); case .high, .flop: check(q.top > n.top * 1.05, "\(k) \(s.name) goes high: \(q.top) against \(n.top)"); case .bite: if q.on == .fairway && n.on == .fairway { check(q.run < n.run + 2, "\(k) backspin stops: \(q.run) against \(n.run)") }; default: if q.on == .fairway && n.on == .fairway { check(q.run > n.run - 1, "\(k) runner runs: \(q.run) against \(n.run)") } }; check(s.share(c) > 0.2 && s.share(c) < 1.15, "\(k) \(s.name) carries \(s.share(c)) of a full one") } }
    // A bot that nobody touches is still a player.
    var pb = Player(id: 1, name: "Chip", color: 1); pb.bot = 2; check((try? JSONDecoder().decode(Player.self, from: JSONEncoder().encode(pb))) == pb, "a bot survives being sent")
    // Straight at the cup on the green: gentle drops, hard runs over.
    var near = Flight(at: h.on(h.pin.x + 0.5, h.pin.z)); play(&near, Shot(club: Club.putterIndex, power: 0.3, heading: -.pi / 2, range: 5), h); check(near.state == .holed, "a half-metre putt drops")
    var hard = Flight(at: h.on(h.pin.x + 0.5, h.pin.z)); play(&hard, Shot(club: Club.putterIndex, power: 1, heading: -.pi / 2, range: 20), h); check(hard.state != .holed, "a putt hit far too hard runs over")
    // Into the cup at many speeds and offsets: it must never jump, never leave the cup once caught, and go round when it catches the edge.
    var most = 0.0, far = 0.0, slow = 0.0, caught = 0; for a in stride(from: -0.064, through: 0.064, by: 0.008) { for power in stride(from: 0.24, through: 1.0, by: 0.04) {
        var f = Flight(at: h.on(h.pin.x + 0.5, h.pin.z + a)); f.hit(Shot(club: Club.putterIndex, power: power, heading: -.pi / 2, range: 2), on: .green); var was = f.p, turn = 0.0, t = 0.0
        while f.state.moving { let v = f.v.len; f.step(h); far = max(far, (f.p - was).len - max(v, f.v.len) * Flight.dt); if f.inCup { t += Flight.dt; let x0 = was.x - h.pin.x, z0 = was.z - h.pin.z, x1 = f.p.x - h.pin.x, z1 = f.p.z - h.pin.z; if hypot(x1, z1) > 0.02 && hypot(x0, z0) > 0.02 { turn += atan2(x0 * z1 - z0 * x1, x0 * x1 + z0 * z1) } }; was = f.p }
        if f.state == .holed { caught += 1; slow = max(slow, t); most = max(most, abs(turn) / (2 * .pi)); if CommandLine.arguments.contains("-v") { print(String(format: "off %+.3f power %.2f  %.2f s in the cup, %.2f times round", a, power, t, abs(turn) / (2 * .pi))) }; check(flat(f.p, h.pin) <= Hole.cup - Flight.radius + 1e-6 && abs(f.p.y - h.pin.y + Hole.cupDeep) < 1e-6, "a holed ball lies in the cup") }
    } }; print(String(format: "cup: %d dropped, up to %.2f times round, longest %.2f s, biggest jump %.4f m", caught, most, slow, far)); check(caught > 60 && most > 0.9 && slow < 4 && far < 0.012, "the ball rolls round the cup and drops, with no jumps")
    var wet = Flight(at: h.tee); play(&wet, Shot(club: 9, power: 0.9), h); check(wet.state == .water, "a short wedge finds the pond"); let d = wet.drop(h); check(h.surface(d.x, d.z) != .water, "the drop is dry")
    // Backspin stops shorter than a runner.
    let g = Hole(Course.practice.holes[0], .park); var bite = Flight(at: g.on(0, -60)), run = bite, plain = bite; play(&bite, Shot(club: 6, style: .bite), g); play(&run, Shot(club: 6, style: .runner), g); play(&plain, Shot(club: 6), g)
    func rolled(_ f: Flight) -> Double { flat(f.p, f.from) - flat(f.landedAt!, f.from) }; check(rolled(run) > rolled(plain) + 3 && rolled(plain) > rolled(bite) + 1, "runner, normal and backspin roll less and less: \(rolled(run)), \(rolled(plain)), \(rolled(bite))"); print("roll", rolled(run), rolled(plain), rolled(bite))
    // Scores.
    var m = Match(Setup(mode: .skins, count: 3), [Player(id: 0, name: "A", color: 0), Player(id: 1, name: "B", color: 1)]); let z = V3(), pin = V3(0, 0, -100)
    m.begin(0, tee: z, pin: pin); check(m.next == 0, "first player starts"); m.played(0, ball: V3(0, 0, -50), pin: pin, holed: false); check(m.next == 1, "everyone tees off first"); m.played(1, ball: V3(0, 0, -20), pin: pin, holed: false); check(m.next == 1, "farthest from the pin plays")
    m.record(0, 0, 4, 0); m.record(1, 0, 4, 0); check(m.finished && m.winner(0) == nil, "a tied hole has no winner"); m.begin(1, tee: z, pin: pin); m.record(0, 1, 5, 0); m.record(1, 1, 3, 0); check(m.points(1) == 2 && m.points(0) == 0, "a tied skin carries over"); m.begin(2, tee: z, pin: pin); check(m.next == 1, "the winner has the honour")
    check(Match.term(3, 4) == "Birdie" && Match.term(1, 3) == "Hole in One" && signed(-2) == "\u{2212}2", "names of scores")
    var q = Match(Setup(mode: .closest, count: 3), m.players); q.begin(0, tee: z, pin: pin); q.played(0, ball: V3(0, 0, -96), pin: pin, holed: false); q.played(1, ball: V3(0, 0, -99), pin: pin, holed: false, penalty: 1, off: true); check(q.finished && q.winner(0) == 0, "a ball in the water cannot be closest")
    for c in Course.all.indices { for m in Mode.allCases { for n in Setup.counts(m, c) { check(Setup(course: c, mode: m, count: n).holes.count == n, "\(m) \(n) has all its holes") } } }
    // The other games.
    let three = (0..<3).map { Player(id: $0, name: "P\($0)", color: $0) }; func card(_ mode: Mode, _ c: [[Int]], near: [[Double]]? = nil) -> Match { var m = Match(Setup(course: Course.all.firstIndex { $0.name == "Bandon Dunes" }!, mode: mode, count: 3), Array(three.prefix(c.count))); for k in c[0].indices { m.begin(k, tee: z, pin: pin); for i in c.indices where !m.out(i, before: k) { m.record(i, k, c[i][k], near?[i][k] ?? 0) } }; return m }
    let ps = Course.practice.holes.map(\.par); check(ps[0] == 4 && ps[1] == 3 && ps[2] == 5, "the first three pars")
    let mp = card(.match, [[4, 3, 9], [5, 3, 5]]); check(mp.points(0) == 1 && mp.points(1) == 2 && mp.stake(1) == 1 && mp.stake(2) == 2, "match play counts holes, not shots, and a tie carries over"); let ties = card(.match, [[4, 3, 5], [4, 3, 6]]); check(ties.stake(1) == 2 && ties.stake(2) == 3 && ties.points(0) == 3 && ties.points(1) == 0 && card(.stroke, [[4, 3, 5], [4, 3, 6]]).stake(2) == 1, "ties stack up"); check(mp.tally(0) == "1 won" && card(.skins, [[4, 3, 9], [5, 3, 5]]).tally(1) == "2 skins" && card(.stroke, [[4, 3, 9], [5, 3, 5]]).tally(0) == nil, "holes won are shown"); let pt = card(.points, [[3, 1, 5], [4, 4, 9]]); check(pt.points(0) == 4 + 8 + 2 && pt.points(1) == 2 + 1, "points for birdies and eagles: \(pt.points(0)), \(pt.points(1))")
    let ko = card(.knockout, [[4, 3, 5], [6, 3, 5], [5, 4, 5]]); check(ko.out(1, before: 1) && ko.out(2, before: 2) && !ko.out(0, before: 3) && ko.decided && ko.standings == [0, 2, 1] && ko.card[1][1] == nil && ko.closed(1), "the worst goes out, and the last one wins: \(ko.standings)")
    let tie = card(.knockout, [[4, 3, 5], [5, 3, 5], [5, 4, 6]]); check(!tie.out(1, before: 1) && tie.out(2, before: 2) && !tie.decided, "a tie for worst saves everybody")
    let sp = card(.speed, [[4, 3, 5], [5, 3, 5]], near: [[20, 20, 20], [5, 5, 5]]); check(sp.points(0) == 180 && sp.points(1) == 145 && sp.standings[0] == 1 && sp.total(1) == "2:25", "fast beats few shots: \(sp.total(1))")
    var be = Match(Setup(mode: .bullseye, count: 3), Array(three.prefix(2))); be.begin(0, tee: z, pin: pin); for d in [1.0, 30, 7] { be.played(0, ball: V3(0, 0, -100 + d), pin: pin, holed: false) }; check(be.points(0) == 125 && be.next == 1, "bullseye adds up three balls: \(be.points(0))"); be.played(1, ball: V3(0, 0, -99), pin: pin, holed: false, penalty: 1, off: true); check(!be.finished && be.turns[1].strokes == 1, "a ball in the water is one ball used")
    var dr = Match(Setup(mode: .drive, count: 3), Array(three.prefix(2))); dr.begin(0, tee: z, pin: pin); dr.played(0, ball: V3(0, 0, -250), pin: pin, holed: false, drive: 250); dr.played(1, ball: V3(0, 0, -270), pin: pin, holed: false, drive: 0); check(dr.finished && dr.winner(0) == 0, "a drive in the rough does not count"); check(Setup(course: 5, mode: .drive, count: 6).holes.allSatisfy { Course.all[$0.course].holes[$0.hole].par > 3 }, "long drive skips par 3s")
    for k in 0..<9 { let b = Setup(mode: .bag, count: 9, seed: 5).bag(k); check(b.count == 5 && Set(b).count == 5 && b == b.sorted() && b.last == Club.putterIndex, "a short bag: \(b)"); check(Setup(mode: .storm, seed: k).wind(k).len >= 8.9, "a storm blows") }
    check(!Setup(course: 99).valid && Setup(course: 0, count: 18).valid && !Setup(course: 0, count: 17).valid && !Setup(count: 400).valid, "nonsense settings are refused"); check(Player(id: 1, name: "  \n", color: 99).name == "Golfer", "an empty name gets one")
}
if only == nil || only == "swing" {
    /// Moves a finger through points at given times, 120 times a second.
    func swing(_ t: SwingTracker, _ path: [(Double, Double, Double)], lift: Bool = true) { var now = 1.0; for i in 1..<path.count { let a = path[i - 1], b = path[i], n = max(Int(b.2 * 120), 1); for k in 1...n { now += 1 / 120.0; let u = Double(k) / Double(n); t.update([Finger(id: 1, pos: V2(lerp(a.0, b.0, u), lerp(a.1, b.1, u)))], at: now) } }; if lift { t.update([], at: now + 0.01) } }
    let t = SwingTracker(); swing(t, [(60, 55, 0), (60, 55, 0.1), (60, 15, 0.5), (60, 65, 0.09)]); check(t.stroke != nil && t.stroke!.power > 0.97 && t.stroke!.curve == 0, "full straight swing: \(String(describing: t.stroke))")
    t.stroke = nil; swing(t, [(60, 55, 0), (60, 55, 0.1), (60, 35, 0.4), (62, 65, 0.09)]); check(t.stroke != nil && abs(t.stroke!.power - 0.5) < 0.05 && abs(t.stroke!.curve) < 0.05, "half swing, a little crooked: \(String(describing: t.stroke))")
    // The way a hand really does it: straight up from A, from B or from C, to the number that is drawn there. Fast, slow, long, short and let go early.
    for s in Shape.all { for (pull, time) in [(40.0, 0.09), (40, 0.16), (22, 0.07)] { for over in [4.0, 9, 16] { t.stroke = nil; let bx = 60 + s.back * pull * 0.5, tx = 60 + s.through * 14; swing(t, [(60, 50, 0), (60, 50, 0.1), (bx, 50 - pull, 0.4), (bx + (tx - bx) * (pull + over) / (pull + 9), 50 + over, time)]); check(t.stroke?.shape.name == s.name, "\(s.name) with \(pull) mm of pull, \(over) mm past the line in \(time) s comes out as \(t.stroke?.shape.name ?? "nothing")") } } }
    t.stroke = nil; swing(t, [(60, 50, 0), (60, 50, 0.1), (60, 10, 0.4), (60, 52, 0.09)], lift: false); check(t.stroke == nil, "waits to see where the push goes"); t.poll(9); check(t.stroke?.shape.name == "B2", "a finger that stops past the line still hits"); t.update([], at: 10)
    // All nine shots, pulled all the way out and pushed to the numbers on the panel.
    let side = 28.0; for (n, s) in Shape.all.enumerated() { t.stroke = nil; swing(t, [(60, 55, 0), (60, 55, 0.1), (60 + s.back * side, 15, 0.45), (60 + s.through * Shape.side, 55 + Shape.past + 3, 0.1)]); let k = t.stroke?.shape; check(k?.name == s.name && abs((k?.curve ?? 9) - s.curve) < 0.12 && t.stroke!.power > 0.95, "\(s.name) comes out as \(k?.name ?? "nothing"), curve \(k?.curve ?? 9), wanted \(s.curve)"); _ = n }
    let flat9 = Hole(Course.practice.holes[0], .park); func ends(_ n: String, _ c: Int = 0) -> (first: Double, last: Double) { let s = Shape.all.first { $0.name == n }!; var f = Flight(at: flat9.tee); f.hit(Shot(club: c, heading: s.push, curve: s.curve), on: .tee); var first = 0.0; while f.state == .air && f.landedAt == nil { f.step(flat9); if first == 0 && f.p.z < -60 { first = f.p.x } }; return (first, f.p.x) }
    print(Shape.all.map { s in let e = ends(s.name), i = ends(s.name, 6); return String(format: "%@ %@: %+.0f then %+.0f m, 7 iron %+.0f", s.name, s.about, e.first, e.last, i.last) }.joined(separator: "\n"))
    check(ends("A3").last > 25 && ends("C1").last < -25 && abs(ends("B2").last) < 2, "A3 goes right, C1 goes left, B2 is straight"); check(ends("B1").first < -5 && abs(ends("B1").last) < 25, "B1 starts left and comes back"); check(ends("A1").first < -5 && ends("A1").last > 15, "A1 starts left and slices right"); check(ends("C3").first > 5 && ends("C3").last < -15, "C3 starts right and hooks left"); check(ends("A2").last > 20 && ends("C2").last < -20, "A2 fades, C2 draws")
    // Speed: a slow push falls short, a good one is left alone, and a rushed one goes further and makes more of what was crooked.
    do { func push(_ sec: Double, _ x: Double) -> Stroke { t.stroke = nil; swing(t, [(60, 55, 0), (60, 55, 0.1), (60, 15, 0.45), (60 + x, 70, sec)]); return t.stroke! }
        let slow = push(0.24, 0), good = push(0.10, 0), fast = push(0.042, 0), bent = push(0.10, 8), wild = push(0.042, 8)
        check(slow.power < 0.9 && slow.pace < 0.9, "a slow swing falls short: \(slow)"); check(abs(good.power - 1) < 0.02 && Stroke.rush(good.pace) == 0 && good.pace > 0.95, "a good swing keeps its power: \(good)"); check(fast.power > 1.015 && Stroke.rush(fast.pace) > 0.5 && abs(fast.push) < 0.02, "a fast straight swing goes further: \(fast)"); check(abs(wild.push) > abs(bent.push) * 1.3 && abs(wild.push) > 0.03, "a fast crooked swing goes wild: \(wild) against \(bent)") }
    t.stroke = nil; swing(t, [(50, 55, 0), (50, 55, 0.1), (50, 15, 0.4), (50, 15, 0.3)]); check(t.stroke == nil, "lifting off after the pull does not hit")
    t.stroke = nil; swing(t, [(50, 55, 0), (50, 15, 0.4), (50, 54, 3)]); check(t.stroke == nil, "creeping back forward does not hit")
    t.stroke = nil; swing(t, [(50, 55, 0), (50, 15, 0.4), (50, 60, 0.42)]); check(t.stroke != nil && t.stroke!.tempo < 0.9, "a lazy push loses power: \(String(describing: t.stroke))")
    t.stroke = nil; swing(t, [(50, 40, 0), (50, 60, 0.3), (50, 30, 0.4), (50, 62, 0.08)]); check(abs((t.stroke?.power ?? 0) - 0.75) < 0.06, "sliding up first moves the start: \(String(describing: t.stroke))")
    t.putting = true; t.stroke = nil; swing(t, [(50, 50, 0), (50, 40, 0.4), (50, 56, 0.25)]); check(abs((t.stroke?.power ?? 0) - 0.25) < 0.04 && t.stroke!.tempo == 1, "a slow putt keeps its power: \(String(describing: t.stroke))"); t.putting = false
    t.stroke = nil; t.turn = 0; for k in 0...30 { t.update([Finger(id: 5, pos: V2(40 + Double(k), 40)), Finger(id: 6, pos: V2(60 + Double(k), 40))], at: 9 + Double(k) / 120) }; t.update([Finger(id: 5, pos: V2(70, 40))], at: 9.3); t.update([Finger(id: 5, pos: V2(70, 20))], at: 9.4); t.update([Finger(id: 5, pos: V2(70, 60))], at: 9.45); check(t.turn > 0.03 && t.stroke == nil && t.clubs == 0, "two fingers aim, and the last one leaving does not swing"); t.update([], at: 9.5)
    for k in 0...30 { t.update([Finger(id: 7, pos: V2(40, 20 + Double(k))), Finger(id: 8, pos: V2(60, 20 + Double(k)))], at: 10 + Double(k) / 120) }; check(t.clubs == 3, "two fingers up change club: \(t.clubs)")
}
if only == nil || only == "link" {
    // Three copies talk over this Mac's own loopback, so nothing reaches the network.
    func wait(_ what: String, _ ok: () -> Bool) { let end = Date().addingTimeInterval(4); while !ok() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; check(ok(), what) }
    let h = Link(), a = Link(), b = Link(), late = Link(); var heard: [String: [Message]] = [:], lost = ""; for (n, l) in [("h", h), ("a", a), ("b", b)] { l.heard = { heard[n, default: []].append($0) } }; b.lost = { lost = $0 }
    try h.host(name: "Host", color: 0, setup: Setup(count: 3), announce: false); wait("host gets a port") { h.port != 0 }
    let end = Link.local(h.port); a.join(end, name: "Same", color: 0); wait("first guest joins") { a.players.count == 2 }; b.join(end, name: "Same", color: 0); wait("second guest joins") { b.players.count == 3 && a.players.count == 3 }
    check(Set(h.players.map(\.color)).count == 3 && Set(h.players.map(\.name)).count == 3, "names and colours are made different"); check(a.me != b.me && a.me != 0, "each guest has a number")
    h.change(Setup(course: 2, mode: .skins, count: 6)); wait("settings reach guests") { b.setup.course == 2 && a.setup.mode == .skins }
    h.start(); wait("everyone starts with the same seed") { a.setup.seed == h.setup.seed && b.setup.seed == h.setup.seed && h.setup.seed != 1 }
    late.lost = { lost = $0 }; late.join(end, name: "Late", color: 3); wait("a late guest is told why not") { lost.contains("already started") }
    func balls(_ n: String) -> Int { heard[n, default: []].filter { if case .ball = $0 { return true }; return false }.count }
    a.send(.ball(id: a.me, hole: 0, x: 1, y: 2, z: 3, state: .air, strokes: 1)); wait("a ball reaches the host and the other guest") { balls("h") == 1 && balls("b") == 1 }; check(balls("a") == 0, "nobody hears themselves")
    a.send(.ball(id: b.me, hole: 0, x: 1, y: 2, z: 3, state: .air, strokes: 1)); a.send(.done(id: a.me, hole: 0, strokes: 900, left: 0)); a.send(.next(5)); a.send(.say(id: a.me, what: 1)); wait("the next good message arrives") { heard["b"]?.contains { if case .say = $0 { return true }; return false } ?? false }; check(balls("h") == 1 && !(heard["h"]!.contains { if case .done = $0 { return true }; if case .next = $0 { return true }; return false }), "a guest cannot speak for others, cheat the count or run the game")
    a.stop(); wait("the others hear when someone leaves") { b.players.first { $0.id == 1 }?.gone ?? false && h.players[1].gone }
    lost = ""; h.stop(); wait("guests hear when the host leaves") { lost == "The host has left" && b.role == .none }
}
if only == nil || only == "far" {
    // Two far-away Macs over a line that loses a third of everything and doubles some of it.
    var r = RNG(8), a: FarWire!, b: FarWire!, got: [Int] = [], bye = false; func line(_ to: @escaping () -> FarWire?) -> (Packet) -> Void { { p in for _ in 0..<(r.next() < 0.33 ? 0 : r.next() < 0.2 ? 2 : 1) { DispatchQueue.main.asyncAfter(deadline: .now() + r.next(0, 0.06)) { to()?.take(p) } } } }
    a = FarWire(line { b }); b = FarWire(line { a }); b.got = { _, m in if case .next(let k) = m { got.append(k) } }; b.closed = { _ in bye = true }; a.open(); b.open(); for k in 0..<60 { a.send(.next(k)) }; let end = Date().addingTimeInterval(40); while got.count < 60 && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    check(got == Array(0..<60), "all 60 arrive once and in order over a bad line: \(got.count)"); a.close(); a = nil; b.close(); check(bye, "and it can hang up")
    check(Relay.clean(" ab2-c3o ") == "AB2C3Q" && Relay.clean("ABC") == nil, "typed codes are tidied up"); check((0..<30).allSatisfy { _ in Relay.clean(Relay.newCode(service: 1))! .count == 6 }, "new codes are good codes")
}
if only == "net" {
    // The real thing: a made-up game over the public message services.
    func wait(_ what: String, _ s: Double, _ ok: () -> Bool) { let t = Date(), end = t.addingTimeInterval(s); while !ok() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; check(ok(), what); print(what, String(format: "%.1f s", Date().timeIntervalSince(t))) }
    let h = Link(), a = Link(), b = Link(), wrong = Link(); var balls: [String: Int] = [:], says = 0, lost = ""; for (n, l) in [("h", h), ("a", a), ("b", b)] { l.heard = { m in if case .ball = m { balls[n, default: 0] += 1 }; if case .say = m { says += 1 } } }; wrong.lost = { lost = $0 }
    try h.host(name: "One", color: 0, setup: Setup(count: 3), announce: false); h.openCode(); wait("a code", 25) { h.code != nil }; let code = h.code ?? "?"; a.join(code: code.lowercased(), name: "Two", color: 1); b.join(code: code, name: "Three", color: 2); wait("two guests join with the code", 15) { h.players.count == 3 && a.players.count == 3 && b.players.count == 3 }
    wrong.join(code: Relay.newCode(service: 0), name: "No", color: 0); h.start(); wait("all start together", 8) { a.setup.seed == h.setup.seed && b.setup.seed == h.setup.seed && h.setup.seed != 1 }
    for k in 0..<40 { a.send(.ball(id: a.me, hole: 0, x: Double(k), y: 0, z: 0, state: .air, strokes: 1)); h.send(.ball(id: 0, hole: 0, x: Double(k), y: 0, z: 0, state: .air, strokes: 1)); RunLoop.main.run(until: Date().addingTimeInterval(0.12)) }; a.send(.say(id: a.me, what: 1)); wait("a remark arrives", 6) { says == 2 }
    print("balls of 40/40/80:", balls); check((balls["h"] ?? 0) >= 36 && (balls["a"] ?? 0) >= 36 && (balls["b"] ?? 0) >= 72, "nearly every ball arrives"); wait("a wrong code says so", 16) { lost.contains("No game found") }; a.stop(); wait("leaving is seen", 6) { b.players.first { $0.id == a.me || $0.name == "Two" }?.gone ?? false }; h.stop(); wait("the host leaving is seen", 6) { b.role == .none }
}
print(failed == 0 ? "All \(passed) checks passed" : "\(failed) FAILED, \(passed) passed"); exit(failed == 0 ? 0 : 1)
