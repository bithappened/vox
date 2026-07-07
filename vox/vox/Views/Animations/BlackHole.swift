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
    case .success: return "Copied — Black Hole ring flare"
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
      deep: Color(red: 0.80, green: 0.54, blue: 0.16), mid: Color(red: 1.0, green: 0.78, blue: 0.32),
      hot: Color(red: 1.0, green: 0.92, blue: 0.62), core: Color(red: 1.0, green: 0.99, blue: 0.90),
      photon: Color(red: 1.0, green: 0.96, blue: 0.80), rim: Color(red: 0.96, green: 0.84, blue: 0.50))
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

  /// The box the object is authored against — snug around the visual mass so
  /// the caption chip sits close beneath the disk.
  static let characterSize = CGSize(width: 172, height: 128)
  /// Empty space below so the glow can fade out and the caption chip can
  /// tuck up under the object (mirrors Rover's shadow headroom).
  static let glowHeadroom: CGFloat = 16
  static let designSize = CGSize(width: characterSize.width,
                                 height: characterSize.height + glowHeadroom)

  // Geometry of the system, in design space. Grown twice by user direction —
  // the figure should command its box, not float in it ("make it bigger —
  // more wow"). The canvas grew with it, so luminous tips still clear the
  // edges with the same margins as before.
  private var C: CGPoint { CGPoint(x: 86, y: 71) }
  private let rHole: CGFloat = 21.0
  private let rRing: CGFloat = 21.0 * 1.13
  private let diskA: CGFloat = 73.0
  private let diskB: CGFloat = 19.6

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
    drawLensedArc(into: &context, pal: pal, a: a, T: T)
    drawBackSpots(into: &context, pal: pal, a: a, T: T)
    drawPhotonRing(into: &context, pal: pal, a: a, T: T)
    drawHorizon(into: &context, pal: pal)
    drawFrontDisk(into: &context, pal: pal, a: a, T: T)
    drawFrontSpots(into: &context, pal: pal, a: a, T: T)
    drawInfall(into: &context, pal: pal, a: a, T: T)
    if phase == .transcribing { drawOrbitGlint(into: &context, pal: pal, T: T) }
    if phase == .success { drawLanding(into: &context, pal: pal, T: T) }
  }

  // MARK: Dynamics

  /// How alive the disk is: voice while listening, steady while working,
  /// one exhale then a contented ember after the words land.
  private var activity: CGFloat {
    switch phase {
    case .listening: return 0.35 + 0.65 * level
    case .transcribing: return 0.55
    case .success: return 0.55 + 0.45 * landingPulse
    case .error: return 0.30
    }
  }

  /// The landing exhale: up within a blink, settled within a second. Calm
  /// mode trades the swell for a plain fade so nothing moves, only light.
  private var landingPulse: CGFloat {
    guard !reduceMotion else { return CGFloat(1 - smoothstep(0.10, 0.70, age)) * 0.6 }
    return CGFloat(smoothstep(0, 0.10, age) * (1 - smoothstep(0.30, 0.95, age)))
  }

  /// Rotation is constant per phase — level drives light, not position, so
  /// the plasma never teleports when the envelope moves.
  private var omega: Double {
    guard !reduceMotion else { return 0 }
    switch phase {
    case .listening: return 1.35
    case .transcribing: return 2.0
    case .success: return 1.7
    case .error: return 0.22
    }
  }

  private var tilt: CGFloat {
    // Lense–Thirring nod: the whole system precesses a fraction of a degree
    // over the better part of a minute — alive, never restless. Error keeps
    // its own faster distress wobble on top.
    let precession: CGFloat = reduceMotion ? 0 : sin(time * 0.11) * 0.012
    let wobble: CGFloat = (phase == .error && !reduceMotion) ? sin(time * 0.8) * 0.06 : 0
    return -0.14 + precession + wobble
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
}

// MARK: - Layers, back to front

extension BlackHoleContent {

