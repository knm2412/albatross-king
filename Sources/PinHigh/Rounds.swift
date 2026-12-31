import AppKit
import GolfCore

/// A finished round, kept for looking back at.
struct Round: Codable {
    struct Line: Codable { var name: String, color: Int, bot: Bool, strokes: [Int?], marks: [String], total: String, sum: Int, toPar: Int, won: Bool }
    var date: Date, course: String, mode: String, title: String, pars: [Int], golf: Bool, lines: [Line]      // golf: scored in strokes against par
    init(_ m: Match) {
        let order = m.standings, best = order.first.map { a in order.filter { m.level($0, a) && !m.players[$0].gone } } ?? []
        golf = !(m.setup.mode.landing || m.setup.mode == .speed); date = Date(); course = Course.all[m.setup.course].name; mode = m.setup.mode.name; pars = (0..<m.count).map { m.spec($0).par }
        title = m.players.count == 1 ? (golf ? signed(m.toPar(0)) : m.total(0)) : best.count == 1 ? "\(m.players[best[0]].name) wins" : "It's a tie"; let g = golf
        lines = order.map { i in let p = m.players[i]; return Line(name: p.name, color: p.color, bot: p.bot != nil, strokes: m.card[i], marks: (0..<m.count).map { k in m.card[i][k] == nil ? "" : g ? "\(m.card[i][k]!)" : m.result(i, k).replacingOccurrences(of: " in", with: "\"").replacingOccurrences(of: " ft ", with: "'") }, total: m.total(i), sum: m.strokes(i), toPar: m.toPar(i), won: best.count == 1 && best[0] == i) }
    }
    /// How somebody did, in a few words: two birdies, five pars.
    func story(_ l: Line) -> String {
        guard golf else { return "" }; var n = [0, 0, 0, 0, 0, 0]; for (k, s) in l.strokes.enumerated() { guard let s else { continue }; let d = s - pars[k]; n[s == 1 ? 0 : d <= -2 ? 1 : d == -1 ? 2 : d == 0 ? 3 : d == 1 ? 4 : 5] += 1 }
        let one = ["hole in one", "eagle", "birdie", "par", "bogey", "double"], many = ["holes in one", "eagles", "birdies", "pars", "bogeys", "doubles"]; return n.indices.filter { n[$0] > 0 }.map { "\(n[$0]) \(n[$0] == 1 ? one[$0] : many[$0])" }.joined(separator: ", ")
    }
    static let row: CGFloat = 54
    private var halves: Bool { pars.count > 9 && golf }
    /// The size it is drawn at before it is made to fit.
    var size: CGSize { CGSize(width: 250 + CGFloat(pars.count) * cell + (halves ? 2 * 52 : 0) + 130, height: 176 + CGFloat(lines.count) * Round.row) }
    private var cell: CGFloat { pars.count > 9 ? 40 : pars.count > 6 ? 58 : 74 }
    /// The whole scorecard, fitted into a frame from its top left corner.
    func draw(_ f: CGRect) {
        let S = size, z = min(f.width / S.width, f.height / S.height, 1), t = NSAffineTransform(); NSGraphicsContext.saveGraphicsState(); t.translateX(by: f.minX, yBy: f.maxY - S.height * z); t.scale(by: z); t.concat(); defer { NSGraphicsContext.restoreGraphicsState() }
        let r = CGRect(origin: .zero, size: S), soft = NSColor(white: 1, alpha: 0.65); plate(r, 18, night.withAlphaComponent(0.90)); text(title, CGPoint(x: 30, y: r.maxY - 60), 38, .black, gold, face: .wide, most: r.width - 60); text("\(course)  \u{00B7}  \(mode)  \u{00B7}  \(date.formatted(date: .abbreviated, time: .shortened))", CGPoint(x: 32, y: r.maxY - 84), 15, .semibold, soft, most: r.width - 60)
        // Where each hole's column is, with the two halves added up after the ninth and the last.
        func x(_ k: Int) -> CGFloat { 250 + (CGFloat(k) + 0.5) * cell + (halves && k > 8 ? 52 : 0) }
        let out = 250 + 9 * cell + 26, back = 250 + CGFloat(pars.count) * cell + 52 + 26, end = r.maxX - 28, top = r.maxY - 122
        plate(CGRect(x: 18, y: top - 30, width: r.width - 36, height: 54), 10, NSColor(srgbRed: 0.10, green: 0.42, blue: 0.22, alpha: 0.9)); text("Hole", CGPoint(x: 34, y: top), 15, .heavy); text("Par", CGPoint(x: 34, y: top - 23), 14, .semibold, soft)
        for k in pars.indices { text("\(k + 1)", CGPoint(x: x(k), y: top), 15, .heavy, align: 0.5); text("\(pars[k])", CGPoint(x: x(k), y: top - 23), 14, .semibold, soft, align: 0.5) }
        if halves { for (q, n, p) in [(out, "Out", pars.prefix(9)), (back, "In", pars.dropFirst(9))] { text(n, CGPoint(x: q, y: top), 14, .heavy, gold, align: 0.5); text("\(p.reduce(0, +))", CGPoint(x: q, y: top - 23), 14, .semibold, soft, align: 0.5) } }
        text("Total", CGPoint(x: end, y: top), 15, .heavy, align: 1); if golf { text("\(pars.reduce(0, +))", CGPoint(x: end, y: top - 23), 14, .semibold, soft, align: 1) }
        for (j, l) in lines.enumerated() {
            let y = top - 34 - CGFloat(j + 1) * Round.row; if j > 0 { NSColor(white: 1, alpha: 0.12).setFill(); CGRect(x: 28, y: y + Round.row, width: r.width - 56, height: 1).fill() }
            dot(CGPoint(x: 38, y: y + 34), 8, ink(tints[l.color % tints.count])); text(l.name, CGPoint(x: 56, y: y + 22), 19, .bold, l.won ? gold : .white, most: 186); text(story(l), CGPoint(x: 56, y: y + 6), 11, .medium, soft, most: 190)
            for k in pars.indices { guard l.strokes[k] != nil else { continue }; let c = x(k); guard golf, let s = l.strokes[k] else { text(l.marks[k], CGPoint(x: c, y: y + 17), 15, .bold, align: 0.5, most: cell - 4); continue }
                // The old way: a circle under par, a square over it, two of them for two.
                let d = s - pars[k], q = CGRect(x: c - 14, y: y + 13, width: 28, height: 28); func mark(_ b: CGRect) -> NSBezierPath { let p = d < 0 ? NSBezierPath(ovalIn: b) : NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4); p.lineWidth = 1.8; return p }
                if d <= -2 { gold.setFill(); mark(q).fill() } else if d != 0 { (d < 0 ? gold : NSColor(white: 1, alpha: 0.5)).setStroke(); mark(q).stroke(); if d >= 2 { mark(q.insetBy(dx: 3.5, dy: 3.5)).stroke() } }
                text("\(s)", CGPoint(x: c, y: y + 17), 17, .bold, d <= -2 ? .black : .white, align: 0.5) }
            if halves { for (q, p) in [(out, l.strokes.prefix(9)), (back, l.strokes.dropFirst(9))] { let v = p.compactMap { $0 }; text(v.isEmpty ? "" : "\(v.reduce(0, +))", CGPoint(x: q, y: y + 16), 18, .heavy, gold, align: 0.5) } }
            text(golf ? "\(l.sum)" : l.total, CGPoint(x: end, y: y + 18), golf ? 25 : 21, .black, gold, align: 1, most: 110); if golf { text(l.total, CGPoint(x: end, y: y + 5), 12, .bold, soft, align: 1, most: 110) }
        }
    }
}
extension Prefs {
    /// Everything finished, the newest first.
    var played: [Round] { rounds ?? [] }
    mutating func keep(_ r: Round) { rounds = Array(([r] + played).prefix(60)) }
    /// Each person's rounds: how many, the best and the usual score against par.
    var people: [(name: String, color: Int, rounds: Int, wins: Int, best: Int?, usual: Double?)] {
        var names: [String] = []; for r in played { for l in r.lines where !l.bot && !names.contains(l.name) { names.append(l.name) } }
        return names.map { n in let mine = played.flatMap { r in r.lines.filter { !$0.bot && $0.name == n }.map { (r, $0) } }, golf = mine.filter { $0.0.golf && !$0.1.strokes.contains { $0 == nil } }.map { ($0.1.toPar, $0.0.pars.count) }; return (n, mine[0].1.color, mine.count, mine.filter { $0.1.won && $0.0.lines.count > 1 }.count, golf.map(\.0).min(), golf.isEmpty ? nil : Double(golf.reduce(0) { $0 + $1.0 }) / Double(golf.reduce(0) { $0 + $1.1 }) * 18) }
    }
}
