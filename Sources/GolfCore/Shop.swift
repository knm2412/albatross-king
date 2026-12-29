import Foundation

/// The five things in a bag that can be bought.
public enum Slot: Int, CaseIterable { case driver, woods, irons, wedges, putter
    public var name: String { ["Driver", "Woods", "Irons", "Wedges", "Putter"][rawValue] }
    public static func of(_ club: Int) -> Slot { club == 0 ? .driver : club < 3 ? .woods : club < 9 ? .irons : club < Club.putterIndex ? .wedges : .putter }
}
public enum Rarity: Int { case plain, common, rare, epic, legendary
    public var name: String { ["Starter", "Common", "Rare", "Epic", "Legendary"][rawValue] }
    public var price: Int { [0, 200, 500, 1100, 2500][rawValue] }
    /// How much farther the club hits.
    public var far: Double { [0, 0.02, 0.04, 0.07, 0.10][rawValue] }
    /// A putter does not hit farther. It takes this much off a crooked push instead.
    public var steady: Double { [0, 0.15, 0.30, 0.45, 0.60][rawValue] }
}
/// One club, or one set of them, in one look. Its number is the look times five plus the slot; look 0 is what everybody starts with.
public struct Item: Equatable {
    public let id: Int; public var look: Int { id / 5 }; public var slot: Slot { Slot(rawValue: id % 5)! }
    public init(_ id: Int) { self.id = id }
    public init(_ look: Int, _ slot: Slot) { id = look * 5 + slot.rawValue }
    public static let looks: [(name: String, rarity: Rarity)] = [("Starter", .plain), ("Clover", .common), ("Harbor", .common), ("Copperline", .rare), ("Night Carbon", .rare), ("Crimson", .epic), ("Arctic", .epic), ("Black Gold", .legendary), ("White Albatross", .legendary)]
    public static let all: [Item] = (0..<(looks.count * 5)).map { Item($0) }
    public var rarity: Rarity { Item.looks[look].rarity }
    public var name: String { "\(Item.looks[look].name) \(slot.name)" }
    public var gain: String { rarity == .plain ? "No extras" : slot == .putter ? "\(Int((rarity.steady * 100).rounded()))% straighter putts" : "+\(Int((rarity.far * 100).rounded()))% distance" }
}
/// Six items a day, the same for everybody on the same date. Every day has something for each part of the bag, and all forty come round in ten days.
public enum Shop {
    public static func today(_ day: Int) -> [Item] {
        let round = Int((Double(day) / 10).rounded(.down)), at = day - round * 10; var r = RNG(round &* 97 &+ 5), order = Slot.allCases
        for i in stride(from: order.count - 1, to: 0, by: -1) { order.swapAt(i, min(Int(r.next() * Double(i + 1)), i)) }
        let flip = (0..<20).map { _ in r.next() < 0.5 ? 0 : 1 }
        // Each kind has two looks. A slot shows one of them the first time it comes up, and the other the second time.
        func one(_ kind: Rarity, _ k: Int, _ second: Bool) -> Item { let slot = order[(at + k) % 5], a = flip[(kind.rawValue - 1) * 5 + slot.rawValue]; return Item(kind.rawValue * 2 - 1 + (second ? 1 - a : a), slot) }
        let late = at >= 5; return [one(.legendary, 0, late), one(.epic, 1, late), one(.rare, 2, false), one(.rare, 3, true), one(.common, 4, false), one(.common, 0, true)]
    }
    public static func day(_ d: Date = Date(), _ c: Calendar = .current) -> Int { let p = c.dateComponents([.year, .month, .day], from: d); var g = Calendar(identifier: .gregorian); g.timeZone = TimeZone(identifier: "UTC")!; return Int((g.date(from: DateComponents(year: p.year, month: p.month, day: p.day))!.timeIntervalSinceReferenceDate / 86400).rounded(.down)) }
    /// Minutes until the next six.
    public static func wait(_ d: Date = Date(), _ c: Calendar = .current) -> Int { let next = c.date(byAdding: .day, value: 1, to: c.startOfDay(for: d))!; return max(Int((next.timeIntervalSince(d) / 60).rounded(.up)), 1) }
    /// What a hole pays.
    public static func coins(strokes: Int, par: Int) -> Int { if strokes == 1 { return 250 }; let d = strokes - par; return d <= -3 ? 200 : d == -2 ? 100 : d == -1 ? 50 : d == 0 ? 25 : d == 1 ? 12 : 5 }
}
