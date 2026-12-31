import WASILibc

// What the page can ask the game. Text goes both ways as UTF-8, everything else as plain numbers.
nonisolated(unsafe) var game: Game?, draw = Renderer(), noise_ = Sound(), link: Link?, reply: [UInt8] = [], kept: [[UInt8]] = [], block: [Float] = [], lines: [Vert] = [], meshes: [Int: [Vert]] = [:], files: [Int] = [], plain: [Course] = [], shown: Stage?, picture: [UInt8] = [], ringAt = 0.0
struct Facts { var trees: Double, sea: Bool }
nonisolated(unsafe) var facts: [String: Facts] = [:], numbers: [String: Int] = [:]

func give(_ b: [UInt8]) -> Int32 { reply = b; return Int32(b.count) }
func quote(_ s: String) -> String { var t = "\""; for u in s.unicodeScalars { if u == "\"" || u == "\\" { t += "\\" }; if u.value > 31 { t.unicodeScalars.append(u) } }; return t + "\"" }
func short(_ v: Double) -> String { v.isFinite ? "\((v * 1000).rounded() / 1000)" : "0" }
func rgb(_ c: F3) -> String { "[\(Int(c.x * 255)),\(Int(c.y * 255)),\(Int(c.z * 255))]" }
func read(_ p: UnsafeMutableRawPointer) -> Reader { Reader(p: UnsafeRawPointer(p)) }

@_expose(wasm, "alloc") @_cdecl("g_alloc") func alloc(_ n: Int32) -> UnsafeMutableRawPointer { UnsafeMutableRawPointer.allocate(byteCount: Int(max(n, 8)), alignment: 16) }
@_expose(wasm, "drop") @_cdecl("g_drop") func drop(_ p: UnsafeMutableRawPointer) { p.deallocate() }
@_expose(wasm, "answer") @_cdecl("g_answer") func answer() -> UnsafePointer<UInt8> { reply.withUnsafeBufferPointer { $0.baseAddress! } }

