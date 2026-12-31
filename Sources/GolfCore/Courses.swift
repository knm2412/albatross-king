import Foundation

public enum Theme: Int, Codable { case park, desert, islands, links }

/// A hole as it is drawn up. Places are metres right of the tee and metres down the hole; `path` also has the height there.
public struct HoleSpec {
    public var name: String, par: Int, path: [V3], half: Double, green: (long: Double, wide: Double, turn: Double)
    public var bunkers: [V3], ponds: [(x: Double, f: Double, rx: Double, rf: Double)], gaps: [(from: Double, to: Double)], trees: Double, site: Site? = nil, gate = 0      // gate: 1 for a drive that has to slice round trees, -1 for a hook
}
private func H(_ name: String, _ par: Int, _ path: [(Double, Double, Double)], w: Double = 16, g: (Double, Double, Double) = (13, 10, 0), b: [(Double, Double, Double)] = [], p: [(Double, Double, Double, Double)] = [], gaps: [(Double, Double)] = [], trees: Double = 1) -> HoleSpec {
    HoleSpec(name: name, par: par, path: path.map { V3($0.0, $0.1, $0.2) }, half: w, green: g, bunkers: b.map { V3($0.0, $0.1, $0.2) }, ponds: p, gaps: gaps, trees: trees)
}

public struct Course {
    public var name: String, about: String, theme: Theme, star = 0, holes: [HoleSpec], place = ""     // star: the hole for its picture
    public var par: Int { holes.reduce(0) { $0 + $1.par } }

    /// Real courses, the easiest first.
    public static let all: [Course] = real.enumerated().sorted { let a = scores[$0.element.name] ?? 9, b = scores[$1.element.name] ?? 9; return a == b ? $0.offset < $1.offset : a < b }.map(\.element)
    /// 1 to 5, from how many shots over par an unsteady test golfer needs on each hole.
    public var level: Int { let v = Course.scores[name] ?? 0.3; return [-9, 0.04, 0.15, 0.21, 0.26].filter { v >= $0 }.count }
    public static let levels = ["Easy", "Fair", "Tricky", "Hard", "Brutal"]
    public static let scores: [String: Double] = ["Pacific Dunes": -0.08, "Pinehurst No. 2": -0.07, "Bandon Dunes": -0.06, "Cypress Point": -0.04, "Sunningdale Old": -0.03, "Brookline Main": -0.02, "Royal Melbourne West": -0.02, "Gleneagles King's": 0.00, "Merion East": 0.01, "Kingston Heath": 0.02, "St George's": 0.02, "St Andrews Old Course": 0.04, "Wentworth West": 0.05, "TPC Harding Park": 0.08, "Royal Liverpool": 0.09, "Winged Foot West": 0.09, "Harbour Town": 0.11, "Medinah No. 3": 0.11, "Bay Hill": 0.12, "Royal Portrush": 0.12, "TPC River Highlands": 0.14, "Valderrama": 0.14, "Augusta National": 0.15, "Baltusrol Lower": 0.16, "Carnoustie": 0.16, "Hazeltine National": 0.16, "Ballybunion Old": 0.17, "Oakmont": 0.17, "Royal Troon": 0.17, "East Lake": 0.18, "Olympic Club Lake": 0.18, "Chambers Bay": 0.19, "Riviera": 0.19, "Oak Hill East": 0.21, "Old Macdonald": 0.21, "PGA West Stadium": 0.21, "Colonial": 0.22, "Lahinch Old": 0.22, "Royal Birkdale": 0.22, "TPC Scottsdale": 0.22, "Congressional Blue": 0.23, "Kingsbarns": 0.24, "Spyglass Hill": 0.24, "Quail Hollow": 0.25, "Muirfield": 0.26, "Turnberry Ailsa": 0.26, "Bethpage Black": 0.27, "Royal County Down": 0.28, "TPC Sawgrass": 0.28, "Kiawah Ocean Course": 0.29, "Muirfield Village": 0.29, "Pebble Beach": 0.29, "Torrey Pines South": 0.31, "Shinnecock Hills": 0.33, "Le Golf National": 0.38, "Whistling Straits": 0.43, "Doral Blue Monster": 0.52]
    /// Not in the game: a plain course that never changes, for the tests.
    public static let practice =
        Course(name: "Juniper Falls", about: "Tall trees and still ponds", theme: .park, holes: [
            H("First Light", 4, [(0, 0, 3), (0, 170, 0), (22, 335, 2)], w: 19, b: [(25, 205, 6), (6, 322, 5), (39, 332, 5)]),
            H("Mirror", 3, [(0, 0, 5), (0, 80, 1), (4, 146, 1.5)], g: (12, 10, 0.3), b: [(21, 142, 5), (-10, 158, 4)], p: [(0, 100, 26, 22)]),
            H("Long Arm", 5, [(0, 0, 2), (-8, 200, 0), (34, 360, 3), (58, 474, 5)], w: 18, b: [(-32, 225, 7), (12, 262, 5), (62, 410, 6), (42, 470, 5), (76, 468, 5)]),
            H("Elbow", 4, [(0, 0, 0), (0, 130, 0), (10, 205, 1), (70, 312, 3)], w: 17, b: [(-22, 222, 7), (30, 206, 5), (54, 312, 5), (76, 294, 4)]),
            H("Step Down", 3, [(0, 0, 17), (0, 60, 8), (-3, 138, 0)], g: (12, 11, 0), b: [(-20, 134, 5), (14, 130, 5), (-2, 156, 4)]),
            H("Twin Creek", 4, [(0, 0, 4), (6, 180, 1), (-4, 362, 2)], w: 17, b: [(-15, 238, 5), (13, 352, 5)], p: [(38, 215, 16, 34), (-30, 338, 14, 24)]),
            H("Switchback", 5, [(0, 0, 0), (0, 190, 2), (56, 320, 5), (30, 462, 7)], w: 17, g: (14, 10, -0.4), b: [(-24, 215, 6), (64, 262, 6), (80, 345, 6), (14, 454, 5), (48, 452, 4)]),
            H("Short Straw", 4, [(0, 0, 6), (0, 130, 1), (14, 262, 3)], w: 15, g: (11, 9, 0.5), b: [(-13, 190, 5), (20, 206, 5), (-2, 236, 5), (32, 250, 5), (12, 281, 4)]),
            H("Homeward", 4, [(0, 0, 5), (-6, 190, 1), (12, 378, 1.5)], w: 18, g: (15, 11, 0.2), b: [(-30, 230, 6), (-4, 374, 5)], p: [(46, 352, 18, 42)]),
        ])
}
