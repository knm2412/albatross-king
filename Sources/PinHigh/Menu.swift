import AppKit
import simd
import GolfCore

enum Page: Int, CaseIterable { case here, near, how, settings, quit
    var title: String { ["This Mac", "Play Online", "How to Play", "Settings", "Quit"][rawValue] }
    var side: String { ["1 to 4 players", "Join code", "", "", ""][rawValue] }
    var color: NSColor { let all: [(CGFloat, CGFloat, CGFloat)] = [(0.10, 0.58, 0.28), (0.10, 0.45, 0.80), (0.86, 0.52, 0.04), (0.45, 0.30, 0.80), (0.72, 0.12, 0.14)], c = all[rawValue]; return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) } }
enum Hit { case page(Page), slot(Int), tint(Int), drop(Int), course(Int), mode(Mode), count(Int), tee, me, meTint, host, join(Int), code, joinCode, copyCode, leave, start, toggle(Int), resume, quitRound, again, home, bot, level(Int) }

/// What the menu shows and changes. Kept between launches.
struct Prefs: Codable { var names = ["Player 1"], colors = [0], me = "", tint = 0, setup = Setup(), sound = true, taps = true, grid = true, ring = true, best: [Int: Int] = [:], bots: [Int]?        // bots: how good each player's bot is, or -1 for a person
    func bot(_ i: Int) -> Int? { bots.flatMap { $0.indices.contains(i) && $0[i] >= 0 ? $0[i] : nil } }
    /// Somebody playing alone gets an opponent the first time.
    mutating func greet() { if bots?.count != names.count { let new = bots == nil; bots = names.map { _ in -1 }; if new && names.count == 1 { names.append("Chip"); colors.append((0..<8).first { !colors.contains($0) } ?? 1); bots!.append(1) } } }
    static func load(_ d: UserDefaults) -> Prefs { d.data(forKey: "prefs").flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) } ?? Prefs() }
    func save(_ d: UserDefaults) { if let x = try? JSONEncoder().encode(self) { d.set(x, forKey: "prefs") } } }

