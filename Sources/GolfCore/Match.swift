import Foundation

public enum Mode: Int, Codable, CaseIterable { case stroke, skins, closest, match, points, knockout, speed, bag, storm, drive, bullseye
    public static let shown: [Mode] = [.stroke, .match, .skins, .points, .knockout, .speed, .bag, .storm, .closest, .drive, .bullseye]
    public var name: String { ["Stroke Play", "Skins", "Closest to the Pin", "Match Play", "Points Rush", "Knockout", "Speed Golf", "Short Bag", "Storm", "Long Drive", "Bullseye"][rawValue] }
    public var about: String { ["Fewest shots wins.", "Win a hole outright to take its skin. Ties carry over.", "Par 3s, one shot each. Nearest takes the hole.", "Win the most holes. A tied hole carries over, so the next one is worth more.", "Birdie 4, eagle 8, par 2, bogey 1. Go for it.", "Worst score on a hole is out. Last one standing wins.", "Your clock runs while you aim. Every shot costs 10 seconds.", "Four clubs and a putter, different on every hole.", "Wild wind on every hole. Fewest shots wins.", "One big drive each. It only counts on the short grass.", "Three balls at the rings round the pin. 100, 50, 25, 10."][rawValue] }
    /// Played on par 3s only, or on long holes only.
    var short: Bool { self == .closest || self == .bullseye }
    /// The hole is over once the ball or balls have landed. Nobody putts.
    public var landing: Bool { self == .closest || self == .bullseye || self == .drive }
    /// Scored in shots against par.
    public var toPar: Bool { [.stroke, .bag, .storm, .knockout].contains(self) } }

public struct Setup: Codable, Equatable {
    public var course = 0, mode = Mode.stroke, count = 9, seed = 1
    public init(course: Int = 0, mode: Mode = .stroke, count: Int = 9, seed: Int = 1) { self.course = course; self.mode = mode; self.count = count; self.seed = seed }
    /// Course and hole number of everything that will be played. Some games only take par 3s, or only long holes, and go on to the next courses for more.
    public var holes: [(course: Int, hole: Int)] {
        if mode.landing { let k = Course.all.count; return Array((0..<k).map { ($0 + course) % k }.lazy.flatMap { c in Course.all[c].holes.indices.filter { (Course.all[c].holes[$0].par == 3) == mode.short }.map { (c, $0) } }.prefix(count)) }
        return Course.all[course].holes.indices.prefix(count).map { (course, $0) }
    }
    public static func counts(_ m: Mode, _ course: Int) -> [Int] { m.landing ? [3, 6] : Course.all.indices.contains(course) && Course.all[course].holes.count >= 18 ? [3, 6, 9, 18] : [3, 6, 9] }
    /// Settings that came from another Mac are only used if they make sense.
    public var valid: Bool { Course.all.indices.contains(course) && Setup.counts(mode, course).contains(count) }
    /// By the sea it always blows, as it does on the real ones.
    public func wind(_ k: Int) -> V3 { var r = RNG(seed &* 31 &+ k &* 7 &+ 5); let a = r.next(0, 2 * .pi), s = r.next(0, 1); let sea = holes[k].course; return way(a) * (mode == .storm ? 9 + 6 * s : Course.all[sea].theme == .links ? 2.5 + 6.5 * s : 0.4 + 5.6 * s * s) }
    public func build(_ k: Int) -> Hole { let h = holes[k], c = Course.all[h.course]; return Hole(c.holes[h.hole], c.theme, seed: seed &+ k) }
    /// The clubs allowed on a hole. The same for everyone.
    public func bag(_ k: Int) -> [Int] {
        guard mode == .bag else { return Array(Club.bag.indices) }; var r = RNG(seed &* 17 &+ k &* 101 &+ 3); func one(_ a: Int, _ b: Int) -> Int { min(a + Int(r.next() * Double(b - a + 1)), b) }
        return [one(0, 2), one(3, 5), one(6, 8), one(9, 11), Club.putterIndex]
    }
    /// What a ball that stops this far from the pin is worth in Bullseye.
    public static let rings: [(metres: Double, points: Int)] = [(2, 100), (5, 50), (10, 25), (18, 10)]
}