  /// A soft pool of night behind the system — the character's own footprint,
  /// like Rover's ambient seat. Without it, additive light has nothing to
  /// glow against on a bright desktop and the disk washes to pastel.
  private func drawSpaceBacking(into context: inout GraphicsContext) {
    // A tight gravitational vignette hugging the shadow — the hole's own
    // darkness bleeding outward, not a stage. The disk no longer relies on
    // it (the bands carry normal-blend paint), so it can stay small; a big
    // pool reads as a grey smudge over light content.
    let rx: CGFloat = 38
    let squash: CGFloat = 0.78
    var pocket = context
    pocket.translateBy(x: C.x, y: C.y + 1.7)
    pocket.scaleBy(x: 1, y: squash)
    pocket.fill(
      Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)),
      with: .radialGradient(
        Gradient(stops: [
          .init(color: Color(red: 0.02, green: 0.03, blue: 0.07).opacity(0.36), location: 0),
          .init(color: Color(red: 0.03, green: 0.04, blue: 0.09).opacity(0.14), location: 0.55),
          .init(color: .clear, location: 0.92)
        ]),
        center: .zero, startRadius: 0, endRadius: rx))
  }

  private func drawCorona(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat) {
    var glow = context
    glow.blendMode = .plusLighter
    let r: CGFloat = 78 + a * 9
    glow.fill(
      Path(ellipseIn: CGRect(x: C.x - r, y: C.y - r, width: r * 2, height: r * 2)),
      with: .radialGradient(
        Gradient(colors: [pal.deep.opacity(0.06 + 0.06 * a), pal.rim.opacity(0.03), .clear]),
        center: C, startRadius: rHole, endRadius: r))
  }

  private func stroke(_ light: inout GraphicsContext, _ path: Path, _ color: Color, _ width: CGFloat) {
    light.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
  }

  /// The far side of the disk, lensed into a tight halo — a true circle,
  /// not a dome; any ellipse-to-dome blend leaves quasi-straight flanks
  /// that close an almond against the band (the dreaded eye). Both ends
  /// dip below the disk plane, so the visible halo emerges from behind the
  /// band's glow at the shadow's flanks and the composition's outer tips
  /// belong to the band alone.
  private func lensedPoint(_ th: Double, _ T: CGFloat) -> CGPoint {
    let u = (th - .pi) / .pi  // 0 = left flank … 1 = right flank
    let dip = 0.5
    let phi = (.pi - dip) + u * (.pi + 2 * dip)
    let R = rHole * 1.42 * (1 + 0.06 * CGFloat(abs(cos(phi))))
    let x = R * CGFloat(cos(phi))
    let y = R * CGFloat(sin(phi))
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

  /// Along-ribbon shading between the two ansae: Doppler blaze on the
  /// approaching (left) end, a dim birth on the receding end, and both tips
  /// melting to nothing well before any stroke cap. The dead zones at the
  /// ends matter doubly: inner orbits are shorter ellipses whose caps land
  /// around locations 0.14/0.86, and the ramp must already be near zero
  /// there or the stacked ends scallop like teeth.
  /// `thinTail` starves the receding half — the outer haze orbits use it so
  /// the band's right tail stays a slim ribbon instead of an orange smudge.
  private func ribbonStops(_ color: Color, peak: CGFloat, thinTail: Bool = false) -> Gradient {
    let tail: CGFloat = thinTail ? 0.40 : 1.0
    let ramp: [(Double, CGFloat)] = [
      (0.00, 0.0), (0.10, 0.02 * tail), (0.20, 0.30 * tail), (0.40, 0.58 * tail),
      (0.62, 0.90), (0.76, 1.0), (0.85, 0.30), (0.92, 0.0), (1.00, 0.0)
    ]
    return Gradient(stops: ramp.map { loc, alpha in
      .init(color: color.opacity(Double(peak * alpha)), location: loc)
    })
  }

  private var planeTips: (right: CGPoint, left: CGPoint) {
    (diskPoint(0, tilt), diskPoint(.pi, tilt))
  }

  /// The halo's own light: ends buried under the band at the flanks, sides
  /// strong where light grazes the photon sphere, blaze just left of the
  /// crown. Locations are spatial (right ansa 0 → left ansa 1); the tight
  /// halo only spans ~0.30…0.70 of that field.
  private func archStops(_ color: Color, peak: CGFloat) -> Gradient {
    // Flank alphas stay high through the overlap zone — the buried tails
    // land inside the band's brightest paint, which absorbs them.
    let ramp: [(Double, CGFloat)] = [
      (0.00, 0.0), (0.27, 0.0), (0.32, 0.30), (0.40, 0.68),
      (0.50, 0.82), (0.60, 1.0), (0.66, 0.75), (0.70, 0.45),
      (0.74, 0.0), (1.00, 0.0)
    ]
    return Gradient(stops: ramp.map { loc, alpha in
      .init(color: color.opacity(Double(peak * alpha)), location: loc)
    })
  }

  /// The lensed arch. Painted body first so it reads over white, then a
  /// breath of additive fire on the approaching shoulder.
  private func drawLensedArc(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    let presence = 0.72 + 0.28 * a
    let tips = planeTips
    let whole = arcPath(.pi, 2 * .pi, T, lensed: true)
    struct Pass { let width: CGFloat; let color: Color; let peak: CGFloat }
    let passes = [
      Pass(width: 4.4, color: pal.deep, peak: 0.42),
      Pass(width: 2.7, color: pal.mid, peak: 0.62),
      Pass(width: 1.3, color: pal.hot, peak: 0.72)
    ]
    var body = context
    body.addFilter(.blur(radius: 0.8))
    for pass in passes {
      body.stroke(whole,
                  with: .linearGradient(archStops(pass.color, peak: pass.peak * presence),
                                        startPoint: tips.right, endPoint: tips.left),
                  style: StrokeStyle(lineWidth: pass.width, lineCap: .round))
    }

    var beamed = context
    beamed.blendMode = .plusLighter
    beamed.addFilter(.blur(radius: 2.0))
    let shoulder = Gradient(stops: [
      .init(color: .clear, location: 0),
      .init(color: .clear, location: 0.46),
      .init(color: pal.hot.opacity(0.07 + 0.09 * a), location: 0.54),
      .init(color: pal.hot.opacity(0.18 + 0.20 * a), location: 0.62),
      .init(color: pal.hot.opacity(0.03), location: 0.70),
      .init(color: .clear, location: 0.76),
      .init(color: .clear, location: 1)
    ])
    beamed.stroke(whole, with: .linearGradient(shoulder, startPoint: tips.right, endPoint: tips.left),
                  style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
  }

  /// The light circle. Never a uniform outline: its brightness follows the
  /// disk plane (beamed left, faint crown), painted in warm mid-tones first
  /// so it survives white desktops, then bloomed additively for the dark.
  private func drawPhotonRing(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    let ring = Path(ellipseIn: CGRect(x: C.x - rRing, y: C.y - rRing,
                                      width: rRing * 2, height: rRing * 2))
    let breathe = reduceMotion ? 0 : sin(time * 0.9) * 0.05
    let base = Angle.radians(Double(T) + breathe)
    // Conic locations, y-down clockwise from +x: 0 right, 0.25 bottom
    // (the band crosses there), 0.5 left (beamed), 0.75 crown.
    func plane(_ c: Color, _ right: CGFloat, _ bottom: CGFloat, _ left: CGFloat, _ crown: CGFloat) -> Gradient {
      Gradient(stops: [
        .init(color: c.opacity(right), location: 0),
        .init(color: c.opacity(bottom), location: 0.25),
        .init(color: c.opacity(left), location: 0.5),
        .init(color: c.opacity(crown), location: 0.75),
        .init(color: c.opacity(right), location: 1)
      ])
    }
    // The bottom quarter goes dark — the front band owns that zone, and a
    // ring line crossing the band's belly reads as an outline again. The
    // crown stays near-invisible for the same reason: the ring is light the
    // disk feeds it, not a circle someone drew.
    context.stroke(ring,
                   with: .conicGradient(plane(pal.mid, 0.26, 0.05, 0.50, 0.05), center: C, angle: base),
                   lineWidth: 1.1)
    var halo = context
    halo.blendMode = .plusLighter
    halo.addFilter(.blur(radius: 1.6))
    let lift = 0.5 + 0.8 * a
    halo.stroke(ring,
                with: .conicGradient(plane(pal.photon, 0.22 * lift, 0.05 * lift, 0.40 * lift, 0.06 * lift),
                                     center: C, angle: base),
                lineWidth: 2.4)
  }

  private func drawHorizon(into context: inout GraphicsContext, pal: HolePalette) {
    // The shadow itself — the one part of the character that emits nothing.
    let hole = Path(ellipseIn: CGRect(x: C.x - rHole, y: C.y - rHole,
                                      width: rHole * 2, height: rHole * 2))
    context.fill(hole, with: .color(.black))
    // A whisper of color where light grazes the edge.
    var rim = context
    rim.blendMode = .plusLighter
    rim.addFilter(.blur(radius: 1.4))
    rim.stroke(hole, with: .color(pal.rim.opacity(0.22)), lineWidth: 1.0)
  }

  private func drawFrontDisk(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    let th0 = 0.02 * .pi, th1 = 0.98 * .pi
    let presence = 0.72 + 0.28 * a  // the disk never fades to wireframe
    let tips = planeTips

    // Body in normal blend: a dense stack of orbits with geometrically
    // decaying weight — the falloff from white-hot inner edge to deep outer
    // haze is continuous, so the band can never split into "crisp line plus
    // separate glow pancake". The inner orbits cross the shadow's lower
    // third, embedding the hole in the disk instead of floating above it.
    let hues: [Color] = [pal.core, pal.hot, pal.hot, pal.mid, pal.mid,
                         pal.deep, pal.deep, pal.deep, pal.deep]
    var body = context
    body.addFilter(.blur(radius: 1.2))
    for i in 0..<9 {
      let radial = 0.70 + 0.05 * CGFloat(i)
      let alpha = 0.88 * pow(0.80, CGFloat(i))
      body.stroke(arcPath(th0, th1, T, radial: radial),
                  with: .linearGradient(ribbonStops(hues[i], peak: alpha * presence, thinTail: i >= 5),
                                        startPoint: tips.right, endPoint: tips.left),
                  style: StrokeStyle(lineWidth: i == 0 ? 4.0 : 4.6, lineCap: .round))
    }

    // Additive fire, gradient-gated so no cap ever shows: the approaching
    // shoulder blazes, and the inner rim runs white-hot where it feeds —
    // attached to the band's painted edge, never a stray hair across the
    // shadow.
    var light = context
    light.blendMode = .plusLighter
    var blaze = light
    blaze.addFilter(.blur(radius: 2.4))
    let blazeRamp = Gradient(stops: [
      .init(color: .clear, location: 0),
      .init(color: .clear, location: 0.45),
      .init(color: pal.hot.opacity(0.12 + 0.18 * a), location: 0.68),
      .init(color: pal.hot.opacity(0.28 + 0.28 * a), location: 0.85),
      .init(color: pal.hot.opacity(0.08), location: 0.97),
      .init(color: .clear, location: 1)
    ])
    blaze.stroke(arcPath(th0, th1, T, radial: 0.88),
                 with: .linearGradient(blazeRamp, startPoint: tips.right, endPoint: tips.left),
                 style: StrokeStyle(lineWidth: 3.8, lineCap: .round))
    let rimRamp = Gradient(stops: [
      .init(color: .clear, location: 0),
      .init(color: pal.core.opacity(0.05), location: 0.35),
      .init(color: pal.core.opacity(0.10 + 0.14 * a), location: 0.70),
      .init(color: pal.core.opacity(0.13 + 0.16 * a), location: 0.84),
      .init(color: .clear, location: 0.92),
      .init(color: .clear, location: 1)
    ])
    light.stroke(arcPath(th0, th1, T, radial: 0.70),
                 with: .linearGradient(rimRamp, startPoint: tips.right, endPoint: tips.left),
                 style: StrokeStyle(lineWidth: 1.0, lineCap: .round))

    // Accretion heat: a loud feed drives the inner edge past white toward
    // blue — hotter really is bluer, and it's the one color the palette
    // itself doesn't own. level² keeps it a loud-moments-only event.
    if phase == .listening && level > 0.05 {
      let heatA = Double(level * level)
      let heat = Gradient(stops: [
        .init(color: .clear, location: 0),
        .init(color: Color(red: 0.82, green: 0.90, blue: 1.0).opacity(0.05 + 0.20 * heatA), location: 0.60),
        .init(color: Color(red: 0.88, green: 0.94, blue: 1.0).opacity(0.10 + 0.26 * heatA), location: 0.82),
        .init(color: .clear, location: 0.93),
        .init(color: .clear, location: 1)
      ])
      light.stroke(arcPath(th0, th1, T, radial: 0.72),
                   with: .linearGradient(heat, startPoint: tips.right, endPoint: tips.left),
                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }
  }

  /// Each knot owns an orbit inside the band, and Kepler sets its pace —
  /// v ∝ r^(−3/2), so the innermost knot laps visibly faster than the
  /// outermost. Differential rotation is what makes a disk read as fluid.
  private var knotRadials: [CGFloat] { [0.74, 0.85, 0.96] }

  /// Where a disk point sits along the tip-to-tip chord (0 = receding right
  /// ansa, 1 = beamed left ansa) — the same field every ribbon gradient
  /// shades against.
  private func chordLocation(_ theta: Double, _ T: CGFloat, radial: CGFloat) -> CGFloat {
    let p = diskPoint(theta, T, radial: radial)
    let tips = planeTips
    let dx = tips.left.x - tips.right.x, dy = tips.left.y - tips.right.y
    let len2 = dx * dx + dy * dy
    guard len2 > 0 else { return 0 }
    return max(0, min(1, ((p.x - tips.right.x) * dx + (p.y - tips.right.y) * dy) / len2))
  }

  /// The band's own along-ribbon luminance at a chord location — mirrors
  /// `ribbonStops`. Knots may never outshine the paint they ride: Doppler
  /// beaming peaks exactly where the left tip melts, and an unchecked knot
  /// there parks a bright pearl on dying haze.
  private func ribbonLuminance(_ loc: CGFloat) -> CGFloat {
    let ramp: [(CGFloat, CGFloat)] = [
      (0, 0), (0.10, 0.02), (0.20, 0.30), (0.40, 0.58),
      (0.62, 0.90), (0.76, 1.0), (0.85, 0.30), (0.92, 0), (1, 0)
    ]
    for i in 1..<ramp.count where loc <= ramp[i].0 {
      let (l0, a0) = ramp[i - 1], (l1, a1) = ramp[i]
      return a0 + (a1 - a0) * ((loc - l0) / max(0.0001, l1 - l0))
    }
    return 0
  }

  private func spotAngle(_ i: Int) -> Double {
    guard !reduceMotion else { return [0.8, 2.9, 4.9][i] }
    let offsets: [Double] = [0, 2.4, 4.4]
    return time * omega * pow(Double(knotRadials[i]), -1.5) + offsets[i]
  }

  private func drawFrontSpots(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    for i in 0..<3 {
      let th = spotAngle(i).truncatingRemainder(dividingBy: 2 * .pi)
      let norm = th < 0 ? th + 2 * .pi : th
      // Front half only, and never the faded tips — a knot past the band's
      // luminous zone reads as a stray dot floating in space.
      guard norm > 0.14 * .pi, norm < 0.86 * .pi else { continue }
      let radial = knotRadials[i]
      let p = diskPoint(norm, T, radial: radial)
      let d = doppler(norm)
      // Beaming brightens the approaching side steeply — receding knots are
      // barely embers (d^2 exaggerates the contrast just past physical).
      let beam = d * d * 0.7
      // a² so quiet knots melt into the ember — a lone pinprick on a faint
      // band reads as a stray dot, not plasma. Ribbon luminance keeps a knot
      // from outshining its paint, and the hard melt window kills it before
      // the beamed tip entirely — d² beaming peaks exactly there and would
      // otherwise buy the pearl back. Both fades double as pop-free entry
      // and exit at 60 fps.
      let loc = chordLocation(norm, T, radial: radial)
      let melt = CGFloat((1 - smoothstep(0.76, 0.84, Double(loc))) * smoothstep(0.05, 0.18, Double(loc)))
      let glowA = a * a * 1.2 * ribbonLuminance(loc) * melt
      // Orbital shear smears each knot along its own orbit — plasma caught
      // in the flow, never a firefly. The streak rides the same parametric
      // curve as the paint and melts to nothing at both ends.
      let dth = 0.11 + 0.10 * Double(level)
      let streak = arcPath(norm - dth, norm + dth, T, radial: radial)
      let streakGrad = Gradient(stops: [
        .init(color: .clear, location: 0),
        .init(color: pal.hot.opacity(0.40 * glowA * beam), location: 0.5),
        .init(color: .clear, location: 1)
      ])
      var soft = light
      soft.addFilter(.blur(radius: 1.2))
      soft.stroke(streak,
                  with: .linearGradient(streakGrad,
                                        startPoint: diskPoint(norm - dth, T, radial: radial),
                                        endPoint: diskPoint(norm + dth, T, radial: radial)),
                  style: StrokeStyle(lineWidth: 2.6 + level * 1.2, lineCap: .round))
      let r = (1.4 + level * 1.2) * (0.7 + 0.4 * d)
      light.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.5, y: p.y - r * 0.5, width: r, height: r)),
                 with: .color(pal.core.opacity(0.75 * glowA * beam)))
    }
  }

  /// Knots on the far side ride the lensed arch itself — the same ribbon
  /// the paint follows, never a private orbit of their own.
  private func drawBackSpots(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    var light = context
    light.blendMode = .plusLighter
    for i in 0..<3 {
      let th = spotAngle(i).truncatingRemainder(dividingBy: 2 * .pi)
      let norm = th < 0 ? th + 2 * .pi : th
      guard norm >= .pi else { continue }
      let p = lensedPoint(norm, T)
      let d = doppler(norm)
      let r = 0.8 + level * 0.4
      light.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.5, y: p.y - r * 0.5, width: r, height: r)),
                 with: .color(pal.core.opacity(0.30 * a * a * 1.15 * d)))
    }
  }

  /// Loud moments tear wisps off the inner disk and spiral them across the
  /// horizon — the hole audibly feeding.
  private func drawInfall(into context: inout GraphicsContext, pal: HolePalette, a: CGFloat, T: CGFloat) {
    guard phase == .listening, a > 0.62 else { return }
    var light = context
    light.blendMode = .plusLighter
    let strength = (a - 0.62) * 2.4
    for k in 0..<3 {
      let thS = (reduceMotion ? 1.4 : time * 1.9) + Double(k) * 2.1
      // Both ends clamp to the front-lower quadrant: wisps feed the ring
      // where the disk already glows, never scratching across the shadow.
      let fromTh = 0.15 * .pi + (thS.truncatingRemainder(dividingBy: 0.7 * .pi)
        + (thS < 0 ? 0.7 * .pi : 0)).truncatingRemainder(dividingBy: 0.7 * .pi)
      let from = diskPoint(fromTh, T, radial: 0.72)
      let toTh = fromTh + 0.65
      let to = CGPoint(x: C.x + rHole * 1.04 * CGFloat(cos(toTh)),
                       y: C.y + rHole * 1.04 * abs(CGFloat(sin(toTh))) * 0.7)
      // A gentle tangential bow — hot matter spiralling in, not a scribble
      // across the shadow's face.
      let control = CGPoint(x: (from.x + to.x) / 2 + (C.y - from.y) * 0.18,
                            y: (from.y + to.y) / 2 + (from.x - C.x) * 0.18)
      var wisp = Path()
      wisp.move(to: from)
      wisp.addQuadCurve(to: to, control: control)
      var soft = light
      soft.addFilter(.blur(radius: 1.0))
      stroke(&soft, wisp, pal.hot.opacity(0.22 * strength), 1.0)
      stroke(&light, wisp, pal.hot.opacity(0.30 * strength), 0.5)
    }
  }

  /// Transcribing's tell: one hot mote orbits the photon ring while the
  /// cooled disk waits — thinking, not flaring.
  private func drawOrbitGlint(into context: inout GraphicsContext, pal: HolePalette, T: CGFloat) {
    let ring = Path(ellipseIn: CGRect(x: C.x - rRing, y: C.y - rRing,
                                      width: rRing * 2, height: rRing * 2))
    var light = context
    light.blendMode = .plusLighter
    guard !reduceMotion else {  // calm mode: a steadier ring, nothing orbits
      light.addFilter(.blur(radius: 1.8))
      light.stroke(ring, with: .color(pal.photon.opacity(0.14)), lineWidth: 2.0)
      return
    }
    let head = time * (2 * .pi / 1.5)
    // The trail lives just behind the seam (locations → 1), because the
    // conic sweep and the head both run clockwise.
    let trail = Gradient(stops: [
      .init(color: pal.photon.opacity(0.50), location: 0),
      .init(color: .clear, location: 0.05),
      .init(color: .clear, location: 0.72),
      .init(color: pal.photon.opacity(0.07), location: 0.85),
      .init(color: pal.photon.opacity(0.26), location: 0.96),
      .init(color: pal.photon.opacity(0.50), location: 1)
    ])
    light.stroke(ring, with: .conicGradient(trail, center: C, angle: .radians(head)), lineWidth: 1.7)
    let hp = CGPoint(x: C.x + rRing * CGFloat(cos(head)), y: C.y + rRing * CGFloat(sin(head)))
    light.fill(Path(ellipseIn: CGRect(x: hp.x - 3, y: hp.y - 3, width: 6, height: 6)),
               with: .radialGradient(Gradient(colors: [pal.core.opacity(0.85), .clear]),
                                     center: hp, startRadius: 0, endRadius: 3))
  }

  /// Landing: the ring exhales once — a champagne bloom and a single glint
  /// lap — then the system settles to a contented ember. No fireworks, no
  /// geometry the physics didn't already own.
  private func drawLanding(into context: inout GraphicsContext, pal: HolePalette, T: CGFloat) {
    let pulse = landingPulse
    let ring = Path(ellipseIn: CGRect(x: C.x - rRing, y: C.y - rRing,
                                      width: rRing * 2, height: rRing * 2))
    var light = context
    light.blendMode = .plusLighter

    if pulse > 0.01 {
      var soft = light
      soft.addFilter(.blur(radius: 2.2))
      soft.stroke(ring, with: .color(pal.photon.opacity(0.42 * pulse)), lineWidth: 3.2)
      let r: CGFloat = 53
      light.fill(
        Path(ellipseIn: CGRect(x: C.x - r, y: C.y - r, width: r * 2, height: r * 2)),
        with: .radialGradient(Gradient(colors: [pal.hot.opacity(0.10 * pulse), .clear]),
                              center: C, startRadius: rHole, endRadius: r))
    }

    guard !reduceMotion else { return }
    let lapT = min(1.0, age / 0.8)
    guard lapT < 1 else { return }
    let ease = 1 - pow(1 - lapT, 3)
    let headRad = Double(T) + .pi + ease * 2 * .pi  // departs the beamed side
    let headFade = 1 - smoothstep(0.85, 1.0, lapT)
    let trail = Gradient(stops: [
      .init(color: pal.photon.opacity(0.80 * headFade), location: 0),
      .init(color: .clear, location: 0.06),
      .init(color: .clear, location: 0.74),
      .init(color: pal.photon.opacity(0.10 * headFade), location: 0.86),
      .init(color: pal.photon.opacity(0.40 * headFade), location: 0.96),
      .init(color: pal.photon.opacity(0.80 * headFade), location: 1)
    ])
    light.stroke(ring, with: .conicGradient(trail, center: C, angle: .radians(headRad)), lineWidth: 1.9)
    let hp = CGPoint(x: C.x + rRing * CGFloat(cos(headRad)), y: C.y + rRing * CGFloat(sin(headRad)))
    light.fill(Path(ellipseIn: CGRect(x: hp.x - 3.5, y: hp.y - 3.5, width: 7, height: 7)),
               with: .radialGradient(Gradient(colors: [pal.core.opacity(0.90 * headFade), .clear]),
                                     center: hp, startRadius: 0, endRadius: 3.5))
  }

  private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }
}
