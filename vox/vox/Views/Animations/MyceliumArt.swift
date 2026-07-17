// swift-format-ignore-file
// swiftlint:disable identifier_name
// The Mycelium's light as data: phase palettes, depth-tinted stroke colors,
// and painted-light sprite builders (nodes, blooms, comets). Pure rendering
// assets — the growth model lives in MyceliumField.swift, the layer
// choreography in Mycelium.swift.

import AppKit

// MARK: - Palette

/// One phase's light, heart-out: `ink` seats the paint on light desktops,
/// `deep` is the limbs' body, `mid` the luminous flesh, `hot` the growing
/// edge, `core` the white-hot filament centers.
struct MyceliumPalette {
  let ink: NSColor
  let deep: NSColor
  let mid: NSColor
  let hot: NSColor
  let core: NSColor

  static func palette(for phase: IndicatorPhase) -> MyceliumPalette {
    switch phase {
    case .listening: return MyceliumPalette(
      ink: NSColor(red: 0.02, green: 0.10, blue: 0.13, alpha: 1),
      deep: NSColor(red: 0.04, green: 0.42, blue: 0.47, alpha: 1),
      mid: NSColor(red: 0.22, green: 0.84, blue: 0.80, alpha: 1),
      hot: NSColor(red: 0.62, green: 0.98, blue: 0.93, alpha: 1),
      core: NSColor(red: 0.93, green: 1.0, blue: 0.98, alpha: 1))
    case .transcribing: return MyceliumPalette(
      ink: NSColor(red: 0.03, green: 0.06, blue: 0.16, alpha: 1),
      deep: NSColor(red: 0.14, green: 0.28, blue: 0.74, alpha: 1),
      mid: NSColor(red: 0.33, green: 0.58, blue: 1.0, alpha: 1),
      hot: NSColor(red: 0.66, green: 0.86, blue: 1.0, alpha: 1),
      core: NSColor(red: 0.93, green: 0.97, blue: 1.0, alpha: 1))
    case .success: return MyceliumPalette(
      ink: NSColor(red: 0.16, green: 0.11, blue: 0.02, alpha: 1),
      deep: NSColor(red: 0.72, green: 0.48, blue: 0.12, alpha: 1),
      mid: NSColor(red: 1.0, green: 0.76, blue: 0.28, alpha: 1),
      hot: NSColor(red: 1.0, green: 0.90, blue: 0.58, alpha: 1),
      core: NSColor(red: 1.0, green: 0.98, blue: 0.88, alpha: 1))
    case .error: return MyceliumPalette(
      ink: NSColor(red: 0.13, green: 0.05, blue: 0.03, alpha: 1),
      deep: NSColor(red: 0.46, green: 0.13, blue: 0.08, alpha: 1),
      mid: NSColor(red: 0.84, green: 0.32, blue: 0.18, alpha: 1),
      hot: NSColor(red: 1.0, green: 0.55, blue: 0.34, alpha: 1),
      core: NSColor(red: 1.0, green: 0.80, blue: 0.62, alpha: 1))
    }
  }

  private func blend(_ a: NSColor, _ b: NSColor, _ f: CGFloat) -> NSColor {
    a.blended(withFraction: f, of: b) ?? b
  }

  /// Thread body by depth: limbs run deep and dense, twigs luminous.
  func body(_ depth: Int) -> NSColor {
    blend(deep, mid, [0.30, 0.52, 0.74, 0.95][max(0, min(depth, 3))])
  }

  /// The glow spill around a thread — one step deeper than its body so the
  /// halo recedes instead of haloing brighter than the flesh.
  func glow(_ depth: Int) -> NSColor {
    blend(deep, mid, [0.15, 0.32, 0.50, 0.68][max(0, min(depth, 3))])
  }

  /// The filament's hot center: the growing edge runs whitest.
  func filament(_ depth: Int) -> NSColor {
    blend(mid, core, [0.50, 0.65, 0.80, 0.95][max(0, min(depth, 3))])
  }
}

// MARK: - Sprites

/// Pre-rendered painted light (the constellation's recipe, grown up): CA
/// layer discs and shadows never read as light, radial-gradient sprites do.
/// Everything rasters at 2× for Retina.
enum MyceliumSprites {