public struct Player: Codable, Equatable {
    public var id: Int, name: String, color: Int
    public var gone = false, bot: Int? = nil       // bot: how good, 0 to 2, when nobody holds the trackpad for it
    public static let skills = [(name: "Rookie", error: 0.17), (name: "Regular", error: 0.085), (name: "Pro", error: 0.03)]
    public init(id: Int, name: String, color: Int) { self.id = id; self.name = Player.clean(name); self.color = min(max(color, 0), 7) }
    public static func clean(_ s: String) -> String { let t = String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) }).trimmingCharacters(in: .whitespaces); return t.isEmpty ? "Golfer" : String(t.prefix(14)) }
}

/// The score of a round. Every Mac keeps its own copy, and they agree because they are told the same things.
public struct Match {
    public struct Turn: Equatable { public var strokes = 0, done = false, ball = V3(), left = 0.0, played = false, sum = 0.0, clock = 0.0 }
    public let setup: Setup
    public var players: [Player]
    public private(set) var hole = 0, turns: [Turn]
    /// Strokes for every hole of every player. `near` is the metres left in Closest to the Pin, metres hit in Long Drive, points in Bullseye and seconds in Speed Golf.
    public private(set) var card: [[Int?]], near: [[Double?]], honour = 0
    public init(_ s: Setup, _ p: [Player]) { setup = s; players = p; turns = p.map { _ in Turn() }; card = p.map { _ in .init(repeating: nil, count: s.holes.count) }; near = p.map { _ in .init(repeating: nil, count: s.holes.count) } }

    public var count: Int { setup.holes.count }
    public func spec(_ k: Int) -> HoleSpec { let h = setup.holes[k]; return Course.all[h.course].holes[h.hole] }
    public var par: Int { spec(hole).par }
    /// Nobody plays for ever.
    public var most: Int { par + 6 }
    public mutating func begin(_ k: Int, tee: V3, pin: V3) { hole = k; if k > 0 { honour = leader(k - 1) ?? honour }; turns = players.map { _ in Turn(ball: tee, left: flat(tee, pin)) }; for i in players.indices where out(i, before: k) { turns[i].done = true }
        // Another Mac may have finished this hole before it was even loaded here.
        for i in players.indices { if let s = card[i][k] { record(i, k, s, near[i][k] ?? 0) } } }
    /// Knocked out before hole `k`: the one worst score on a hole goes. A tie for worst saves everybody.
    public func out(_ i: Int, before k: Int) -> Bool { setup.mode == .knockout && fell(before: k).contains(i) }
    private func fell(before k: Int) -> Set<Int> {
        guard setup.mode == .knockout, players.count > 1 else { return [] }; var gone = Set<Int>()
        for h in 0..<min(k, count) { let on = players.indices.filter { !gone.contains($0) && !players[$0].gone }; guard on.count > 1, on.allSatisfy({ card[$0][h] != nil }) else { continue }; let worst = on.map { card[$0][h]! }.max()!, last = on.filter { card[$0][h] == worst }; if last.count == 1 { gone.insert(last[0]) } }; return gone
    }
    /// Only one player is left in a Knockout, so there is nothing more to play.
    public var decided: Bool { setup.mode == .knockout && players.count > 1 && players.indices.filter { !players[$0].gone && !out($0, before: hole + 1) }.count < 2 }
    private func leader(_ k: Int) -> Int? { let v = players.indices.filter { !players[$0].gone }.compactMap { i in rank(i, k).map { (i, $0) } }; guard let low = v.map(\.1).min() else { return nil }; let best = v.filter { $0.1 == low }; return best.count == 1 ? best[0].0 : nil }
    private func rank(_ i: Int, _ k: Int) -> Double? { guard let c = card[i][k] else { return nil }; switch setup.mode { case .closest: return near[i][k]; case .drive, .bullseye: return near[i][k].map { -$0 }; case .speed: return Double(c * 10) + (near[i][k] ?? 0); default: return Double(c) } }

