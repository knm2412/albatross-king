import AppKit
import GolfCore
import simd

let args = CommandLine.arguments
func opt(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
func save(_ i: CGImage, _ path: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(fileURLWithPath: path)) }

/// --look <folder> [course]: pictures of holes, without opening a window.
func looks(_ folder: String) throws {
    let r = try Renderer(); r.renderScale = 1; try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let one = opt("--course").flatMap(Int.init); for (c, h) in one.map({ c in [(c, (opt("--hole").flatMap(Int.init) ?? Course.all[c].star + 1) - 1)] }) ?? [(0, 0), (0, 1), (1, 0), (2, 1)] { let t0 = Date(); let hole = Hole(Course.all[c].holes[h], Course.all[c].theme), t1 = Date(); r.show(Stage(hole, r.device)); let t2 = Date()
        var f = Frame(); f.time = 3; f.wind = F3(2, 0, -1); let tee = F3(hole.tee); f.focus = tee; f.balls = [(tee, F3(1, 1, 1))]; f.club = (hole.spec.par == 3 ? 2 : 0, opt("--look-of").flatMap(Int.init) ?? 0, move(tee)); f.camera = Camera(eye: tee + F3(0.25, 1.5, 3.1), look: tee + F3(0, 0.1, -9), fov: 50); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-tee.jpg")
        let p = F3(hole.pin); f.club = nil; f.grid = 1; f.focus = p + F3(0, 0, 5); f.balls = [(F3(hole.on(hole.pin.x, hole.pin.z + 5)), F3(1, 1, 1))]; f.camera = Camera(eye: p + F3(0.8, 1.9, 8.2), look: p + F3(0, 0.2, 0), fov: 48); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-green.jpg")
        f.grid = 0; f.blades = false; let m = F3(hole.point(at: hole.length * 0.5)); f.camera = Camera(eye: m + F3(20, Float(hole.length) * 0.42, Float(hole.length) * 0.50), look: m + F3(0, 0, -10), fov: 50); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-air.jpg")
        save(r.picture(postcard(hole), 1280, 832), "\(folder)/\(c)\(h)-card.jpg"); let w = F3(hole.point(at: hole.length * 0.35)); f.camera = Camera(eye: w + F3(3, 7, 9), look: w + F3(0, 2, -30), fov: 55); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-walk.jpg")
        print(hole.spec.name, String(format: "hole %.2f s, stage %.2f s, gpu %.1f ms", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), r.gpuMS)) }
}
if let f = opt("--look") { do { try looks(f) } catch { print(error); exit(1) }; exit(0) }

/// --cards: the little picture of every course for the menu, saved with the game.
func cards(_ folder: String) throws {
    let r = try Renderer(); r.renderScale = 1; try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for (i, c) in Course.all.enumerated() where opt("--course").flatMap(Int.init).map({ $0 == i }) ?? true { autoreleasepool { let h = Hole(c.holes[c.star], c.theme); r.show(Stage(h, r.device)); save(r.picture(postcard(h), 480, 320), "\(folder)/\(i).jpg") } }
}
/// --clubs: a picture of every club in the shop, saved with the game.
func clubs(_ folder: String) throws {
    let r = try Renderer(); r.renderScale = 1; try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true); let h = Hole(Course.all[9].holes[0], .park); r.show(Stage(h, r.device)); let at = F3(h.on(h.pin.x, h.pin.z + 4))
    for i in Item.all where opt("--look-of").flatMap(Int.init).map({ $0 == i.look }) ?? true { autoreleasepool {
        let k = i.slot.rawValue, spin: Float = k == 4 ? 0.5 : k > 1 ? -0.55 : 0.62, mid = F3(0, 0.03, k < 2 ? 0.075 : 0.035), M = move(at + F3(0, 0.002, 0)) * turn(spin, F3(0, 1, 0)) * move(F3(-mid.x, 0, -mid.z)); var f = Frame(); f.blades = false; f.flag = false; f.focus = at; f.club = (k, i.look, M)
        f.camera = Camera(eye: at + (k == 4 ? F3(0.05, 0.30, 0.26) : k > 1 ? F3(0.04, 0.10, 0.32) : F3(0.10, 0.17, -0.30)), look: at + F3(0, k == 4 ? 0.012 : 0.030, 0), fov: k > 1 && k < 4 ? 24 : 29); save(r.picture(f, 720, 450), "\(folder)/\(i.id).jpg") } }
}
/// --art <file>: the picture in the app's icon, drawn by the game: a ball with a crown on, on the grass. Kept in tools/icon.png.
func art(_ path: String) throws {
    func three(_ n: String, _ d: F3) -> F3 { guard let v = opt(n)?.split(separator: ",").compactMap({ Float($0) }), v.count == 3 else { return d }; return F3(v[0], v[1], v[2]) }
    let r = try Renderer(), h = Hole(Course.all[9].holes[Course.all[9].star], .park); r.renderScale = 1; r.show(Stage(h, r.device)); let a = three("--spot", F3(0, 0, 9)), at = F3(h.on(h.pin.x + Double(a.x), h.pin.z + Double(a.z))), big: Float = 1.25, ball = at + F3(0, 0.02135 * big, 0); var f = Frame(); f.time = 2; f.focus = at; f.flag = false; f.blades = opt("--bare") == nil; f.balls = [(at, F3(1, 1, 1))]
    f.club = (5, 0, move(ball) * turn(0.16, F3(0, 0, 1)) * turn(0.10, F3(1, 0, 0)) * turn(three("--turn", F3(0.2, 0, 0)).x, F3(0, 1, 0)) * size(F3(big, big, big))); f.camera = Camera(eye: ball + three("--eye", F3(0.05, 0.045, 0.34)), look: ball + three("--at", F3(0, 0.0105, 0)), fov: three("--fov", F3(14, 0, 0)).x)
    try NSBitmapImageRep(cgImage: r.picture(f, 1024, 1024)).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
do { if let f = opt("--art") { try art(f); exit(0) }; if let f = opt("--clubs") { try clubs(f); exit(0) }; if let f = opt("--cards") { try cards(f); exit(0) }; if let f = opt("--icon") { try icon(f); exit(0) }; if let f = opt("--shots") { try shots(f); exit(0) }; if let f = opt("--air") { try air(f); exit(0) }; if args.contains("--pair") { try pair() }; if args.contains("--bench") { try bench(); exit(0) } } catch { print(error); exit(1) }
let app = NSApplication.shared, delegate = App(); app.setActivationPolicy(args.contains("--quiet") ? .accessory : .regular); app.delegate = delegate; app.run()
