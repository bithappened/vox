// swift-format-ignore-file
// swiftlint:disable identifier_name
// Hand-drawn cosmic rendering: compact math notation and dense drawing
// statements are deliberate — authored like art directions, same as Rover.

import AppKit
import SwiftUI

// MARK: - Black Hole (app wrapper)

struct BlackHoleIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  /// Multiplier on the native design size (see `IndicatorSize`).
  var scale: CGFloat = 1

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var appearTime = Date().timeIntervalSinceReferenceDate

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
      let now = timeline.date.timeIntervalSinceReferenceDate
      BlackHoleContent(
        time: now,
        level: Self.voiceEnvelope(samples, now: now),
        phase: phase,
        age: now - appearTime,
        reduceMotion: reduceMotion,
        scale: scale
      )
    }
    .frame(width: BlackHoleContent.designSize.width * scale,
           height: BlackHoleContent.designSize.height * scale)
    .accessibilityLabel(accessibilityLabel)
    .onAppear { appearTime = Date().timeIntervalSinceReferenceDate }
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return "Recording — Black Hole feeding"
    case .transcribing: return "Transcribing — Black Hole spinning"
    case .success: return "Copied — Black Hole jet"
    case .error: return "Error — Black Hole cooling"
    }
  }

  /// Same envelope follower as Rover: fast attack keeps syllables visible,
  /// slow decay keeps the disk from strobing between words.
  private static func voiceEnvelope(_ samples: [AudioSample], now: TimeInterval) -> CGFloat {
    var env: CGFloat = 0
    var sawAny = false
    for sample in samples where now - sample.time < 0.6 {
      sawAny = true
      let level = CGFloat(max(0, min(1, sample.level)))
      env += (level - env) * (level > env ? 0.45 : 0.12)
    }
    return sawAny ? pow(env, 0.7) : 0
  }
}

// MARK: - Palette (accretion firelight per phase)

private struct HolePalette {
  let deep: Color; let mid: Color; let hot: Color; let core: Color
  let photon: Color; let rim: Color

  static func palette(for phase: IndicatorPhase) -> HolePalette {
    switch phase {
    case .listening: return HolePalette(
      deep: Color(red: 0.82, green: 0.28, blue: 0.10), mid: Color(red: 1.0, green: 0.58, blue: 0.20),
      hot: Color(red: 1.0, green: 0.86, blue: 0.55), core: Color(red: 1.0, green: 0.97, blue: 0.88),
      photon: Color(red: 1.0, green: 0.94, blue: 0.78), rim: Color(red: 0.45, green: 0.36, blue: 0.92))
    case .transcribing: return HolePalette(
      deep: Color(red: 0.14, green: 0.32, blue: 0.86), mid: Color(red: 0.34, green: 0.62, blue: 1.0),
      hot: Color(red: 0.72, green: 0.90, blue: 1.0), core: Color(red: 0.93, green: 0.98, blue: 1.0),
      photon: Color(red: 0.85, green: 0.95, blue: 1.0), rim: Color(red: 0.40, green: 0.52, blue: 1.0))
    case .success: return HolePalette(
      deep: Color(red: 0.85, green: 0.55, blue: 0.12), mid: Color(red: 1.0, green: 0.78, blue: 0.28),
      hot: Color(red: 1.0, green: 0.94, blue: 0.62), core: Color(red: 1.0, green: 1.0, blue: 0.93),
      photon: Color(red: 1.0, green: 0.98, blue: 0.85), rim: Color(red: 0.55, green: 0.90, blue: 0.60))
    case .error: return HolePalette(
      deep: Color(red: 0.45, green: 0.08, blue: 0.10), mid: Color(red: 0.82, green: 0.20, blue: 0.16),
      hot: Color(red: 1.0, green: 0.42, blue: 0.30), core: Color(red: 1.0, green: 0.64, blue: 0.50),
      photon: Color(red: 1.0, green: 0.55, blue: 0.45), rim: Color(red: 0.88, green: 0.24, blue: 0.20))
    }
  }
}

// MARK: - Black Hole (pure content)

struct BlackHoleContent: View {
  var time: TimeInterval
  var level: CGFloat
  var phase: IndicatorPhase
  var age: TimeInterval
  var reduceMotion: Bool = false
  var scale: CGFloat = 1

