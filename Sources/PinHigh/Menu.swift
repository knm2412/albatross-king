import AppKit
import simd
import GolfCore

enum Page: Int, CaseIterable { case here, near, shop, scores, how, settings, quit
    var title: String { ["This Mac", "Play Online", "Shop", "Scorecards", "How to Play", "Settings", "Quit"][rawValue] }
    var side: String { ["1 to 4 players", "Join code", "New clubs daily", "Past rounds", "", "", ""][rawValue] }
    var color: NSColor { let all: [(CGFloat, CGFloat, CGFloat)] = [(0.10, 0.58, 0.28), (0.10, 0.45, 0.80), (0.80, 0.24, 0.42), (0.05, 0.56, 0.56), (0.86, 0.52, 0.04), (0.45, 0.30, 0.80), (0.72, 0.12, 0.14)], c = all[rawValue]; return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) } }
enum Hit { case page(Page), slot(Int), tint(Int), drop(Int), course(Int), mode(Mode), count(Int), tee, me, meTint, host, join(Int), code, joinCode, copyCode, leave, start, toggle(Int), resume, quitRound, again, home, bot, level(Int), buy(Int), wear(Int), swap(Int), flag(Int), round(Int) }

/// What the menu shows and changes. Kept between launches.
struct Prefs: Codable { var names = ["Player 1"], colors = [0], me = "", tint = 0, setup = Setup(), sound = true, taps = true, grid = true, ring = true, best: [Int: Int] = [:], bots: [Int]?, coins: Int?, owned: [Int]?, worn: [Int]?, flag: Int?, noLine: Bool?, noFlag: Bool?, tops: [String: Int]?, rounds: [Round]?        // owned and worn: clubs from the shop. bots: how good each player's bot is, or -1 for a person
    func bot(_ i: Int) -> Int? { bots.flatMap { $0.indices.contains(i) && $0[i] >= 0 ? $0[i] : nil } }
    /// Everybody starts with enough for one common club.
    var purse: Int { get { coins ?? 200 } set { coins = max(newValue, 0) } }
    /// The look in use for each slot.
    var kit: [Int] { get { let w = worn ?? []; return Slot.allCases.map { s in w.indices.contains(s.rawValue) && has(Item(w[s.rawValue], s)) ? w[s.rawValue] : 0 } } set { worn = newValue } }
    func has(_ i: Item) -> Bool { i.look == 0 || (owned ?? []).contains(i.id) && Item.looks.indices.contains(i.look) }
    /// Buys it and puts it in the bag. False when there are not enough coins, or it is already here.
    mutating func buy(_ i: Item) -> Bool { guard !has(i), purse >= i.rarity.price else { return false }; purse -= i.rarity.price; owned = (owned ?? []) + [i.id]; wear(i); return true }
    mutating func wear(_ i: Item) { guard has(i) else { return }; kit[i.slot.rawValue] = i.look }
    /// The next one owned for this slot.
    mutating func swap(_ s: Slot) { let mine = Item.looks.indices.filter { has(Item($0, s)) }, at = mine.firstIndex(of: kit[s.rawValue]) ?? 0; kit[s.rawValue] = mine[(at + 1) % mine.count] }
    /// Somebody playing alone gets an opponent the first time.
    mutating func greet() { if bots?.count != names.count { let new = bots == nil; bots = names.map { _ in -1 }; if new && names.count == 1 { names.append("Chip"); colors.append((0..<8).first { !colors.contains($0) } ?? 1); bots!.append(1) } } }
    static func load(_ d: UserDefaults) -> Prefs { d.data(forKey: "prefs").flatMap { try? JSONDecoder().decode(Prefs.self, from: $0) } ?? Prefs() }
    func save(_ d: UserDefaults) { if let x = try? JSONEncoder().encode(self) { d.set(x, forKey: "prefs") } } }

