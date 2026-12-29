import AppKit

/// --icon <folder.iconset>: draws the app icon, a ball beside a flag on a sunny green. build.sh turns it into an .icns.
func icon(_ folder: String) throws {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func col(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
        func fade(_ a: CGColor, _ b: CGColor) -> CGGradient { CGGradient(colorsSpace: space, colors: [a, b] as CFArray, locations: [0, 1])! }
        c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)); c.clip()
        c.drawLinearGradient(fade(col(0x1E7FD6), col(0xBFE9FF)), start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 400), options: .drawsAfterEndLocation)
        func hill(_ y: CGFloat, _ lift: CGFloat, _ top: Int, _ low: Int) {
            let p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: y)); p.addCurve(to: CGPoint(x: 1024, y: y - lift * 0.4), control1: CGPoint(x: 340, y: y + lift), control2: CGPoint(x: 640, y: y + lift)); p.addLine(to: CGPoint(x: 1024, y: 0)); p.closeSubpath()
            c.saveGState(); c.addPath(p); c.clip(); c.drawLinearGradient(fade(col(top), col(low)), start: CGPoint(x: 0, y: y + lift), end: CGPoint(x: 0, y: 100), options: []); c.restoreGState()
        }
        hill(470, 130, 0x2F8F3E, 0x1B5E2C); hill(330, 150, 0x8FDB4B, 0x3FA136)
        // Cup, pole and flag.
        c.setFillColor(col(0x14401C)); c.fillEllipse(in: CGRect(x: 580, y: 352, width: 130, height: 40))
        c.setFillColor(col(0xFFFFFF)); c.fill(CGRect(x: 634, y: 370, width: 22, height: 450))
        let flag = CGMutablePath(); flag.move(to: CGPoint(x: 638, y: 824)); flag.addCurve(to: CGPoint(x: 330, y: 716), control1: CGPoint(x: 540, y: 838), control2: CGPoint(x: 440, y: 716)); flag.addCurve(to: CGPoint(x: 638, y: 620), control1: CGPoint(x: 440, y: 690), control2: CGPoint(x: 540, y: 610)); flag.closeSubpath()
        c.saveGState(); c.addPath(flag); c.clip(); c.drawLinearGradient(fade(col(0xFFB31A), col(0xFF4B1F)), start: CGPoint(x: 330, y: 0), end: CGPoint(x: 640, y: 0), options: []); c.restoreGState()
        // Ball, with its shadow and dimples.
        c.setFillColor(col(0x1B5E2C, 0.45)); c.fillEllipse(in: CGRect(x: 236, y: 196, width: 330, height: 70))
        let ball = CGRect(x: 250, y: 212, width: 272, height: 272); c.saveGState(); c.addEllipse(in: ball); c.clip()
        c.drawRadialGradient(fade(col(0xFFFFFF), col(0xB9C6D3)), startCenter: CGPoint(x: 345, y: 410), startRadius: 20, endCenter: CGPoint(x: 386, y: 348), endRadius: 160, options: .drawsAfterEndLocation)
        if px >= 64 { c.setFillColor(col(0x8FA0B2, 0.45)); for r in -4...4 { for q in -4...4 { let x = 386 + (CGFloat(q) + (r % 2 == 0 ? 0 : 0.5)) * 44, y = 348 + CGFloat(r) * 38; c.fillEllipse(in: CGRect(x: x - 11, y: y - 10, width: 22, height: 20)) } } }
        c.restoreGState()
        try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/icon_\(name).png"))
    }
}