  /// The box the object is authored against.
  static let characterSize = CGSize(width: 150, height: 122)
  /// Empty space below so the corona can fade out and the caption chip can
  /// tuck up under the object (mirrors Rover's shadow headroom).
  static let glowHeadroom: CGFloat = 16
  static let designSize = CGSize(width: characterSize.width,
                                 height: characterSize.height + glowHeadroom)

  // Geometry of the system, in design space.
  private var C: CGPoint { CGPoint(x: 75, y: 58) }
  private let rHole: CGFloat = 15.5
  private let diskA: CGFloat = 54
  private let diskB: CGFloat = 14.5

  var body: some View {
    Canvas { context, size in
      render(into: &context, size: size)
    }
    .frame(width: Self.designSize.width * scale, height: Self.designSize.height * scale)
  }

  // MARK: Orchestration

  private func render(into context: inout GraphicsContext, size canvasSize: CGSize) {
    let fit = min(canvasSize.width / Self.designSize.width,
                  canvasSize.height / Self.designSize.height)
    context.scaleBy(x: fit, y: fit)

    let pal = HolePalette.palette(for: phase)
    let a = activity
    let T = tilt

    drawSpaceBacking(into: &context)
    drawCorona(into: &context, pal: pal, a: a)
    if phase == .success { drawJet(into: &context, pal: pal, main: false) }
    drawLensedArc(into: &context, pal: pal, a: a, T: T)
    drawBackSpots(into: &context, pal: pal, a: a, T: T)
    drawPhotonRing(into: &context, pal: pal, a: a)
    drawHorizon(into: &context, pal: pal)
    if phase == .transcribing { drawPrecessionRing(into: &context, pal: pal, T: T) }
    drawFrontDisk(into: &context, pal: pal, a: a, T: T)
    drawFrontSpots(into: &context, pal: pal, a: a, T: T)
    drawInfall(into: &context, pal: pal, a: a, T: T)
    if phase == .success { drawJet(into: &context, pal: pal, main: true) }
  }

  // MARK: Dynamics

  /// How alive the disk is: voice while listening, steady while working.
  private var activity: CGFloat {
    switch phase {
    case .listening: return 0.35 + 0.65 * level
    case .transcribing: return 0.62
    case .success: return 1.0
    case .error: return 0.30
    }
  }

  /// Rotation is constant per phase — level drives light, not position, so
  /// the plasma never teleports when the envelope moves.
  private var omega: Double {
    guard !reduceMotion else { return 0 }
    switch phase {
    case .listening: return 1.35
    case .transcribing: return 2.4
    case .success: return 3.0
    case .error: return 0.22
    }
  }

  private var tilt: CGFloat {
    let wobble: CGFloat = (phase == .error && !reduceMotion) ? sin(time * 0.8) * 0.06 : 0
    return -0.14 + wobble
  }

  /// Point on the disk ellipse; θ = 0 is the right ansa, sin θ > 0 is the
  /// front (viewer's) side in canvas coordinates.
  private func diskPoint(_ theta: Double, _ T: CGFloat, radial: CGFloat = 1) -> CGPoint {
    let x = diskA * radial * CGFloat(cos(theta))
    let y = diskB * radial * CGFloat(sin(theta))
    return CGPoint(x: C.x + x * cos(T) - y * sin(T),
                   y: C.y + x * sin(T) + y * cos(T))
  }

  /// Relativistic beaming: the approaching (left) side outshines the
  /// receding side — the M87 asymmetry.
  private func doppler(_ theta: Double) -> CGFloat {
    max(0.35, min(1.65, 1 - 0.6 * CGFloat(cos(theta))))
  }

  private var shimmer: CGFloat {
    reduceMotion ? 0.5 : (sin(time * 5.2) + 1) / 2
  }

  // MARK: Layers, back to front