    /// Whose turn it is on a shared Mac: the last hole's winner first off the tee, then whoever is farthest away.
    public var next: Int? {
        let open = players.indices.filter { !turns[$0].done && !players[$0].gone }; guard !open.isEmpty else { return nil }
        let fresh = open.filter { !turns[$0].played }; if !fresh.isEmpty { return fresh.min { ($0 - honour + players.count) % players.count < ($1 - honour + players.count) % players.count } }
        if setup.mode == .bullseye { return open.min { turns[$0].strokes < turns[$1].strokes } }
        return open.max { turns[$0].left < turns[$1].left }
    }
    public var finished: Bool { next == nil }
    /// The clock of Speed Golf runs while somebody aims.
    public mutating func tick(_ i: Int, _ dt: Double) { if turns.indices.contains(i), !turns[i].done { turns[i].clock += dt } }
    /// `penalty` strokes come on top of the one played. `drive` is how far it went, if it counts.
    public mutating func played(_ i: Int, ball: V3, pin: V3, holed: Bool, penalty: Int = 0, off: Bool = false, drive: Double = 0) {
        guard turns.indices.contains(i), !turns[i].done else { return }
        turns[i].played = true; turns[i].strokes += 1 + penalty; turns[i].ball = ball; turns[i].left = holed ? 0 : flat(ball, pin)
        switch setup.mode {
        case .closest: record(i, hole, turns[i].strokes, off ? 999 : turns[i].left)
        case .drive: record(i, hole, 1, off ? 0 : drive)
        case .bullseye: turns[i].strokes -= penalty; if !off { turns[i].sum += Double(Setup.rings.first { turns[i].left <= $0.metres }?.points ?? 0) }; if turns[i].strokes >= 3 { record(i, hole, 3, turns[i].sum) }
        default: if holed || turns[i].strokes >= most { record(i, hole, min(turns[i].strokes, most), setup.mode == .speed ? turns[i].clock : turns[i].left) }
        }
    }
    public mutating func record(_ i: Int, _ k: Int, _ strokes: Int, _ left: Double) { guard card.indices.contains(i), card[i].indices.contains(k) else { return }; card[i][k] = strokes; near[i][k] = left; if k == hole { turns[i].done = true; turns[i].played = true; turns[i].strokes = strokes; turns[i].left = left } }

    /// Puts the ball back, for the next of three in Bullseye.
    public mutating func place(_ i: Int, _ p: V3) { if turns.indices.contains(i) { turns[i].ball = p } }
    /// How a player did on a hole, in a few words.
    public func result(_ i: Int, _ k: Int) -> String {
        guard let c = card[i][k] else { return "" }; let v = near[i][k] ?? 0; switch setup.mode {
        case .closest: return v < 900 ? Match.feet(v) : "wet"; case .drive: return v > 0 ? "\(Int((v / yard).rounded())) yd" : "no good"; case .bullseye: return "\(Int(v))"; case .speed: return Match.time(c * 10 + Int(v.rounded())); default: return "\(c)" }
    }
    public static func feet(_ m: Double) -> String { let i = Int((m / foot * 12).rounded()); return i < 24 ? "\(i) in" : i < 12 * 100 ? "\(i / 12) ft \(i % 12) in" : "\(Int((m / yard).rounded())) yd" }
    /// What another Mac says about its player's ball, before that player is done.
    public mutating func watch(_ i: Int, ball: V3, pin: V3, strokes: Int, rest: Bool) { guard turns.indices.contains(i), !turns[i].done else { return }; turns[i].ball = ball; turns[i].strokes = strokes; turns[i].played = strokes > 0; if rest { turns[i].left = flat(ball, pin) } }

