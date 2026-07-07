// swift-format-ignore-file
// swiftlint:disable identifier_name
// Hand-drawn instrument rendering: compact math notation and dense drawing
// statements are deliberate — authored like art directions, same as Rover.

import AppKit
import SwiftUI

// MARK: - Needle physics (pure, testable)
//
// The needle is a driven, underdamped spring. Because the drive signal is the
// recent sample history (already carried by the view), the response can be
// computed statelessly each frame as a convolution with the spring's impulse
// response — real overshoot and ring on transients, no integration state.

enum VUNeedleMath {
  /// Natural frequency (rad/s) and damping ratio of the live needle. Real VU
  /// ballistics ring near 300 ms — and anything much faster than ~11 rad/s
  /// can't be honestly reconstructed from the recorder's 20 Hz level feed.
  static let omega: Double = 11.0
  static let zeta: Double = 0.34
  static var omegaD: Double { omega * (1 - zeta * zeta).squareRoot() }

  /// Impulse-response weight at lag `tau`, normalized so a constant input of
  /// 1 settles the needle at 1 (weights × sampleInterval sum to ~1).
  static func weight(atLag tau: Double, calm: Bool = false) -> Double {
    guard tau >= 0 else { return 0 }
    let w0 = calm ? 7.0 : omega
    let z = calm ? 1.0 : zeta
    if z >= 1 {  // critically damped (Reduce Motion): w0²·τ·e^(−w0 τ)
      return w0 * w0 * tau * exp(-w0 * tau)
    }
    let wd = w0 * (1 - z * z).squareRoot()
    return (w0 * w0 / wd) * exp(-z * w0 * tau) * sin(wd * tau)
  }

  /// Needle position for a sample history — convolution over the last second.
  static func needle(samples: [AudioSample], now: TimeInterval, calm: Bool = false) -> Double {
    var value = 0.0
    var lastTime: TimeInterval?
    for sample in samples {
      let tau = now - sample.time
      guard tau >= 0, tau < 1.0 else { continue }
      // Integrate with each sample's actual spacing so irregular delivery
      // doesn't change the settling level.
      let dt = lastTime.map { min(0.1, sample.time - $0) } ?? 0.05
      lastTime = sample.time
      value += Double(max(0, min(1, sample.level))) * weight(atLag: tau, calm: calm) * dt
    }
    return max(0, min(1.25, value))  // slight over-travel available for slams
  }

  /// Analytic unit step response — used by phases with no live microphone
  /// (success slams to the top, error falls to silence) driven by view age.
  static func stepResponse(_ t: Double, calm: Bool = false) -> Double {
    guard t > 0 else { return 0 }
    let w0 = calm ? 7.0 : omega
    let z = calm ? 1.0 : zeta
    if z >= 1 { return 1 - exp(-w0 * t) * (1 + w0 * t) }
    let wd = w0 * (1 - z * z).squareRoot()
    return 1 - exp(-z * w0 * t) * (cos(wd * t) + z * w0 / wd * sin(wd * t))
  }
}

// MARK: - VU Deck (app wrapper)

struct VUMeterIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  var scale: CGFloat = 1

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var appearTime = Date().timeIntervalSinceReferenceDate

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
      let now = timeline.date.timeIntervalSinceReferenceDate
      VUMeterContent(
        time: now,
        samples: samples,
        phase: phase,
        age: now - appearTime,
        reduceMotion: reduceMotion,
        scale: scale
      )
    }
    .frame(width: VUMeterContent.designSize.width * scale,
           height: VUMeterContent.designSize.height * scale)
    .accessibilityLabel(accessibilityLabel)
    .onAppear { appearTime = Date().timeIntervalSinceReferenceDate }
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return "Recording — VU meter riding your voice"
    case .transcribing: return "Transcribing — VU meter processing"
    case .success: return "Copied — VU meter"
    case .error: return "Error — VU meter"
    }
  }
}

// MARK: - VU Deck (pure content)

struct VUMeterContent: View {
  var time: TimeInterval
  var samples: [AudioSample]
  var phase: IndicatorPhase
  var age: TimeInterval
  var reduceMotion: Bool = false
  var scale: CGFloat = 1