/// The list of courses: names and pars. The land comes later, only for the ones that are played.
@_expose(wasm, "index") @_cdecl("g_index") func index(_ p: UnsafeMutableRawPointer) -> Int32 {
    var q = read(p); var real: [Course] = []
    for i in 0..<q.int() { let name = q.text(), place = q.text(), about = q.text(), theme = Theme(rawValue: q.int())!, trees = q.num(), sea = q.int() == 1, star = q.int(), n = q.int(); facts[name] = Facts(trees: trees, sea: sea); numbers[name] = i
        let holes = (0..<n).map { _ in HoleSpec(name: q.text(), par: q.int(), path: [], half: 15, green: (14, 12, 0), bunkers: [], ponds: [], gaps: [], trees: trees) }; real.append(Course(name: name, about: about, theme: theme, star: min(max(star - 1, 0), n - 1), holes: holes, place: place)) }
    Course.all = Course.order(real)
    let list = Course.all.map { c in "{\"name\":\(quote(c.name)),\"place\":\(quote(c.place)),\"about\":\(quote(c.about)),\"par\":\(c.par),\"level\":\(c.level),\"file\":\(numbers[c.name]!),\"holes\":\(c.holes.count)}" }.joined(separator: ",")
    let modes = Mode.shown.map { "{\"id\":\($0.rawValue),\"name\":\(quote($0.name)),\"about\":\(quote($0.about)),\"short\":\($0.landing)}" }.joined(separator: ",")
    return give(Array("{\"courses\":[\(list)],\"modes\":[\(modes)],\"levels\":[\(Course.levels.map(quote).joined(separator: ","))]}".utf8))
}
@_expose(wasm, "course") @_cdecl("g_course") func course(_ i: Int32, _ p: UnsafeMutableRawPointer) {
    var q = read(p); let land = Land(&q); var long = 0; let c = Course.all[Int(i)], f = facts[c.name]!
    Course.all[Int(i)].holes = (0..<q.int()).map { _ in
        let name = q.text(), par = q.int(), at = [q.num(), q.num()], turn = q.num(), path = (0..<q.int()).map { _ in [q.num(), q.num()] }, green = q.ints(); func many() -> [[Int]] { (0..<q.int()).map { _ in q.ints() } }
        let fair = many(), tees = many(), bunkers = many(), water = many(), isles = many(), woods = many(), has = q.int() == 1, l = q.num()
        let h = RealHole(name: name, par: par, at: at, turn: turn, path: path, green: green, fair: fair, tees: tees, bunkers: bunkers, water: water, isles: isles, woods: woods, level: has ? l : nil)
        var s = HoleSpec(name: name, par: par, path: Site.path(h), half: 15, green: (14, 12, 0), bunkers: [], ponds: [], gaps: [], trees: f.trees, site: Site(hole: h, land: land, sea: f.sea, trees: f.trees, bend: Bend(h)))
        if par > 3 { long += 1; let e = s.path.last!; s.gate = abs(e.x) > e.y * 0.07 ? (e.x > 0 ? 1 : -1) : long % 2 == 1 ? 1 : -1 }; return s }
}
/// Which courses a game needs, as numbers in the list.
@_expose(wasm, "needs") @_cdecl("g_needs") func needs(_ c: Int32, _ m: Int32, _ n: Int32) -> Int32 { let s = Setup(course: Int(c), mode: Mode(rawValue: Int(m)) ?? .stroke, count: Int(n)); return give(Array("[\(Set(s.holes.map(\.course)).sorted().map(String.init).joined(separator: ","))]".utf8)) }
/// For the helper: builds one hole and packs it up.
@_expose(wasm, "build") @_cdecl("g_build") func build(_ c: Int32, _ m: Int32, _ n: Int32, _ seed: Int32, _ k: Int32) -> Int32 { let s = Setup(course: Int(c), mode: Mode(rawValue: Int(m)) ?? .stroke, count: Int(n), seed: Int(seed)); var w = Writer(); Stage(s.build(Int(k))).pack(&w); return give(w.b) }
@_expose(wasm, "deliver") @_cdecl("g_deliver") func deliver(_ k: Int32, _ p: UnsafeMutableRawPointer) { guard let g = game, Int(k) < g.setup.holes.count else { return }; var q = read(p); let h = g.setup.holes[Int(k)], c = Course.all[h.course], o = Hole(ready: &q, c.holes[h.hole], c.theme, seed: g.setup.seed &+ Int(k)); g.deliver(Int(k), Stage(ready: &q, o)) }

/// role: 0 alone, 1 host, 2 guest. Then the players: id, colour, bot (-1: a person), name.
@_expose(wasm, "begin") @_cdecl("g_begin") func begin(_ p: UnsafeMutableRawPointer) {
    var q = read(p); let s = Setup(course: q.int(), mode: Mode(rawValue: q.int()) ?? .stroke, count: q.int(), seed: q.int()), role = q.int(), me = q.int(); let P = (0..<q.int()).map { _ -> Player in let id = q.int(), c = q.int(), b = q.int(); var p = Player(id: id, name: q.text(), color: c); if b >= 0 { p.bot = b }; return p }
    draw = Renderer(); shown = nil; noise_.list = []; link = role == 0 ? nil : Link(role == 1 ? .host : .guest, me); game = Game(s, P, renderer: draw, sound: noise_, link: link)
}
@_expose(wasm, "end") @_cdecl("g_end") func end() { game = nil; link = nil; shown = nil; draw = Renderer() }

