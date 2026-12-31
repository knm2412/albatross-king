import AppKit
import simd
import GolfCore

func ink(_ c: F3, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: a) }
let gold = NSColor(srgbRed: 1, green: 0.80, blue: 0.20, alpha: 1), night = NSColor(srgbRed: 0.03, green: 0.07, blue: 0.06, alpha: 1)
enum Face { case wide, plain }
@discardableResult func text(_ s: String, _ p: CGPoint, _ size: CGFloat, _ w: NSFont.Weight = .semibold, _ c: NSColor = .white, align: CGFloat = 0, face: Face = .plain, shadow: Bool = false, most: CGFloat = 9999) -> CGFloat {
    var z = size; func make() -> NSAttributedString { var a: [NSAttributedString.Key: Any] = [.font: face == .wide ? NSFont.systemFont(ofSize: z, weight: w, width: .expanded) : NSFont.monospacedDigitSystemFont(ofSize: z, weight: w), .foregroundColor: c]; if shadow { let h = NSShadow(); h.shadowColor = NSColor(white: 0, alpha: 0.55); h.shadowBlurRadius = z * 0.25; h.shadowOffset = .init(width: 0, height: -1); a[.shadow] = h }; return NSAttributedString(string: s, attributes: a) }
    var t = make(); while t.size().width > most && z > 8 { z -= 1; t = make() }; let q = t.size(); t.draw(at: CGPoint(x: p.x - q.width * align, y: p.y)); return q.width
}
func plate(_ r: CGRect, _ radius: CGFloat = 12, _ c: NSColor = night.withAlphaComponent(0.62)) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
func dot(_ p: CGPoint, _ r: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)).fill() }

/// A piece of the screen that is only painted again when what it shows has changed.
final class Panel: NSView {
    private var stamp = "", paint: ((CGRect) -> Void)?
    func show(_ s: String, _ r: CGRect, _ p: @escaping (CGRect) -> Void) { isHidden = false; if frame != r { frame = r; needsDisplay = true }; if s != stamp || paint == nil { stamp = s; paint = p; needsDisplay = true } }
    override func draw(_ d: NSRect) { paint?(bounds) }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

/// Everything written over the picture while playing.
final class HUD: NSView {
    private let plaque = Panel(), map = Panel(), club = Panel(), pad = Panel(), big = Panel(), tags = Panel(), card = Panel(), tip = Panel(), fade = Panel(), clubs = Panel(), dial = Panel(), pick = Panel(), lens = Panel()
    /// The bag is open and the pointer is free to choose from it.
    var choosing = false, mouse: CGPoint?; private var spots: [(r: CGRect, club: Int?, style: Style?)] = []
    private var mapKey = "", mapPicture: CGImage?, mapBox = (x: 0.0, z: 0.0, w: 1.0, h: 1.0); var swings = 0, showTips = true
    override init(frame: NSRect) { super.init(frame: frame); for p in [tags, plaque, map, club, clubs, pad, lens, dial, pick, tip, card, big, fade] { p.wantsLayer = true; addSubview(p) } }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    func update(_ g: Game) {
        let W = bounds.width, H = bounds.height, m = match(g), aim = g.phase == .aim || g.phase == .fly || g.phase == .rest, play = aim || g.phase == .watch
        // Black while a hole is being built, then a quick fade in.
        let dark = g.phase == .loading ? 1 : g.phase == .intro ? max(0, 1 - (g.clock - g.since) * 2.2) : 0; fade.isHidden = dark <= 0; if dark > 0 { fade.show("", bounds) { r in NSColor.black.setFill(); r.fill() }; fade.alphaValue = CGFloat(dark) }
        guard let h = g.hole else { [plaque, map, club, clubs, pad, big, tags, card, tip, dial, pick, lens].forEach { $0.isHidden = true }; return }
        plaque.isHidden = g.phase == .board || g.phase == .over; map.isHidden = !play && g.phase != .intro; club.isHidden = !aim; pad.isHidden = g.phase != .aim && !(g.phase == .fly && g.clock - g.since < 1.8 && !g.ball.inCup)
        if !plaque.isHidden { holePlaque(g, m, h, H) }; if !map.isHidden { holeMap(g, h, W, H) }; if aim { clubCard(g, h) }; if !pad.isHidden { swingPad(g, W) }; swingPath(g, W); bagList(g, H); powerDial(g, W)
        shout(g, W, H); nameTags(g); scorecard(g, m, W, H)
        let hint = g.botTurn ? "\(g.players[g.cur].name) is playing. Hold Space to speed up" : g.planning ? "\(Int((g.wantPower * 100).rounded()))% power, \(g.putting ? feet(g.want ?? 0) : "\(Int(((g.want ?? 0) / yard).rounded())) yards") before wind.  \(g.pinned ? "Click the ground to move it" : "Move to aim, click to set")" : choosing ? "Click a club or a shot" : g.phase == .aim && !g.putting && g.hint.curve != 0 && g.tracker.phase == .ready ? "\(g.hint.about) it round the trees: pull back to \("ABC".map(String.init)[g.hint.row]), push through to \(g.hint.column + 1)" : !showTips || swings > 2 || g.phase != .aim ? (g.phase == .intro && g.clock - g.since > 0.8 ? "Tap to skip" : g.phase == .fly && swings < 8 && !g.fast ? "Hold Space to speed up" : g.phase == .watch ? "Waiting for the others" : g.phase == .board ? (g.link?.role == .guest ? "The host moves on" : "Tap to go on") : "") : g.putting ? "Pull back, push through. The arrows run downhill." : swings == 0 ? "One finger: pull back to A, B or C, push through to 1, 2 or 3" : swings == 1 ? "Two fingers: slide to aim, up and down for clubs" : "S for a different shot. C opens the bag"
        tip.isHidden = hint.isEmpty; if !hint.isEmpty { let w = CGFloat(hint.count) * 8.6 + 48; tip.show(hint, CGRect(x: (W - w) / 2, y: 26, width: w, height: 38)) { r in plate(r, 19); text(hint, CGPoint(x: r.midX, y: r.midY - 10), 16, .semibold, align: 0.5) } }
    }
    private func match(_ g: Game) -> Match { g.match }
    enum Knob { case close, less, more, power(Double), done, full, flag }
    private var knobs: [(r: CGRect, k: Int)] = []
    /// Aiming: a big button that says how to pick the spot. Picking: the power, a close-up of the spot, and done.
    private func powerDial(_ g: Game, _ W: CGFloat) {
        let ready = g.phase == .aim && !g.botTurn && g.tracker.phase == .ready; pick.isHidden = !ready || choosing; dial.isHidden = !g.planning
        if !pick.isHidden { let set = g.want != nil, s = set ? "\(Int((g.wantPower * 100).rounded()))% power set.  Click to change" : "Click: pick where it lands", w: CGFloat = 300; pick.show(s, CGRect(x: (W - w) / 2, y: 74, width: w, height: 44)) { r in plate(r, 12, gold); text(s, CGPoint(x: r.midX, y: r.midY - 11), 17, .bold, .black, align: 0.5, most: r.width - 24) } }
        guard g.planning else { knobs = []; return }
        let w = max(420, min(620, W - 640)), x = max(298, (W - w) / 2), box = CGRect(x: x, y: 74, width: w, height: 116), bar = CGRect(x: 214, y: 8, width: w - 214 - 172, height: 62)
        let rs = [CGRect(x: 10, y: 10, width: 134, height: 58), CGRect(x: 154, y: 10, width: 48, height: 58), CGRect(x: w - 160, y: 10, width: 48, height: 58), bar, CGRect(x: w - 102, y: 10, width: 92, height: 58)] + (g.putting ? [.zero, CGRect(x: 10, y: 76, width: w - 20, height: 30)] : [CGRect(x: 10, y: 76, width: w / 2 - 15, height: 30), CGRect(x: w / 2 + 5, y: 76, width: w / 2 - 15, height: 30)]); knobs = rs.enumerated().map { ($1.offsetBy(dx: x, dy: 74), $0) }
        let over = mouse.flatMap { m in knobs.first { $0.r.contains(m) }?.k } ?? -1, p = g.wantPower, near = g.closeUp, far = g.putting ? feet(g.want ?? 0) : String(format: "%.1f yd", (g.want ?? 0) / yard)
        dial.show("\(g.putting) \(g.showFlag) \(g.showFull) \(Int(p * 200)) \(near) \(over) \(far)", box) { r in
            plate(r, 14, night.withAlphaComponent(0.9)); func key(_ i: Int, _ s: String, _ size: CGFloat, _ on: Bool) { plate(rs[i], 9, on ? gold : NSColor(white: 1, alpha: over == i ? 0.34 : 0.16)); text(s, CGPoint(x: rs[i].midX, y: rs[i].midY - size * 0.62), size, .bold, on ? .black : .white, align: 0.5) }
            key(0, near ? "Zoom out  Z" : "Close up  Z", 16, near); key(1, "−", 28, false); key(2, "+", 28, false); key(4, "Done", 18, true); key(6, g.showFlag ? "Take the flag out  G" : "Put the flag back  G", 15, false); if !g.putting { key(5, g.showFull ? "Hide the 100% line  H" : "Show the 100% line  H", 15, false) }
            text("\(Int((p * 100).rounded()))%", CGPoint(x: bar.minX, y: 38), 22, .black, gold); text(far, CGPoint(x: bar.maxX, y: 41), 17, .bold, align: 1); let t = CGRect(x: bar.minX, y: 20, width: bar.width, height: 10); plate(t, 5, NSColor(white: 1, alpha: 0.25)); plate(CGRect(x: t.minX, y: t.minY, width: max(10, t.width * CGFloat(p)), height: 10), 5, gold); dot(CGPoint(x: t.minX + t.width * CGFloat(p), y: t.midY), 9, .white) }
    }
    /// What the pointer is on in the power panel.
    func knob(_ p: CGPoint) -> Knob? { guard !dial.isHidden, let q = knobs.first(where: { $0.r.contains(p) }) else { return nil }; return [.close, .less, .more, .power(Double((p.x - q.r.minX) / q.r.width)), .done, .full, .flag][q.k] }