  static let characterSize = CGSize(width: 172, height: 106)
  static let designSize = CGSize(width: characterSize.width,
                                 height: characterSize.height + 12)

  // Instrument geometry (design space).
  private let pivot = CGPoint(x: 86, y: 96)
  private let needleR: CGFloat = 66
  private let arcR: CGFloat = 56
  /// Needle sweep: −20 dB … +3 dB across ±43°, zero-VU two thirds in.
  private let angMin: CGFloat = -43 * .pi / 180
  private let angMax: CGFloat = 43 * .pi / 180

  var body: some View {
    Canvas { context, size in
      render(into: &context, size: size)
    }
    .frame(width: Self.designSize.width * scale, height: Self.designSize.height * scale)
  }

  // MARK: Palette

  private var lampColor: Color {
    switch phase {
    case .listening: return Color(red: 1.0, green: 0.30, blue: 0.22)
    case .transcribing: return Color(red: 1.0, green: 0.72, blue: 0.25)
    case .success: return Color(red: 0.35, green: 0.88, blue: 0.45)
    case .error: return Color(red: 1.0, green: 0.30, blue: 0.22)
    }
  }

  private var lampLabel: String {
    switch phase {
    case .listening: return "REC"
    case .transcribing: return "PROC"
    case .success: return "DONE"
    case .error: return "ERR"
    }
  }

  // MARK: Needle position

  /// 0…1 across the dial (0 = −20 dB rest, 1 = +3 dB pin).
  private var needleValue: Double {
    switch phase {
    case .listening:
      return VUNeedleMath.needle(samples: samples, now: time, calm: reduceMotion)
    case .transcribing:
      // Gentle mechanical idle around −7 VU — the deck is working.
      let sway = reduceMotion ? 0 : sin(time * 2.1) * 0.045 + sin(time * 3.7) * 0.02
      return 0.55 + sway
    case .success:
      // Slam to the top with real spring overshoot, then hold proudly.
      return VUNeedleMath.stepResponse(age, calm: reduceMotion) * 0.94
    case .error:
      // Power dies: fall from mid-scale to rest.
      return 0.45 * (1 - VUNeedleMath.stepResponse(age, calm: reduceMotion))
    }
  }

  private var liveLevel: CGFloat {
    guard phase == .listening else { return phase == .success ? 0.7 : 0.25 }
    return latestLevel(samples)
  }

  private var peaked: Bool {
    guard phase == .listening else { return false }
    return samples.contains { time - $0.time < 0.6 && $0.level > 0.9 }
  }

  // MARK: Orchestration

  private func render(into context: inout GraphicsContext, size canvasSize: CGSize) {
    let fit = min(canvasSize.width / Self.designSize.width,
                  canvasSize.height / Self.designSize.height)
    context.scaleBy(x: fit, y: fit)

    drawBody(into: &context)
    drawFace(into: &context)
    drawScale(into: &context)
    drawNeedle(into: &context)
    drawTrim(into: &context)
  }

  // MARK: Chassis