/// The menu. The list stays on the left, a page opens beside it, and one click does the thing.
/// Buttons fill with paint that runs down from their top edge.
final class MenuView: NSView {
    enum Look { case menu, pause, end }
    var prefs = Prefs(), page = Page.here, shown = 0, look = Look.menu, link: Link?, code = "", copied = false, note: (String, Double)?, host = true, onHit: ((Hit) -> Void)?, moved: (() -> Void)?
    private var heat: [String: CGFloat] = [:], hits: [(r: CGRect, id: String, hit: Hit)] = [], focus: String?, mouse: CGPoint?, last = 0.0, minute = 0; private(set) var typing: Int?      // a slot, 9 for the name used with others, or 8 for a join code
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
        if page == .shop, look == .menu, Int(now / 20) != minute { minute = Int(now / 20); needsDisplay = true }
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
        switch page { case .here: here(a); case .near: near(a); case .shop: shop(a); case .scores: scores(a); case .how: how(a); case .settings: settings(a); case .quit: break }
    }
    private func logo(_ p: CGPoint, _ s: CGFloat) {
        // Two lines, and the "i" of King is a putter standing on its head, with a ball for the dot.
        let c = NSColor.white, z = s * 0.80; text("Albatross", CGPoint(x: p.x, y: p.y + s * 0.62), z, .black, c, face: .wide)
        let q = CGPoint(x: p.x, y: p.y - s * 0.30), w = text("K", q, z, .black, gold, face: .wide), x = q.x + w + z * 0.09, base = q.y + z * 0.245, red = NSColor(srgbRed: 0.93, green: 0.18, blue: 0.13, alpha: 1)
        func bar(_ r: CGRect, _ k: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: k, yRadius: k).fill() }
        // The shaft and its grip, then the head with a line to aim by.
        bar(CGRect(x: x + z * 0.035, y: base + z * 0.08, width: z * 0.09, height: z * 0.40), z * 0.02, c); bar(CGRect(x: x + z * 0.005, y: base + z * 0.29, width: z * 0.15, height: z * 0.31), z * 0.06, red)
        bar(CGRect(x: x - z * 0.01, y: base, width: z * 0.40, height: z * 0.165), z * 0.05, c); bar(CGRect(x: x + z * 0.23, y: base + z * 0.095, width: z * 0.045, height: z * 0.07), 0, red)
        let b = CGPoint(x: x + z * 0.08, y: base + z * 0.755); dot(b, z * 0.115, c); for (u, v) in [(-0.045, 0.03), (0.03, 0.045), (0, -0.02), (0.06, -0.02), (-0.05, -0.045), (0.02, -0.07)] as [(CGFloat, CGFloat)] { dot(CGPoint(x: b.x + z * u, y: b.y + z * v), z * 0.014, NSColor(white: 0.66, alpha: 1)) }
        text("ng", CGPoint(x: x + z * 0.44, y: q.y), z, .black, gold, face: .wide)
    }
    /// Course, game and length, all in view at once. One line beside each heading tells about what is chosen or pointed at.
    private func game(_ a: CGRect, _ top: CGFloat, _ s: Setup, live: Bool) -> CGFloat {
        func about(_ t: String, _ x: CGFloat, _ y: CGFloat) { text(t, CGPoint(x: x, y: y + 3), 14, .semibold, gold, most: a.maxX - x) }
        let every = Course.all, all = Array(every.indices), cols = 8, rows = (all.count + cols - 1) / cols, gap: CGFloat = 9, modes = Mode.shown, mc = 4, mr = (modes.count + mc - 1) / mc, foot: CGFloat = 58
        let room = top - 34 - a.minY - foot - 14 - (CGFloat(mr) * 47 + 40), w = (a.width - gap * CGFloat(cols - 1)) / CGFloat(cols), h = min(max(room / CGFloat(rows) - gap, 50), w * 0.72)
        head("Course", a.minX, top - 24); let look = focus.flatMap { f in all.first { "course\($0)" == f } } ?? s.course, c = every[look]; about("\(Course.levels[c.level - 1]).  \(c.name)\(c.place.isEmpty ? "" : ", \(c.place)").  \(c.about).  \(c.holes.count) holes, par \(c.par)." + (prefs.tops?[c.name].map { "  Best \(signed($0))." } ?? ""), a.minX + 88, top - 24)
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
    static let shades: [Rarity: NSColor] = [.plain: NSColor(white: 0.75, alpha: 1), .common: NSColor(srgbRed: 0.45, green: 0.85, blue: 0.50, alpha: 1), .rare: NSColor(srgbRed: 0.36, green: 0.70, blue: 1, alpha: 1), .epic: NSColor(srgbRed: 0.80, green: 0.52, blue: 1, alpha: 1), .legendary: gold]
    private func coin(_ p: CGPoint, _ r: CGFloat) { dot(p, r, NSColor(srgbRed: 0.78, green: 0.50, blue: 0.08, alpha: 1)); dot(p, r * 0.82, gold); dot(p, r * 0.52, NSColor(srgbRed: 0.90, green: 0.64, blue: 0.12, alpha: 1)) }
    private func picture(_ i: Item, _ r: CGRect, _ round: CGFloat) { NSGraphicsContext.saveGraphicsState(); NSBezierPath(roundedRect: r, xRadius: round, yRadius: round).addClip(); if let g = Cards.club(i.id) { let k = g.size, z = max(r.width / k.width, r.height / k.height); g.draw(in: CGRect(x: r.midX - k.width * z / 2, y: r.midY - k.height * z / 2, width: k.width * z, height: k.height * z), from: .zero, operation: .sourceOver, fraction: 1) } else { night.setFill(); r.fill() }; NSGraphicsContext.restoreGraphicsState() }
    /// Six clubs a day, and under them what is in the bag now.
    private func shop(_ a: CGRect) {
        let wait = Shop.wait(), purse = "\(prefs.purse)", w = NSAttributedString(string: purse, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 28, weight: .black)]).size().width
        head("Today's clubs", a.minX, a.maxY - 24); text("New ones in " + (wait >= 60 ? "\(wait / 60) h \(wait % 60) min" : "\(wait) min"), CGPoint(x: a.minX + 146, y: a.maxY - 21), 14, .semibold, gold)
        text(purse, CGPoint(x: a.maxX, y: a.maxY - 32), 28, .black, gold, align: 1); coin(CGPoint(x: a.maxX - w - 20, y: a.maxY - 14), 12)
        let gap: CGFloat = 14, bag: CGFloat = min(150, a.height * 0.21), cw = (a.width - gap * 2) / 3, ch = (a.height - 44 - bag - 48 - gap) / 2, foot: CGFloat = 84
        for (n, i) in Shop.today(Shop.day()).enumerated() {
            let r = CGRect(x: a.minX + CGFloat(n % 3) * (cw + gap), y: a.maxY - 44 - CGFloat(n / 3 + 1) * (ch + gap) + gap, width: cw, height: ch), has = prefs.has(i), on = prefs.kit[i.slot.rawValue] == i.look, can = prefs.purse >= i.rarity.price, id = "shop\(i.id)", tone = MenuView.shades[i.rarity]!
            option(r, id, has ? .wear(i.id) : .buy(i.id), Page.shop.color, on: false, radius: 14); picture(i, CGRect(x: r.minX + 5, y: r.minY + foot, width: r.width - 10, height: r.height - foot - 5), 10)
            let q = CGRect(x: r.minX + 14, y: r.maxY - 36, width: CGFloat(i.rarity.name.count) * 8.4 + 20, height: 23); plate(q, 11.5, night.withAlphaComponent(0.85)); text(i.rarity.name, CGPoint(x: q.midX, y: q.minY + 4), 12.5, .heavy, tone, align: 0.5)
            text(i.name, CGPoint(x: r.minX + 16, y: r.minY + 50), 19, .bold, most: r.width - 32); text(i.gain, CGPoint(x: r.minX + 16, y: r.minY + 20), 15, .bold, tone, most: r.width - 156)
            let b = CGRect(x: r.maxX - 128, y: r.minY + 12, width: 114, height: 34); plate(b, 9, on ? NSColor(white: 1, alpha: 0.16) : has ? NSColor(white: 1, alpha: 0.9) : can ? gold : NSColor(white: 1, alpha: 0.16)); if has { text(on ? "In your bag" : "Use", CGPoint(x: b.midX, y: b.midY - 9), 15, .bold, on ? .white : .black, align: 0.5) } else { coin(CGPoint(x: b.minX + 24, y: b.midY), 9); text("\(i.rarity.price)", CGPoint(x: b.minX + 40, y: b.midY - 11), 18, .heavy, can ? .black : NSColor(white: 1, alpha: 0.7)) }
            tone.withAlphaComponent(0.9).setStroke(); let e = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 13, yRadius: 13); e.lineWidth = on ? 3.5 : 1.5; e.stroke()
        }
        head("Your bag", a.minX, a.minY + bag + 10); text("Click to swap. Every hole pays coins, and birdies pay double.", CGPoint(x: a.minX + 100, y: a.minY + bag + 13), 14, .semibold, NSColor(white: 1, alpha: 0.85), most: a.width - 100)
        let sw = (a.width - gap * 4) / 5; for s in Slot.allCases { let i = Item(prefs.kit[s.rawValue], s), r = CGRect(x: a.minX + CGFloat(s.rawValue) * (sw + gap), y: a.minY, width: sw, height: bag), n = Item.looks.indices.filter { prefs.has(Item($0, s)) }.count, tone = MenuView.shades[i.rarity]!
            option(r, "swap\(s.rawValue)", .swap(s.rawValue), Page.shop.color, radius: 12); picture(i, CGRect(x: r.minX + 4, y: r.minY + 48, width: r.width - 8, height: r.height - 52), 9); text(i.name, CGPoint(x: r.minX + 10, y: r.minY + 26), 14, .bold, most: r.width - 20); text(i.gain, CGPoint(x: r.minX + 10, y: r.minY + 8), 12, .bold, tone, most: r.width - 60); text("\(n) owned", CGPoint(x: r.maxX - 10, y: r.minY + 8), 11.5, .medium, NSColor(white: 1, alpha: 0.7), align: 1) }
    }
    private func how(_ a: CGRect) {
        head("Pull back to a letter, push through to a number", a.minX, a.maxY - 24); let sh: CGFloat = 178; nineShots(CGRect(x: a.minX, y: a.maxY - 40 - sh, width: a.width, height: sh), focus == nil ? "B2" : nil, big: true)
        let names = ["Slice", "Fade", "Right", "Fade", "Straight", "Draw", "Left", "Draw", "Hook"], cw = (a.width - 8) / 9; for i in 0..<9 { text(names[i], CGPoint(x: a.minX + 4 + (CGFloat(i) + 0.5) * cw, y: a.maxY - 40 - 26), 13, .bold, focus == nil && i == 4 ? .black : gold, align: 0.5) }
        let rows: [(String, String, String)] = [("swing", "Swing", "One finger. Pull back for power, push through to hit."), ("bend", "Aim off", "A3 and C1 are one straight line. The ball flies that way."), ("aim", "Aim", "Two fingers, side to side. Or click and pick where it lands."), ("club", "Change club", "Two fingers, up or down. Or press C and click one."), ("s", "Shot types", "Press S for punch, flop, stinger and more. Or press C and click one."), ("putt", "Putt", "The same swing, shorter. The arrows run downhill.")]
        let gap: CGFloat = 14, top = a.maxY - 54 - sh, w = (a.width - gap * 2) / 3, h = min((top - a.minY - 40) / 2 - gap, 214)
        for (i, q) in rows.enumerated() { let r = CGRect(x: a.minX + CGFloat(i % 3) * (w + gap), y: top - CGFloat(i / 3 + 1) * (h + gap) + gap, width: w, height: h); plate(r, 14, night.withAlphaComponent(0.74)); let ph = min(h - 84, 124), p = CGRect(x: r.midX - ph * 0.82, y: r.maxY - ph - 14, width: ph * 1.64, height: ph); hand(q.0, p); text(q.1, CGPoint(x: r.minX + 16, y: r.minY + 40), 18, .bold, gold)
            NSAttributedString(string: q.2, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]).draw(in: CGRect(x: r.minX + 16, y: r.minY + 4, width: w - 28, height: 36)) }
        text("Hold Space: look ahead, or speed up a shot     Click: pick the landing spot     C: clubs and shots     M: sound     1 to 4: say something to the others     Esc: pause", CGPoint(x: a.minX, y: top - 2 * (h + gap) - 14), 15, .semibold, most: a.width)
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
        case "s": let q = CGRect(x: g.x - u * 0.24, y: g.y - u * 0.24, width: u * 0.48, height: u * 0.48); plate(q, 9, NSColor(white: 1, alpha: 0.2)); text("S", CGPoint(x: g.x, y: g.y - u * 0.17), u * 0.28, .black, c, align: 0.5)
        default: dot(g, 8, c); for q in [17, 26] as [CGFloat] { let o = NSBezierPath(ovalIn: CGRect(x: g.x - q, y: g.y - q, width: q * 2, height: q * 2)); o.lineWidth = 2.5; c.withAlphaComponent(q == 17 ? 0.8 : 0.4).setStroke(); o.stroke() } }
    }
    /// The rounds already played: who has done what, one card in full, and a list to pick from.
    private func scores(_ a: CGRect) {
        let all = prefs.played; guard !all.isEmpty else { head("Scorecards", a.minX, a.maxY - 24); text("Every round you finish is kept here, with everybody's score on every hole.", CGPoint(x: a.minX, y: a.maxY - 56), 17, .semibold, NSColor(white: 1, alpha: 0.85), most: a.width); return }
        let people = Array(prefs.people.prefix(4)), gap: CGFloat = 12, pw = (a.width - gap * 3) / 4; head("Players", a.minX, a.maxY - 24)
        for (n, p) in people.enumerated() { let r = CGRect(x: a.minX + CGFloat(n) * (pw + gap), y: a.maxY - 116, width: pw, height: 78); plate(r, 12, night.withAlphaComponent(0.74)); dot(CGPoint(x: r.minX + 20, y: r.maxY - 23), 8, ink(tints[p.color % tints.count])); text(p.name, CGPoint(x: r.minX + 38, y: r.maxY - 35), 18, .bold, most: pw - 50)
            text("\(p.rounds) \(p.rounds == 1 ? "round" : "rounds")" + (p.wins > 0 ? ", \(p.wins) won" : ""), CGPoint(x: r.minX + 14, y: r.minY + 25), 13, .semibold, most: pw - 28); if let b = p.best, let u = p.usual { text("Best \(signed(b)).  Usually \(signed(Int(u.rounded()))) over 18", CGPoint(x: r.minX + 14, y: r.minY + 8), 13, .semibold, gold, most: pw - 28) } }
        let r = all[min(shown, all.count - 1)], top = a.maxY - 132, z = min(a.width / r.size.width, max(top - a.minY - 170, 120) / r.size.height, 1); r.draw(CGRect(x: a.minX, y: top - r.size.height * z, width: a.width, height: r.size.height * z))
        let y0 = top - r.size.height * z - 34, rh: CGFloat = 48, fit = max(Int((y0 - 8 - a.minY) / (rh + 8)), 1) * 2, w = (a.width - gap) / 2; head("Rounds", a.minX, y0)
        for (n, q) in all.prefix(fit).enumerated() { let b = CGRect(x: a.minX + CGFloat(n % 2) * (w + gap), y: y0 - 8 - CGFloat(n / 2 + 1) * (rh + 8) + 8, width: w, height: rh); option(b, "round\(n)", .round(n), Page.scores.color, on: n == min(shown, all.count - 1)); text(q.course, CGPoint(x: b.minX + 14, y: b.midY - 1), 16, .bold, most: w * 0.52); text("\(q.mode), \(q.pars.count) holes, \(q.date.formatted(date: .abbreviated, time: .omitted))", CGPoint(x: b.minX + 14, y: b.midY - 18), 12, .medium, NSColor(white: 1, alpha: 0.7), most: w * 0.52); text(q.lines.prefix(3).map { "\($0.name) \($0.total)" }.joined(separator: "   "), CGPoint(x: b.maxX - 14, y: b.midY - 9), 14, .bold, gold, align: 1, most: w * 0.44) }
    }
    private func settings(_ a: CGRect) {
        let fw: CGFloat = 118, fx = a.minX + 452, cols = max(Int((a.maxX - fx + 12) / (fw + 12)), 2); head("Your flag", fx, a.maxY - 24)
        for (i, n) in Flags.names.enumerated() { let r = CGRect(x: fx + CGFloat(i % cols) * (fw + 12), y: a.maxY - 40 - CGFloat(i / cols + 1) * 124 + 12, width: fw, height: 112); option(r, "flag\(i)", .flag(i), Page.settings.color, on: (prefs.flag ?? 0) == i); NSGraphicsContext.current?.cgContext.draw(Flags.image(i), in: CGRect(x: r.minX + 9, y: r.minY + 32, width: 100, height: 68)); text(n, CGPoint(x: r.midX, y: r.minY + 9), 13, .bold, align: 0.5, most: fw - 10) }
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
    static let clubs = Bundle.main.url(forResource: "clubs", withExtension: nil) ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/clubs")
    private static var held: [Int: NSImage] = [:]; static func club(_ i: Int) -> NSImage? { if let g = held[i] { return g }; let g = NSImage(contentsOf: clubs.appendingPathComponent("\(i).jpg")); held[i] = g; return g }
    private static var got: [Int: NSImage] = [:]; static func of(_ i: Int) -> NSImage? { if let g = got[i] { return g }; let g = NSImage(contentsOf: folder.appendingPathComponent("\(i).jpg")); got[i] = g; return g }
}