  /// A soft pool of night behind the system — the character's own footprint,
  /// like Rover's ambient seat. Without it, additive light has nothing to
  /// glow against on a bright desktop and the disk washes to pastel.
  private func drawSpaceBacking(into context: inout GraphicsContext) {
    // Flattened to the disk's proportions and falling off fast — a pocket,
    // not a fog. Squash the context vertically so the radial gradient itself
    // stays elliptical.
    let rx: CGFloat = 60
    let squash: CGFloat = 0.60
    var pocket = context
    pocket.translateBy(x: C.x, y: C.y + 2)
    pocket.scaleBy(x: 1, y: squash)
    pocket.fill(
      Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)),
      with: .radialGradient(
        Gradient(stops: [
          .init(color: Color(red: 0.02, green: 0.03, blue: 0.07).opacity(0.66), location: 0),
          .init(color: Color(red: 0.03, green: 0.04, blue: 0.09).opacity(0.34), location: 0.58),
          .init(color: .clear, location: 0.95)
        ]),
        center: .zero, startRadius: 0, endRadius: rx))
  }

  private func drawCorona(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat) {
    var glow = context
    glow.blendMode = .plusLighter
    let r: CGFloat = 62 + a * 8
    glow.fill(
      Path(ellipseIn: CGRect(x: C.x - r, y: C.y - r, width: r * 2, height: r * 2)),
      with: .radialGradient(
        Gradient(colors: [pal.deep.opacity(0.06 + 0.06 * a), pal.rim.opacity(0.03), .clear]),
        center: C, startRadius: rHole, endRadius: r))
  }

  private var roundCap: StrokeStyle { StrokeStyle(lineWidth: 1, lineCap: .round) }

  private func stroke(_ light: inout GraphicsContext, _ path: Path, _ color: Color, _ width: CGFloat) {
    light.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
  }

  private func lensedPoint(_ th: Double, _ T: CGFloat) -> CGPoint {
    let lensA = rHole * 2.1, lensB = rHole * 1.28
    let x = lensA * CGFloat(cos(th))
    let y = -lensB * abs(CGFloat(sin(th))) - 1.5
    return CGPoint(x: C.x + x * cos(T) - y * sin(T),
                   y: C.y + x * sin(T) + y * cos(T))
  }

  /// One smooth polyline along a θ range — continuous paths leave no seams,
  /// which additive blending would otherwise turn into bright beads.
  private func arcPath(_ from: Double, _ to: Double, _ T: CGFloat,
                       radial: CGFloat = 1, lensed lens: Bool = false) -> Path {
    var path = Path()
    let steps = 40
    for i in 0...steps {
      let th = from + (to - from) * Double(i) / Double(steps)
      let p = lens ? lensedPoint(th, T) : diskPoint(th, T, radial: radial)
      if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    return path
  }

  /// The far side of the disk, lensed over the top of the shadow — the
  /// Interstellar "hat brim". Drawn as continuous bands, with the beamed
  /// (approaching) end brightened by a blurred overlay.
  private func drawLensedArc(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    let whole = arcPath(.pi + 0.05, 2 * .pi - 0.05, T, lensed: true)
    stroke(&light, whole, pal.mid.opacity(0.18 * a), 3.2)
    stroke(&light, whole, pal.hot.opacity(0.30 * a), 1.3)
    // Doppler overlay: the back-left quadrant approaches, so it blazes.
    var beamed = light
    beamed.addFilter(.blur(radius: 2.4))
    let bright = arcPath(.pi + 0.15, .pi + 0.62 * .pi, T, lensed: true)
    beamed.stroke(bright, with: .color(pal.hot.opacity(0.34 * a)),
                  style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
  }

  private func drawPhotonRing(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    let r = rHole * 1.20
    let ring = Path(ellipseIn: CGRect(x: C.x - r, y: C.y - r, width: r * 2, height: r * 2))
    var halo = light
    halo.addFilter(.blur(radius: 1.8))
    halo.stroke(ring, with: .color(pal.photon.opacity(0.22 + 0.16 * a)), lineWidth: 1.8)
    light.stroke(ring, with: .color(pal.photon.opacity(0.40 + 0.22 * a)), lineWidth: 0.7)
  }

  private func drawHorizon(into context: inout GraphicsContext, pal: HolePalette) {
    // The shadow itself — the one part of the character that emits nothing.
    let hole = Path(ellipseIn: CGRect(x: C.x - rHole, y: C.y - rHole,
                                      width: rHole * 2, height: rHole * 2))
    context.fill(hole, with: .color(.black))
    // A whisper of blue-violet where light grazes the edge.
    var rim = context
    rim.blendMode = .plusLighter
    rim.addFilter(.blur(radius: 1.4))
    rim.stroke(hole, with: .color(pal.rim.opacity(0.30)), lineWidth: 1.1)
  }

  /// Transcribing wears an extra thin ring that slowly precesses — the
  /// "thinking" tell, cool and orbital.
  private func drawPrecessionRing(into context: inout GraphicsContext, pal: HolePalette, T: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    let precess = reduceMotion ? 0 : sin(time * 0.7) * 0.10
    let segments = 30
    var path = Path()
    for i in 0...segments {
      let th = Double(i) / Double(segments) * 2 * .pi
      let x = diskA * 1.16 * CGFloat(cos(th))
      let y = diskB * 1.55 * CGFloat(sin(th))
      let Tp = T + CGFloat(precess)
      let p = CGPoint(x: C.x + x * cos(Tp) - y * sin(Tp),
                      y: C.y + x * sin(Tp) + y * cos(Tp))
      if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    light.stroke(path, with: .color(pal.photon.opacity(0.16 + shimmer * 0.10)), lineWidth: 0.8)
  }

  private func drawFrontDisk(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    // Depth cue first: the disk shades the space just under the shadow.
    var shade = context
    shade.addFilter(.blur(radius: 2.5))
    var under = Path()
    under.move(to: diskPoint(0.25 * .pi, T, radial: 0.42))
    under.addLine(to: diskPoint(0.75 * .pi, T, radial: 0.42))
    shade.stroke(under, with: .color(.black.opacity(0.30)), lineWidth: 5)

    var light = context
    light.blendMode = .plusLighter
    let thick = 0.8 + 0.5 * a
    let th0 = 0.04 * .pi, th1 = 0.96 * .pi

    // The disk has radial body: a wide cool underglow, then outer, mid, and
    // white-hot inner orbits — a disk, not a ribbon. Continuous paths keep
    // the additive light seam-free.
    var wide = light
    wide.addFilter(.blur(radius: 3.0))
    wide.stroke(arcPath(th0, th1, T), with: .color(pal.deep.opacity(0.14 * a)),
                style: StrokeStyle(lineWidth: 9.5 * thick, lineCap: .round))
    stroke(&light, arcPath(th0, th1, T), pal.mid.opacity(0.28 * a), 3.8 * thick)
    stroke(&light, arcPath(th0, th1, T, radial: 0.88), pal.hot.opacity(0.38 * a), 1.8 * thick)
    stroke(&light, arcPath(th0, th1, T, radial: 0.76), pal.core.opacity(0.34 * a), 0.9)

    // Doppler overlay: the approaching (left, θ→π) side blazes; blur melts
    // the highlight into the bands with no hard boundary.
    var beamed = light
    beamed.addFilter(.blur(radius: 2.6))
    let bright = arcPath(0.52 * .pi, th1, T, radial: 0.94)
    beamed.stroke(bright, with: .color(pal.hot.opacity(0.42 * a)),
                  style: StrokeStyle(lineWidth: 4.6 * thick, lineCap: .round))
    let brightCore = arcPath(0.62 * .pi, 0.92 * .pi, T, radial: 0.86)
    beamed.stroke(brightCore, with: .color(pal.core.opacity(0.38 * a)),
                  style: StrokeStyle(lineWidth: 2.2 * thick, lineCap: .round))
  }

  private func spotAngle(_ i: Int) -> Double {
    guard !reduceMotion else { return [0.8, 2.9, 4.9][i] }
    let speeds: [Double] = [1.0, 0.82, 1.18]
    let offsets: [Double] = [0, 2.4, 4.4]
    return time * omega * speeds[i] + offsets[i]
  }

  private func drawFrontSpots(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    for i in 0..<3 {
      let th = spotAngle(i).truncatingRemainder(dividingBy: 2 * .pi)
      let norm = th < 0 ? th + 2 * .pi : th
      guard norm < .pi else { continue }  // back half rides the lensed arc
      let p = diskPoint(norm, T)
      let d = doppler(norm)
      // Beaming brightens the approaching side steeply — receding knots are
      // barely embers (d^2 exaggerates the contrast just past physical).
      let beam = d * d * 0.7
      let r = (1.7 + level * 1.6) * (0.7 + 0.4 * d)
      light.fill(
        Path(ellipseIn: CGRect(x: p.x - r * 2.4, y: p.y - r * 2.4, width: r * 4.8, height: r * 4.8)),
        with: .radialGradient(
          Gradient(colors: [pal.hot.opacity(0.45 * a * beam), .clear]),
          center: p, startRadius: 0, endRadius: r * 2.4))
      light.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.5, y: p.y - r * 0.5, width: r, height: r)),
                 with: .color(pal.core.opacity(0.80 * a * beam)))
    }
  }

  private func drawBackSpots(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    let lensA = rHole * 1.55, lensB = rHole * 1.15
    for i in 0..<3 {
      let th = spotAngle(i).truncatingRemainder(dividingBy: 2 * .pi)
      let norm = th < 0 ? th + 2 * .pi : th
      guard norm >= .pi else { continue }
      let x = lensA * CGFloat(cos(norm))
      let y = -lensB * abs(CGFloat(sin(norm))) - 1.5
      let p = CGPoint(x: C.x + x * cos(T) - y * sin(T),
                      y: C.y + x * sin(T) + y * cos(T))
      let d = doppler(norm)
      let r = 1.1 + level * 0.8
      light.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.5, y: p.y - r * 0.5, width: r, height: r)),
                 with: .color(pal.core.opacity(0.55 * a * d)))
    }
  }

  /// Loud moments tear wisps off the inner disk and spiral them across the
  /// horizon — the hole audibly feeding.
  private func drawInfall(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    guard phase == .listening, a > 0.62 else { return }
    var light = context
    light.blendMode = .plusLighter
    let strength = (a - 0.62) * 2.4
    for k in 0..<2 {
      let thS = (reduceMotion ? 1.4 : time * 1.9) + Double(k) * 2.7
      let from = diskPoint(thS.truncatingRemainder(dividingBy: .pi), T, radial: 0.72)
      let toTh = thS - 0.7
      let to = CGPoint(x: C.x + rHole * 1.02 * CGFloat(cos(toTh)),
                       y: C.y + rHole * 1.02 * CGFloat(sin(toTh)) * 0.6)
      // A gentle tangential bow — hot matter spiralling in, not a scribble
      // across the shadow's face.
      let control = CGPoint(x: (from.x + to.x) / 2 + (C.y - from.y) * 0.18,
                            y: (from.y + to.y) / 2 + (from.x - C.x) * 0.18)
      var wisp = Path()
      wisp.move(to: from)
      wisp.addQuadCurve(to: to, control: control)
      var soft = light
      soft.addFilter(.blur(radius: 1.0))
      stroke(&soft, wisp, pal.hot.opacity(0.30 * strength), 1.2)
      stroke(&light, wisp, pal.hot.opacity(0.40 * strength), 0.5)
    }
  }

  /// Success fires the relativistic jet along the spin axis. The counter-jet
  /// (drawn behind the disk) is shorter and fainter, as observed in nature.
  private func drawJet(into context: inout GraphicsContext, pal: HolePalette, main: Bool) {
    let grow = reduceMotion ? 1.0 : smoothstep(0, 0.4, age)
    guard grow > 0.02 else { return }
    var light = context
    light.blendMode = .plusLighter
    let len: CGFloat = (main ? 46 : 16) * CGFloat(grow)
    let dir: CGFloat = main ? -1 : 1
    let baseR: CGFloat = main ? 3.2 : 1.8
    let tip = CGPoint(x: C.x, y: C.y + dir * (rHole + len))

    // The beam launches from the pole, not across the shadow's face.
    var beam = Path()
    beam.move(to: CGPoint(x: C.x - baseR, y: C.y + dir * rHole * 0.95))
    beam.addLine(to: CGPoint(x: C.x - 0.5, y: tip.y))
    beam.addLine(to: CGPoint(x: C.x + 0.5, y: tip.y))
    beam.addLine(to: CGPoint(x: C.x + baseR, y: C.y + dir * rHole * 0.95))
    beam.closeSubpath()

    var halo = light
    halo.addFilter(.blur(radius: 3.2))
    halo.fill(beam, with: .color(pal.mid.opacity(main ? 0.45 : 0.24)))
    light.fill(beam, with: .color(pal.core.opacity(main ? 0.75 : 0.30)))

    if main {
      // A bright knot rides out along the beam as it grows.
      let knotY = C.y - rHole - len * CGFloat(reduceMotion ? 0.65 : grow) * 0.85
      let knot = CGPoint(x: C.x, y: knotY)
      light.fill(
        Path(ellipseIn: CGRect(x: knot.x - 5, y: knot.y - 5, width: 10, height: 10)),
        with: .radialGradient(Gradient(colors: [pal.core.opacity(0.9), .clear]),
                              center: knot, startRadius: 0, endRadius: 5))
    }
  }

  private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }
}