@_expose(wasm, "fingers") @_cdecl("g_fingers") func fingers(_ n: Int32, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ t: Double) {
    guard let g = game, !g.botTurn, g.phase == .aim else { return }; var f: [Finger] = []; if n > 0 { f.append(Finger(id: 1, pos: V2(x0, y0))) }; if n > 1 { f.append(Finger(id: 2, pos: V2(x1, y1))) }; if g.planning { return }; g.tracker.update(f, at: t); g.swish()
}
@_expose(wasm, "poll") @_cdecl("g_poll") func poll(_ t: Double) { if let g = game, g.phase == .aim, !g.botTurn { g.tracker.poll(t) } }
/// Everything a key or a button can do.
@_expose(wasm, "act") @_cdecl("g_act") func act(_ k: Int32, _ a: Double, _ b: Double, _ c: Double) {
    guard let g = game else { return }; if g.botTurn && ![1, 2].contains(k) { return }
    switch k {
    case 1: g.fast = a > 0; case 2: g.skip(); case 3: g.turn(by: a); case 4: g.change(Int(a)); case 5: g.take(Int(a)); case 6: if let s = Style(rawValue: Int(a)) { g.play(s) }; case 7: g.plan(a > 0); case 8: g.close(a > 0)
    case 9: g.place(a, b, aspect: c); case 10: g.hold(); case 11: g.loosen(); case 12: g.strength(a); case 13: g.nudge(a); case 14: g.sidle(a); case 15: g.showFull = a > 0; case 16: g.showFlag = a > 0; case 17: g.cycle(); case 18: g.looking = a > 0 && g.phase == .aim
    case 19: g.favour(Shape(back: a, through: b)); case 20: g.remark(Int(a)); case 21: g.pan(a, b, c); case 22: g.cloth = Int(a); case 23: g.tracker.cancel(); default: break }
}
// What the others say.
@_expose(wasm, "heardBall") @_cdecl("g_heardBall") func heardBall(_ id: Int32, _ h: Int32, _ x: Double, _ y: Double, _ z: Double, _ s: Int32, _ n: Int32) { game?.heard(.ball(id: Int(id), hole: Int(h), x: x, y: y, z: z, state: BallState(rawValue: Int(s)) ?? .rest, strokes: Int(n))) }
@_expose(wasm, "heardDone") @_cdecl("g_heardDone") func heardDone(_ id: Int32, _ h: Int32, _ n: Int32, _ l: Double) { game?.heard(.done(id: Int(id), hole: Int(h), strokes: Int(n), left: l)) }
@_expose(wasm, "heardOther") @_cdecl("g_heardOther") func heardOther(_ k: Int32, _ a: Int32, _ b: Int32) { switch k { case 0: game?.heard(.next(Int(a))); case 1: game?.heard(.finish); case 2: game?.heard(.say(id: Int(a), what: Int(b))); case 3: game?.heard(.left(id: Int(a))); default: break } }

