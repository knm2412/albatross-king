import WASILibc

// What the Mac game takes from macOS, done plainly.
func dot(_ a: F3, _ b: F3) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
func dot(_ a: F4, _ b: F4) -> Float { a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w }
func cross(_ a: F3, _ b: F3) -> F3 { F3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
func simd_length(_ a: F3) -> Float { dot(a, a).squareRoot() }
func simd_length(_ a: F2) -> Float { (a.x * a.x + a.y * a.y).squareRoot() }
func length(_ a: F3) -> Float { simd_length(a) }
func length(_ a: F2) -> Float { simd_length(a) }
func simd_distance(_ a: F3, _ b: F3) -> Float { simd_length(a - b) }
func simd_distance(_ a: F2, _ b: F2) -> Float { simd_length(a - b) }
func normalize(_ a: F3) -> F3 { a / simd_length(a) }
func normalize(_ a: F2) -> F2 { a / simd_length(a) }
func simd_clamp(_ v: F3, _ a: F3, _ b: F3) -> F3 { v.clamped(lowerBound: a, upperBound: b) }
struct simd_quatf { var v: F4; init(angle a: Float, axis: F3) { let s = sin(a / 2), n = axis; v = F4(n.x * s, n.y * s, n.z * s, cos(a / 2)) } }
struct float4x4 {
    var columns: (F4, F4, F4, F4)
    init(_ a: F4, _ b: F4, _ c: F4, _ d: F4) { columns = (a, b, c, d) }
    init() { self.init(diagonal: F4(1, 1, 1, 1)) }
    init(diagonal d: F4) { self.init(F4(d.x, 0, 0, 0), F4(0, d.y, 0, 0), F4(0, 0, d.z, 0), F4(0, 0, 0, d.w)) }
    init(_ q: simd_quatf) { let x = q.v.x, y = q.v.y, z = q.v.z, w = q.v.w; self.init(F4(1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0), F4(2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0), F4(2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0), F4(0, 0, 0, 1)) }
    static func * (m: float4x4, v: F4) -> F4 { m.columns.0 * v.x + m.columns.1 * v.y + m.columns.2 * v.z + m.columns.3 * v.w }
    static func * (a: float4x4, b: float4x4) -> float4x4 { float4x4(a * b.columns.0, a * b.columns.1, a * b.columns.2, a * b.columns.3) }
}
enum DispatchQueue { static func concurrentPerform(iterations n: Int, _ f: (Int) -> Void) { for i in 0..<n { f(i) } } }
enum NSHapticFeedbackManager { enum FeedbackPattern { case alignment, levelChange, generic } }
func tidy(_ s: String) -> String { var t = Substring(String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value > 31 && !(127...159).contains($0.value) && $0.value != 0x2028 && $0.value != 0x2029 }))); while t.first == " " { t.removeFirst() }; while t.last == " " { t.removeLast() }; return String(t) }

final class Renderer { var stage: Stage?; var turn = 0; func show(_ s: Stage) { stage = s; turn += 1 } }
final class Sound {
    enum Clip: String, CaseIterable { case woodPerfect, woodGood, woodLeft, woodRight, ironPerfect, ironGood, ironLeft, ironRight, putt, swing, bounce, sand, splash, cup, lip, leaves, wood, pin, tick, click, cheer, big, aww }
    static func hit(wood: Bool, side: Int, perfect: Bool) -> Clip { side < 1 ? (wood ? .woodLeft : .ironLeft) : side > 1 ? (wood ? .woodRight : .ironRight) : perfect ? (wood ? .woodPerfect : .ironPerfect) : (wood ? .woodGood : .ironGood) }
    var list: [(Clip, Double)] = []
    func play(_ c: Clip, _ v: Double = 1) { if v > 0.02 { list.append((c, min(v, 1))) } }
}
enum Message { case hello, welcome(id: Int), refused(String), lobby([Player], Setup), start([Player], Setup), ball(id: Int, hole: Int, x: Double, y: Double, z: Double, state: BallState, strokes: Int), done(id: Int, hole: Int, strokes: Int, left: Double), next(Int), finish, say(id: Int, what: Int), left(id: Int) }
/// The talking is done in js/net.js. Here is only who plays, and what is waiting to be sent.
final class Link { enum Role { case none, host, guest }; let role: Role, me: Int, far = true; var out: [String] = []
    init(_ r: Role, _ m: Int) { role = r; me = m }
    func send(_ m: Message) { switch m {
        case .ball(let i, let h, let x, let y, let z, let s, let n): out.append("{\"ball\":{\"id\":\(i),\"hole\":\(h),\"x\":\(x),\"y\":\(y),\"z\":\(z),\"state\":\(s.rawValue),\"strokes\":\(n)}}")
        case .done(let i, let h, let s, let l): out.append("{\"done\":{\"id\":\(i),\"hole\":\(h),\"strokes\":\(s),\"left\":\(l)}}")
        case .next(let k): out.append("{\"next\":{\"_0\":\(k)}}"); case .finish: out.append("{\"finish\":{}}")
        case .say(let i, let k): out.append("{\"say\":{\"id\":\(i),\"what\":\(k)}}"); default: break } }
}

