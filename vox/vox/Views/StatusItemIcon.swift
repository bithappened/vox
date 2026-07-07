import AppKit

// MARK: - Status-item icon rendering
//
// Pure drawing for the menu-bar icon's states. The recording waveform renders
// recent audio levels at ~12 fps via AppDelegate's icon timer; everything here
// is stateless so it stays unit-testable.

enum StatusIconState: Equatable {
  case idle
  case recording
  case transcribing
  case success
  case error
}

enum StatusItemIcon {
  static let size = NSSize(width: 22, height: 16)

  /// The image for a state. `levels` feeds the recording waveform (newest
  /// last); `tick` advances the transcribing pulse.
  static func image(for state: StatusIconState, levels: [Float], tick: Int) -> NSImage {
    switch state {
    case .idle:
      return symbol("mic.fill")
    case .success:
      return symbol("checkmark.circle.fill")
    case .error:
      return symbol("exclamationmark.circle.fill")
    case .recording:
      return waveform(levels: levels)
    case .transcribing:
      return ellipsis(tick: tick)
    }
  }

  private static func symbol(_ name: String) -> NSImage {
    let image =
      NSImage(systemSymbolName: name, accessibilityDescription: "vox") ?? NSImage(size: size)
    image.isTemplate = true
    return image
  }

  /// Five red bars tracking the most recent levels — the glanceable
  /// "vox is listening" signal. Deliberately non-template: red reads as
  /// "recording" on both light and dark menu bars.
  private static func waveform(levels: [Float]) -> NSImage {
    let image = NSImage(size: size, flipped: false) { rect in
      let barCount = 5
      let barWidth: CGFloat = 2.6
      let gap = (rect.width - CGFloat(barCount) * barWidth) / CGFloat(barCount + 1)
      for barIndex in 0..<barCount {
        // Newest level drives the rightmost bar; step back ~150 ms per bar.
        let sampleIndex = levels.count - 1 - (barCount - 1 - barIndex) * 3
        let level =
          sampleIndex >= 0 && sampleIndex < levels.count ? CGFloat(levels[sampleIndex]) : 0
        let height = max(3, 3 + level * (rect.height - 4))
        let originX = gap + CGFloat(barIndex) * (barWidth + gap)
        let bar = NSRect(
          x: originX, y: (rect.height - height) / 2, width: barWidth, height: height)
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: bar, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
      }
      return true
    }
    image.isTemplate = false
    return image
  }

  /// Three pulsing dots — "thinking". Drawn as a template (alpha becomes tint
  /// intensity) so the menu bar adapts it to light and dark.
  private static func ellipsis(tick: Int) -> NSImage {
    let image = NSImage(size: size, flipped: false) { rect in
      let dotCount = 3
      let radius: CGFloat = 2.2
      let gap = (rect.width - CGFloat(dotCount) * radius * 2) / CGFloat(dotCount + 1)
      for dotIndex in 0..<dotCount {
        let phase = Double(tick) * 0.35 - Double(dotIndex) * 0.9
        let alpha = 0.25 + 0.75 * (sin(phase) + 1) / 2
        let centerX = gap + CGFloat(dotIndex) * (radius * 2 + gap) + radius
        NSColor.black.withAlphaComponent(alpha).setFill()
        let dot = NSRect(
          x: centerX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2)
        NSBezierPath(ovalIn: dot).fill()
      }
      return true
    }
    image.isTemplate = true
    return image
  }
}