/// One step of the game, and what to draw. The answer is a list of numbers; the thin lines are in `lines`.
@_expose(wasm, "frame") @_cdecl("g_frame") func frame(_ dt: Double) -> UnsafePointer<Float>? {
    guard let g = game else { return nil }; g.step(dt); let f = g.frame(); lines = f.lines; let s = draw.stage; var b: [Float] = [Float(draw.turn), s == nil ? 0 : 1]
    func v(_ p: F3) { b += [p.x, p.y, p.z] }; v(f.camera.eye); v(f.camera.look); b.append(f.camera.fov); b.append(f.time); v(f.wind); b.append(f.grid); v(f.focus); b += [f.blades ? 1 : 0, f.flag ? 1 : 0, Float(f.cloth), Float(lines.count)]      // 2...20
    b.append(Float(f.club?.kind ?? -1)); b.append(Float(f.club?.look ?? 0)); let m = f.club?.m ?? float4x4(); for c in [m.columns.0, m.columns.1, m.columns.2, m.columns.3] { b += [c.x, c.y, c.z, c.w] }      // 21...38
    b.append(Float(f.balls.count)); for q in f.balls { v(q.p); v(q.c) }; block = b; return block.withUnsafeBufferPointer { $0.baseAddress! }
}
@_expose(wasm, "linesAt") @_cdecl("g_linesAt") func linesAt() -> UnsafeRawPointer { lines.withUnsafeBytes { $0.baseAddress ?? UnsafeRawPointer(bitPattern: 16)! } }
/// The hole on show: where it is and how it is lit.
@_expose(wasm, "stage") @_cdecl("g_stage") func stage() -> UnsafePointer<Float>? {
    guard let s = draw.stage else { return nil }; shown = s; let h = s.hole, l = s.light, m = h.on(-2.6, -1.6), n = h.on(2.6, -1.6)
    block = [Float(h.nx), Float(h.nz), Float(h.x0), Float(h.z0), Float(h.water), h.sea ? 1 : 0, Float(h.theme.rawValue), Float(h.pin.x), Float(h.pin.y), Float(h.pin.z), l.sun.x, l.sun.y, l.sun.z, l.col.x, l.col.y, l.col.z, l.zenith.x, l.zenith.y, l.zenith.z, l.horizon.x, l.horizon.y, l.horizon.z, l.exposure, Float(m.x), Float(m.y), Float(m.z), Float(n.x), Float(n.y), Float(n.z), Float(s.outer.count)] + s.plants.map { Float($0.count) }
    return block.withUnsafeBufferPointer { $0.baseAddress! }
}
@_expose(wasm, "part") @_cdecl("g_part") func part(_ k: Int32) -> UnsafeRawPointer { let s = shown!, none = UnsafeRawPointer(bitPattern: 16)!; switch k { case 0: return s.hole.ground.withUnsafeBytes { $0.baseAddress! }; case 1: return s.edges.withUnsafeBytes { $0.baseAddress! }; case 2: return s.soil.withUnsafeBytes { $0.baseAddress! }; case 3: return s.outer.withUnsafeBytes { $0.baseAddress ?? none }; default: return s.plants[Int(k) - 4].withUnsafeBytes { $0.baseAddress ?? none } } }
/// Models. 0-11: plants, near and far. 20 ball, 21 pole, 22 flag, 23 marker, 100 and up: clubs.
@_expose(wasm, "mesh") @_cdecl("g_mesh") func mesh(_ k: Int32) -> Int32 {
    let i = Int(k), m: Mesh; if i < 12 { let near = i % 2 == 0; switch i / 2 { case 0: m = Plants.pine(near); case 1: m = Plants.broad(near); case 2: m = Plants.palm(near); case 3: m = Plants.cactus(near ? 12 : 7); case 4: m = Plants.bush(near ? 26 : 9); default: m = near ? Plants.boulder(9, 14) : Plants.boulder(5, 8) } } else { switch i { case 20: m = Gear.ball(); case 21: m = Gear.pole(); case 22: m = Gear.flag(); case 23: m = Gear.marker(); default: m = Gear.club((i - 100) % 10, (i - 100) / 10) } }
    var w = Writer(); w.raw(m.v); return give(Array(w.b.dropFirst(4)))
}
/// The hole from above, for the map: width and height, then its box, then the picture.
@_expose(wasm, "map") @_cdecl("g_map") func map() -> Int32 {
    guard let h = draw.stage?.hole else { return 0 }; let xs = h.line.map { $0.p.x }, zs = h.line.map { $0.p.y }, x0 = xs.min()! - 42, x1 = xs.max()! + 42, z0 = zs.min()! - 32, z1 = zs.max()! + 16, k = max((x1 - x0) / 220, (z1 - z0) / 440), w = Int((x1 - x0) / k), t = Int((z1 - z0) / k); var px = [UInt8](repeating: 255, count: w * t * 4)
    for y in 0..<t { for x in 0..<w { let X = x0 + (Double(x) + 0.5) * k, Z = z0 + (Double(y) + 0.5) * k, e = h.edges(X, Z), hi = h.height(X, Z); var c = h.theme == .desert ? F3(0.70, 0.44, 0.28) : h.theme == .links ? F3(0.55, 0.47, 0.26) : F3(0.20, 0.36, 0.17)
        if min(e.fair, e.green) < 7 { c = F3(0.26, 0.44, 0.20) }; if h.sea && hi < 0.85 { c = F3(0.90, 0.82, 0.64) }; if e.fair < 0 { c = F3(0.42, 0.66, 0.30) }; if e.tee < 0 { c = F3(0.48, 0.72, 0.36) }; if e.green < 0 { c = F3(0.60, 0.86, 0.44) }; if e.bunker < 0 { c = F3(0.95, 0.88, 0.70) }; if hi < h.water { c = F3(0.18, 0.52, 0.74) }
        for n in 0..<3 { px[(y * w + x) * 4 + n] = UInt8(min(max(c[n], 0), 1) * 255) } } }
    for q in h.trees where q.kind < 4 { let r = (q.kind == 3 ? 1.0 : 2.6 * q.size) / k, cx = (q.x - x0) / k, cy = (q.z - z0) / k; guard cx > -r, cy > -r, cx < Double(w) + r, cy < Double(t) + r else { continue }; for y in stride(from: max(Int(cy - r), 0), through: min(Int(cy + r), t - 1), by: 1) { for x in stride(from: max(Int(cx - r), 0), through: min(Int(cx + r), w - 1), by: 1) where hypot(Double(x) - cx, Double(y) - cy) < r { let i = (y * w + x) * 4; px[i] = q.kind == 1 ? 46 : 26; px[i + 1] = q.kind == 1 ? 92 : 64; px[i + 2] = 28 } } }
    var o = Writer(); o.int(w); o.int(t); o.num(x0); o.num(z0); o.num(x1 - x0); o.num(z1 - z0); return give(o.b + px)
}

