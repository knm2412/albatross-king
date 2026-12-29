import AppKit
import GolfCore

let args = CommandLine.arguments
func opt(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
func save(_ i: CGImage, _ path: String) { try! NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(fileURLWithPath: path)) }

/// --look <folder> [course]: pictures of holes, without opening a window.
func looks(_ folder: String) throws {
    let r = try Renderer(); r.renderScale = 1; try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let one = opt("--course").flatMap(Int.init); for (c, h) in one.map({ c in [(c, (opt("--hole").flatMap(Int.init) ?? Course.all[c].star + 1) - 1)] }) ?? [(0, 0), (0, 1), (1, 0), (2, 1)] { let t0 = Date(); let hole = Hole(Course.all[c].holes[h], Course.all[c].theme), t1 = Date(); r.show(Stage(hole, r.device)); let t2 = Date()
        var f = Frame(); f.time = 3; f.wind = F3(2, 0, -1); let tee = F3(hole.tee); f.focus = tee; f.balls = [(tee, F3(1, 1, 1))]; f.club = (hole.spec.par == 3 ? 2 : 0, move(tee)); f.camera = Camera(eye: tee + F3(0.25, 1.5, 3.1), look: tee + F3(0, 0.1, -9), fov: 50); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-tee.jpg")
        let p = F3(hole.pin); f.club = nil; f.grid = 1; f.focus = p + F3(0, 0, 5); f.balls = [(F3(hole.on(hole.pin.x, hole.pin.z + 5)), F3(1, 1, 1))]; f.camera = Camera(eye: p + F3(0.8, 1.9, 8.2), look: p + F3(0, 0.2, 0), fov: 48); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-green.jpg")
        f.grid = 0; f.blades = false; let m = F3(hole.point(at: hole.length * 0.5)); f.camera = Camera(eye: m + F3(20, Float(hole.length) * 0.42, Float(hole.length) * 0.50), look: m + F3(0, 0, -10), fov: 50); save(r.picture(f, 1280, 832), "\(folder)/\(c)\(h)-air.jpg")
        print(hole.spec.name, String(format: "hole %.2f s, stage %.2f s, gpu %.1f ms", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), r.gpuMS)) }
}
if let f = opt("--look") { do { try looks(f) } catch { print(error); exit(1) }; exit(0) }

/// --cards: the little picture of every course for the menu, saved with the game.
func cards(_ folder: String) throws {
    let r = try Renderer(); r.renderScale = 1; try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for (i, c) in Course.all.enumerated() where opt("--course").flatMap(Int.init).map({ $0 == i }) ?? true { autoreleasepool { let h = Hole(c.holes[c.star], c.theme); r.show(Stage(h, r.device)); save(r.picture(postcard(h), 480, 320), "\(folder)/\(i).jpg") } }
}
do { if let f = opt("--cards") { try cards(f); exit(0) }; if let f = opt("--icon") { try icon(f); exit(0) }; if let f = opt("--shots") { try shots(f); exit(0) }; if let f = opt("--air") { try air(f); exit(0) }; if args.contains("--pair") { try pair() }; if args.contains("--bench") { try bench(); exit(0) } } catch { print(error); exit(1) }
let app = NSApplication.shared, delegate = App(); app.setActivationPolicy(args.contains("--quiet") ? .accessory : .regular); app.delegate = delegate; app.run()