    private func holePlaque(_ g: Game, _ m: Match, _ h: Hole, _ H: CGFloat) {
        let rows = m.players.indices.map { i -> (String, F3, String, String, Bool, Bool) in let t = m.turns[i]; let score = m.setup.mode == .speed && !t.done ? Match.time(m.points(i) + Int(t.clock) + t.strokes * 10) : m.tally(i) ?? m.total(i)
            return (m.players[i].name, tints[m.players[i].color], score, m.players[i].gone ? "left" : m.out(i, before: m.hole) ? "" : t.done ? (m.setup.mode.landing ? m.result(i, m.hole) : "in \(m.card[i][m.hole] ?? 0)") : "Shot \(max(g.shot(i), 1))", i == g.cur && g.shared, m.players[i].gone) }
        let c = Course.all[m.setup.holes[m.hole].course], small = "\(c.name)", won = m.tally(0) != nil, stake = m.stake(m.hole), key = "\(m.hole) \(won) \(rows)", w: CGFloat = 262, h0 = 92 + CGFloat(rows.count) * 32 + 6
        plaque.show(key, CGRect(x: 24, y: H - 24 - h0, width: w, height: h0)) { r in
            plate(r); text("\(m.hole + 1)", CGPoint(x: 18, y: r.maxY - 78), 56, .black, gold, face: .wide); let x: CGFloat = m.hole > 8 ? 112 : 78
            text("Par \(h.spec.par)", CGPoint(x: x, y: r.maxY - 40), 20, .bold); text("\(h.yards) yd", CGPoint(x: r.maxX - 16, y: r.maxY - 39), 18, .semibold, NSColor(white: 1, alpha: 0.85), align: 1); text(stake > 1 ? "Worth \(stake) \(m.setup.mode == .skins ? "skins" : "holes")" : h.spec.name, CGPoint(x: x, y: r.maxY - 60), 14, stake > 1 ? .heavy : .semibold, stake > 1 ? gold : .white, most: 170); text(small, CGPoint(x: x, y: r.maxY - 77), 12, .medium, NSColor(white: 1, alpha: 0.7))
            for (n, q) in rows.enumerated() { let y = r.maxY - 92 - CGFloat(n + 1) * 32, a: CGFloat = q.5 ? 0.4 : 1; if q.4 && rows.count > 1 { plate(CGRect(x: 8, y: y + 1, width: r.width - 16, height: 30), 8, ink(q.1, 0.26)) }
                dot(CGPoint(x: 26, y: y + 16), 6, ink(q.1, a)); text(q.0, CGPoint(x: 42, y: y + 6), 16, .semibold, NSColor(white: 1, alpha: a), most: won ? 82 : 108); text(q.3, CGPoint(x: won ? 180 : 206, y: y + 7), won ? 13 : 14, .medium, NSColor(white: 1, alpha: 0.75 * a), align: 1); text(q.2, CGPoint(x: r.maxX - 16, y: y + (won ? 7 : 5)), won ? 15 : 18, .heavy, won ? gold.withAlphaComponent(a) : NSColor(white: 1, alpha: a), align: 1) }
        }
    }
    /// The hole from above, painted once from its real edges.
    private func paintMap(_ h: Hole) {
        let xs = h.line.map { $0.p.x }, zs = h.line.map { $0.p.y }, x0 = xs.min()! - 42, x1 = xs.max()! + 42, z0 = zs.min()! - 32, z1 = zs.max()! + 16, k = max((x1 - x0) / 300, (z1 - z0) / 600), w = Int((x1 - x0) / k), t = Int((z1 - z0) / k); mapBox = (x0, z0, x1 - x0, z1 - z0)
        var px = [UInt8](repeating: 0, count: w * t * 4); let trees = h.trees.filter { $0.kind < 4 }
        px.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: t) { y in for x in 0..<w {
            let X = x0 + (Double(x) + 0.5) * k, Z = z0 + (Double(y) + 0.5) * k, e = h.edges(X, Z), hi = h.height(X, Z); var c = h.theme == .desert ? F3(0.70, 0.44, 0.28) : h.theme == .links ? F3(0.55, 0.47, 0.26) : F3(0.20, 0.36, 0.17)
            if min(e.fair, e.green) < 7 { c = F3(0.26, 0.44, 0.20) }; if h.sea && hi < 0.85 { c = F3(0.90, 0.82, 0.64) }; if e.fair < 0 { c = F3(0.42, 0.66, 0.30) }; if e.tee < 0 { c = F3(0.48, 0.72, 0.36) }; if e.green < 0 { c = F3(0.60, 0.86, 0.44) }; if e.bunker < 0 { c = F3(0.95, 0.88, 0.70) }; if hi < h.water { c = F3(0.18, 0.52, 0.74) }
            let s = h.slope(X, Z); if hi >= h.water { c *= 1 + min(max(Float(s.x) * 1.2, -0.22), 0.22) }; let i = (y * w + x) * 4; for n in 0..<3 { b[i + n] = UInt8(min(max(c[n], 0), 1) * 255) }; b[i + 3] = 255 } } }
        let c = CGContext(data: &px, width: w, height: t, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for q in trees { let r = (q.kind == 3 ? 1.0 : 2.6 * q.size) / k, p = CGPoint(x: (q.x - x0) / k, y: Double(t) - (q.z - z0) / k); guard p.x > 0, p.x < Double(w), p.y > 0, p.y < Double(t) else { continue }; c.setFillColor(CGColor(srgbRed: q.kind == 1 ? 0.18 : 0.10, green: q.kind == 1 ? 0.36 : 0.25, blue: 0.11, alpha: 0.95)); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
        mapPicture = c.makeImage()
    }
    private func holeMap(_ g: Game, _ h: Hole, _ W: CGFloat, _ H: CGFloat) {
        let k = "\(g.match.setup.course) \(g.match.hole) \(h.spec.name)"; if k != mapKey { mapKey = k; paintMap(h) }; guard let pic = mapPicture else { return }
        let tall = min(H * 0.40, 330), s = min(tall / CGFloat(mapBox.h), 190 / CGFloat(mapBox.w)), w = CGFloat(mapBox.w) * s, t = CGFloat(mapBox.h) * s, wide = max(w + 16, 150), box = CGRect(x: W - 24 - wide, y: H - 24 - t - 16 - 62 - 34, width: wide, height: t + 16 + 62 + 34)
        let q = g.ball.p, ring = g.landing, others = g.others, wind = g.wind, turn = CGFloat(atan2(wind.x, -wind.z) - (g.phase == .aim ? g.heading : 0)), mph = Int((wind.len * 2.237).rounded())
        let key = k + "\(Int(q.x)) \(Int(q.z)) \(others.map { "\(Int($0.at.x)) \(Int($0.at.z))" }) \(ring.map { "\(Int($0.x)) \(Int($0.z))" } ?? "") \(Int(turn * 40))"; let top = g.planning, hot = choosing && mouse.map { box.contains($0) } == true, mb = mapBox, me = tints[g.players[g.cur].color], list = others.map { ($0.at, tints[g.players[$0.i].color]) }
        map.show(key + "\(top) \(hot)", box) { r in
            plate(r); let b0 = CGRect(x: 8, y: 7, width: r.width - 16, height: 28); plate(b0, 8, top ? gold : hot ? NSColor(white: 1, alpha: 0.34) : NSColor(white: 1, alpha: 0.16)); text("Top view", CGPoint(x: b0.minX + 10, y: b0.minY + 6), 13, .bold, top ? .black : .white); text("V", CGPoint(x: b0.maxX - 10, y: b0.minY + 6), 13, .heavy, top ? .black : gold, align: 1); let a = CGRect(x: (r.width - w) / 2, y: 42, width: w, height: t); func at(_ x: Double, _ z: Double) -> CGPoint { CGPoint(x: a.minX + CGFloat((x - mb.x) / mb.w) * w, y: a.maxY - CGFloat((z - mb.z) / mb.h) * t) }
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: a, xRadius: 7, yRadius: 7).addClip(); let c = NSGraphicsContext.current!.cgContext; c.interpolationQuality = .high; c.draw(pic, in: a)
            let p = at(q.x, q.z); if let l = ring { let e = at(l.x, l.z), b = NSBezierPath(); b.move(to: p); b.line(to: e); b.lineWidth = 1.5; b.setLineDash([4, 3], count: 2, phase: 0); NSColor.white.setStroke(); b.stroke(); let o = NSBezierPath(ovalIn: CGRect(x: e.x - 5, y: e.y - 5, width: 10, height: 10)); o.lineWidth = 2; ink(me).setStroke(); o.stroke() }
            let f = at(h.pin.x, h.pin.z); NSColor.white.setStroke(); let b = NSBezierPath(); b.move(to: f); b.line(to: CGPoint(x: f.x, y: f.y + 13)); b.lineWidth = 1.5; b.stroke(); NSColor(srgbRed: 0.93, green: 0.15, blue: 0.12, alpha: 1).setFill(); let v = NSBezierPath(); v.move(to: CGPoint(x: f.x, y: f.y + 13)); v.line(to: CGPoint(x: f.x + 9, y: f.y + 9.5)); v.line(to: CGPoint(x: f.x, y: f.y + 6)); v.fill()
            for (o, c) in list { let p = at(Double(o.x), Double(o.z)); dot(p, 5, NSColor.black); dot(p, 4, ink(c)) }; dot(p, 5.5, .black); dot(p, 4.5, ink(me)); NSGraphicsContext.restoreGraphicsState()
            // The wind, as it blows from where you stand.
            let o = CGPoint(x: r.midX - 34, y: r.maxY - 32); NSGraphicsContext.saveGraphicsState(); let m = NSAffineTransform(); m.translateX(by: o.x, yBy: o.y); m.rotate(byRadians: -turn); m.concat(); let y = NSBezierPath(); y.move(to: CGPoint(x: 0, y: 17)); y.line(to: CGPoint(x: 10, y: -3)); y.line(to: CGPoint(x: 3.5, y: -3)); y.line(to: CGPoint(x: 3.5, y: -16)); y.line(to: CGPoint(x: -3.5, y: -16)); y.line(to: CGPoint(x: -3.5, y: -3)); y.line(to: CGPoint(x: -10, y: -3)); y.close(); (mph > 9 ? NSColor(srgbRed: 1, green: 0.5, blue: 0.3, alpha: 1) : gold).setFill(); y.fill(); NSGraphicsContext.restoreGraphicsState()
            text("\(mph)", CGPoint(x: r.midX - 8, y: r.maxY - 47), 25, .heavy); text("mph", CGPoint(x: r.midX + (mph > 9 ? 28 : 11), y: r.maxY - 43), 13, .semibold, NSColor(white: 1, alpha: 0.75))
        }
    }
    private func clubCard(_ g: Game, _ h: Hole) {
        let c = Club.bag[g.club], putt = g.putting, air = g.phase == .fly && !putt, l = air ? g.gone : g.left, far = putt || (l < 30 && !air) ? feet(l) : "\(Int((l / yard).rounded())) yd", up = g.climb, lift = air ? "" : abs(up) < 0.04 ? "Level" : abs(up) < 0.6 ? "\(Int((abs(up) / foot * 12).rounded())) in \(up > 0 ? "up" : "down")" : "\(Int((abs(up) / foot).rounded())) ft \(up > 0 ? "up" : "down")"
        let reach = putt ? "\(Int((g.range / foot).rounded())) ft at full" : "\(Int((g.carry(g.club) * g.share * g.style.share(g.club) / yard).rounded())) yd at full" + (g.boost(g.club) > 1 ? "  +\(Int(((g.boost(g.club) - 1) * 100).rounded()))%" : ""), lie = g.lie.name + (g.share < 1 ? "  \(Int((g.share * 100).rounded()))%" : ""), style = putt ? "" : g.style.name, stand = putt || air ? "" : g.stance.name, shot = g.shot(g.cur), key = "\(shot) \(stand) \(c.name) \(far) \(lift) \(reach) \(lie) \(style)", bad = g.share < 0.9
        club.show(key, CGRect(x: 24, y: 24, width: 262, height: 172)) { r in
            plate(r); text(far, CGPoint(x: 18, y: r.maxY - 50), 34, .black, face: .wide, most: 160); text(air ? "shot \(shot)" : "to the pin, shot \(shot)", CGPoint(x: 19, y: r.maxY - 66), 12, .medium, NSColor(white: 1, alpha: 0.7)); text(lift, CGPoint(x: r.maxX - 16, y: r.maxY - 66), 13, .semibold, NSColor(white: 1, alpha: 0.85), align: 1)
            NSColor(white: 1, alpha: 0.16).setFill(); CGRect(x: 18, y: 92, width: r.width - 36, height: 1).fill()
            text(c.name, CGPoint(x: 18, y: 60), 23, .bold, gold, most: 226); text(reach, CGPoint(x: 18, y: 42), 13, .semibold, NSColor(white: 1, alpha: 0.85)); if !stand.isEmpty { text(stand.prefix(1).uppercased() + stand.dropFirst(), CGPoint(x: 18, y: 5), 11.5, .bold, gold, most: 226) }; text(lie, CGPoint(x: 18, y: stand.isEmpty ? 16 : 20), 14, .semibold, bad ? NSColor(srgbRed: 1, green: 0.62, blue: 0.42, alpha: 1) : .white)
            if !style.isEmpty { let n = NSAttributedString(string: style, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold)]).size().width + 20, q = CGRect(x: r.maxX - 16 - n, y: 13, width: n, height: 23); plate(q, 11.5, style == "Normal" ? NSColor(white: 1, alpha: 0.14) : gold); text(style, CGPoint(x: q.midX, y: q.minY + 3.5), 13, .bold, style == "Normal" ? .white : .black, align: 0.5) }
        }
    }
    /// Every club in the bag, always in sight while aiming. C or a two-finger click frees the pointer to pick one, or one of its shots.
    private func bagList(_ g: Game, _ H: CGFloat) {
        clubs.isHidden = g.phase != .aim || g.botTurn || g.closeUp || (g.tracker.phase != .ready && !choosing); if clubs.isHidden { spots = []; return }
        let open = choosing, list = g.bag, y0: CGFloat = 206, room = plaque.frame.minY - 12 - y0 - 34, rh = min(room / CGFloat(list.count), open ? 36 : 27), w: CGFloat = open ? 262 : 172, h = rh * CGFloat(list.count) + 34, shots = Style.of(g.club), sw: CGFloat = 250, sh: CGFloat = 52, W2 = open && !g.putting ? w + 12 + sw : w, tall = max(h, open ? sh * CGFloat(shots.count) + 40 : 0), me = CGPoint(x: (mouse?.x ?? -999) - 24, y: (mouse?.y ?? -999) - y0)
        var hot: [(CGRect, Int?, Style?)] = []; for (i, c) in list.enumerated() { hot.append((CGRect(x: 6, y: h - 34 - CGFloat(i + 1) * rh, width: w - 12, height: rh), c, nil)) }; if W2 > w { for (i, q) in shots.enumerated() { hot.append((CGRect(x: w + 18, y: sh * CGFloat(shots.count - 1 - i) + 6, width: sw - 12, height: sh - 4), nil, q)) } }
        spots = hot.map { ($0.0.offsetBy(dx: 24, dy: y0), $0.1, $0.2) }; let over = open ? hot.firstIndex { $0.0.contains(me) } : nil, now = g.club, style = g.style, share = g.share
        clubs.show("\(open) \(list) \(now) \(style) \(over ?? -1) \(Int(share * 100)) \(Int(rh * 10))", CGRect(x: 24, y: y0, width: W2, height: tall)) { _ in
            plate(CGRect(x: 0, y: 0, width: w, height: h), 12, night.withAlphaComponent(open ? 0.88 : 0.62)); text("Clubs", CGPoint(x: 16, y: h - 27), 15, .heavy); text(open ? "C to close" : "press C", CGPoint(x: w - 14, y: h - 26), 12, .semibold, NSColor(white: 1, alpha: 0.7), align: 1)
            if W2 > w { plate(CGRect(x: w + 12, y: 0, width: sw, height: sh * CGFloat(shots.count) + 40), 12, night.withAlphaComponent(0.88)); text("Shots", CGPoint(x: w + 28, y: sh * CGFloat(shots.count) + 12), 15, .heavy) }
            for (i, (r, c, q)) in hot.enumerated() { let on = c == now || (q != nil && q == style), z = r.insetBy(dx: 0, dy: 1); if on { plate(z, 7, gold) } else if i == over { plate(z, 7, NSColor(white: 1, alpha: 0.24)) }; let k = on ? NSColor.black : .white
                if let c { let b = Club.bag[c], big: CGFloat = open ? 16 : 13; text(b.name == "Pitching Wedge" && !open ? "Pitch Wedge" : b.name, CGPoint(x: r.minX + 10, y: r.midY - big * 0.62), big, .bold, k, most: w - 74); if !b.putter { text("\(Int((g.carry(c) * (c == now ? share : 1) / yard).rounded()))", CGPoint(x: r.maxX - 10, y: r.midY - big * 0.62), big, .semibold, k, align: 1) } }
                if let q { text(q.name, CGPoint(x: r.minX + 12, y: r.midY + 1), 16, .bold, k); text(q.about, CGPoint(x: r.minX + 12, y: r.midY - 17), 12, .medium, on ? .black : NSColor(white: 1, alpha: 0.8)) } }
        }
    }
    /// Over the map, or over any panel.
    func onMap(_ p: CGPoint) -> Bool { !map.isHidden && map.frame.contains(p) }
    func covers(_ p: CGPoint) -> Bool { [plaque, map, club, clubs, pad, dial].contains { !$0.isHidden && $0.frame.contains(p) } }
    /// What the pointer is on in the open bag. In window points.
    func spot(_ p: CGPoint) -> (club: Int?, style: Style?)? { spots.last { $0.r.contains(p) }.map { ($0.club, $0.style) } }
    /// Which of the nine shots the pointer is on, while it is free.
    func shape(_ p: CGPoint) -> Shape? { guard choosing, !pad.isHidden, let b = nine, b.contains(p) else { return nil }; return Shape.all[min(max(Int((p.x - b.minX - 4) / ((b.width - 8) / 9)), 0), 8)] }
    private var nine: CGRect?
    private var grow: CGFloat = 0, grew = 0.0
    /// Small in the corner while you aim, big beside the ball from the moment the swing starts until the shot is away.
    /// The trackpad itself: where the finger is, how far back it has come and how much power that gives.
    private func swingPad(_ g: Game, _ W: CGFloat) {
        let t = g.tracker, s: CGFloat = 1.9, w = CGFloat(t.pad.x) * s, h = CGFloat(t.pad.y) * s, f = t.finger, begin = t.finger == nil ? V2(t.pad.x / 2, t.pad.y * 0.72) : t.start, pull = t.pull, tick = g.phase == .aim ? g.advice : g.swung?.want, c = tints[g.players[g.cur].color], after = g.phase != .aim, power = after ? g.power : pull, putt = g.putting, idle = !after && t.phase == .ready, shape = after ? g.shape : t.shape, live = !idle && !putt, strip: CGFloat = putt ? 0 : 78
        let hit = after && !putt, want: CGFloat = after ? (g.clock - g.since < 1.5 ? 1 : 0) : t.phase == .ready ? 0 : 1, dt = CGFloat(min(max(g.clock - grew, 0), 0.1)); grew = g.clock; grow += (want - grow) * (1 - exp(-dt * 16)); if abs(want - grow) < 0.01 { grow = want }
        let z = 1 + 0.75 * grow, top: CGFloat = hit ? 34 : 0
        let plan = idle && !putt && g.hint.curve != 0 ? g.hint : nil, x0 = W - 24 - (w + 76) * z; nine = putt ? nil : CGRect(x: x0 + 40 * z, y: 24 + (h + 8) * z, width: (w + 36) * z, height: 70 * z)
        let key = "\(plan?.name ?? "") \(f.map { "\(Int($0.x * 4)) \(Int($0.y * 4))" } ?? "-") \(Int(begin.y * 4)) \(Int(power * 100)) \(Int((tick ?? -1) * 100)) \(after) \(t.trail.count) \(c) \(putt) \(live) \(shape.name) \(t.phase) \(Int(z * 200))", trail = t.trail
        pad.show(key, CGRect(x: W - 24 - (w + 76) * z, y: 24, width: (w + 76) * z, height: (h + strip + top) * z)) { _ in
            let grown = NSAffineTransform(); grown.scale(by: z); grown.concat()
            if hit { text("\(shape.name)  \(shape.about)", CGPoint(x: 40 + (w + 36) / 2, y: h + strip + 5), 22, .black, gold, align: 0.5, shadow: true) }
            if !putt { nineShots(CGRect(x: 40, y: h + 8, width: w + 36, height: 70), live && (after || t.phase == .through) ? shape.name : plan?.name, row: live ? shape.row : nil) }
            let a = CGRect(x: 76, y: 0, width: w, height: h); plate(a, 14); NSColor(white: 1, alpha: 0.22).setStroke(); let e = NSBezierPath(roundedRect: a.insetBy(dx: 1, dy: 1), xRadius: 13, yRadius: 13); e.lineWidth = 1.5; e.stroke()
            func at(_ p: V2) -> CGPoint { CGPoint(x: a.minX + CGFloat(p.x) * s, y: CGFloat(p.y) * s) }
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: a, xRadius: 14, yRadius: 14).addClip(); let y0 = CGFloat(begin.y) * s, full = CGFloat(SwingTracker.full) * s
            for k in 0...4 { let y = y0 - full * CGFloat(k) / 4; NSColor(white: 1, alpha: k == 0 ? 0.65 : 0.20).setFill(); CGRect(x: a.minX, y: y - (k == 0 ? 1 : 0.5), width: w, height: k == 0 ? 2 : 1).fill(); if k > 0 { text("\(k * 25)", CGPoint(x: a.minX + 8, y: y + 1), 10, .semibold, NSColor(white: 1, alpha: 0.5)) } }
            if let q = tick { let y = y0 - full * CGFloat(q); gold.setFill(); CGRect(x: a.minX, y: y - 1.5, width: w, height: 3).fill() }
            if !putt {      // pull back to A, B or C, push through to 1, 2 or 3
                for k in 0..<3 { let q = Double(k - 1), on = live && shape.row == k || plan?.row == k, p = CGPoint(x: a.minX + CGFloat(begin.x + q * 21) * s, y: y0 - (k == 1 ? 34 : 29) * s); wedge(p, "ABC".map(String.init)[k], NSColor(srgbRed: 0.24, green: 0.60, blue: 1, alpha: 1), on, up: false, lean: CGFloat(q)) }
                for k in 0..<3 { let q = Double(k - 1), on = live && (after || t.phase == .through) && shape.column == k || plan?.column == k, p = CGPoint(x: a.minX + CGFloat(begin.x + q * 21) * s, y: y0 + (k == 1 ? 13 : 9) * s); wedge(p, "\(k + 1)", NSColor(srgbRed: 1, green: 0.30, blue: 0.24, alpha: 1), on, up: true, lean: CGFloat(q)) }
            }
            if trail.count > 1 { let b = NSBezierPath(); b.move(to: at(trail[0])); trail.dropFirst().forEach { b.line(to: at($0)) }; b.lineWidth = 5; b.lineCapStyle = .round; b.lineJoinStyle = .round; ink(c, 0.8).setStroke(); b.stroke() }
            if let p = f { dot(at(p), 13, ink(c, 0.35)); dot(at(p), 8, ink(c)) } else if !after { let p = CGPoint(x: a.midX, y: y0); let o = NSBezierPath(ovalIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)); o.lineWidth = 2; ink(c, 0.9).setStroke(); o.stroke() }; NSGraphicsContext.restoreGraphicsState()
            // The same as a bar, with the caddie's mark.
            let b = CGRect(x: 40, y: 0, width: 24, height: h); plate(b, 8); let n = CGFloat(power) * h; if n > 1 { NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8).addClip(); ink(c).setFill(); CGRect(x: b.minX, y: 0, width: 24, height: n).fill(); NSGraphicsContext.restoreGraphicsState() }
            if let q = tick { gold.setFill(); CGRect(x: 34, y: min(CGFloat(q) * h, h - 1.5) - 1.5, width: 36, height: 3).fill() }; text("\(Int((power * 100).rounded()))", CGPoint(x: 32, y: min(max(n - 11, 0), h - 22)), 18, .heavy, .white, align: 1, shadow: true)
        }
    }
    /// While the ball is on its way: the swing that sent it, in a small circle in the corner. White going back, the player's colour going through.
    private func swingPath(_ g: Game, _ W: CGFloat) {
        let P = g.path; guard pad.isHidden, g.phase == .fly || g.phase == .rest, P.count > 1 else { lens.isHidden = true; return }
        let R: CGFloat = 80, c = tints[g.players[g.cur].color], putt = g.putting, name = putt ? "Putt" : "\(g.shape.name)  \(g.shape.about)", power = Int((g.power * 100).rounded())
        lens.show("\(P.count) \(P[P.count - 1].x) \(P[P.count - 1].y) \(name) \(power) \(c)", CGRect(x: W - 24 - 420, y: 24, width: 420, height: R * 2 + 30)) { r in
            if let q = g.swung { self.verdict(CGRect(x: 0, y: 20, width: 246, height: putt ? 58 : 120), q, putt) }
            let o = CGPoint(x: r.maxX - R, y: R), box = CGRect(x: o.x - R, y: 0, width: R * 2, height: R * 2), low = P.indices.min { P[$0].y < P[$1].y }!, lift = P[low].y / 2 + 4, far = P.map { hypot($0.x, $0.y - lift) }.max()!, s = min(CGFloat(putt ? 5 : 2.6), (R - 16) / CGFloat(max(far, 1)))
            func at(_ p: V2) -> CGPoint { CGPoint(x: o.x + CGFloat(p.x) * s, y: o.y + CGFloat(p.y - lift) * s) }
            text(name, CGPoint(x: r.maxX - R, y: R * 2 + 6), 16, .heavy, gold, align: 0.5, shadow: true, most: 158)
            night.withAlphaComponent(0.72).setFill(); NSBezierPath(ovalIn: box).fill(); NSGraphicsContext.saveGraphicsState(); NSBezierPath(ovalIn: box).addClip()
            // Where the ball was, and straight through it.
            let b = at(V2(0, 0)); NSColor(white: 1, alpha: 0.40).setFill(); CGRect(x: box.minX, y: b.y - 0.75, width: R * 2, height: 1.5).fill(); let m = NSBezierPath(); m.move(to: CGPoint(x: b.x, y: 0)); m.line(to: CGPoint(x: b.x, y: R * 2)); m.setLineDash([4, 5], count: 2, phase: 0); m.lineWidth = 1.5; NSColor(white: 1, alpha: 0.25).setStroke(); m.stroke()
            func line(_ Q: ArraySlice<V2>, _ k: NSColor, _ w: CGFloat) { guard Q.count > 1 else { return }; let l = NSBezierPath(); l.move(to: at(Q.first!)); Q.dropFirst().forEach { l.line(to: at($0)) }; l.lineWidth = w; l.lineCapStyle = .round; l.lineJoinStyle = .round; k.setStroke(); l.stroke() }
            line(P[...low], NSColor(white: 1, alpha: 0.75), 3); line(P[low...], ink(c), 5); dot(at(P[P.count - 1]), 6, ink(c)); dot(b, 4, .white); NSGraphicsContext.restoreGraphicsState()
            let e = NSBezierPath(ovalIn: box.insetBy(dx: 1.5, dy: 1.5)); e.lineWidth = 3; ink(c, 0.9).setStroke(); e.stroke(); text("\(power)%", CGPoint(x: o.x, y: 9), 14, .heavy, .white, align: 0.5, shadow: true)
        }
    }
    /// How the swing went: too fast or too slow, and over or under the power it needed.
    private func verdict(_ r: CGRect, _ q: (power: Double, want: Double, pace: Double), _ putt: Bool) {
        plate(r, 12, night.withAlphaComponent(0.72)); let n = Int((abs(q.power - q.want) * 100).rounded()), good = NSColor(srgbRed: 0.45, green: 0.90, blue: 0.42, alpha: 1), over = NSColor(srgbRed: 1, green: 0.42, blue: 0.32, alpha: 1), under = NSColor(srgbRed: 1, green: 0.66, blue: 0.32, alpha: 1), soft = NSColor(white: 1, alpha: 0.65)
        func row(_ y: CGFloat, _ name: String, _ says: String, _ c: NSColor, _ at: Double, _ lo: Double, _ hi: Double) {
            text(name, CGPoint(x: 14, y: r.minY + y + 16), 13, .semibold, soft); text(says, CGPoint(x: r.maxX - 14, y: r.minY + y + 15), 15, .heavy, c, align: 1)
            let b = CGRect(x: 14, y: r.minY + y, width: r.width - 28, height: 9); plate(b, 4.5, under.withAlphaComponent(0.55)); func x(_ v: Double) -> CGFloat { b.minX + b.width * CGFloat(clamp(v, 0, 1)) }
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: b, xRadius: 4.5, yRadius: 4.5).addClip(); over.withAlphaComponent(0.65).setFill(); CGRect(x: x(hi), y: b.minY, width: b.maxX - x(hi), height: 9).fill(); good.setFill(); CGRect(x: x(lo), y: b.minY, width: x(hi) - x(lo), height: 9).fill(); NSGraphicsContext.restoreGraphicsState()
            let m = min(max(x(at), b.minX + 3), b.maxX - 3); plate(CGRect(x: m - 3, y: b.minY - 4, width: 6, height: 17), 3, .white)
        }
        row(16, "Power", n <= 2 ? "Perfect" : q.power > q.want ? "Overswing \(n)%" : "Underswing \(n)%", n <= 2 ? good : q.power > q.want ? over : under, 0.5 + (q.power - q.want) / 0.5, 0.46, 0.54)
        if !putt { func at(_ p: Double) -> Double { log(max(p, 0.1) / 0.4) / log(5.5 / 0.4) }; let slow = q.pace < 0.9, fast = Stroke.rush(q.pace) > 0.05; row(72, "Speed", slow ? "Too slow" : fast ? "Too fast" : "Good", slow ? under : fast ? over : good, at(q.pace), at(0.9), at(Stroke.fast)) }
    }
    private var last: (key: [[Int?]], r: Round)?
    private func shout(_ g: Game, _ W: CGFloat, _ H: CGFloat) {
        guard let c = g.callout, g.clock - c.at < 2.4 else { big.isHidden = true; return }; let t = g.clock - c.at, r = CGRect(x: W / 2 - 480, y: H * 0.68, width: 960, height: 150)
        big.show("\(c.text) \(c.small)", r) { r in text(c.text, CGPoint(x: r.midX, y: 48), 66, .black, ink(c.color), align: 0.5, face: .wide, shadow: true, most: 920); if !c.small.isEmpty { text(c.small, CGPoint(x: r.midX, y: 14), 24, .bold, .white, align: 0.5, shadow: true) } }; big.alphaValue = CGFloat(min(t / 0.10, 1) * min((2.4 - t) / 0.35, 1))
    }
    /// Names over the other players' balls.
    private func nameTags(_ g: Game) {
        guard g.link != nil, let _ = g.hole, g.phase != .board, g.phase != .over, g.phase != .intro else { tags.isHidden = true; return }; let a = Float(bounds.width / max(bounds.height, 1))
        var list: [(CGPoint, String, F3)] = []; for o in g.others { let p = g.players[o.i], s = g.says[p.id].map { remarks[$0.0] }; if g.match.turns[o.i].done && s == nil { continue }; if let q = g.spot(o.at + F3(0, 0.25, 0), aspect: a), q.x > 0, q.x < 1, q.y > 0, q.y < 1 { list.append((CGPoint(x: CGFloat(q.x) * bounds.width, y: CGFloat(q.y) * bounds.height), s.map { "\(p.name): \($0)" } ?? p.name, tints[p.color])) } else if let s { list.append((CGPoint(x: bounds.midX, y: bounds.height * 0.55), "\(p.name): \(s)", tints[p.color])) } }
        tags.isHidden = list.isEmpty; if list.isEmpty { return }; tags.show(list.map { "\(Int($0.0.x)) \(Int($0.0.y)) \($0.1)" }.joined(), bounds) { _ in for (p, n, c) in list { let w = NSAttributedString(string: n, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .bold)]).size().width + 20, r = CGRect(x: p.x - w / 2, y: p.y + 14, width: w, height: 24); plate(r, 12, ink(c, 0.92)); text(n, CGPoint(x: r.midX, y: r.minY + 3.5), 14, .bold, .black, align: 0.5) } }
    }
    private func scorecard(_ g: Game, _ m: Match, _ W: CGFloat, _ H: CGFloat) {
        if g.phase == .over { let r = last.flatMap { $0.key == g.match.card ? $0.r : nil } ?? Round(m); last = (g.match.card, r); let z = min((W - 60) / r.size.width, (H - 220) / r.size.height, 1.15), q = CGSize(width: r.size.width * z, height: r.size.height * z); card.show("end \(r.date) \(m.players)", CGRect(x: (W - q.width) / 2, y: max(116, (H - q.height) / 2 - 60), width: q.width, height: q.height)) { b in r.draw(b) }; return }
        guard g.phase == .board || g.phase == .over else { card.isHidden = true; return }; let end = g.phase == .over, n = m.count, order = m.standings, cw: CGFloat = n > 9 ? 40 : n > 6 ? 58 : 74, w = 230 + CGFloat(n) * cw + 110, rh: CGFloat = 46, h = 126 + 34 + CGFloat(order.count) * rh + 22
        let best = order.first.map { a in order.filter { m.level($0, a) && !m.players[$0].gone } } ?? [], title = !end ? "Hole \(m.hole + 1)" : m.players.count == 1 ? (m.setup.mode.toPar || m.setup.mode == .match || m.setup.mode == .skins ? signed(m.toPar(0)) : m.total(0)) : best.count == 1 ? "\(m.players[best[0]].name) wins" : "It's a tie", solo = end && m.players.count == 1 && m.setup.mode == .closest
        card.show("\(end) \(m.hole) \(order) \(m.card) \(m.players)", CGRect(x: (W - w) / 2, y: max(100, (H - h) / 2 - 130), width: w, height: h)) { r in
            plate(r, 18, night.withAlphaComponent(0.86)); text(solo ? "\(m.points(0)) of \(n) on target" : title, CGPoint(x: 30, y: r.maxY - 66), 42, .black, end ? gold : .white, face: .wide, most: w - 60); text("\(Course.all[m.setup.course].name)  \u{00B7}  \(m.setup.mode.name)", CGPoint(x: 32, y: r.maxY - 90), 15, .semibold, NSColor(white: 1, alpha: 0.75))
            let top = r.maxY - 128, x0: CGFloat = 230; for k in 0..<n { let x = x0 + CGFloat(k) * cw + cw / 2, on = k == m.hole && !end; if on { plate(CGRect(x: x - cw / 2 + 3, y: 14, width: cw - 6, height: top + 16), 8, NSColor(white: 1, alpha: 0.10)) }; text("\(k + 1)", CGPoint(x: x, y: top - 4), 15, .heavy, on ? gold : .white, align: 0.5); text(n > 9 ? "\(m.spec(k).par)" : "par \(m.spec(k).par)", CGPoint(x: x, y: top - 20), 11, .medium, NSColor(white: 1, alpha: 0.6), align: 0.5) }
            text(m.setup.mode.toPar ? "Total" : m.setup.mode == .skins ? "Skins" : m.setup.mode == .speed ? "Time" : m.setup.mode == .points || m.setup.mode == .bullseye ? "Points" : "Won", CGPoint(x: r.maxX - 28, y: top - 6), 15, .heavy, align: 1)
            for (j, i) in order.enumerated() { let y = top - 34 - CGFloat(j + 1) * rh, p = m.players[i], a: CGFloat = p.gone ? 0.4 : 1; NSColor(white: 1, alpha: 0.10).setFill(); CGRect(x: 28, y: y + rh, width: w - 56, height: 1).fill()
                dot(CGPoint(x: 38, y: y + 23), 8, ink(tints[p.color], a)); text(p.name, CGPoint(x: 58, y: y + 11), 20, .bold, NSColor(white: 1, alpha: a), most: 160)
                for k in 0..<n { let x = x0 + CGFloat(k) * cw + cw / 2; guard let s = m.card[i][k] else { continue }
                    if m.setup.mode.landing || m.setup.mode == .speed { let l = m.result(i, k); text(l.replacingOccurrences(of: " in", with: "\"").replacingOccurrences(of: " ft ", with: "'"), CGPoint(x: x, y: y + 13), n > 9 ? 12 : 15, .bold, m.winner(k) == i ? gold : NSColor(white: 1, alpha: 0.9), align: 0.5); continue }
                    // The old way: a circle under par, a square over it.
                    let d = s - m.spec(k).par, q = CGRect(x: x - 14, y: y + 9, width: 28, height: 28); if d != 0 { let b = d < 0 ? NSBezierPath(ovalIn: q) : NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4); if d <= -2 { gold.setFill(); b.fill() } else { b.lineWidth = 2; (d < 0 ? gold : NSColor(white: 1, alpha: 0.45)).setStroke(); b.stroke() } }
                    text("\(s)", CGPoint(x: x, y: y + 12), 18, .bold, d <= -2 ? .black : .white, align: 0.5); if [.skins, .match].contains(m.setup.mode) && m.winner(k) == i { gold.setFill(); CGRect(x: x - 14, y: y + 4, width: 28, height: 3).fill() } }
                if m.setup.mode.toPar { text(m.total(i), CGPoint(x: r.maxX - 28, y: y + 8), 25, .black, gold, align: 1); text("\(m.strokes(i))", CGPoint(x: r.maxX - 84, y: y + 13), 16, .semibold, NSColor(white: 1, alpha: 0.7), align: 1) } else { text(m.total(i), CGPoint(x: r.maxX - 28, y: y + 8), 25, .black, gold, align: 1) } }
        }
    }
}
extension Game { var landing: V3? { phase == .aim ? (putting ? (want != nil ? target.map { V3(Double($0.x), Double($0.y), Double($0.z)) } : hole?.pin) : ringSpot) : nil } }