  private static func context(_ w: CGFloat, _ h: CGFloat) -> CGContext? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: max(2, Int(w * 2)), height: max(2, Int(h * 2)),
                              bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.scaleBy(x: 2, y: 2)
    return ctx
  }

  private static func radial(_ ctx: CGContext, at c: CGPoint, color: NSColor,
                             stops: [(CGFloat, CGFloat)], radius: CGFloat) {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
    let colors = stops.map { color.withAlphaComponent($0.1).cgColor } as CFArray
    var locs = stops.map { $0.0 }
    guard let grad = CGGradient(colorsSpace: space, colors: colors, locations: &locs) else { return }
    ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0,
                           endCenter: c, endRadius: radius, options: [])
  }

  /// A node of the network: ink seat → halo → hot core. `coreStrength` dials
  /// the center from white-hot growth tip (1) down to a sleeping interior
  /// knot (~0.25).
  static func node(radius R: CGFloat, ink: NSColor, halo: NSColor, core: NSColor,
                   coreStrength: CGFloat = 1) -> CGImage? {
    guard let ctx = context(R * 2, R * 2) else { return nil }
    let c = CGPoint(x: R, y: R)
    radial(ctx, at: c, color: ink, stops: [(0, 0.44), (0.55, 0.28), (1, 0)], radius: R * 0.66)
    radial(ctx, at: c, color: halo, stops: [(0, 0.66), (0.38, 0.34), (1, 0)], radius: R)
    if coreStrength > 0.01 {
      radial(ctx, at: c, color: core,
             stops: [(0, coreStrength), (0.55, coreStrength * 0.8), (1, 0)], radius: R * 0.34)
    }
    return ctx.makeImage()
  }

  /// A pure soft bloom — nebula washes, the heart's aura, bokeh motes, the
  /// success shockwave. `strength` scales the whole falloff.
  static func bloom(radius R: CGFloat, color: NSColor, strength: CGFloat = 1) -> CGImage? {
    guard let ctx = context(R * 2, R * 2) else { return nil }
    radial(ctx, at: CGPoint(x: R, y: R), color: color,
           stops: [(0, 0.50 * strength), (0.42, 0.26 * strength), (1, 0)], radius: R)
    return ctx.makeImage()
  }

  /// The grounding pool — the dark between the threads. Deeper stops than a
  /// bloom; stretched into an ellipse by the layer that carries it.
  static func pool(radius R: CGFloat, ink: NSColor) -> CGImage? {
    guard let ctx = context(R * 2, R * 2) else { return nil }
    radial(ctx, at: CGPoint(x: R, y: R), color: ink,
           stops: [(0, 0.34), (0.50, 0.17), (0.92, 0)], radius: R)
    return ctx.makeImage()
  }

  /// A signal riding the network: hot head, tail melting to nothing. Authored
  /// pointing +x — riders orient with `rotationMode = .rotateAuto`, so the
  /// head leads and the tail trails the motion.
  static func comet(length L: CGFloat, girth G: CGFloat,
                    hot: NSColor, core: NSColor) -> CGImage? {
    guard let ctx = context(L, G) else { return nil }
    let headR = G * 0.5
    let head = CGPoint(x: L - headR, y: G * 0.5)
    // The tail: overlapping soft pads shrinking toward the tip — a continuous
    // melt, no bead seams.
    let pads = 11
    for i in 0..<pads {
      let f = CGFloat(i) / CGFloat(pads - 1)   // 0 tail tip … 1 head
      let x = headR + (L - 2 * headR) * f
      let r = headR * (0.30 + 0.70 * f)
      radial(ctx, at: CGPoint(x: x, y: G * 0.5), color: hot,
             stops: [(0, 0.26 * f * f), (1, 0)], radius: r)
    }
    radial(ctx, at: head, color: hot, stops: [(0, 0.60), (0.5, 0.30), (1, 0)], radius: headR)
    radial(ctx, at: head, color: core, stops: [(0, 0.95), (0.55, 0.70), (1, 0)], radius: headR * 0.55)
    return ctx.makeImage()
  }
}