struct Reader {
    let p: UnsafeRawPointer; var at = 0
    mutating func int() -> Int { let v = p.loadUnaligned(fromByteOffset: at, as: Int32.self); at += 4; return Int(v) }
    mutating func num() -> Double { let v = p.loadUnaligned(fromByteOffset: at, as: Double.self); at += 8; return v }
    mutating func v3() -> V3 { let a = num(), b = num(), c = num(); return V3(a, b, c) }
    mutating func text() -> String { let n = int(); defer { at += n }; return String(decoding: UnsafeRawBufferPointer(start: p + at, count: n), as: UTF8.self) }
    mutating func raw<T>() -> [T] { let n = int(), s = n * MemoryLayout<T>.stride; defer { at += s }; return [T](unsafeUninitializedCapacity: n) { b, c in if n > 0 { UnsafeMutableRawPointer(b.baseAddress!).copyMemory(from: p + at, byteCount: s) }; c = n } }
    mutating func floats() -> [Float] { raw() }
    mutating func ints() -> [Int] { let n = int(); return (0..<n).map { _ in int() } }
}
struct Writer {
    var b: [UInt8] = []
    mutating func any<T>(_ v: T) { withUnsafeBytes(of: v) { b.append(contentsOf: $0) } }
    mutating func int(_ v: Int) { any(Int32(v)) }; mutating func num(_ v: Double) { any(v) }; mutating func v3(_ v: V3) { num(v.x); num(v.y); num(v.z) }
    mutating func raw<T>(_ a: [T]) { int(a.count); a.withUnsafeBytes { b.append(contentsOf: $0) } }
    mutating func floats(_ a: [Float]) { raw(a) }
}
/// The height of the land round a real course. The same sums as on the Mac.
public final class Land {
    struct Grid { var e0: Double, n0: Double, step: Double, w: Int, h: Int, v: [Float]
        init(_ q: inout Reader) { e0 = q.num(); n0 = q.num(); step = q.num(); w = q.int(); h = q.int(); let n = w * h, a = q.at, p = q.p; v = (0..<n).map { Float(p.loadUnaligned(fromByteOffset: a + $0 * 2, as: Int16.self)) / 10 }; q.at += n * 2 } }
    let fine: Grid, far: Grid
    init(_ q: inout Reader) { fine = Grid(&q); far = Grid(&q) }
    private static func at(_ g: Grid, _ e: Double, _ n: Double) -> Double {
        let x = clamp((e - g.e0) / g.step, 1, Double(g.w) - 2.001), y = clamp((n - g.n0) / g.step, 1, Double(g.h) - 2.001), i = Int(x), j = Int(y)
        func w(_ t: Double) -> (Double, Double, Double, Double) { let s = 1 - t; return (s * s * s / 6, (3 * t * t * t - 6 * t * t + 4) / 6, (3 * s * s * s - 6 * s * s + 4) / 6, t * t * t / 6) }
        let p = w(x - Double(i)), q = w(y - Double(j))
        return g.v.withUnsafeBufferPointer { v in func row(_ k: Int) -> Double { let o = k * g.w + i; return p.0 * Double(v[o - 1]) + p.1 * Double(v[o]) + p.2 * Double(v[o + 1]) + p.3 * Double(v[o + 2]) }; return q.0 * row(j - 1) + q.1 * row(j) + q.2 * row(j + 1) + q.3 * row(j + 2) }
    }
    func height(_ e: Double, _ n: Double) -> Double {
        let g = fine, m = min(min(e - g.e0, g.e0 + Double(g.w - 1) * g.step - e), min(n - g.n0, g.n0 + Double(g.h - 1) * g.step - n)), k = smooth(20, 90, m)
        if k <= 0 { return Self.at(far, e, n) }; let f = Self.at(g, e, n); return k >= 1 ? f : lerp(Self.at(far, e, n), f, k)
    }
}