/// A pointer on the swing dial, with its letter or number.
func wedge(_ p: CGPoint, _ s: String, _ c: NSColor, _ on: Bool, up: Bool, lean: CGFloat, size: CGFloat = 13) {
    NSGraphicsContext.saveGraphicsState(); let m = NSAffineTransform(); m.translateX(by: p.x, yBy: p.y); m.rotate(byDegrees: up ? -lean * 38 : 180 + lean * 38); m.concat()
    let z = size * (on ? 1.45 : 1), b = NSBezierPath(); b.move(to: CGPoint(x: 0, y: z * 1.15)); b.line(to: CGPoint(x: z, y: -z * 0.75)); b.line(to: CGPoint(x: -z, y: -z * 0.75)); b.close(); b.lineJoinStyle = .round; (on ? c : c.withAlphaComponent(0.55)).setFill(); b.fill(); if on { NSColor.white.setStroke(); b.lineWidth = 2; b.stroke() }; NSGraphicsContext.restoreGraphicsState()
    text(s, CGPoint(x: p.x, y: p.y - (on ? 9 : 7)), on ? 15 : 11, .black, align: 0.5)
}
/// All nine shots, each with the way the ball flies.
func nineShots(_ r: CGRect, _ now: String?, row: Int? = nil, big: Bool = false) {
    plate(r, 10); let w = (r.width - 8) / 9; for (i, s) in Shape.all.enumerated() {
        let a = CGRect(x: r.minX + 4 + CGFloat(i) * w, y: r.minY, width: w, height: r.height), on = s.name == now, dim = now == nil && row != nil && row != s.row, c = NSColor(white: 1, alpha: on ? 1 : dim ? 0.25 : 0.75)
        if on { plate(a.insetBy(dx: 1, dy: 3), 7, NSColor(srgbRed: 0.90, green: 0.56, blue: 0.04, alpha: 0.95)) }; text(s.name, CGPoint(x: a.midX, y: a.minY + (big ? 8 : 6)), big ? 17 : 12, .heavy, on ? .black : c, align: 0.5)
        let base = a.minY + (big ? 36 : 24), tall = a.height - (big ? 82 : 34), side = min(w * 0.42, tall * 0.8), mid = a.midX - side * CGFloat(0.55 * s.through + 0.85 * s.curve) * 0.5; func at(_ t: CGFloat) -> CGPoint { CGPoint(x: mid + side * (0.95 * CGFloat(s.through) * t + 1.25 * CGFloat(s.curve) * t * t), y: base + tall * t) }
        let b = NSBezierPath(); b.move(to: at(0)); for k in 1...10 { b.line(to: at(CGFloat(k) / 10)) }; let e = at(1), f = at(0.86), g = atan2(e.y - f.y, e.x - f.x), h: CGFloat = big ? 9 : 5.5; for q in [2.55, -2.55] as [CGFloat] { b.move(to: e); b.line(to: CGPoint(x: e.x + cos(g + q) * h, y: e.y + sin(g + q) * h)) }
        b.lineWidth = big ? 3 : 2; b.lineCapStyle = .round; b.lineJoinStyle = .round; (on ? NSColor.black : c).setStroke(); b.stroke()
    }
}