/// Everything the page writes over the picture, and what is waiting: sounds, messages, holes to build.
@_expose(wasm, "news") @_cdecl("g_news") func news(_ aspect: Double) -> Int32 {
    guard let g = game else { return give(Array("null".utf8)) }; let m = g.match, t = g.tracker; var o = "{"
    func put(_ k: String, _ v: String) { if o.utf8.count > 1 { o += "," }; o += "\"\(k)\":\(v)" }; func num(_ k: String, _ v: Double) { put(k, short(v)) }; func str(_ k: String, _ v: String) { put(k, quote(v)) }; func flag(_ k: String, _ v: Bool) { put(k, v ? "true" : "false") }
    let phases: [(Game.Phase, String)] = [(.loading, "loading"), (.intro, "intro"), (.aim, "aim"), (.fly, "fly"), (.rest, "rest"), (.watch, "watch"), (.board, "board"), (.over, "over")]; str("phase", phases.first { $0.0 == g.phase }!.1); num("since", g.clock - g.since); num("hole", Double(m.hole)); num("turn", Double(draw.turn))
    put("want", "[\(g.wanted.map(String.init).joined(separator: ","))]"); g.wanted = []; put("sounds", "[" + noise_.list.map { "[\(quote($0.0.rawValue)),\(short($0.1))]" }.joined(separator: ",") + "]"); noise_.list = []; put("send", "[" + (link?.out ?? []).joined(separator: ",") + "]"); link?.out = []
    if let h = g.hole {
        num("par", Double(h.spec.par)); num("yards", Double(h.yards)); str("name", h.spec.name); str("course", Course.all[m.setup.holes[m.hole].course].name); num("stake", Double(m.stake(m.hole))); str("mode", m.setup.mode.name); num("count", Double(m.count)); num("cur", Double(g.cur)); flag("bot", g.botTurn); flag("host", g.link?.role != .guest); flag("putting", g.putting); flag("rushed", g.rushed)
        put("rows", "[" + m.players.indices.map { i in let q = m.turns[i], p = m.players[i], score = m.setup.mode == .speed && !q.done ? Match.time(m.points(i) + Int(q.clock) + q.strokes * 10) : m.tally(i) ?? m.total(i), what = p.gone ? "left" : m.out(i, before: m.hole) ? "" : q.done ? (m.setup.mode.landing ? m.result(i, m.hole) : "in \(m.card[i][m.hole] ?? 0)") : "Shot \(max(g.shot(i), 1))"; return "{\"name\":\(quote(p.name)),\"c\":\(rgb(tints[p.color])),\"score\":\(quote(score)),\"what\":\(quote(what)),\"gone\":\(p.gone)}" }.joined(separator: ",") + "]")
        let c = Club.bag[g.club], air = g.phase == .fly && !g.putting, l = air ? g.gone : g.left, up = g.climb; str("far", g.putting || (l < 30 && !air) ? feet(l) : "\(Int((l / yard).rounded())) yd"); str("lift", air ? "" : abs(up) < 0.04 ? "Level" : abs(up) < 0.6 ? "\(Int((abs(up) / foot * 12).rounded())) in \(up > 0 ? "up" : "down")" : "\(Int((abs(up) / foot).rounded())) ft \(up > 0 ? "up" : "down")")
        str("club", c.name); num("clubN", Double(g.club)); str("reach", g.putting ? "\(Int((g.range / foot).rounded())) ft at full" : "\(Int((g.carry(g.club) * g.share * g.style.share(g.club) / yard).rounded())) yd at full"); str("lie", g.lie.name + (g.share < 1 ? "  \(Int((g.share * 100).rounded()))%" : "")); flag("bad", g.share < 0.9); num("style", Double(g.style.rawValue)); str("stand", g.putting || air ? "" : g.stance.name); num("shot", Double(g.shot(g.cur)))
        put("bag", "[" + g.bag.map { "[\($0),\(quote(Club.bag[$0].name)),\(Int((g.carry($0) * ($0 == g.club ? g.share : 1) / yard).rounded()))]" }.joined(separator: ",") + "]"); put("styles", "[" + Style.of(g.club).map { "[\($0.rawValue),\(quote($0.name)),\(quote($0.about))]" }.joined(separator: ",") + "]")
        let w = g.wind; num("mph", (w.len * 2.237).rounded()); num("windTurn", atan2(w.x, -w.z) - (g.phase == .aim ? g.heading : 0)); put("ball", "[\(short(g.ball.p.x)),\(short(g.ball.p.z))]"); put("pin", "[\(short(h.pin.x)),\(short(h.pin.z))]"); if let r = g.ringSpot { put("ring", "[\(short(r.x)),\(short(r.z))]") }
        put("others", "[" + g.others.map { q in let p = g.players[q.i], s = g.says[p.id].map { remarks[$0.0] }, at = g.spot(q.at + F3(0, 0.25, 0), aspect: Float(aspect)); return "{\"at\":[\(short(Double(q.at.x))),\(short(Double(q.at.z)))],\"c\":\(rgb(tints[p.color])),\"name\":\(quote(p.name)),\"done\":\(m.turns[q.i].done),\"says\":\(quote(s ?? "")),\"on\":[\(at.map { "\(short(Double($0.x))),\(short(Double($0.y)))" } ?? "")]}" }.joined(separator: ",") + "]")
        flag("planning", g.planning); flag("close", g.closeUp); flag("pinned", g.pinned); flag("full", g.showFull); flag("flag", g.showFlag); if let q = g.want { num("goal", q); str("goalText", g.putting ? feet(q) : "\((q / yard * 10).rounded() / 10) yd") }; num("goalPower", g.wantPower); put("hint", "[\(g.hint.row),\(g.hint.column),\(quote(g.hint.name)),\(quote(g.hint.about)),\(short(g.hint.curve))]")
        // The swing.
        let after = g.phase != .aim, shape = after ? g.shape : t.shape, P = after ? g.path : t.trail.map { $0 - t.start }; str("swing", t.phase == .ready ? "ready" : t.phase == .back ? "back" : "through"); num("power", after ? g.power : t.pull); if let a = g.phase == .aim ? g.advice : g.swung?.want { num("advice", a) }; put("shape", "[\(shape.row),\(shape.column),\(quote(shape.name)),\(quote(shape.about))]"); let skip = max(P.count / 90, 1); put("path", "[" + P.indices.filter { $0 % skip == 0 || $0 == P.count - 1 }.map { "\(short(P[$0].x)),\(short(P[$0].y))" }.joined(separator: ",") + "]")
        if let q = g.swung { put("swung", "[\(short(q.power)),\(short(q.want)),\(short(q.pace))]") }; if let q = g.callout, g.clock - q.at < 2.4 { put("shout", "[\(quote(q.text)),\(quote(q.small)),\(rgb(q.color)),\(short(g.clock - q.at))]") }
        if g.phase == .board || g.phase == .over { let order = m.standings, best = order.first.map { a in order.filter { m.level($0, a) && !m.players[$0].gone } } ?? [], end = g.phase == .over
            str("title", !end ? "Hole \(m.hole + 1)" : m.players.count == 1 ? m.total(0) : best.count == 1 ? "\(m.players[best[0]].name) wins" : "It's a tie"); put("pars", "[" + (0..<m.count).map { "\(m.spec($0).par)" }.joined(separator: ",") + "]")
            put("card", "[" + order.map { i in "{\"name\":\(quote(m.players[i].name)),\"c\":\(rgb(tints[m.players[i].color])),\"total\":\(quote(m.total(i))),\"holes\":[\((0..<m.count).map { quote(m.result(i, $0)) }.joined(separator: ","))]}" }.joined(separator: ",") + "]") }
    }
    return give(Array((o + "}").utf8))
}