    /// Who takes each hole: a player, or nil for a tie. Closest to the Pin needs a ball that is still in play.
    public func winner(_ k: Int) -> Int? { let w = leader(k); if let w { let v = near[w][k] ?? 0; if setup.mode == .closest && v >= 900 || (setup.mode == .drive || setup.mode == .bullseye) && v <= 0 { return nil } }; return w }
    /// Whether everyone still here has finished it.
    public func closed(_ k: Int) -> Bool { players.indices.allSatisfy { players[$0].gone || out($0, before: k) || card[$0][k] != nil } }
    /// Skins, holes, points or seconds, whatever the game is played for.
    public func points(_ i: Int) -> Int {
        switch setup.mode {
        case .points: return (0..<count).reduce(0) { n, k in n + (card[i][k].map { Match.worth($0 - spec(k).par) } ?? 0) }
        case .bullseye: return Int((0..<count).reduce(0.0) { $0 + (near[i][$1] ?? 0) })
        case .speed: return (0..<count).reduce(0) { n, k in n + (card[i][k].map { $0 * 10 + Int((near[i][k] ?? 0).rounded()) } ?? 0) }
        default: break }
        var n = 0, pot = 0; for k in 0..<count where closed(k) { pot = carries ? pot + 1 : 1; if let w = winner(k) { if w == i { n += pot }; pot = 0 } }; return n
    }
    /// Whether a tied hole goes to whoever wins the next one.
    public var carries: Bool { setup.mode == .skins || setup.mode == .match }
    /// How many holes winning this one gives: itself, and every tied one just before it.
    public func stake(_ k: Int) -> Int { guard carries else { return 1 }; var n = 1, j = k - 1; while j >= 0, closed(j), winner(j) == nil { n += 1; j -= 1 }; return n }
    public static func worth(_ d: Int) -> Int { d <= -3 ? 12 : d == -2 ? 8 : d == -1 ? 4 : d == 0 ? 2 : d == 1 ? 1 : 0 }
    public func strokes(_ i: Int) -> Int { card[i].compactMap { $0 }.reduce(0, +) }
    public func toPar(_ i: Int) -> Int { (0..<count).reduce(0) { sum, k in sum + (card[i][k].map { $0 - spec(k).par } ?? 0) } }
    /// Best first.
    public var standings: [Int] { players.indices.sorted { a, b in
        if players[a].gone != players[b].gone { return players[b].gone }
        let x = score(a), y = score(b); if x != y { return x < y }; if !setup.mode.landing, toPar(a) != toPar(b) { return toPar(a) < toPar(b) }; return a < b } }
    /// One number to put players in order. Lower is better.
    private func score(_ i: Int) -> Int {
        switch setup.mode { case .stroke, .bag, .storm: return toPar(i); case .speed: return points(i)
        case .knockout: return toPar(i) - 1000 * ((0...count).first { out(i, before: $0) } ?? count + 1)
        default: return -points(i) }
    }
    public func level(_ a: Int, _ b: Int) -> Bool { score(a) == score(b) }
    /// How many holes, or skins, someone has won. Nil in the games that are not won hole by hole.
    public func tally(_ i: Int) -> String? { let n = points(i); switch setup.mode { case .match, .closest, .drive: return "\(n) won"; case .skins: return "\(n) skin\(n == 1 ? "" : "s")"; default: return nil } }
    /// A player's total as it is shown.
    public func total(_ i: Int) -> String { setup.mode == .knockout && out(i, before: count) ? "Out" : setup.mode.toPar ? signed(toPar(i)) : setup.mode == .speed ? Match.time(points(i)) : "\(points(i))" }
    public static func time(_ s: Int) -> String { "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)" }

    public static func term(_ strokes: Int, _ par: Int) -> String {
        if strokes == 1 { return "Hole in One" }
        switch strokes - par { case ...(-3): return "Albatross"; case -2: return "Eagle"; case -1: return "Birdie"; case 0: return "Par"; case 1: return "Bogey"; case 2: return "Double Bogey"; case 3: return "Triple Bogey"; default: return "+\(strokes - par)" }
    }
}
public func signed(_ n: Int) -> String { n == 0 ? "E" : n > 0 ? "+\(n)" : "\u{2212}\(-n)" }

