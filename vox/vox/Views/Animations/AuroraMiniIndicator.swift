// swift-format-ignore-file
// swiftlint:disable identifier_name
// Compact math-notation drawing code, same conventions as the other art files.

import AppKit
import SwiftUI

// MARK: - Aurora mini indicator (compact pill preview)
//
// The real Aurora lives along the screen edges (AuroraWindow.swift). This
// tiny variant is its pill/menu representation: a miniature horizon with two
// translucent curtains of light waving above it, in the phase palette.

struct AuroraMiniIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
      Canvas { context, size in
        let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
        let level = phase == .listening ? max(0.18, latestLevel(samples)) : 0.45
        let palette = AuroraChoreography.palette(for: phase).map(Color.init(nsColor:))
        let baseY = size.height - 3.5

        drawCurtains(in: &context, size: size, time: time, level: level, palette: palette, baseY: baseY)
        drawHorizon(in: &context, size: size, palette: palette, baseY: baseY)
      }
    }
    .frame(width: 34, height: 24)
    .accessibilityLabel(accessibilityLabel)
  }

  // The curtain math is split out with explicit types: as one closure body it
  // exceeded the Swift 6.2 type-checker's budget (the Pro's toolchain), while
  // Swift 6.3 (the Air's) accepted it.

  /// Two curtains, back then front, each a filled wave down to the horizon.
  private func drawCurtains(
    in context: inout GraphicsContext, size: CGSize, time: Double, level: Double,
    palette: [Color], baseY: Double
  ) {
    let speed: Double = phase == .transcribing ? 2.6 : 1.7
    let errorScale: Double = phase == .error ? 0.45 : 1
    for c in 0..<2 {
      let color = palette[c % max(1, palette.count - 1)]
      let depth: Double = c == 0 ? 5.5 : 7.5
      let amp: Double = (2.2 + level * depth) * errorScale
      let lift: Double = c == 0 ? 1.5 : 0
      let phaseA: Double = Double(c) * 2.1
      let phaseB: Double = Double(c) * 4.4
      let path = curtainPath(width: size.width, baseY: baseY, time: time, speed: speed,
                             amp: amp, lift: lift, phaseA: phaseA, phaseB: phaseB)

      var glow = context
      glow.addFilter(.blur(radius: 1.6))
      glow.fill(path, with: .linearGradient(
        Gradient(colors: [color.opacity(0.10), color.opacity(0.55)]),
        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: baseY)))
    }
  }

  private func curtainPath(
    width: Double, baseY: Double, time: Double, speed: Double,
    amp: Double, lift: Double, phaseA: Double, phaseB: Double
  ) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: 0, y: baseY))
    let steps = 22
    for i in 0...steps {
      let x: Double = width * Double(i) / Double(steps)
      let w: Double = sin(time * speed + x * 0.42 + phaseA)
      let w2: Double = sin(time * speed * 0.6 + x * 0.21 + phaseB)
      let y: Double = baseY - amp * (0.55 + 0.45 * w * w2) - lift
      path.addLine(to: CGPoint(x: x, y: y))
    }
    path.addLine(to: CGPoint(x: width, y: baseY))
    path.closeSubpath()
    return path
  }

  /// The lit horizon line the curtains stand on.
  private func drawHorizon(
    in context: inout GraphicsContext, size: CGSize, palette: [Color], baseY: Double
  ) {
    guard let horizon = palette.last else { return }
    var line = Path()
    line.move(to: CGPoint(x: 1, y: baseY))
    line.addLine(to: CGPoint(x: size.width - 1, y: baseY))
    var glow = context
    glow.addFilter(.blur(radius: 1.2))
    glow.stroke(line, with: .color(horizon.opacity(0.8)), lineWidth: 1.6)
    context.stroke(line, with: .color(.white.opacity(0.75)), lineWidth: 0.7)
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return "Recording — Aurora listening"
    case .transcribing: return "Transcribing — Aurora"
    case .success: return "Copied — Aurora"
    case .error: return "Error — Aurora"
    }
  }
}
