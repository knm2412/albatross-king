import AppKit
import MetalKit
import GolfCore

/// Receives raw fingers and keys. Covers the whole window and draws nothing.
final class TrackpadView: NSView {
    unowned let app: App
    init(_ a: App) { app = a; super.init(frame: .zero); allowedTouchTypes = [.indirect]; wantsRestingTouches = true }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    private func send(_ e: NSEvent) {
        let on = e.touches(matching: .touching, in: self); var pad = V2(122, 74); if let s = on.first?.deviceSize, s.width > 0 { pad = V2(s.width, s.height) * 25.4 / 72 }       // points, 72 to the inch
        app.touched(on.map { Finger(id: app.fingerID($0.identity), pos: V2($0.normalizedPosition.x, $0.normalizedPosition.y) * pad) }, pad: on.isEmpty ? nil : pad, at: e.timestamp)
    }
    override func touchesBegan(with e: NSEvent) { send(e) }
    override func touchesMoved(with e: NSEvent) { send(e) }
    override func touchesEnded(with e: NSEvent) { send(e) }
    override func touchesCancelled(with e: NSEvent) { send(e) }
    // Swallow ordinary gestures so two-finger moves never scroll or zoom anything.
    override func scrollWheel(with e: NSEvent) {}
    override func magnify(with e: NSEvent) {}
    override func rotate(with e: NSEvent) {}
    override func swipe(with e: NSEvent) {}
    override func smartMagnify(with e: NSEvent) {}
    override func rightMouseDown(with e: NSEvent) { if app.game != nil && app.menu.isHidden { app.choose(!app.hud.choosing) } else { app.click(e.locationInWindow) } }
    override func mouseDown(with e: NSEvent) { app.click(e.locationInWindow) }
    override func mouseMoved(with e: NSEvent) { app.menu.point(e.locationInWindow); app.hud.mouse = e.locationInWindow; app.hover(e.locationInWindow) }
    override func mouseDragged(with e: NSEvent) { app.menu.point(e.locationInWindow); app.hud.mouse = e.locationInWindow; app.hover(e.locationInWindow); app.slide(e.locationInWindow) }
    override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)) }
    override func keyDown(with e: NSEvent) { app.key(e) }
    override func keyUp(with e: NSEvent) { if e.keyCode == 49 { app.game?.looking = false; app.game?.fast = false } }
}

/// Fills the screen without macOS full screen, which would put the game on a Space that swipes can slide away.
final class GameWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}

