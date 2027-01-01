import SwiftUI
import AppKit

extension ThemeMode {
  var appearance: NSAppearance? {
    NSAppearance(named: self == .light ? .aqua : .darkAqua)
  }
  var colorScheme: ColorScheme { self == .light ? .light : .dark }
}

// Semantic colors follow the window's selected NSAppearance, not the system menu bar.
// The dark palette preserves the existing design; light uses native control and
// window backgrounds, darker high-contrast accents, and macOS label semantics.
enum ThemeColors {
  private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
  }
  private static func adaptive(_ dark: NSColor, _ light: NSColor) -> NSColor {
    NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
    }
  }
  private static func color(_ dark: NSColor, _ light: NSColor) -> Color {
    Color(nsColor: adaptive(dark, light))
  }
  static let panelNS = adaptive(rgb(0.043, 0.055, 0.073), .windowBackgroundColor)
  static let panel = Color(nsColor: panelNS)
  static let card = color(.white.withAlphaComponent(0.038), .controlBackgroundColor)
  static let cardBorder = color(.white.withAlphaComponent(0.085), .black.withAlphaComponent(0.11))
  static let overlay = color(.white, .black)
  static let label = Color(nsColor: .labelColor)
  static let muted = color(rgb(0.62, 0.68, 0.74), rgb(0.30, 0.34, 0.39))
  static let mint = color(rgb(0.28, 0.95, 0.76), rgb(0.00, 0.39, 0.29))
  static let blue = color(rgb(0.42, 0.72, 1), rgb(0.04, 0.32, 0.70))
  static let purple = color(rgb(0.76, 0.58, 1), rgb(0.38, 0.20, 0.63))
  static let disk = color(rgb(1, 0.72, 0.39), rgb(0.56, 0.29, 0.04))
  static let warning = color(.systemOrange, rgb(0.57, 0.27, 0.02))
  static let danger = color(.systemRed, rgb(0.70, 0.12, 0.15))
  static let pink = color(.systemPink, rgb(0.62, 0.14, 0.36))
  static let cyan = color(.systemTeal, rgb(0.01, 0.43, 0.50))
  static let development = color(rgb(0.28, 0.69, 0.75), rgb(0.08, 0.37, 0.47))
  static let gray = color(.systemGray, rgb(0.35, 0.37, 0.41))
  static let pointCenter = color(.white, .white)
  static let labelShadow = color(.black.withAlphaComponent(0.6), .clear)
}
