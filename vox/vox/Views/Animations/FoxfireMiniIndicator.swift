// swift-format-ignore-file
// swiftlint:disable identifier_name
// Compact math-notation drawing code, same conventions as Foxfire.swift.

import AppKit
import SwiftUI

// MARK: - Foxfire mini indicator (compact pill preview)
//
// The real Foxfire experience is the full-screen network (FoxfireWindow.swift),
// which takes over the screen and hides the status pill. This tiny variant only
// exists so the style has a pill/menu representation — a few drifting glints in
// the Foxfire palette.

struct FoxfireMiniIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
      Canvas { context, size in
        let time = timeline.date.timeIntervalSinceReferenceDate
        let level = phase == .listening ? max(0.12, latestLevel(samples)) : 0.4
        let pal = palette
        let n = 4
        for i in 0..<n {
          let t = (sin(time * 1.4 + Double(i) * 1.7) + 1) / 2
          let x = size.width * (0.16 + 0.68 * CGFloat(i) / CGFloat(n - 1))
          let y = size.height * (0.5 + CGFloat(sin(time * 2.0 + Double(i))) * 0.22 * (0.4 + level))
          let r = 1.4 + CGFloat(t) * (1.6 + level * 2.0)
          var glow = context
          glow.addFilter(.blur(radius: 2.4))
          glow.fill(Path(ellipseIn: CGRect(x: x - r * 2, y: y - r * 2, width: r * 4, height: r * 4)),
                    with: .color(pal[i % pal.count].opacity(0.5)))
          context.fill(Path(ellipseIn: CGRect(x: x - r * 0.5, y: y - r * 0.5, width: r, height: r)),
                       with: .color(.white.opacity(0.9)))
        }
      }
    }
    .frame(width: 34, height: 24)
    .accessibilityLabel("Foxfire")
  }

  private var palette: [Color] {
    switch phase {
    case .listening: return [Color(red: 0.42, green: 1.0, blue: 0.62), Color(red: 1.0, green: 0.84, blue: 0.46)]
    case .transcribing: return [Color(red: 0.50, green: 0.88, blue: 1.0), Color(red: 0.55, green: 1.0, blue: 0.78)]
    case .success: return [Color(red: 0.40, green: 1.0, blue: 0.60), Color(red: 1.0, green: 0.95, blue: 0.6)]
    case .error: return [Color(red: 1.0, green: 0.62, blue: 0.30), Color(red: 1.0, green: 0.42, blue: 0.24)]
    }
  }
}