/// The menu. The list stays on the left, a page opens beside it, and one click does the thing.
/// Buttons fill with paint that runs down from their top edge.
final class MenuView: NSView {
    enum Look { case menu, pause, end }
    var prefs = Prefs(), page = Page.here, look = Look.menu, link: Link?, code = "", copied = false, note: (String, Double)?, host = true, onHit: ((Hit) -> Void)?, moved: (() -> Void)?
    private var heat: [String: CGFloat] = [:], hits: [(r: CGRect, id: String, hit: Hit)] = [], focus: String?, mouse: CGPoint?, last = 0.0; private(set) var typing: Int?      // a slot, 9 for the name used with others, or 8 for a join code
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    func point(_ p: CGPoint?) { mouse = p }
    var all: [(r: CGRect, id: String, hit: Hit)] { hits }
    func click(_ p: CGPoint) { if let h = hits.last(where: { $0.r.contains(p) }) { typing = nil; if case .slot(let i) = h.hit { if i < prefs.names.count { typing = i } else { add() } } else if case .me = h.hit { typing = 9 } else if case .code = h.hit { typing = 8 }; onHit?(h.hit) } else { typing = nil }; needsDisplay = true }
    private func add() { let n = prefs.names.count; guard n < 4 else { return }; prefs.names.append("Player \(n + 1)"); prefs.colors.append((0..<8).first { !prefs.colors.contains($0) } ?? 0); prefs.bots?.append(-1); typing = n }
    func addBot() { let n = prefs.names.count; guard n < 4 else { return }; prefs.names.append(["Chip", "Sandy", "Birdie", "Mulligan", "Ace"].first { !prefs.names.contains($0) } ?? "Bot"); prefs.colors.append((0..<8).first { !prefs.colors.contains($0) } ?? 0); if prefs.bots == nil { prefs.bots = prefs.names.dropLast().map { _ in -1 } }; prefs.bots!.append(1) }
    /// Typing a name. Returns false when the key is not for that.
    func key(_ e: NSEvent) -> Bool {
        guard let i = typing else { return false }
        if i == 8 {     // a code: only its letters count, and it joins by itself once it is whole
            if e.keyCode == 51 { code = String(code.dropLast()) } else if e.keyCode == 53 { typing = nil } else { let new = e.modifierFlags.contains(.command) ? (e.charactersIgnoringModifiers == "v" ? NSPasteboard.general.string(forType: .string) ?? "" : "") : e.characters ?? ""; code = String((code + new.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }).prefix(Link.codeSize)); if code.count == Link.codeSize { typing = nil; onHit?(.joinCode) } }; needsDisplay = true; return true
        }
        var s = i == 9 ? prefs.me : prefs.names[i]; if e.keyCode == 51 { s = String(s.dropLast()) } else if [36, 76, 53, 48].contains(e.keyCode) { typing = e.keyCode == 48 && i < prefs.names.count - 1 ? i + 1 : nil; if i != 9 { prefs.names[i] = Player.clean(prefs.names[i]) == "Golfer" ? "Player \(i + 1)" : Player.clean(prefs.names[i]) }; needsDisplay = true; return true } else if let c = e.characters, c.unicodeScalars.allSatisfy({ $0.value >= 32 && !(0xF700...0xF8FF).contains($0.value) }) { s = String((s + c).prefix(14)) }
        if i == 9 { prefs.me = s } else { prefs.names[i] = s }; needsDisplay = true; return true
    }
    func tick(_ now: Double) {
        let dt = min(now - last, 0.05); last = now; let was = focus; focus = mouse.flatMap { m in hits.last { $0.r.contains(m) }?.id }; if focus != was { if focus != nil { moved?() }; needsDisplay = true }
        for id in Set(heat.keys).union(focus.map { [$0] } ?? []) { let on = id == focus, v = (heat[id] ?? 0) + (on ? 1 : -1) * CGFloat(dt) / (on ? 0.36 : 0.26); if v != heat[id], !(on && heat[id] == 1) { needsDisplay = true }; heat[id] = v <= 0 ? nil : min(v, 1) }
        if typing != nil { needsDisplay = true }; if let n = note, now - n.1 > 5 { note = nil; needsDisplay = true }
    }
    private func option(_ r: CGRect, _ id: String, _ hit: Hit?, _ c: NSColor, on: Bool = false, radius: CGFloat = 10) {
        let s = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius); night.withAlphaComponent(0.74).setFill(); s.fill(); if on { c.withAlphaComponent(0.55).setFill(); s.fill() }; if let h = heat[id], hit != nil { paint(r, s, c, h) }
        if on { NSColor.white.setStroke(); let b = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: radius - 1, yRadius: radius - 1); b.lineWidth = 2; b.stroke() }; if let hit { hits.append((r, id, hit)) }
    }
    private func paint(_ r: CGRect, _ shape: NSBezierPath, _ c: NSColor, _ heat: CGFloat) {
        NSGraphicsContext.saveGraphicsState(); shape.addClip(); let e = heat * heat * (3 - 2 * heat), n = max(Int(r.width / 3), 8), seed = r.minX * 0.013 + r.minY * 0.031
        for (lead, a) in [(CGFloat(1), CGFloat(0.45)), (0.8, 1)] { let p = NSBezierPath(); p.move(to: CGPoint(x: r.minX, y: r.maxY + 1)); for i in 0...n { let x = CGFloat(i) / CGFloat(n), q = x * r.width / 46 + seed, w = 0.5 + 0.28 * sin(q * 1.7 + seed * 9) + 0.22 * sin(q * 3.9 + 1.3), k = q.rounded(.down), d = q - k - 0.5, drip = exp(-d * d * 34) * (abs(sin(k * 12.99 + seed * 4)) * 0.9 + 0.1), deep = e * (0.62 + 0.4 * w + 0.75 * drip) * lead + e * e * 0.75; p.line(to: CGPoint(x: r.minX + x * r.width, y: r.maxY - deep * r.height)) }; p.line(to: CGPoint(x: r.maxX, y: r.maxY + 1)); p.close(); c.withAlphaComponent(a).setFill(); p.fill() }
        NSGraphicsContext.restoreGraphicsState()
    }
    private func button(_ r: CGRect, _ s: String, _ hit: Hit, _ c: NSColor, on: Bool = false, size: CGFloat = 18) { option(r, "\(hit)", hit, c, on: on); text(s, CGPoint(x: r.midX, y: r.midY - size * 0.61), size, .bold, align: 0.5, most: r.width - 16) }
    private func head(_ s: String, _ x: CGFloat, _ y: CGFloat) { text(s, CGPoint(x: x, y: y), 20, .bold) }
    private func field(_ r: CGRect, _ id: Int, _ s: String, _ hit: Hit, _ c: F3, tint: Hit, empty: String) {
        option(r, "f\(id)", hit, ink(c * 0.62), on: typing == id); dot(CGPoint(x: r.minX + 25, y: r.midY), 10, ink(c)); hits.append((CGRect(x: r.minX, y: r.minY, width: 46, height: r.height), "t\(id)", tint)); let blink = typing == id && Int(CACurrentMediaTime() * 2) % 2 == 0
        text((s.isEmpty && typing != id ? empty : s) + (blink ? "|" : ""), CGPoint(x: r.minX + 46, y: r.midY - 12), 19, .bold, s.isEmpty && typing != id ? NSColor(white: 1, alpha: 0.6) : .white, most: r.width - 84)
    }

    override func draw(_ d: NSRect) {
        let W = bounds.width, H = bounds.height; hits = []; if look != .menu { side(W, H); return }
        NSGradient(colors: [night.withAlphaComponent(0.86), night.withAlphaComponent(0.50), night.withAlphaComponent(0.34)], atLocations: [0, 0.36, 1], colorSpace: .sRGB)!.draw(in: bounds, angle: 0); logo(CGPoint(x: 56, y: H - 122), 53)
        for (n, p) in Page.allCases.enumerated() { let r = CGRect(x: 56, y: H - 178 - CGFloat(n + 1) * 64, width: 268, height: 56), id = "\(Hit.page(p))"; option(r, id, .page(p), p.color, on: page == p); text(p.title, CGPoint(x: r.minX + 20 + 8 * (heat[id] ?? 0), y: r.midY - 14), 22, .bold); if !p.side.isEmpty { text(p.side, CGPoint(x: r.maxX - 14, y: r.midY - 8), 12, .semibold, NSColor(white: 1, alpha: 0.85), align: 1) } }
        if let n = note { let w = CGFloat(n.0.count) * 8.4 + 44, r = CGRect(x: max((W - w) / 2, 20), y: 22, width: w, height: 40); plate(r, 20, NSColor(srgbRed: 0.72, green: 0.16, blue: 0.12, alpha: 0.95)); text(n.0, CGPoint(x: r.midX, y: r.midY - 10), 16, .bold, align: 0.5, most: w - 20) }
        let a = CGRect(x: 372, y: 56, width: min(W - 372 - 56, 1080), height: H - 56 - 60)
        switch page { case .here: here(a); case .near: near(a); case .how: how(a); case .settings: settings(a); case .quit: break }
    }
    private func logo(_ p: CGPoint, _ s: CGFloat) {
        // Two lines, and the "i" of King is a flagstick in its hole.
        let c = NSColor.white, z = s * 0.80; text("Albatross", CGPoint(x: p.x, y: p.y + s * 0.62), z, .black, c, face: .wide)
        let q = CGPoint(x: p.x, y: p.y - s * 0.30), w = text("K", q, z, .black, gold, face: .wide), x = q.x + w + z * 0.13, base = q.y + z * 0.255; NSColor(white: 0, alpha: 0.7).setFill(); NSBezierPath(ovalIn: CGRect(x: x - z * 0.13, y: base - z * 0.055, width: z * 0.30, height: z * 0.11)).fill(); c.setFill(); CGRect(x: x, y: base, width: z * 0.06, height: z * 0.92).fill(); NSColor(srgbRed: 0.93, green: 0.18, blue: 0.13, alpha: 1).setFill(); let f = NSBezierPath(); f.move(to: CGPoint(x: x + z * 0.06, y: base + z * 0.92)); f.line(to: CGPoint(x: x + z * 0.46, y: base + z * 0.79)); f.line(to: CGPoint(x: x + z * 0.06, y: base + z * 0.64)); f.fill(); text("ng", CGPoint(x: x + z * 0.17, y: q.y), z, .black, gold, face: .wide)
    }
    /// Course, game and length, all in view at once. One line beside each heading tells about what is chosen or pointed at.
    private func game(_ a: CGRect, _ top: CGFloat, _ s: Setup, live: Bool) -> CGFloat {
        func about(_ t: String, _ x: CGFloat, _ y: CGFloat) { text(t, CGPoint(x: x, y: y + 3), 14, .semibold, gold, most: a.maxX - x) }
        let every = Course.all, all = Array(every.indices), cols = 8, rows = (all.count + cols - 1) / cols, gap: CGFloat = 9, modes = Mode.shown, mc = 4, mr = (modes.count + mc - 1) / mc, foot: CGFloat = 58
        let room = top - 34 - a.minY - foot - 14 - (CGFloat(mr) * 47 + 40), w = (a.width - gap * CGFloat(cols - 1)) / CGFloat(cols), h = min(max(room / CGFloat(rows) - gap, 50), w * 0.72)
        head("Course", a.minX, top - 24); let look = focus.flatMap { f in all.first { "course\($0)" == f } } ?? s.course, c = every[look]; about("\(Course.levels[c.level - 1]).  \(c.name)\(c.place.isEmpty ? "" : ", \(c.place)").  \(c.about).  \(c.holes.count) holes, par \(c.par)." + (prefs.best[look].map { "  Best \(signed($0))." } ?? ""), a.minX + 88, top - 24)
        for (n, i) in all.enumerated() { let c = every[i], r = CGRect(x: a.minX + CGFloat(n % cols) * (w + gap), y: top - 34 - CGFloat(n / cols + 1) * (h + gap) + gap, width: w, height: h), id = "course\(i)", on = s.course == i, p = NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9)
            NSGraphicsContext.saveGraphicsState(); p.addClip(); if let g = Cards.of(i) { let k = g.size, z = max(w / k.width, h / k.height); g.draw(in: CGRect(x: r.midX - k.width * z / 2, y: r.midY - k.height * z / 2, width: k.width * z, height: k.height * z), from: .zero, operation: .sourceOver, fraction: on || live ? 1 : 0.55) } else { night.setFill(); r.fill() }
            let b = CGRect(x: r.minX, y: r.minY, width: w, height: 23); night.withAlphaComponent(0.80).setFill(); b.fill(); if let q = heat[id], live { paint(b, NSBezierPath(rect: b), Page.here.color, q) }; NSGraphicsContext.restoreGraphicsState(); if on { gold.setStroke(); let e = NSBezierPath(roundedRect: r.insetBy(dx: 1.5, dy: 1.5), xRadius: 8, yRadius: 8); e.lineWidth = 3; e.stroke() }
            let d = CGRect(x: r.maxX - 62, y: r.maxY - 19, width: 57, height: 14), tone = [NSColor(srgbRed: 0.40, green: 0.88, blue: 0.42, alpha: 1), NSColor(srgbRed: 0.72, green: 0.90, blue: 0.30, alpha: 1), gold, NSColor(srgbRed: 1, green: 0.56, blue: 0.18, alpha: 1), NSColor(srgbRed: 1, green: 0.30, blue: 0.24, alpha: 1)][c.level - 1]; plate(d, 7, night.withAlphaComponent(0.80)); for k in 0..<5 { dot(CGPoint(x: d.minX + 8.5 + CGFloat(k) * 10, y: d.midY), 3.4, k < c.level ? tone : NSColor(white: 1, alpha: 0.22)) }
            text(c.name, CGPoint(x: r.midX, y: r.minY + 4), 12.5, .bold, on ? gold : .white, align: 0.5, most: w - 10); if live { hits.append((r, id, .course(i))) } }
        var y = top - 34 - CGFloat(rows) * (h + gap) - 24; head("Game", a.minX, y); let m = focus.flatMap { f in modes.first { "mode\($0.rawValue)" == f } } ?? s.mode; about(m.about, a.minX + 70, y); y -= 8
        let mw = (a.width - gap * CGFloat(mc - 1)) / CGFloat(mc); for (i, m) in modes.enumerated() { let r = CGRect(x: a.minX + CGFloat(i % mc) * (mw + gap), y: y - CGFloat(i / mc + 1) * 47 + 5, width: mw, height: 42); option(r, "mode\(m.rawValue)", live ? .mode(m) : nil, Page.here.color, on: s.mode == m); text(m.name, CGPoint(x: r.midX, y: r.midY - 10), 16, .bold, align: 0.5, most: mw - 16) }
        y -= CGFloat(mr) * 47 + foot + 4; head("Holes", a.minX, y + 17); for (i, n) in Setup.counts(s.mode, s.course).enumerated() { let r = CGRect(x: a.minX + 76 + CGFloat(i) * 72, y: y + 5, width: 64, height: 48); option(r, "n\(n)", live ? .count(n) : nil, Page.here.color, on: s.count == n); text("\(n)", CGPoint(x: r.midX, y: r.midY - 13), 21, .heavy, align: 0.5) }
        return y
    }
    private func here(_ a: CGRect) {
        head("Players", a.minX, a.maxY - 24); let gap: CGFloat = 14, w = (a.width - gap * 3) / 4, y = a.maxY - 86
        for i in 0..<4 { let r = CGRect(x: a.minX + CGFloat(i) * (w + gap), y: y, width: w, height: 50); if i < prefs.names.count { field(r, i, prefs.names[i], .slot(i), tints[prefs.colors[i]], tint: .tint(i), empty: "Name"); if prefs.names.count > 1 { let x = CGRect(x: r.maxX - 34, y: r.minY, width: 34, height: r.height); text("\u{00D7}", CGPoint(x: x.midX, y: x.midY - 13), 20, .bold, NSColor(white: 1, alpha: focus == "x\(i)" ? 1 : 0.6), align: 0.5); hits.append((x, "x\(i)", .drop(i))) } } else if i == prefs.names.count { let q = CGRect(x: r.minX, y: r.minY, width: (r.width - 8) / 2, height: r.height), z = q.offsetBy(dx: q.width + 8, dy: 0); option(q, "f\(i)", .slot(i), Page.here.color); text("+ Player", CGPoint(x: q.midX, y: q.midY - 11), 16, .bold, NSColor(white: 1, alpha: 0.9), align: 0.5, most: q.width - 10); option(z, "bot", .bot, Page.near.color); text("+ Bot", CGPoint(x: z.midX, y: z.midY - 11), 16, .bold, NSColor(white: 1, alpha: 0.9), align: 0.5) }
            if i < prefs.names.count, let b = prefs.bot(i) { let q = CGRect(x: r.maxX - 108, y: r.midY - 13, width: 72, height: 26); option(q, "level\(i)", .level(i), Page.near.color, on: true, radius: 8); text(Player.skills[b].name, CGPoint(x: q.midX, y: q.midY - 8), 12.5, .bold, align: 0.5) } }
        let b = game(a, y - 22, prefs.setup, live: true); button(CGRect(x: a.maxX - 230, y: b, width: 230, height: 58), "Tee Off", .tee, NSColor(srgbRed: 0.90, green: 0.58, blue: 0.04, alpha: 1), size: 24)
    }
    private func near(_ a: CGRect) {
        guard let l = link else { return }
        if l.role == .none {
            let w = min((a.width - 20) / 2, 480); head("Your name", a.minX, a.maxY - 24); field(CGRect(x: a.minX, y: a.maxY - 86, width: w, height: 50), 9, prefs.me, .me, tints[prefs.tint], tint: .meTint, empty: "Type your name")
            // One card to start a game, one to get into somebody else's.
            let top = a.maxY - 112, h: CGFloat = 236, p = CGRect(x: a.minX, y: top - h, width: w, height: h), q = CGRect(x: a.minX + w + 20, y: top - h, width: w, height: h); plate(p, 14, night.withAlphaComponent(0.74)); plate(q, 14, night.withAlphaComponent(0.74))
            text("Start a game", CGPoint(x: p.minX + 24, y: p.maxY - 48), 25, .bold); text("You get a code. Send it to your friends.", CGPoint(x: p.minX + 24, y: p.maxY - 74), 15, .medium, NSColor(white: 1, alpha: 0.85), most: w - 48); button(CGRect(x: p.minX + 24, y: p.minY + 24, width: w - 48, height: 64), "Get a Code", .host, Page.near.color, size: 23)
            text("Join with a code", CGPoint(x: q.minX + 24, y: q.maxY - 48), 25, .bold); let n = Link.codeSize, cw = (w - 48 - CGFloat(n - 1) * 8) / CGFloat(n), row = CGRect(x: q.minX + 24, y: q.maxY - 136, width: w - 48, height: 64), typed = Array(code)
            for i in 0..<n { let r = CGRect(x: row.minX + CGFloat(i) * (cw + 8), y: row.minY, width: cw, height: 64), on = typing == 8 && i == min(typed.count, n - 1); plate(r, 9, NSColor(white: 1, alpha: on ? 0.24 : 0.11)); if on { gold.setStroke(); let b = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8); b.lineWidth = 2; b.stroke() }; if i < typed.count { text(String(typed[i]), CGPoint(x: r.midX, y: r.midY - 21), 34, .black, align: 0.5) } }
            hits.append((row, "code", .code)); let ok = typed.count == n; button(CGRect(x: q.minX + 24, y: q.minY + 24, width: w - 48, height: 58), "Join", ok ? .joinCode : .code, NSColor(srgbRed: 0.90, green: 0.58, blue: 0.04, alpha: 1), on: ok, size: 23)
            head("Games near you", a.minX, top - h - 42); var y = top - h - 42; if l.games.isEmpty { text(l.trouble ?? "Looking\u{2026} Games in the same room show up here, no code needed.", CGPoint(x: a.minX, y: y - 30), 15, .medium, NSColor(white: 1, alpha: 0.8), most: a.width) }
            for (i, g) in l.games.prefix(4).enumerated() { let r = CGRect(x: a.minX, y: y - 62, width: w, height: 52), id = "\(Hit.join(i))"; option(r, id, .join(i), Page.near.color); text(g.name, CGPoint(x: r.minX + 18, y: r.midY - 13), 20, .bold); text("Join", CGPoint(x: r.maxX - 18, y: r.midY - 11), 17, .bold, gold, align: 1); y -= 60 }; return
        }
        let boss = l.role == .host; guard !l.players.isEmpty else { head("Joining\u{2026}", a.minX, a.maxY - 24); button(CGRect(x: a.minX, y: a.maxY - 100, width: 170, height: 50), "Cancel", .leave, Page.quit.color); return }
        let gap: CGFloat = 9, side: CGFloat = boss ? 230 : 0, w = (a.width - side - (boss ? 18 : 0) - gap * 5) / 6, y = a.maxY - 86; head(boss ? "Your game" : "\(l.players[0].name)'s game", a.minX, a.maxY - 24)
        for i in 0..<linkMost { let r = CGRect(x: a.minX + CGFloat(i) * (w + gap), y: y, width: w, height: 50); if i < l.players.count { let p = l.players[i]; option(r, "", nil, ink(tints[p.color] * 0.62), on: p.id == l.me); dot(CGPoint(x: r.minX + 16, y: r.midY), 6, ink(tints[p.color])); text(p.name, CGPoint(x: r.minX + 28, y: r.midY - 10), 16, .bold, most: w - 34) } else { option(r, "", nil, .gray); text("Open", CGPoint(x: r.midX, y: r.midY - 9), 14, .medium, NSColor(white: 1, alpha: 0.45), align: 0.5) } }
        if boss { let r = CGRect(x: a.maxX - side, y: y, width: side, height: 78), c = l.code; option(r, "copy", c == nil ? nil : .copyCode, NSColor(srgbRed: 0.90, green: 0.58, blue: 0.04, alpha: 1)); text(c ?? (l.codeTrouble ? "No internet" : "Getting a code\u{2026}"), CGPoint(x: r.midX, y: r.minY + (c == nil ? 28 : 26)), c == nil ? 18 : 38, .black, c == nil ? .white : gold, align: 0.5, face: .wide, most: side - 20); if c != nil { text(copied ? "Copied" : "Join code. Click to copy", CGPoint(x: r.midX, y: r.minY + 8), 13, .semibold, NSColor(white: 1, alpha: 0.85), align: 0.5) } }
        let b = game(a, y - 14, l.setup, live: boss); button(CGRect(x: a.maxX - 230 - 184, y: b, width: 170, height: 58), "Leave", .leave, Page.quit.color, size: 20)
        if boss { button(CGRect(x: a.maxX - 230, y: b, width: 230, height: 58), l.players.count > 1 ? "Tee Off" : "Play Alone", .start, NSColor(srgbRed: 0.90, green: 0.58, blue: 0.04, alpha: 1), size: 24) } else { let r = CGRect(x: a.maxX - 230, y: b, width: 230, height: 58); option(r, "", nil, .gray); text("Waiting for the host", CGPoint(x: r.midX, y: r.midY - 10), 17, .semibold, align: 0.5) }
    }
    private func how(_ a: CGRect) {
        head("Pull back to a letter, push through to a number", a.minX, a.maxY - 24); let sh: CGFloat = 178; nineShots(CGRect(x: a.minX, y: a.maxY - 40 - sh, width: a.width, height: sh), focus == nil ? "B2" : nil, big: true)
        let names = ["Slice", "Fade", "Right", "Fade", "Straight", "Draw", "Left", "Draw", "Hook"], cw = (a.width - 8) / 9; for i in 0..<9 { text(names[i], CGPoint(x: a.minX + 4 + (CGFloat(i) + 0.5) * cw, y: a.maxY - 40 - 26), 13, .bold, focus == nil && i == 4 ? .black : gold, align: 0.5) }
        let rows: [(String, String, String)] = [("swing", "Swing", "One finger. Pull back for power, push through to hit."), ("bend", "Aim off", "A3 and C1 are one straight line. The ball flies that way."), ("aim", "Aim", "Two fingers, side to side. Or press V and click where it should land."), ("club", "Change club", "Two fingers, up or down. Or press C and click one."), ("click", "Shot types", "Click for punch, flop, stinger and more. Each club has its own."), ("putt", "Putt", "The same swing, shorter. The arrows run downhill.")]
        let gap: CGFloat = 14, top = a.maxY - 54 - sh, w = (a.width - gap * 2) / 3, h = min((top - a.minY - 40) / 2 - gap, 214)
        for (i, q) in rows.enumerated() { let r = CGRect(x: a.minX + CGFloat(i % 3) * (w + gap), y: top - CGFloat(i / 3 + 1) * (h + gap) + gap, width: w, height: h); plate(r, 14, night.withAlphaComponent(0.74)); let ph = min(h - 84, 124), p = CGRect(x: r.midX - ph * 0.82, y: r.maxY - ph - 14, width: ph * 1.64, height: ph); hand(q.0, p); text(q.1, CGPoint(x: r.minX + 16, y: r.minY + 40), 18, .bold, gold)
            NSAttributedString(string: q.2, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]).draw(in: CGRect(x: r.minX + 16, y: r.minY + 4, width: w - 28, height: 36)) }
        text("Hold Space: look ahead, or speed up a shot     V: top view     C: clubs and shots     M: sound     1 to 4: say something to the others     Esc: pause", CGPoint(x: a.minX, y: top - 2 * (h + gap) - 14), 15, .semibold, most: a.width)
    }
    /// A small trackpad with where the fingers go, as dotted lines.
    private func hand(_ k: String, _ r: CGRect) {
        let b = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10); NSColor(white: 1, alpha: 0.10).setFill(); b.fill(); NSColor(white: 1, alpha: 0.4).setStroke(); b.lineWidth = 1.5; b.stroke(); let c = ink(tints[0]), g = CGPoint(x: r.midX, y: r.midY), u = r.height
        func path(_ P: [CGPoint], _ col: NSColor) { let l = NSBezierPath(); l.move(to: P[0]); P.dropFirst().forEach { l.line(to: $0) }; l.lineWidth = 3.5; l.lineCapStyle = .round; l.setLineDash([0.5, 8], count: 2, phase: 0); col.setStroke(); l.stroke(); let e = P[P.count - 1], f = P[P.count - 2], a = atan2(e.y - f.y, e.x - f.x), t = NSBezierPath(); for s in [2.5, -2.5] as [CGFloat] { t.move(to: e); t.line(to: CGPoint(x: e.x + cos(a + s) * 10, y: e.y + sin(a + s) * 10)) }; t.lineWidth = 3.5; t.lineCapStyle = .round; t.stroke() }
        switch k {
        case "swing", "putt": let d: CGFloat = k == "putt" ? 0.18 : 0.32; path([CGPoint(x: g.x - 12, y: g.y + u * 0.2), CGPoint(x: g.x - 12, y: g.y + u * (0.2 - d * 1.7))], .white); path([CGPoint(x: g.x + 12, y: g.y + u * (0.2 - d * 1.7)), CGPoint(x: g.x + 12, y: g.y + u * 0.38)], c); dot(CGPoint(x: g.x - 12, y: g.y + u * 0.2), 8, c)
        case "bend": path([CGPoint(x: g.x - 6, y: g.y + u * 0.2), CGPoint(x: g.x - 26, y: g.y - u * 0.34)], .white); path([CGPoint(x: g.x - 10, y: g.y - u * 0.34), CGPoint(x: g.x + 32, y: g.y + u * 0.36)], c); dot(CGPoint(x: g.x - 6, y: g.y + u * 0.2), 8, c)
        case "aim": for y in [-0.14, 0.14] as [CGFloat] { path([CGPoint(x: g.x - 34, y: g.y + u * y), CGPoint(x: g.x + 38, y: g.y + u * y)], c); dot(CGPoint(x: g.x - 34, y: g.y + u * y), 8, c) }
        case "club": for x in [-15, 15] as [CGFloat] { path([CGPoint(x: g.x + x, y: g.y - u * 0.28), CGPoint(x: g.x + x, y: g.y + u * 0.32)], c); dot(CGPoint(x: g.x + x, y: g.y - u * 0.28), 8, c) }
        default: dot(g, 8, c); for q in [17, 26] as [CGFloat] { let o = NSBezierPath(ovalIn: CGRect(x: g.x - q, y: g.y - q, width: q * 2, height: q * 2)); o.lineWidth = 2.5; c.withAlphaComponent(q == 17 ? 0.8 : 0.4).setStroke(); o.stroke() } }
    }
    private func settings(_ a: CGRect) {
        head("Settings", a.minX, a.maxY - 24); for (i, q) in [("Sound", prefs.sound), ("Trackpad taps", prefs.taps), ("Slope arrows on greens", prefs.grid), ("Landing ring and curve", prefs.ring)].enumerated() { let r = CGRect(x: a.minX, y: a.maxY - 40 - CGFloat(i + 1) * 64, width: 420, height: 54); option(r, "\(Hit.toggle(i))", .toggle(i), Page.settings.color, on: q.1); text(q.0, CGPoint(x: r.minX + 18, y: r.midY - 12), 19, .bold); text(q.1 ? "On" : "Off", CGPoint(x: r.maxX - 18, y: r.midY - 12), 19, .bold, q.1 ? gold : NSColor(white: 1, alpha: 0.6), align: 1) }
        text("Real course maps \u{00A9} OpenStreetMap contributors, ODbL. Heights: Terrain Tiles (Mapzen, USGS, SRTM, EU-DEM). Not connected with any of the courses.", CGPoint(x: a.minX, y: a.minY), 12, .medium, NSColor(white: 1, alpha: 0.65), most: a.width)
    }
    /// Paused, or the round is over: a few buttons in the middle or under the card.
    private func side(_ W: CGFloat, _ H: CGFloat) {
        let list: [(String, Hit, NSColor)] = look == .pause ? [("Resume", .resume, Page.here.color), ("Leave the Round", .quitRound, Page.quit.color)] : host ? [("Play Again", .again, Page.here.color), ("Menu", .home, Page.near.color)] : [("Menu", .home, Page.near.color)]
        if look == .pause { night.withAlphaComponent(0.6).setFill(); bounds.fill(); logo(CGPoint(x: W / 2 - 190, y: H / 2 + 90), 62); for (i, q) in list.enumerated() { button(CGRect(x: W / 2 - 150, y: H / 2 - CGFloat(i) * 72, width: 300, height: 60), q.0, q.1, q.2, size: 22) } } else { let w: CGFloat = 220, x = (W - CGFloat(list.count) * (w + 16) + 16) / 2; for (i, q) in list.enumerated() { button(CGRect(x: x + CGFloat(i) * (w + 16), y: 40, width: w, height: 58), q.0, q.1, q.2, size: 21) } }
    }
}

/// The little picture of each course, made once with --cards.
enum Cards {
    static let folder = Bundle.main.url(forResource: "cards", withExtension: nil) ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/cards")
    private static var got: [Int: NSImage] = [:]; static func of(_ i: Int) -> NSImage? { if let g = got[i] { return g }; let g = NSImage(contentsOf: folder.appendingPathComponent("\(i).jpg")); got[i] = g; return g }
}
