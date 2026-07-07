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

        // Two curtains, back then front, each a filled wave down to the horizon.
        for c in 0..<2 {
          let color = palette[c % max(1, palette.count - 1)]
          let amp = (2.2 + level * (c == 0 ? 5.5 : 7.5)) * (phase == .error ? 0.45 : 1)
          let speed = phase == .transcribing ? 2.6 : 1.7
          var path = Path()
          path.move(to: CGPoint(x: 0, y: baseY))
          let steps = 22
          for i in 0...steps {
            let x = size.width * CGFloat(i) / CGFloat(steps)
            let w = sin(time * speed + Double(x) * 0.42 + Double(c) * 2.1)
            let w2 = sin(time * speed * 0.6 + Double(x) * 0.21 + Double(c) * 4.4)
            let y = baseY - amp * CGFloat(0.55 + 0.45 * w * w2) - CGFloat(c == 0 ? 1.5 : 0)
            path.addLine(to: CGPoint(x: x, y: y))
          }
          path.addLine(to: CGPoint(x: size.width, y: baseY))
          path.closeSubpath()

          var glow = context
          glow.addFilter(.blur(radius: 1.6))
          glow.fill(path, with: .linearGradient(
            Gradient(colors: [color.opacity(0.10), color.opacity(0.55)]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: baseY)))
        }

        // The lit horizon line the curtains stand on.
        if let horizon = palette.last {
          var line = Path()
          line.move(to: CGPoint(x: 1, y: baseY))
          line.addLine(to: CGPoint(x: size.width - 1, y: baseY))
          var glow = context
          glow.addFilter(.blur(radius: 1.2))
          glow.stroke(line, with: .color(horizon.opacity(0.8)), lineWidth: 1.6)
          context.stroke(line, with: .color(.white.opacity(0.75)), lineWidth: 0.7)
        }
      }
    }
    .frame(width: 34, height: 24)
    .accessibilityLabel(accessibilityLabel)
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
