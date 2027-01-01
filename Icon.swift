import AppKit

@main struct IconBuilder {
  static func main() throws {
    let dir = URL(fileURLWithPath: ".build/AppIcon.iconset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for n in [16, 32, 128, 256, 512] {
      for scale in 1...2 {
        let pixels = n * scale
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: Double(pixels) / 1024, y: Double(pixels) / 1024)
        let rect = NSBezierPath(
          roundedRect: NSRect(x: 60, y: 60, width: 904, height: 904), xRadius: 216, yRadius: 216)
        NSGradient(
          starting: NSColor(srgbRed: 0.05, green: 0.08, blue: 0.14, alpha: 1),
          ending: NSColor(srgbRed: 0.09, green: 0.26, blue: 0.29, alpha: 1))!.draw(
            in: rect, angle: 65)
        rect.addClip()
        NSColor.white.withAlphaComponent(0.2).setStroke()
        rect.lineWidth = 10
        rect.stroke()
        let apple = AppleMark.outline(in: NSRect(x: 166, y: 182, width: 692, height: 692))
        let mint = NSColor(srgbRed: 0.32, green: 1, blue: 0.8, alpha: 1)
        context.saveGState()
        context.setShadow(
          offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024),
          blur: 42 * CGFloat(pixels) / 1024, color: mint.withAlphaComponent(0.28).cgColor)
        mint.setFill()
        apple.fill()
        context.restoreGState()
        NSGradient(colors: [
          NSColor(srgbRed: 0.09, green: 0.78, blue: 0.73, alpha: 1), mint,
          NSColor(srgbRed: 0.74, green: 1, blue: 0.88, alpha: 1),
        ])!.draw(in: apple, angle: 67)
        NSGraphicsContext.current = nil
        try bitmap.representation(using: .png, properties: [:])!.write(
          to: dir.appendingPathComponent("icon_\(n)x\(n)\(scale == 2 ? "@2x" : "").png"))
      }
    }
    func chunk(_ type: String, _ content: Data) -> Data {
      var length = UInt32(content.count + 8).bigEndian
      return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + content
    }
    var icons = Data()
    for (n, normal, retina) in [
      (16, "icp4", "ic11"), (32, "icp5", "ic12"), (128, "ic07", "ic13"), (256, "ic08", "ic14"),
      (512, "ic09", "ic10"),
    ] {
      for (code, suffix) in [(normal, ""), (retina, "@2x")] {
        let png = try Data(contentsOf: dir.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
        icons.append(chunk(code, png))
      }
    }
    try chunk("icns", icons).write(
      to: URL(fileURLWithPath: "OhMyMac.app/Contents/Resources/AppIcon.icns"))

  }
}
