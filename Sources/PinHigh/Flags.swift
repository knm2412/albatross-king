import AppKit
import Metal

/// The flags to choose from, drawn once and used both in the menu and on the pin.
enum Flags {
    static let names = ["Classic", "Checkered", "Pirate", "Crown", "Rainbow", "Smiley", "Flames", "Stars and Stripes", "Lightning", "Yellow"], wide = 372, high = 252
    private static var held: [Int: CGImage] = [:]
    static func image(_ i: Int) -> CGImage { if let g = held[i] { return g }; let c = context(); paint(i, c); let g = c.makeImage()!; held[i] = g; return g }
    static func texture(_ i: Int, _ d: MTLDevice, _ q: MTLCommandQueue) -> MTLTexture { let c = context(); paint(i, c); let n = wide * high * 4; return Paint.upload(d, q, wide, high, [UInt8](UnsafeRawBufferPointer(start: c.data!, count: n)), srgb: true) }
    private static func context() -> CGContext { CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)! }
    private static func paint(_ i: Int, _ c: CGContext) {
        let W = CGFloat(wide), H = CGFloat(high), all = CGRect(x: 0, y: 0, width: W, height: H), m = CGPoint(x: W / 2, y: H / 2)
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        func fill(_ k: CGColor, _ r: CGRect) { c.setFillColor(k); c.fill(r) }
        func round(_ k: CGColor, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ q: CGFloat? = nil) { c.setFillColor(k); c.fillEllipse(in: CGRect(x: x - r, y: y - (q ?? r), width: r * 2, height: (q ?? r) * 2)) }
        func shape(_ k: CGColor, _ P: [(CGFloat, CGFloat)]) { c.setFillColor(k); c.beginPath(); c.addLines(between: P.map { CGPoint(x: $0.0, y: $0.1) }); c.closePath(); c.fillPath() }
        let red = rgb(0.84, 0.07, 0.08), gold = rgb(1, 0.78, 0.12), white = rgb(0.97, 0.97, 0.96), black = rgb(0.05, 0.05, 0.06), navy = rgb(0.07, 0.13, 0.36)
        switch i {
        case 1: fill(white, all); let s = H / 6; for y in 0..<6 { for x in 0..<9 where (x + y) % 2 == 0 { fill(black, CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s)) } }
        case 2: fill(black, all); c.setStrokeColor(white); c.setLineWidth(17); c.setLineCap(.round)
            for e in [CGFloat(-1), 1] { c.move(to: CGPoint(x: m.x - 92, y: 62 - e * 26)); c.addLine(to: CGPoint(x: m.x + 92, y: 62 + e * 26)); c.strokePath(); for x in [CGFloat(-1), 1] { round(white, m.x + x * 98, 62 + x * e * 26 + 9, 12); round(white, m.x + x * 98, 62 + x * e * 26 - 9, 12) } }
            round(white, m.x, 152, 66, 60); fill(white, CGRect(x: m.x - 34, y: 76, width: 68, height: 44)); round(black, m.x - 26, 146, 18, 20); round(black, m.x + 26, 146, 18, 20); shape(black, [(m.x, 128), (m.x - 9, 110), (m.x + 9, 110)]); for x in [CGFloat(-17), 0, 17] { fill(black, CGRect(x: m.x + x - 2, y: 76, width: 4, height: 22)) }
        case 3: fill(rgb(0.30, 0.10, 0.52), all); shape(gold, [(96, 78), (276, 78), (296, 178), (236, 128), (186, 206), (136, 128), (76, 178)]); fill(rgb(1, 0.90, 0.45), CGRect(x: 96, y: 60, width: 180, height: 14)); for (x, y) in [(CGFloat(76), CGFloat(184)), (186, 212), (296, 184)] { round(gold, x, y, 13) }; for (x, k) in [(CGFloat(136), red), (186, rgb(0.10, 0.45, 0.90)), (236, red)] { round(k, x, 98, 10) }
        case 4: let K = [rgb(0.45, 0.16, 0.66), rgb(0.12, 0.36, 0.86), rgb(0.10, 0.62, 0.28), rgb(1, 0.84, 0.10), rgb(1, 0.50, 0.08), rgb(0.88, 0.10, 0.12)]; for (n, k) in K.enumerated() { fill(k, CGRect(x: 0, y: CGFloat(n) * H / 6, width: W, height: H / 6 + 1)) }
        case 5: fill(rgb(0.10, 0.52, 0.88), all); round(rgb(1, 0.83, 0.10), m.x, m.y, 98); round(black, m.x - 34, m.y + 30, 12, 19); round(black, m.x + 34, m.y + 30, 12, 19); c.setStrokeColor(black); c.setLineWidth(13); c.setLineCap(.round); c.addArc(center: CGPoint(x: m.x, y: m.y + 2), radius: 58, startAngle: .pi * 1.12, endAngle: .pi * 1.88, clockwise: false); c.strokePath()
        case 6: fill(black, all); for (k, s) in [(rgb(0.86, 0.10, 0.05), CGFloat(1)), (rgb(1, 0.48, 0.05), 0.70), (rgb(1, 0.86, 0.22), 0.40)] { c.setFillColor(k); c.beginPath(); c.move(to: .zero); let n = 6; for j in 0..<n { let x0 = W * CGFloat(j) / CGFloat(n), w = W / CGFloat(n), t = H * s * [0.72, 0.96, 0.66, 0.90, 0.78, 0.60][j]; c.addCurve(to: CGPoint(x: x0 + w * 0.62, y: t), control1: CGPoint(x: x0 - w * 0.1, y: t * 0.55), control2: CGPoint(x: x0 + w * 0.75, y: t * 0.6)); c.addCurve(to: CGPoint(x: x0 + w, y: H * s * 0.24), control1: CGPoint(x: x0 + w * 0.70, y: t * 0.55), control2: CGPoint(x: x0 + w, y: t * 0.5)) }; c.addLine(to: CGPoint(x: W, y: 0)); c.closePath(); c.fillPath() }
        case 7: for n in 0..<13 { fill(n % 2 == 0 ? rgb(0.75, 0.06, 0.14) : white, CGRect(x: 0, y: CGFloat(n) * H / 13, width: W, height: H / 13 + 1)) }; let b = CGRect(x: 0, y: H * 6 / 13, width: W * 0.42, height: H * 7 / 13); fill(navy, b)
            for r in 0..<9 { for k in 0..<(r % 2 == 0 ? 6 : 5) { let o = CGPoint(x: b.width * (CGFloat(k * 2 + (r % 2 == 0 ? 1 : 2)) / 12), y: b.minY + b.height * CGFloat(r + 1) / 10); shape(white, (0..<10).map { j in let a = CGFloat(j) * .pi / 5 + .pi / 2, q: CGFloat = j % 2 == 0 ? 6.4 : 2.6; return (o.x + cos(a) * q, o.y + sin(a) * q) }) } }
        case 8: fill(navy, all); shape(gold, [(214, 240), (112, 116), (178, 116), (150, 12), (262, 146), (194, 146)])
        case 9: fill(rgb(1, 0.80, 0.06), all)
        default: fill(red, all); round(gold, 188, 126, 66); round(red, 188, 126, 52); round(gold, 188, 126, 20)
        }
    }
}
