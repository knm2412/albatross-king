import AppKit

/// --icon <folder.iconset>: the app icon in every size, from the picture in tools/icon.png, which --art draws. build.sh turns it into an .icns.
func icon(_ folder: String) throws {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../tools/icon.png").standardizedFileURL; guard let art = NSBitmapImageRep(data: try Data(contentsOf: file))?.cgImage else { throw CocoaError(.fileReadCorruptFile) }
    for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.interpolationQuality = .high; c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        func grey(_ w: CGFloat, _ a: CGFloat) -> CGColor { CGColor(srgbRed: w, green: w, blue: w, alpha: a) }
        let r = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: r, cornerWidth: 186, cornerHeight: 186, transform: nil)
        c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -CGFloat(px) * 0.010), blur: CGFloat(px) * 0.022, color: grey(0, 0.40)); c.addPath(shape); c.setFillColor(grey(0, 1)); c.fillPath(); c.restoreGState()
        c.saveGState(); c.addPath(shape); c.clip(); c.draw(art, in: r)
        // Darker towards the corners, and a thin light along the edge.
        c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [grey(0, 0), grey(0, 0.42)] as CFArray, locations: [0.55, 1])!, startCenter: CGPoint(x: 512, y: 520), startRadius: 0, endCenter: CGPoint(x: 512, y: 520), endRadius: 600, options: [])
        c.addPath(shape); c.setLineWidth(10); c.replacePathWithStrokedPath(); c.clip(); c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [grey(1, 0.55), grey(1, 0.08)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: []); c.restoreGState()
        try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/icon_\(name).png"))
    }
}
