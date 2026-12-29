import AppKit
import simd
import GolfCore

func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
/// Lets waiting messages in without stopping for any.
func sip() { for _ in 0..<6 { RunLoop.main.run(mode: .default, before: .distantPast) } }
/// The picture and everything written over it, as one image.
func compose(_ r: Renderer, _ f: Frame, _ views: [NSView], _ w: Int, _ h: Int) -> CGImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.draw(r.picture(f, w, h), in: CGRect(x: 0, y: 0, width: w, height: h)); c.scaleBy(x: CGFloat(w) / views[0].bounds.width, y: CGFloat(h) / views[0].bounds.height)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); func paint(_ v: NSView) { guard !v.isHidden, v.alphaValue > 0.01 else { return }; c.saveGState(); c.translateBy(x: v.frame.minX, y: v.frame.minY); c.setAlpha(v.alphaValue); c.beginTransparencyLayer(auxiliaryInfo: nil); v.draw(v.bounds); c.endTransparencyLayer(); v.subviews.forEach(paint); c.restoreGState() }
    views.forEach(paint); NSGraphicsContext.current = nil; return c.makeImage()!
}
/// --shots <folder>: a two-player round played by pretend fingers, with pictures along the way. No window.
func shots(_ folder: String) throws {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true); let r = try Renderer(); r.renderScale = 0.8; let W = 1470, H = 956, box = NSRect(x: 0, y: 0, width: W, height: H), hud = HUD(frame: box), menu = MenuView(frame: box), link = Link(); menu.link = link
    if !args.contains("--play") {
        r.renderScale = 1; menu.prefs.names = ["Ana", "Ben", "Player 3"]; menu.prefs.colors = [0, 1, 2]; menu.prefs.bots = [-1, 1, 2]; menu.prefs.best = [0: -3]; menu.prefs.setup.course = 5; menu.code = "K7M"; let s = Stage(Hole(Course.all[0].holes[0], .park), r.device); r.show(s)
        for p in [Page.here, .near, .how, .settings] { menu.page = p; if p == .here { menu.point(CGPoint(x: 200, y: 660)); for k in 0..<14 { menu.tick(Double(k) * 0.03) } }; save(compose(r, drone(s.hole, 6), [menu], W, H), "\(folder)/menu-\(p).jpg"); menu.point(nil) }
        try link.host(name: "Ana", color: 0, setup: Setup(course: 2, mode: .skins), announce: false); pump(0.2); menu.page = .near; save(compose(r, drone(s.hole, 6), [menu], W, H), "\(folder)/menu-lobby.jpg"); link.stop()
    }
    let course = opt("--course").flatMap(Int.init) ?? 0, mode = Mode(rawValue: opt("--mode").flatMap(Int.init) ?? 0) ?? .stroke, g = Game(Setup(course: course, mode: mode, count: 3, seed: 7), [Player(id: 0, name: "Ana", color: 0), { var p = Player(id: 1, name: "Chip", color: 1); p.bot = 1; return p }()], renderer: r, sound: nil), bot = Bot(3, error: 0.05); if let s = opt("--swing"), let k = Shape.all.first(where: { $0.name == s }) { bot.shape = k }; var seen: [String: Double] = [:], n = 0
    var theirs = 0, cupped = 0, cups = 0, bags = 0
    func snap(_ k: String) { hud.update(g); save(compose(r, g.frame(), [hud], W, H), "\(folder)/\(String(format: "%02d", n))-\(k).jpg"); n += 1 }
    let dt = 1 / 60.0; for _ in 0..<30000 {
        if g.phase == .loading { pump(0.01) }; if g.botTurn { theirs += 1; if theirs % 300 == 0 { g.skip() } } else { bot.step(g, dt) }; if g.tracker.stroke != nil { hud.swings += 1 }; g.step(dt); let t = g.clock - g.since
        for (k, at) in [("intro", 0.9), ("intro2", 3.0), ("aim", 0.5), ("swing", 1.42), ("fly", 0.12), ("fly", 0.5), ("fly2", 2.8), ("rest", 0.6), ("board", 1.5), ("over", 2.0)] where k.hasPrefix("\(g.phase)") && t >= at && t < at + dt * 1.5 || k == "swing" && g.phase == .aim && t >= at && t < at + dt * 1.5 { let key = "\(k)\(g.putting && ["aim", "swing", "fly", "rest"].contains(k) ? "-putt" : "")"; if (seen[key] ?? 0) < (k.hasPrefix("intro") || k == "board" ? 1 : 2) { seen[key, default: 0] += 1; snap(key) } }
        if g.ball.inCup { cupped += 1; if cupped % 7 == 1 && cups < 6 { cups += 1; snap("cup") } }
        if g.phase == .aim && !g.putting && t >= 0.7 && bags < 2 { bags += 1; g.take(bags == 1 ? 5 : 10); hud.choosing = true; hud.mouse = CGPoint(x: 100, y: 300); snap("bag"); hud.choosing = false; g.take(g.plan.club); if bags == 1 { hud.choosing = true; g.plan(true); g.place(0.56, 0.6, aspect: Double(W) / Double(H)); for _ in 0..<90 { g.step(dt) }; snap("top"); hud.choosing = false; g.plan(false) } }
        if g.phase == .board && t > 2 { g.skip() }; if g.phase == .over && t > 2.1 { break }
    }
    print("shots: a bot had \(theirs) frames, ended in \(g.phase), \(g.match.card)"); if g.phase != .over { exit(1) }
}
/// --pair: two copies play three holes together over this Mac's own loopback, and must agree on every score.
func pair() throws {
    let r = try Renderer(), a = Link(), b = Link(); var ga: Game?, gb: Game?, bad = ""; let mode = Mode(rawValue: opt("--mode").flatMap(Int.init) ?? 0)!; b.lost = { bad = $0 }
    a.heard = { if case .start(let p, let s) = $0 { ga = Game(s, p, renderer: r, sound: nil, link: a) } else { ga?.heard($0) } }; b.heard = { if case .start(let p, let s) = $0 { gb = Game(s, p, renderer: r, sound: nil, link: b) } else { gb?.heard($0) } }
    try a.host(name: "Ana", color: 0, setup: Setup(course: 2, mode: mode, count: 3), announce: false); while a.port == 0 { pump(0.01) }; b.join(Link.local(a.port), name: "Ben", color: 0); while a.players.count < 2 { pump(0.01) }; a.start(); while gb == nil { pump(0.01) }
    let ba = Bot(1, error: 0.05), bb = Bot(2, error: 0.05); var steps = 0, off: Float = 0, gone = false, calm = Date(), slowest = 0.0; while !(ga!.phase == .over && (gone || gb!.phase == .over)) && steps < 60000 && bad.isEmpty {
        steps += 1; if ga!.phase == .loading || gb!.phase == .loading { pump(0.01) } else if steps % 3 == 0 { sip() }; ba.step(ga!, 1 / 60.0); ga!.step(1 / 60.0); if !gone { bb.step(gb!, 1 / 60.0); gb!.step(1 / 60.0); 
            // Both stand still: the ball seen on one Mac must be where it is on the other. The test runs faster than life, so the network is given real time to deliver.
            if ga!.phase == .aim && gb!.phase == .aim, ga!.match.hole == gb!.match.hole { let d0 = simd_distance(ga!.others[0].at, F3(gb!.ball.p)); if d0 > 1 { let t = Date(); while simd_distance(ga!.others[0].to, F3(gb!.ball.p)) > 0.5 && Date().timeIntervalSince(t) < 1 { gb!.shareBall(); pump(0.002) }; slowest = max(slowest, Date().timeIntervalSince(t)) }; off = max(off, simd_distance(ga!.others[0].to, F3(gb!.ball.p))) } }; _ = calm; calm = Date()
        if args.contains("--quit"), ga!.match.hole == 1, !gone { gone = true; b.lost = nil; b.stop() }
    }
    let ok = ga!.phase == .over && (gone ? ga!.players[1].gone : gb!.phase == .over && ga!.match.card == gb!.match.card && ga!.match.standings == gb!.match.standings && off < 1) && bad.isEmpty; print("pair \(mode)\(gone ? " with a guest leaving" : ""): \(ok ? "agree" : "DIFFER") after \(steps / 60) s of play, other ball off by at most \(off) m, longest wait for news \(Int(slowest * 1000)) ms, \(ga!.match.card) / \(gb!.match.card) \(bad)"); exit(ok ? 0 : 1)
}
/// --bench: how long the graphics chip needs for a full-screen picture.
func bench() throws { let r = try Renderer(); for c in [0, 1, 3, 5] { let h = Hole(Course.all[c].holes[2], Course.all[c].theme); r.show(Stage(h, r.device)); var f = Frame(); let t = F3(h.tee); f.focus = t; f.balls = [(t, F3(1, 1, 1))]; f.club = (0, move(t)); f.camera = Camera(eye: t + F3(0.34, 1.26, 2.35), look: t + F3(0, 0.55, -14), fov: 52); for s in [1.0, 0.8, 0.6] { r.renderScale = s; var all: [Double] = []; for _ in 0..<24 { _ = r.picture(f, 2560, 1664); pump(0.002); all.append(r.gpuMS) }; all.sort(); print(Course.all[c].name, "scale", s, String(format: "%.1f ms (best %.1f)", all[12], all[1])) } } }