/// Suggests a club and a line, like a caddie. Also plays whole rounds for the tests.
public struct Caddie {
    /// Aims at the pin when it can be reached, and down the middle when it cannot.
    public static func plan(_ h: Hole, from p: V3, tee: Bool, bag: [Int] = Array(Club.bag.indices), boost: (Int) -> Double = { _ in 1 }) -> (club: Int, heading: Double, target: V3, power: Double, shape: Shape) {
        if tee, let g = h.gate, flat(p, h.tee) < 1, bag.contains(g.club) { return (g.club, g.heading, g.target, min(1 / boost(g.club), 1), g.shape) }
        let lie = h.surface(p.x, p.z), left = flat(p, h.pin); if lie == .green || (lie == .fringe && left < 14) { return (Club.putterIndex, heading(from: p, to: h.pin), h.pin, 0, Shape()) }
        let least = tee ? 0 : lie == .fairway || lie == .tee ? 1 : lie == .rough ? 2 : 3, clubs = bag.filter { $0 < Club.putterIndex }, first = clubs.first { $0 >= least } ?? clubs.last ?? 0
        func far(_ c: Int) -> Double { Club.bag[c].carry * lie.share(Club.bag[c]) * boost(c) }
        // Uphill plays longer and downhill plays shorter.
        func plays(_ t: V3) -> Double { flat(p, t) + (t.y - p.y) * 0.9 }
        let s0 = h.along(p); var target = h.pin
        if plays(h.pin) > far(first) + 4 { target = h.point(at: min(s0 + far(first) + 12, h.length - 34))
            // Lay up short of a gap it cannot carry.
            var s = s0 + far(first) + 12; while s > s0 + 60 { let q = h.point(at: min(s, h.length)); let k = h.surface(q.x, q.z), ahead = h.point(at: min(s + 9, h.length)), a = h.surface(ahead.x, ahead.z); if (k == .fairway || k == .rough || k == .green) && a != .water && a != .sand { target = q; break }; s -= 6 } }
        let want = plays(target) * (target == h.pin ? 0.975 : 0.96); var club = first
        for c in clubs where c >= first && far(c) >= want { club = c }
        let plain = (club, heading(from: p, to: target), target, clamp(want / far(club), 0.05, 1), Shape())
        // Hits it in the head first. If a tree or water is in the way, it looks for the best way round the corner.
        func cost(_ c: Int, _ way: Double, _ power: Double) -> (Double, Bool) {
            var f = Flight(at: p); f.hit(Shot(club: c, power: power, heading: way), on: lie); var hits = 0.0; while f.state.moving { f.step(h); for e in f.events { if e == .leaves || e == .wood { hits += 1 } } }
            if f.state == .holed { return (0, true) }; let wet = f.state == .water || f.state == .out, k = h.surface(f.p.x, f.p.z), rest = max(h.length - h.along(f.p), 0) + (k == .green ? 0 : 8), bad = k == .sand || k == .waste ? 22.0 : k == .deep ? 30 : k == .rough ? 7 : 0
            let q = h.point(at: min(h.along(f.p) + 60, h.length)), blind = !wet && k != .green && h.trees.contains { t in guard t.kind < 3 else { return false }; let d = V2(q.x - f.p.x, q.z - f.p.z), l = max(hypot(d.x, d.y), 1), g = V2(t.x - f.p.x, t.z - f.p.z), a = (g.x * d.x + g.y * d.y) / l; return a > 0 && a < min(l, 28) && abs(g.x * d.y - g.y * d.x) / l < 3 }
            return (rest + bad + min(hits, 3) * 18 + (wet ? 190 : 0) + (blind ? 25 : 0), !wet && hits == 0)
        }
        let (c0, clean) = cost(plain.0, plain.1, plain.3); if clean { return plain }; var best = plain, low = c0 - 6
        func attempt(_ t: V3) { let want = max(plays(t) * 0.96, 8); var c = first; for k in clubs where k >= first && far(k) >= want { c = k }; let w = clamp(want / far(c), 0.05, 1), a = heading(from: p, to: t), v = cost(c, a, w).0; if v < low { low = v; best = (c, a, t, w, Shape()) } }
        for d in stride(from: 40.0, through: far(first) + 12, by: 14) { let s = s0 + d; if s < h.length + 5 { let q = h.point(at: min(s, h.length)), n = h.point(at: min(s + 5, h.length)), m = h.point(at: max(min(s + 5, h.length) - 10, 0)), l = max(flat(n, m), 0.1); for o in [0.0, -9, 9] { attempt(h.on(q.x - (n.z - m.z) / l * o, q.z + (n.x - m.x) / l * o)) } } }
        return best
    }
    /// How hard to putt: the distance, plus what the climb costs, plus a little.
    public static func putt(_ h: Hole, from p: V3, range: Double) -> Double { let up = h.pin.y - p.y; return clamp((flat(p, h.pin) + up * Flight.g * 5 / 7 / Surface.greenDrag + 0.35) / range, 0.02, 1) }
    public static func range(_ left: Double) -> Double { clamp(left * 1.7, 3, 45) }
}
