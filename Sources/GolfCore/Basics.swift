import Foundation
import simd

public typealias V2 = SIMD2<Double>
public typealias V3 = SIMD3<Double>
public func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(max(v, a), b) }
public func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
/// 0 at `a`, 1 at `b`, eased in between. Works both ways round.
public func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }
public let yard = 0.9144, foot = 0.3048

/// Heading 0 looks down the hole (-z), and positive turns right.
public func way(_ heading: Double) -> V3 { V3(sin(heading), 0, -cos(heading)) }
public func heading(from a: V3, to b: V3) -> Double { atan2(b.x - a.x, -(b.z - a.z)) }
public func flat(_ a: V3, _ b: V3) -> Double { hypot(a.x - b.x, a.z - b.z) }

func hash(_ x: Int, _ y: Int, _ seed: Int = 0) -> Double {
    var h = UInt64(bitPattern: Int64(x)) &* 0x9E3779B97F4A7C15 ^ UInt64(bitPattern: Int64(y)) &* 0xC2B2AE3D27D4EB4F ^ UInt64(bitPattern: Int64(seed)) &* 0x165667B19E3779F9
    h ^= h >> 29; h = h &* 0xBF58476D1CE4E5B9; h ^= h >> 32; h = h &* 0x94D049BB133111EB; h ^= h >> 29
    return Double(h >> 11) / Double(1 << 53)
}
/// Smooth noise from -1 to 1.
func noise(_ x: Double, _ y: Double, _ seed: Int = 0) -> Double {
    let i = x.rounded(.down), j = y.rounded(.down), u = x - i, v = y - j, a = Int(i), b = Int(j)
    func g(_ p: Int, _ q: Int, _ dx: Double, _ dy: Double) -> Double { let t = hash(p, q, seed) * 2 * .pi; return cos(t) * dx + sin(t) * dy }
    let su = u * u * u * (u * (u * 6 - 15) + 10), sv = v * v * v * (v * (v * 6 - 15) + 10)
    return lerp(lerp(g(a, b, u, v), g(a + 1, b, u - 1, v), su), lerp(g(a, b + 1, u, v - 1), g(a + 1, b + 1, u - 1, v - 1), su), sv) * 1.5
}

public struct RNG {
    var s: UInt64
    public init(_ seed: Int) { s = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 | 1; _ = next(); _ = next() }
    public mutating func next() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double((s &* 0x2545F4914F6CDD1D) >> 11) / Double(1 << 53) }
    public mutating func next(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}