  private func drawBody(into context: inout GraphicsContext) {
    let body = CGRect(x: 1, y: 1, width: 170, height: 104)
    let shape = Path(roundedRect: body, cornerRadius: 14, style: .continuous)
    // Grounding shadow, tight and cheap (one blur, small).
    var shadow = context
    shadow.addFilter(.blur(radius: 2.2))
    shadow.fill(Path(roundedRect: body.offsetBy(dx: 0, dy: 2.5), cornerRadius: 14, style: .continuous),
                with: .color(.black.opacity(0.30)))
    context.fill(shape, with: .linearGradient(
      Gradient(colors: [Color(red: 0.30, green: 0.25, blue: 0.20),
                        Color(red: 0.16, green: 0.13, blue: 0.11)]),
      startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 105)))
    // Bevel: light kisses the top edge, the bottom sits in its own shade.
    context.stroke(shape, with: .linearGradient(
      Gradient(colors: [Color.white.opacity(0.35), Color.black.opacity(0.35)]),
      startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 105)), lineWidth: 1.2)
  }

  private func drawFace(into context: inout GraphicsContext) {
    let face = CGRect(x: 9, y: 9, width: 154, height: 74)
    let shape = Path(roundedRect: face, cornerRadius: 9, style: .continuous)
    // Warm cream face; the backlight breathes with the voice.
    let glow = 0.10 + 0.28 * Double(liveLevel)
    let cream = Color(red: 0.95, green: 0.90, blue: 0.78)
    let lit = Color(red: 1.0, green: 0.84, blue: 0.52)
    context.fill(shape, with: .linearGradient(
      Gradient(colors: [cream, cream.opacity(1)]),
      startPoint: CGPoint(x: 0, y: 9), endPoint: CGPoint(x: 0, y: 83)))
    context.fill(shape, with: .radialGradient(
      Gradient(colors: [lit.opacity(glow), .clear]),
      center: CGPoint(x: 86, y: 78), startRadius: 6, endRadius: 85))
    if phase == .error {
      context.fill(shape, with: .color(Color(red: 0.55, green: 0.10, blue: 0.08).opacity(0.12)))
    }
    // Inset shade under the bezel lip.
    context.stroke(shape, with: .color(.black.opacity(0.28)), lineWidth: 1.0)
  }

  private func angle(for value: Double) -> CGFloat {
    angMin + (angMax - angMin) * CGFloat(max(0, min(1.08, value)))
  }

  private func dialPoint(_ ang: CGFloat, _ r: CGFloat) -> CGPoint {
    CGPoint(x: pivot.x + sin(ang) * r, y: pivot.y - cos(ang) * r)
  }

  private func drawScale(into context: inout GraphicsContext) {
    let ink = Color(red: 0.24, green: 0.19, blue: 0.15)
    let red = Color(red: 0.80, green: 0.20, blue: 0.14)

    // The red zone: 0 VU (value 0.87 ≈ where 0 dB sits) to the end stop.
    var redArc = Path()
    redArc.addArc(center: pivot, radius: arcR,
                  startAngle: .radians(Double(angle(for: 0.87)) - .pi / 2),
                  endAngle: .radians(Double(angMax) - .pi / 2), clockwise: false)
    context.stroke(redArc, with: .color(red.opacity(0.85)),
                   style: StrokeStyle(lineWidth: 3.4, lineCap: .butt))
    // Main arc.
    var arc = Path()
    arc.addArc(center: pivot, radius: arcR,
               startAngle: .radians(Double(angMin) - .pi / 2),
               endAngle: .radians(Double(angle(for: 0.87)) - .pi / 2), clockwise: false)
    context.stroke(arc, with: .color(ink.opacity(0.85)),
                   style: StrokeStyle(lineWidth: 1.4, lineCap: .butt))

    // Ticks + figures, the analog liturgy: −20 −10 −5 0 +3.
    struct Mark { let value: Double; let label: String; let major: Bool }
    let marks = [
      Mark(value: 0.0, label: "20", major: true), Mark(value: 0.28, label: "10", major: true),
      Mark(value: 0.52, label: "5", major: true), Mark(value: 0.70, label: "3", major: false),
      Mark(value: 0.87, label: "0", major: true), Mark(value: 1.0, label: "+3", major: true)
    ]
    for mark in marks {
      let a = angle(for: mark.value)
      let inR = arcR - (mark.major ? 7 : 4.5)
      var tick = Path()
      tick.move(to: dialPoint(a, inR))
      tick.addLine(to: dialPoint(a, arcR - 0.5))
      let isRed = mark.value >= 0.87 && mark.value > 0.86
      context.stroke(tick, with: .color((isRed ? red : ink).opacity(0.9)),
                     lineWidth: mark.major ? 1.3 : 0.8)
      if mark.major {
        let labelPos = dialPoint(a, arcR - 13)
        context.draw(
          Text(mark.label).font(.system(size: 7.5, weight: .semibold, design: .serif))
            .foregroundColor((isRed ? red : ink).opacity(0.95)),
          at: labelPos)
      }
    }

    context.draw(
      Text("VU").font(.system(size: 12, weight: .bold, design: .serif))
        .foregroundColor(ink.opacity(0.92)),
      at: CGPoint(x: 86, y: 70))
  }

  private func drawNeedle(into context: inout GraphicsContext) {
    let a = angle(for: needleValue)
    let tip = dialPoint(a, needleR)
    let base = dialPoint(a, 6)
    let side = CGPoint(x: cos(a) * 1.4, y: sin(a) * 1.4)

    // Soft cast shadow first — offset, one small blur.
    var shadow = context
    shadow.addFilter(.blur(radius: 1.1))
    var shadowPath = Path()
    shadowPath.move(to: CGPoint(x: base.x - side.x + 1.2, y: base.y - side.y + 2.0))
    shadowPath.addLine(to: CGPoint(x: tip.x + 1.2, y: tip.y + 2.0))
    shadowPath.addLine(to: CGPoint(x: base.x + side.x + 1.2, y: base.y + side.y + 2.0))
    shadowPath.closeSubpath()
    shadow.fill(shadowPath, with: .color(.black.opacity(0.30)))

    var needle = Path()
    needle.move(to: CGPoint(x: base.x - side.x, y: base.y - side.y))
    needle.addLine(to: tip)
    needle.addLine(to: CGPoint(x: base.x + side.x, y: base.y + side.y))
    needle.closeSubpath()
    context.fill(needle, with: .linearGradient(
      Gradient(colors: [Color(red: 0.55, green: 0.14, blue: 0.11),
                        Color(red: 0.30, green: 0.07, blue: 0.06)]),
      startPoint: base, endPoint: tip))

    // Pivot boss: dark screw with a specular bite.
    context.fill(Path(ellipseIn: CGRect(x: pivot.x - 5, y: pivot.y - 5, width: 10, height: 10)),
                 with: .color(Color(red: 0.13, green: 0.11, blue: 0.09)))
    context.fill(Path(ellipseIn: CGRect(x: pivot.x - 2.2, y: pivot.y - 3.6, width: 3.4, height: 2.6)),
                 with: .color(.white.opacity(0.22)))
  }

  private func drawTrim(into context: inout GraphicsContext) {
    // Lamps live on the chassis, under the face.
    let breathing = reduceMotion ? 0.75 : (0.62 + 0.38 * (sin(time * 2.6) + 1) / 2)
    let recAlpha: Double = {
      switch phase {
      case .listening: return breathing
      case .transcribing: return reduceMotion ? 0.8 : (0.35 + 0.65 * ((sin(time * 5.0) + 1) / 2))
      case .success: return 1.0
      case .error: return 1.0
      }
    }()

    drawLamp(into: &context, at: CGPoint(x: 26, y: 94), color: lampColor,
             on: recAlpha, label: lampLabel)
    drawLamp(into: &context, at: CGPoint(x: 146, y: 94),
             color: Color(red: 1.0, green: 0.70, blue: 0.22),
             on: peaked ? 1.0 : 0.10, label: "PEAK")
  }

  private func drawLamp(into context: inout GraphicsContext, at p: CGPoint,
                        color: Color, on: Double, label: String) {
    // Halo only when lit — additive over the dark chassis, cheap.
    if on > 0.3 {
      var halo = context
      halo.addFilter(.blur(radius: 2.4))
      halo.fill(Path(ellipseIn: CGRect(x: p.x - 6.5, y: p.y - 6.5, width: 13, height: 13)),
                with: .color(color.opacity(0.55 * on)))
    }
    context.fill(Path(ellipseIn: CGRect(x: p.x - 3.4, y: p.y - 3.4, width: 6.8, height: 6.8)),
                 with: .color(Color(red: 0.10, green: 0.08, blue: 0.07)))
    context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                 with: .color(color.opacity(0.25 + 0.75 * on)))
    context.fill(Path(ellipseIn: CGRect(x: p.x - 1.2, y: p.y - 1.9, width: 1.8, height: 1.4)),
                 with: .color(.white.opacity(0.5 * on)))
    context.draw(
      Text(label).font(.system(size: 6.5, weight: .bold, design: .rounded))
        .foregroundColor(Color(red: 0.78, green: 0.70, blue: 0.58).opacity(0.9)),
      at: CGPoint(x: p.x + (label == "PEAK" ? -19 : 19), y: p.y))
  }
}
