import AppKit

// Draw in an unflipped square. Menu bar, in-app labels and the ICNS builder
// share the outline so both bites remain legible even at 1x.
enum AppleMark {
  static func outline(in rect: NSRect) -> NSBezierPath {
    let path = NSBezierPath()
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
      NSPoint(x: rect.minX + rect.width * x / 100, y: rect.minY + rect.height * y / 100)
    }
    func curve(
      _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
      _ x: CGFloat, _ y: CGFloat
    ) {
      path.curve(to: p(x, y), controlPoint1: p(x1, y1), controlPoint2: p(x2, y2))
    }
    path.move(to: p(50, 70))
    curve(43, 70, 39, 75, 29, 75)
    curve(18, 75, 8, 68, 5, 57)
    curve(25, 54, 26, 30, 8, 26)
    curve(13, 13, 23, 1, 33, 1)
    curve(40, 1, 43, 5, 50, 5)
    curve(57, 5, 60, 1, 67, 1)
    curve(77, 1, 87, 13, 92, 26)
    curve(74, 30, 75, 54, 95, 57)
    curve(92, 68, 82, 75, 71, 75)
    curve(61, 75, 57, 70, 50, 70)
    path.close()
    path.move(to: p(48, 78))
    curve(48, 89, 59, 99, 74, 99)
    curve(73, 86, 63, 77, 48, 78)
    path.close()
    return path
  }

  static func image(_ color: NSColor, template: Bool = false) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
      color.setFill()
      outline(in: rect).fill()
      return true
    }
    image.isTemplate = template
    image.accessibilityDescription = "OhMyMac"
    return image
  }
  static let normal = image(.black, template: true)
  static let red = image(NSColor(srgbRed: 1, green: 0.19, blue: 0.17, alpha: 1))
  static let dimRed = image(NSColor(srgbRed: 1, green: 0.19, blue: 0.17, alpha: 0.36))
}