final class App: NSObject, NSApplicationDelegate, MTKViewDelegate, NSWindowDelegate {
    private var window: GameWindow!, view: MTKView!, pad: TrackpadView!, renderer: Renderer!; let menu = MenuView(frame: .zero), hud = HUD(frame: .zero), sound = Sound(), link = Link()
    private(set) var game: Game?; private var paused = false, locked = false, scenes: [Int: Stage] = [:], building = Set<Int>(), shownCourse = -1, demo = 0.0, ids: [NSObject: Int] = [:], nextID = 1, fingers = 0, tapAt: (Double, V2)?, held = false
    private var displayLink: CADisplayLink?, watch: Timer?, last = CACurrentMediaTime(), sharp = Sharpness(), frames = 0, counted = CACurrentMediaTime(), busy: NSObjectProtocol?, over = false
    /// --quiet: the real app in a window that cannot be seen, clicked or focused, playing by itself. For checking.
    private let quiet = args.contains("--quiet"); private lazy var store = quiet ? UserDefaults(suiteName: "local.pinhigh.quiet")! : .standard; private var bot: Bot?, seen: [String] = [], rates: [Double] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        let bar = NSMenu(), item = NSMenuItem(), sub = NSMenu(); bar.addItem(item); item.submenu = sub; sub.addItem(withTitle: "Quit Albatross King", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); NSApp.mainMenu = bar
        do { renderer = try Renderer() } catch { let a = NSAlert(); a.messageText = "Albatross King could not start its graphics"; a.informativeText = "\(error)"; a.runModal(); exit(1) }
        menu.prefs = Prefs.load(store); menu.prefs.greet(); hud.swings = store.integer(forKey: "swings"); menu.link = link; NSEvent.isMouseCoalescingEnabled = false
        let s = NSScreen.main!; window = GameWindow(contentRect: s.frame, styleMask: [.borderless], backing: .buffered, defer: false); window.title = "Albatross King"; window.delegate = self; window.isReleasedWhenClosed = false; window.backgroundColor = .black; window.acceptsMouseMovedEvents = true
        view = MTKView(frame: .zero, device: renderer.device); view.colorPixelFormat = .bgra8Unorm; view.framebufferOnly = false; view.isPaused = true; view.enableSetNeedsDisplay = false; view.delegate = self; pad = TrackpadView(self); menu.wantsLayer = true; let c = NSView(); window.contentView = c
        for v in [view!, hud, menu, pad!] as [NSView] { v.frame = c.bounds; v.autoresizingMask = [.width, .height]; c.addSubview(v) }
        menu.onHit = { [unowned self] in self.pick($0) }; menu.moved = { [unowned self] in self.buzz(.alignment); self.sound.play(.tick, 0.6) }
        link.changed = { [unowned self] in self.menu.needsDisplay = true }; link.heard = { [unowned self] in self.heard($0) }; link.lost = { [unowned self] w in if self.game?.link != nil { self.leave() }; self.menu.note = (w, CACurrentMediaTime()); self.menu.page = .near; self.link.look(); self.menu.needsDisplay = true }
        apply(); startLink(); NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // With the screen off nothing asks for frames. A game with others must still go on.
        watch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in guard let self, CACurrentMediaTime() - self.last > 0.5 else { return }; if self.game?.link != nil || self.quiet { self.game?.step(CACurrentMediaTime() - self.last); self.last = CACurrentMediaTime() }; if self.window.isVisible, CACurrentMediaTime() - self.counted > 3 { self.counted = CACurrentMediaTime(); self.startLink() } }
        if quiet { window.alphaValue = 0; window.ignoresMouseEvents = true; window.orderBack(nil); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if args.contains("--clicks") { self.pressAll(); return }; self.menu.prefs.names = ["Ana", "Ben"]; self.menu.prefs.colors = [0, 1]; self.menu.prefs.bots = [-1, 1]; self.pick(.course(1)); self.pick(.course(2)); self.pick(.mode(.closest)); self.pick(.count(3)); self.bot = Bot(4); self.pick(.tee) } } else { window.makeKeyAndOrderFront(nil); window.makeFirstResponder(pad); NSApp.activate(ignoringOtherApps: true); NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.sound.start() } }; if !menu.prefs.setup.valid { menu.prefs.setup = Setup() }; scene(course)
    }
    private func startLink() { displayLink?.invalidate(); displayLink = view.displayLink(target: self, selector: #selector(tick)); displayLink?.add(to: .main, forMode: .common) }
    @objc private func tick() { view.draw() }
    @objc private func screenChanged() { guard let s = window.screen ?? NSScreen.main else { return }; window.setFrame(s.frame, display: true); startLink() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { lock(false); link.stop(); menu.prefs.save(store) }
    func applicationWillResignActive(_ n: Notification) { if game != nil && !over && !quiet { pause(true) } }
    private func apply() { sound.on = menu.prefs.sound; game?.helpGrid = menu.prefs.grid; game?.helpRing = menu.prefs.ring; game?.showFull = !(menu.prefs.noLine ?? false); game?.showFlag = !(menu.prefs.noFlag ?? false); menu.prefs.save(store) }
    private func buzz(_ p: NSHapticFeedbackManager.FeedbackPattern) { if menu.prefs.taps && !quiet { NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now) } }
    /// Holds the pointer still and out of sight while fingers are playing golf.
    private func lock(_ on: Bool) {
        guard on != locked, !quiet else { return }; locked = on; let f = window.frame, h = NSScreen.screens.first?.frame.height ?? f.height
        if on { CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: h - f.midY)); CGAssociateMouseAndMouseCursorPosition(0); NSCursor.hide(); menu.point(nil) } else { CGAssociateMouseAndMouseCursorPosition(1); NSCursor.unhide() }
    }

    /// --quiet --clicks: presses every button of the menu, every club and every shot, as a pointer would.
    private func pressAll() {
        var n = 0; func show() { if let b = menu.bitmapImageRepForCachingDisplay(in: menu.bounds) { menu.cacheDisplay(in: menu.bounds, to: b) } }
        func press(_ want: (Hit) -> Bool) { show(); for i in 0..<menu.all.count { guard menu.all.indices.contains(i), want(menu.all[i].hit) else { continue }; let r = menu.all[i].r; click(CGPoint(x: r.midX, y: r.midY)); n += 1; if case .course = menu.all[i].hit { continue }; show() } }
        func safe(_ h: Hit) -> Bool { switch h { case .page, .tee, .host, .join, .joinCode, .copyCode, .start, .leave, .quitRound, .home, .again, .resume: false; default: true } }
        menu.prefs = Prefs(); menu.prefs.greet()
        for p in [Page.here, .near, .shop, .scores, .how, .settings, .here] { pick(.page(p)); for _ in 0..<2 { press(safe) } }
        // The shop: too poor, then rich, then swapping back.
        let sold = Shop.today(Shop.day()); func tell(_ ok: Bool, _ s: String) { if !ok { print("clicks: shop: \(s)"); exit(1) } }; menu.prefs.owned = nil; menu.prefs.worn = nil; menu.prefs.coins = nil; pick(.page(.shop)); show()
        func tap(_ id: String) { guard let h = menu.all.last(where: { $0.id == id }) else { print("clicks: shop: nothing called \(id)"); exit(1) }; click(CGPoint(x: h.r.midX, y: h.r.midY)); show(); n += 1 }
        tap("shop\(sold[0].id)"); tell(menu.prefs.purse == 200 && !menu.prefs.has(sold[0]), "sold on credit"); menu.prefs.coins = 9000; for i in sold { tap("shop\(i.id)"); tell(menu.prefs.has(i) && menu.prefs.kit[i.slot.rawValue] == i.look, "\(i.name) not bought") }
        tell(menu.prefs.purse == 9000 - sold.reduce(0) { $0 + $1.rarity.price }, "wrong change: \(menu.prefs.purse)"); let left = menu.prefs.purse; tap("shop\(sold[0].id)"); tell(menu.prefs.purse == left, "paid twice"); let s0 = sold[0].slot; tap("swap\(s0.rawValue)"); tell(menu.prefs.kit[s0.rawValue] != sold[0].look, "swap"); tell(Prefs.load(store).owned == menu.prefs.owned && Prefs.load(store).purse == left, "not saved")
        menu.prefs.owned = Item.all.map(\.id); menu.prefs.kit = [7, 7, 7, 7, 7]; pick(.page(.here)); show()
        for _ in 0..<3 { pick(.bot) }; for _ in 0..<4 { press { if case .level = $0 { true } else { false } } }; menu.prefs.names = ["Ana"]; menu.prefs.colors = [0]; menu.prefs.bots = [-1]; menu.prefs.setup = Setup(course: 6, count: 3); show(); for h in menu.all { if case .tee = h.hit { click(CGPoint(x: h.r.midX, y: h.r.midY)); n += 1; break } }
        print("clicks: \(n) in the menu"); fflush(stdout); inGame(0)
    }
    private func inGame(_ tries: Int) {
        guard let g = game, tries < 400 else { print("clicks: the round did not start, \(game.map { "stuck in \($0.phase)" } ?? "Tee Off did nothing")"); exit(1) }
        if g.phase != .aim || g.botTurn { g.skip(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.inGame(tries + 1) }; return }
        func tell(_ ok: Bool, _ s: String) { if !ok { print("clicks: \(s)"); exit(1) } }; var clubs = Set<Int>(), shots = Set<String>(); let b = hud.bounds
        for y in stride(from: b.minY, to: b.maxY, by: 9) { for x in stride(from: b.minX, to: min(b.maxX, 620), by: 40) { let q = CGPoint(x: x, y: y); if !hud.choosing { choose(true); hud.update(g) }; guard let k = hud.spot(q) else { continue }; click(q); if let c = k.club { clubs.insert(c) } else if let s = k.style { shots.insert("\(g.club) \(s)") }; for c in Club.bag.indices where k.club == c { for s in Style.of(c) { g.play(s); shots.insert("\(c) \(s)"); if !hud.choosing { choose(true) }; hud.update(g) } } } }
        tell(g.kit == [7, 7, 7, 7, 7] && abs(g.boost(0) - 1.1) < 1e-9 && g.boost(Club.putterIndex) == 1, "the clubs are not in the round")
        choose(false); g.take(0); top(true); guard g.planning else { print("clicks: no view from above"); exit(1) }; var spots = 0, worst = 0.0; let W = b.width, H = b.height
        for i in 1..<12 { for j in 1..<12 { let q = CGPoint(x: b.minX + W * CGFloat(i) / 12, y: b.minY + H * CGFloat(j) / 12); if hud.covers(q) { continue }; hover(q); hud.update(g); spots += 1; guard let a = g.advice, a >= 0.04, a <= 1 else { print("clicks: power \(String(describing: g.advice)) from above"); exit(1) }; if a < 1, a > 0.05, let t = g.target, let s = g.spot(t, aspect: Float(W / H), from: g.above) { worst = max(worst, hypot(Double(s.x) - Double(q.x / W), Double(s.y) - Double(q.y / H))) } } }
        print("clicks: \(spots) spots from above, ring off the pointer by at most \(String(format: "%.4f", worst)) of the screen"); if worst > 0.01 { exit(1) }; click(CGPoint(x: b.midX, y: b.midY)); if hud.choosing || g.planning || g.want == nil { print("clicks: a click did not set the spot"); exit(1) }
        // The power panel: every button by a click, and the picture down close.
        fingers = 1; g.tracker.cancel(); held = false; click(CGPoint(x: b.midX, y: b.midY)); fingers = 0; hud.update(g); guard g.planning else { print("clicks: a click while aiming does not open the top view"); exit(1) }
        var at: [Int: CGPoint] = [:]; for x in stride(from: b.minX, to: b.maxX, by: 6) { let q = CGPoint(x: x, y: 110); if let k = hud.knob(q) { switch k { case .close: at[0] = q; case .less: at[1] = q; case .more: at[2] = q; case .power(let v): if v < 0.55 { at[3] = q }; case .done: at[4] = q; case .full, .flag: break } } }; at[6] = CGPoint(x: at[4]!.x, y: 74 + 91); at[5] = CGPoint(x: at[0]!.x, y: 74 + 91); guard at.count == 7 else { print("clicks: power panel has \(at.count) of 7 parts"); exit(1) }
        func press(_ i: Int) { click(at[i]!); hud.update(g) }
        press(3); let p0 = g.wantPower, w0 = g.want!; tell(abs(p0 - 0.55) < 0.05, "the bar gives \(p0)"); press(2); tell(abs(g.wantPower - p0 - 0.01) < 0.001 && g.want! > w0, "plus"); press(1); press(1); tell(abs(g.wantPower - p0 + 0.01) < 0.001 && g.want! < w0, "minus")
        g.strength(0.7); hud.update(g); print("clicks: planning \(g.hint.name) at \(Int(g.wantPower * 100))%"); press(0); tell(g.closeUp && abs(Double(g.above.look.x - g.target!.x)) < 0.01 && Double(simd_distance(g.above.eye, g.target!)) < 110, "close up does not look at the spot"); for (u, v) in [(0.40, 0.60), (0.58, 0.45)] { let q = CGPoint(x: b.width * u, y: b.height * v); hover(q); let p = g.spot(g.target!, aspect: Float(b.width / b.height), from: g.above); tell(!g.pinned && p.map { abs(Double($0.x) - u) < 0.02 && abs(Double($0.y) - v) < 0.02 } == true, "the spot does not follow the pointer in the close up: \(String(describing: p)) for \(u), \(v), power \(g.wantPower), pinned \(g.pinned)") }; do { let q = CGPoint(x: b.midX, y: b.height * 0.93); if !hud.covers(q) { hover(q); hud.mouse = q; g.strength(0.5); press(0); press(0); hover(q); hud.mouse = q; let a = g.want!; for _ in 0..<30 { glide(g, 1 / 60) }; let p = g.spot(g.target!, aspect: Float(b.width / b.height), from: g.above); tell(g.want! > a + 5 && p.map { abs(Double($0.y) - 0.93) < 0.02 } == true, "the close up does not slide along: \(a) to \(g.want!), \(String(describing: p))"); hud.mouse = nil; g.strength(0.7); hud.update(g) } }
        let had = g.showFull, spot0 = g.want!, power0 = g.wantPower; press(5); tell(g.showFull != had && g.closeUp && g.want! == spot0 && g.wantPower == power0, "the 100% line button"); press(5); tell(g.showFull == had, "the 100% line does not come back"); press(6); tell(!g.showFlag && g.ball.bare && !g.frame().flag, "the flag does not come out"); press(6); tell(g.showFlag && !g.ball.bare, "the flag does not go back"); press(2); tell(abs(Double(g.above.look.z - g.target!.z)) < 0.01, "close up does not follow the power"); let w1 = g.want!; hover(CGPoint(x: b.midX, y: b.height * 0.7)); tell(g.want! == w1, "the spot slides off after setting the power")
        click(CGPoint(x: b.midX, y: b.height * 0.62)); tell(g.planning && g.want! > w1, "clicking the ground does not move the spot"); let w2 = g.want!; press(4); tell(!g.planning && !hud.choosing && g.want == w2 && abs((g.advice ?? 0) - g.wantPower) < 0.01, "done does not keep the spot"); print("clicks: power panel and close up")
        // Going over to a menu and taking another shot or club leaves the ball landing where it was.
        top(true); g.take(0); g.play(.normal); g.strength(0.6); g.loosen(); hud.update(g); usleep(260_000); var from = CGPoint(x: b.width * 0.55, y: b.height * 0.55); hover(from); hud.update(g); usleep(260_000); let mark = g.target!
        func away() -> Double { Double(simd_distance(g.target!, mark)) }
        for s in Style.of(0) + [.normal] { g.loosen(); let q = stride(from: b.minX, to: 620, by: 20).lazy.flatMap { x in stride(from: b.minY, to: b.maxY, by: 9).lazy.map { CGPoint(x: x, y: $0) } }.first { self.hud.spot($0)?.style == s }!; for k in 1...20 { let t = CGFloat(k) / 20; hover(CGPoint(x: from.x + (q.x - from.x) * t, y: from.y + (q.y - from.y) * t)) }; tell(away() < 0.5, "going to the menu moved the spot by \(away()) m"); click(q); hud.update(g); tell(g.style == s && g.pinned && (g.wantPower >= 1 || away() < 0.5), "\(s) moved the spot by \(away()) m"); from = q; hover(CGPoint(x: b.midX, y: b.height * 0.7)); tell(g.wantPower >= 1 || away() < 0.5, "the spot left after the menu"); usleep(210_000) }
        for s in [Shape(back: 1, through: 1), Shape(back: -1, through: -1), Shape()] { g.favour(s); tell(away() < 1.5, "\(s.name) moved the spot by \(away()) m") }; g.take(8); g.take(0); tell(away() < 0.5, "another club and back moved the spot by \(away()) m")
        // One tap of an arrow is half a yard, and less with Shift.
        func arrow(_ c: UInt16, _ m: NSEvent.ModifierFlags = []) -> Double { let a = g.target!; key(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: c)!); let q = g.target!; return Double(hypot(q.x - a.x, q.z - a.z)) }
        for c in [UInt16(123), 124, 125, 126] { let a = arrow(c), f = arrow(c, .shift); tell(abs(a - 0.457) < 0.06 && abs(f - 0.114) < 0.06, "arrow \(c) moves \(a) m, \(f) m with Shift") }; choose(false)
        // The same while simply aiming, where [ and ] change the club.
        tell(!g.planning, "still in the top view"); let c0 = g.club; for c in [UInt16(125), 126] { let a = arrow(c), f = arrow(c, .shift); tell(abs(a - 0.457) < 0.06 && abs(f - 0.114) < 0.06 && g.club == c0, "arrow \(c) while aiming moves \(a) m, \(f) m with Shift, club \(g.club)") }; let far = g.want!; _ = arrow(30); tell(g.club == c0 + 1, "] does not change the club"); _ = arrow(33); tell(g.club == c0 && abs(g.want! - far) < 0.5, "[ does not bring the club back"); print("clicks: menus keep the spot, arrows are fine")
        let e = { self.menu.display() }; pause(true); e(); pick(.resume); pause(true); e(); pick(.quitRound); e(); print("clicks: \(clubs.count) clubs, \(shots.count) club and shot pairs, paused and left"); exit(clubs.count == Club.bag.count ? 0 : 1)
    }

    // MARK: menu
    /// Builds the best-known hole of a course for behind the menu. Only one is kept.
    private static let scenery = DispatchQueue(label: "scenery", qos: .userInitiated)
    private func scene(_ i: Int) {
        guard scenes[i] == nil, building.insert(i).inserted else { return }; let d = renderer.device
        Self.scenery.async {
            // Somebody looking through the courses has often moved on by the time it is this one's turn.
            guard DispatchQueue.main.sync(execute: { let on = i == self.course && self.game == nil; if !on { self.building.remove(i) }; return on }) else { return }; let c = Course.all[i], s = Stage(Hole(c.holes[c.star], c.theme), d); DispatchQueue.main.async { self.building.remove(i); if i == self.course && self.game == nil { self.scenes = [i: s] } } }
    }
    private var course: Int { link.role == .none ? menu.prefs.setup.course : link.setup.course }
    private func pick(_ h: Hit) {
        sound.play(.click); buzz(.generic); func setup(_ f: (inout Setup) -> Void) { if link.role == .host { var s = link.setup; f(&s); if !s.valid { s.count = Setup.counts(s.mode, s.course).last { $0 <= s.count } ?? 3 }; link.change(s); menu.prefs.setup = s } else { f(&menu.prefs.setup); if !menu.prefs.setup.valid { menu.prefs.setup.count = Setup.counts(menu.prefs.setup.mode, menu.prefs.setup.course).last { $0 <= menu.prefs.setup.count } ?? 3 } } }
        func free(_ now: Int, _ taken: [Int]) -> Int { (1...8).map { (now + $0) % 8 }.first { !taken.contains($0) } ?? now }
        switch h {
        case .page(let p): if p == .quit { NSApp.terminate(nil); return }; if p != .near && link.role != .none { menu.note = ("Leave the game first", CACurrentMediaTime()); menu.page = .near } else { menu.page = p }; if menu.page == .near { link.look() } else { link.stopLooking() }
        case .slot, .me, .code: break
        case .buy(let n): let i = Item(n); if menu.prefs.buy(i) { sound.play(.cup); sound.play(.cheer, 0.4) } else { menu.note = ("\(i.rarity.price - menu.prefs.purse) more coins for that one. Play a few holes", CACurrentMediaTime()) }
        case .wear(let n): menu.prefs.wear(Item(n)); case .swap(let s): menu.prefs.swap(Slot(rawValue: s)!)
        case .flag(let i): menu.prefs.flag = i; case .round(let i): menu.shown = i
        case .joinCode: link.stopLooking(); link.join(code: menu.code, name: menu.prefs.me, color: menu.prefs.tint)
        case .copyCode: if let c = link.code { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(c, forType: .string); menu.copied = true }
        case .tint(let i): menu.prefs.colors[i] = free(menu.prefs.colors[i], menu.prefs.colors); case .meTint: menu.prefs.tint = (menu.prefs.tint + 1) % 8
        case .drop(let i): if menu.prefs.names.count > 1 { menu.prefs.names.remove(at: i); menu.prefs.colors.remove(at: i); menu.prefs.bots?.remove(at: i) }
        case .bot: menu.addBot(); case .level(let i): if let k = menu.prefs.bot(i) { menu.prefs.bots?[i] = (k + 1) % 3 }
        case .course(let i): setup { $0.course = i }; scene(i); case .mode(let m): setup { $0.mode = m }; case .count(let n): setup { $0.count = n }
        case .tee: var s = menu.prefs.setup; s.seed = .random(in: 1...999_999); begin(Game(s, menu.prefs.names.indices.map { { i in var p = Player(id: i, name: menu.prefs.names[i], color: menu.prefs.colors[i]); p.bot = menu.prefs.bot(i); return p }($0) }, renderer: renderer, sound: sound))
        case .host: menu.copied = false; do { try link.host(name: menu.prefs.me, color: menu.prefs.tint, setup: menu.prefs.setup); link.stopLooking() } catch { menu.note = ("Could not host: \(error.localizedDescription)", CACurrentMediaTime()) }
        case .join(let i): if link.games.indices.contains(i) { let g = link.games[i]; link.join(g.end, name: menu.prefs.me, color: menu.prefs.tint) }
        case .leave: link.stop(); link.look(); case .start: link.start()
        case .toggle(let i): switch i { case 0: menu.prefs.sound.toggle(); case 1: menu.prefs.taps.toggle(); case 2: menu.prefs.grid.toggle(); default: menu.prefs.ring.toggle() }
        case .resume: pause(false); case .quitRound, .home: let net = game?.link != nil; leave(); if net { link.stop(); link.look(); menu.page = .near }
        case .again: if game?.link != nil { leave(); menu.page = .near; link.again() } else if let g = game { var s = g.setup; s.seed = .random(in: 1...999_999); begin(Game(s, g.players, renderer: renderer, sound: sound)) }
        }
        apply(); menu.needsDisplay = true
    }
    /// Opens the bag and lets go of the pointer, or closes it again. A finger still down does not start a swing.
    func choose(_ on: Bool) {
        guard let g = game, !paused, !over, on != hud.choosing, !on || (g.phase == .aim && !g.botTurn) else { return }; hud.choosing = on; g.plan(false); g.tracker.cancel(); g.tracker.stroke = nil; g.tracker.clubs = 0; g.tracker.turn = 0; g.looking = false; held = true; tapAt = nil; sound.play(.click); lock(!on)
        if on, !quiet { let p = CGPoint(x: 160, y: 420), f = window.frame, h = NSScreen.screens.first?.frame.height ?? f.height; CGWarpMouseCursorPosition(CGPoint(x: f.minX + p.x, y: h - f.minY - p.y)); hud.mouse = p } else { hud.mouse = nil }
    }
    /// The view from above, with the pointer on the spot where the ball will land.
    func top(_ on: Bool) {
        guard let g = game else { return }; if !on { choose(false); return }; choose(true); guard hud.choosing else { return }; g.plan(true); aimPointer()
    }
    /// Puts the pointer on the landing spot.
    private func aimPointer() {
        guard let g = game, g.planning, let q = g.target, let p = g.spot(q, aspect: Float(hud.bounds.width / max(hud.bounds.height, 1)), from: g.above) else { return }
        let at = CGPoint(x: CGFloat(p.x) * hud.bounds.width, y: CGFloat(p.y) * hud.bounds.height); hud.mouse = at; if !quiet { let f = window.frame, h = NSScreen.screens.first?.frame.height ?? f.height; CGWarpMouseCursorPosition(CGPoint(x: f.minX + at.x, y: h - f.minY - at.y)) }
    }
    /// The power panel of the top view.
    private func turn(_ k: HUD.Knob) { guard let g = game else { return }; switch k { case .close: zoom(); case .less: g.strength(g.wantPower - 0.01); sound.play(.tick); case .more: g.strength(g.wantPower + 0.01); sound.play(.tick); case .power(let p): g.strength(p); case .done: choose(false); case .full: fullLine(); case .flag: takeFlag() } }
    /// Takes the flag out of the hole, or puts it back. It stays that way next time.
    private func takeFlag() { menu.prefs.noFlag = !(menu.prefs.noFlag ?? false); sound.play(.click); apply(); game?.say(menu.prefs.noFlag == true ? "Flag out" : "Flag in") }
    /// Hides or shows the line at 100% power. It stays that way next time.
    private func fullLine() { menu.prefs.noLine = !(menu.prefs.noLine ?? false); sound.play(.click); apply() }
    func slide(_ p: CGPoint) { if game?.planning == true, !paused, case .power(let v)? = hud.knob(p) { game?.strength(v) } }
    private func zoom() { guard let g = game, g.planning else { return }; g.loosen(); g.close(!g.closeUp); aimPointer(); sound.play(.click) }      // the pointer goes back on the spot and keeps moving it
    /// The pointer moves the landing spot, unless it is over a panel.
    /// On the way to a panel the pointer drags the spot along, so over a panel it goes back to where the pointer last rested.
    func hover(_ p: CGPoint) {
        guard let g = game, g.planning, !g.pinned, !paused else { return }; let now = CACurrentMediaTime(); if now - moved > 0.2 || rested == nil { rested = g.aimed }; moved = now
        if hud.covers(p) { if let a = rested, !onPanel { g.back(a) }; onPanel = true; return }; onPanel = false; g.place(Double(p.x / hud.bounds.width), Double(p.y / hud.bounds.height), aspect: Double(hud.bounds.width / hud.bounds.height))
    }
    /// Close up, a pointer near the edge slides the picture along, and the spot stays under the pointer.
    private func glide(_ g: Game, _ dt: Double) {
        guard g.closeUp, !g.pinned, !paused, let m = hud.mouse, !hud.covers(m), hud.bounds.width > 0 else { return }
        func push(_ t: Double) -> Double { let k = abs(t - 0.5) - 0.32; return k > 0 ? min(k / 0.18, 1) * (t > 0.5 ? 0.9 : -0.9) : 0 }
        let x = push(Double(m.x / hud.bounds.width)), y = push(Double(m.y / hud.bounds.height)); guard x != 0 || y != 0 else { return }
        g.pan(x, y, dt); g.place(Double(m.x / hud.bounds.width), Double(m.y / hud.bounds.height), aspect: Double(hud.bounds.width / hud.bounds.height))
    }
    private var moved = 0.0, rested: (line: Double, far: Double)?, onPanel = false, repeats = 0
    private func begin(_ g: Game) { game = g; g.kit = menu.prefs.kit; g.earn = { [unowned self] in self.menu.prefs.purse += $0; self.menu.prefs.save(self.store) }; over = false; paused = false; menu.look = .menu; menu.isHidden = true; hud.choosing = false; g.tap = { [unowned self, unowned g] in if !g.botTurn { self.buzz($0) } }; scenes = [:]; shownCourse = -1; apply(); lock(NSApp.isActive); if busy == nil { busy = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing golf") } }
    private func leave() { hud.choosing = false; game = nil; paused = false; over = false; menu.look = .menu; menu.isHidden = false; menu.needsDisplay = true; lock(false); if let b = busy { ProcessInfo.processInfo.endActivity(b); busy = nil }; scene(course) }
    private func pause(_ on: Bool) { guard let g = game, !over else { return }; hud.choosing = false; paused = on; g.tracker.cancel(); g.looking = false; g.fast = false; g.plan(false); menu.look = on ? .pause : .menu; menu.isHidden = !on; menu.needsDisplay = true; lock(!on) }
    private func heard(_ m: Message) {
        switch m { case .start(let p, let s): link.stopLooking(); begin(Game(s, p, renderer: renderer, sound: sound, link: link)); case .lobby: if game != nil && over { leave(); menu.page = .near }; menu.needsDisplay = true; if scenes[course] == nil && game == nil { scene(course) }; default: game?.heard(m) }
    }

    // MARK: fingers and keys
    func fingerID(_ i: NSCopying & NSObjectProtocol) -> Int { let o = i as! NSObject; if let n = ids[o] { return n }; if ids.count > 60 { ids = [:] }; ids[o] = nextID; nextID += 1; return ids[o]! }
    func touched(_ f: [Finger], pad: V2?, at t: Double) {
        // A quick tap moves on when there is nothing to hit.
        if fingers == 0, f.count == 1 { tapAt = (t, f[0].pos) } else if f.count > 1 { tapAt = nil } else if f.isEmpty, let (a, _) = tapAt { if t - a < 0.25, !paused { game?.skip() }; tapAt = nil } else if let (_, p) = tapAt, let q = f.first?.pos, hypot(p.x - q.x, p.y - q.y) > 4 { tapAt = nil }
        fingers = f.count; if hud.choosing { return }; if held { if f.isEmpty { held = false }; return }; guard let g = game, !paused, !over, !g.botTurn else { return }; if let p = pad { g.tracker.pad = p }; g.tracker.update(f, at: t); g.swish(); if g.tracker.stroke != nil && g.phase == .aim { hud.swings += 1; store.set(hud.swings, forKey: "swings") }
    }
    func click(_ p: CGPoint) {
        if !menu.isHidden { menu.click(p); return }; guard let g = game else { return }; if hud.choosing { let above = g.planning; if let s = hud.shape(p) { g.favour(s); sound.play(.click); return }; if let q = hud.spot(p) { if let c = q.club { g.take(c); if Style.of(c).count < 2, !above { choose(false) } } else if let s = q.style { g.play(s); if !above { choose(false) } } } else if above, let k = hud.knob(p) { turn(k) } else if hud.onMap(p) { top(!above) } else if above, hud.covers(p) {} else if above, g.pinned { g.loosen(); hover(p); if g.closeUp { g.hold() } } else { hover(p); choose(false) }; return }; if g.botTurn { g.skip(); return }
        // A real press has a finger on the pad. A tap that macOS turned into a click does not, and must not change the shot.
        if g.phase == .aim { if fingers > 0, g.tracker.phase == .ready { top(true) } } else { g.skip() }
    }
    func key(_ e: NSEvent) {
        if !menu.isHidden, menu.key(e) { apply(); return }; if e.keyCode == 53 { if hud.choosing { choose(false); return }; if game != nil && !over { pause(!paused) }; return }; if e.charactersIgnoringModifiers == "m" { menu.prefs.sound.toggle(); apply(); menu.needsDisplay = true; return }
        guard let g = game, !paused, !over else { return }; repeats = e.isARepeat ? repeats + 1 : 0; let step = min(1 + Double(repeats) / 4, 6) * (e.modifierFlags.contains(.shift) ? 0.25 : 1)      // a tap is a small step, holding goes faster
        if e.keyCode == 49, g.rushed { g.fast = true; return }; if g.botTurn { if e.keyCode == 36 { g.skip() }; return }; if !e.isARepeat, e.charactersIgnoringModifiers?.lowercased() == "v" { top(!g.planning); return }; if g.planning { switch e.keyCode { case 126: g.nudge(step); return; case 125: g.nudge(-step); return; case 49, 36: choose(false); return; default: break }; if e.charactersIgnoringModifiers?.lowercased() == "z" { if !e.isARepeat { zoom() }; return }; if !g.putting, e.charactersIgnoringModifiers?.lowercased() == "h" { if !e.isARepeat { fullLine() }; return } }; if !e.isARepeat, e.charactersIgnoringModifiers?.lowercased() == "g" { takeFlag(); return }; if !e.isARepeat, e.charactersIgnoringModifiers?.lowercased() == "c" { choose(!hud.choosing); return }
        switch e.keyCode { case 123: g.sidle(-step); case 124: g.sidle(step); case 126: g.nudge(step); case 125: g.nudge(-step); case 30: if !e.isARepeat { g.change(1) }; case 33: if !e.isARepeat { g.change(-1) }
        case 49, 36: if !e.isARepeat { if g.phase == .aim { if e.keyCode == 49 { g.looking = true } } else { g.skip() } }
        default: if e.isARepeat { return }; if e.charactersIgnoringModifiers == "s" { g.cycle() } else if e.charactersIgnoringModifiers?.lowercased() == "f" { let i = ((menu.prefs.flag ?? 0) + 1) % Flags.names.count; menu.prefs.flag = i; sound.play(.click); g.say(Flags.names[i], "Your flag"); apply() } else if let c = e.characters, let n = Int(c), (1...4).contains(n) { g.remark(n - 1) } }
    }

    // MARK: frames
    func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}
    func draw(in v: MTKView) {
        let now = CACurrentMediaTime(), dt = min(now - last, 0.1); last = now; frames += 1; if !menu.isHidden { menu.tick(now) }; sound.step(dt, far: !menu.isHidden)
        var f: Frame?; if let g = game {
            if hud.choosing && g.phase != .aim { choose(false) }; if !g.botTurn { bot?.step(g, dt) }; if bot == nil, !g.botTurn { g.tracker.poll(ProcessInfo.processInfo.systemUptime) }; if !paused || g.link != nil { g.step(dt) }; glide(g, dt); hud.isHidden = false; hud.update(g); f = g.stage == nil ? nil : g.frame()
            if g.phase == .over && !over { over = true; paused = false; lock(false); menu.host = g.link?.role != .guest; menu.look = .end; menu.isHidden = false; menu.needsDisplay = true; menu.prefs.keep(Round(g.match)); menu.shown = 0; menu.prefs.save(store); let s = g.setup; if g.shared && s.mode == .stroke && s.count == Course.all[s.course].holes.count, let b = g.players.indices.filter({ g.players[$0].bot == nil }).map({ g.match.toPar($0) }).min() { let n = Course.all[s.course].name; var t = menu.prefs.tops ?? [:]; t[n] = min(t[n] ?? 99, b); menu.prefs.tops = t; apply() } }
        } else { hud.isHidden = true; if let s = scenes[course] { if shownCourse != course { renderer.show(s); shownCourse = course }; demo += dt; f = drone(s.hole, demo) } else { scene(course); if let s = renderer.stage, shownCourse >= 0 { demo += dt; f = drone(s.hole, demo) } } }
        if let f, renderer.stage != nil, let d = v.currentDrawable { renderer.renderScale = sharp.scale; renderer.draw(f, into: d.texture) { $0.present(d) } }
        if let g = game, bot != nil { let k = "\(g.phase)"; if seen.last != k { seen.append(k); if k == "board" { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { g.skip() } }; if k == "over" { print("quiet: \(seen.joined(separator: " "))\nframes a second: \(rates.map { Int($0) }), sharpness \(sharp.scale), \(g.match.near)"); exit(0) } } }
        if now - counted >= 1 { let fps = Double(frames) / (now - counted); rates.append(fps); if quiet { print("quiet \(rates.count)s: \(Int(fps)) fps, \(game.map { "\($0.phase) hole \($0.match.hole)" } ?? "menu")"); fflush(stdout) }; if game != nil || !scenes.isEmpty { _ = sharp.step(fps: fps, goal: Double(min(window.screen?.maximumFramesPerSecond ?? 60, 120)), gpu: renderer.gpuMS) }; frames = 0; counted = now }
    }
}
/// A slow flight over a hole, for behind the menu.
func drone(_ h: Hole, _ t: Double) -> Frame {
    let u = 0.5 - 0.5 * cos(t * 0.045 + 0.7), s = h.length * (0.10 + 0.62 * u), p = F3(h.point(at: s)), q = F3(h.point(at: min(s + 90, h.length))), d = simd_normalize(q - p + F3(0, 0, -0.01)); var f = Frame(); f.time = Float(t); f.wind = F3(2, 0, -1.5); f.blades = false; f.focus = p; let side = Float(sin(t * 0.07)) * 16
    var e = p - d * 26 + F3(side - 6, 15, 0); e.y = max(e.y, Float(h.height(Double(e.x), Double(e.z))) + 7); f.camera = Camera(eye: e, look: q + F3(-10, 2, 0), fov: 50); return f
}
func postcard(_ h: Hole) -> Frame { let p = F3(h.pin); var f = Frame(); f.time = 2; if h.spec.site != nil { let q = F3(h.point(at: max(h.length - 75, 0))), d = normalize(F3(p.x - q.x, 0, p.z - q.z)), s = F3(-d.z, 0, d.x); f.blades = false; f.focus = p; var e = p - d * 48 - s * 14; e.y = max(p.y, Float(h.height(Double(e.x), Double(e.z)))) + 15; f.wind = F3(2, 0, -1); f.camera = Camera(eye: e, look: p + d * 12, fov: 46); return f }; f.wind = F3(2, 0, -1); f.blades = false; let e = F3(-16, 11, 36); f.camera = Camera(eye: p + e, look: p + F3(0, 1, 0), fov: 46); f.focus = p; return f }
