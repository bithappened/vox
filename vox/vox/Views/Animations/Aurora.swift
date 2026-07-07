// swift-format-ignore-file
// swiftlint:disable identifier_name
// Choreography tables read as staged light, not prose: compact tuples and
// dense one-line specs are deliberate. Formatters stand down for this file.

import AppKit

// MARK: - Aurora choreography — polar light along the screen edges
//
// Aurora is vox's ambient style: soft curtains of light that live on the
// bottom and lower-side edges of the screen and breathe with your voice.
// Unlike the retired Foxfire, it never lays a veil — the desktop stays
// untouched except for the glow itself.
//
// This file is the pure, testable half: where the light sits, what colors
// each phase wears, and how microphone level maps to intensity. The Core
// Animation half (AuroraWindow.swift) turns these specs into layers whose
// idle motion runs entirely on the render server — no per-frame CPU work,
// which is what makes Aurora smooth where Foxfire was not.

enum AuroraChoreography {

  // MARK: Lobe specs

  enum Edge: Equatable { case bottom, left, right }

  /// One curtain of light. Geometry is resolution-independent: positions are
  /// fractions of screen size, radii are fractions of the screen diagonal.
  struct Lobe: Equatable {
    let edge: Edge
    /// Position along the edge (0...1, left→right or bottom→top).
    let along: CGFloat
    /// Radius as a fraction of the screen's larger dimension.
    let radius: CGFloat
    /// Widening along the edge (transform scale across the glow axis).
    let stretch: CGFloat
    /// Index into the phase palette.
    let colorIndex: Int
    /// Resting opacity before voice energy is applied.
    let baseOpacity: CGFloat
    /// Idle drift travel along the edge (fraction of edge length) and period.
    let driftSpan: CGFloat
    let driftPeriod: TimeInterval
    /// Idle breathing (scale amplitude) period.
    let breathePeriod: TimeInterval
  }

  /// The staged curtain: a dense bottom horizon plus lower-side shimmers.
  /// Deterministic — index-derived phasing decorrelates the motion without RNG.
  static func lobes() -> [Lobe] {
    var result: [Lobe] = []
    // Bottom curtain — six overlapping lobes, alternating palette colors.
    let bottomAlong: [CGFloat] = [0.06, 0.24, 0.42, 0.58, 0.76, 0.94]
    for (i, along) in bottomAlong.enumerated() {
      result.append(Lobe(
        edge: .bottom, along: along,
        radius: 0.20 + 0.04 * CGFloat((i * 2) % 3),
        stretch: 2.6,
        colorIndex: i % 3,
        baseOpacity: 0.68 + 0.10 * CGFloat(i % 2),
        driftSpan: 0.05 + 0.014 * CGFloat(i % 3),
        driftPeriod: 9.0 + 2.3 * Double((i * 5) % 4),
        breathePeriod: 6.0 + 1.7 * Double((i * 3) % 4)))
    }
    // Side shimmer — two lobes per side hugging the lower half.
    for (i, along) in [0.12, 0.38].enumerated() {
      for edge in [Edge.left, .right] {
        result.append(Lobe(
          edge: edge, along: CGFloat(along),
          radius: 0.13 + 0.02 * CGFloat(i),
          stretch: 2.1,
          colorIndex: (i + (edge == .left ? 1 : 2)) % 3,
          baseOpacity: 0.46 - 0.08 * CGFloat(i),
          driftSpan: 0.04,
          driftPeriod: 11.0 + 3.0 * Double(i),
          breathePeriod: 7.5 + 2.0 * Double(i)))
      }
    }
    return result
  }

  /// Center of a lobe in layer coordinates (origin bottom-left). Centers sit
  /// just off-screen so only the soft upper body of each glow shows — that is
  /// what keeps the middle of the display untouched.
  static func center(of lobe: Lobe, in size: CGSize) -> CGPoint {
    let r = radius(of: lobe, in: size)
    switch lobe.edge {
    case .bottom: return CGPoint(x: size.width * lobe.along, y: -r * 0.28)
    case .left:   return CGPoint(x: -r * 0.32, y: size.height * lobe.along)
    case .right:  return CGPoint(x: size.width + r * 0.32, y: size.height * lobe.along)
    }
  }

  static func radius(of lobe: Lobe, in size: CGSize) -> CGFloat {
    max(90, max(size.width, size.height) * lobe.radius)
  }

  // MARK: Palettes

  /// Phase palettes, three curtain colors + a horizon-line color each.
  /// Saturated enough to read on a light desktop, soft enough not to shout.
  static func palette(for phase: IndicatorPhase) -> [NSColor] {
    switch phase {
    case .listening: return [
      NSColor(red: 0.16, green: 0.94, blue: 0.62, alpha: 1),   // polar green
      NSColor(red: 0.20, green: 0.78, blue: 0.98, alpha: 1),   // ion teal-blue
      NSColor(red: 0.62, green: 0.42, blue: 0.98, alpha: 1),   // high-altitude violet
      NSColor(red: 0.42, green: 1.00, blue: 0.78, alpha: 1)]   // horizon line
    case .transcribing: return [
      NSColor(red: 0.30, green: 0.62, blue: 1.00, alpha: 1),
      NSColor(red: 0.46, green: 0.50, blue: 1.00, alpha: 1),
      NSColor(red: 0.28, green: 0.86, blue: 0.98, alpha: 1),
      NSColor(red: 0.62, green: 0.78, blue: 1.00, alpha: 1)]
    case .success: return [
      NSColor(red: 0.42, green: 1.00, blue: 0.56, alpha: 1),
      NSColor(red: 0.96, green: 0.88, blue: 0.42, alpha: 1),
      NSColor(red: 0.30, green: 0.94, blue: 0.80, alpha: 1),
      NSColor(red: 0.86, green: 1.00, blue: 0.60, alpha: 1)]
    case .error: return [
      NSColor(red: 1.00, green: 0.38, blue: 0.22, alpha: 1),
      NSColor(red: 0.92, green: 0.22, blue: 0.30, alpha: 1),
      NSColor(red: 1.00, green: 0.60, blue: 0.24, alpha: 1),
      NSColor(red: 1.00, green: 0.50, blue: 0.32, alpha: 1)]
    }
  }

  // MARK: Energy

  /// Resting intensity per phase; listening adds the live voice on top.
  static func energyTarget(for phase: IndicatorPhase, level: CGFloat) -> CGFloat {
    switch phase {
    case .listening:    return 0.30 + 0.70 * max(0, min(1, level))
    case .transcribing: return 0.55
    case .success:      return 1.0
    case .error:        return 0.42
    }
  }

  /// Error curtains collapse low against the edge; success stands tall.
  static func curtainHeightScale(for phase: IndicatorPhase) -> CGFloat {
    switch phase {
    case .listening:    return 1.0
    case .transcribing: return 0.92
    case .success:      return 1.18
    case .error:        return 0.62
    }
  }
}
