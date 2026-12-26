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
      return mark()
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

  /// The app icon in one color: a hole with its disk passing in front.
  private static func mark() -> NSImage {
    let image = NSImage(size: size, flipped: false) { rect in
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      let center = CGPoint(x: rect.midX, y: rect.midY)
      let radius: CGFloat = 5.4

      context.setLineWidth(1.9)
      context.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
      context.strokePath()

      // Two shallow curves that meet in a point on either side.
      let disk = CGMutablePath()
      let left = CGPoint(x: center.x - 10.6, y: center.y + 2.5)
      let right = CGPoint(x: center.x + 10.6, y: center.y - 2.5)
      disk.move(to: left)
      disk.addQuadCurve(to: right, control: CGPoint(x: center.x - 0.6, y: center.y - 3.5))
      disk.addQuadCurve(to: left, control: CGPoint(x: center.x + 0.6, y: center.y + 0.3))
      disk.closeSubpath()

      // A gap around the disk keeps it apart from the ring at this size.
      context.saveGState()
      context.setBlendMode(.destinationOut)
      context.addPath(disk)
      context.setLineWidth(2)
      context.setLineJoin(.round)
      context.strokePath()
      context.restoreGState()
      context.addPath(disk)
      context.fillPath()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "vox"
    return image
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

/// Keeps the menu-bar icon in step with the dictation flow. Recording and
/// transcribing redraw about 12 times a second; a tick or an error shows briefly
/// and then gives way to what vox is doing by then.
final class StatusIconController: StatusIcon {
  private weak var button: NSStatusBarButton?
  /// What to show when a tick or an error has had its time.
  private let resting: () -> StatusIconState
  private var timer: Timer?
  private var revert: DispatchWorkItem?
  private var levels: [Float] = []
  private var tick = 0

  var state: StatusIconState = .idle {
    didSet { stateChanged() }
  }

  init(button: NSStatusBarButton?, resting: @escaping () -> StatusIconState = { .idle }) {
    self.button = button
    self.resting = resting
  }

  func note(level: Float) {
    guard state == .recording else { return }
    levels.append(level)
    if levels.count > 24 { levels.removeFirst(levels.count - 24) }
  }

  private func stateChanged() {
    revert?.cancel()
    revert = nil
    switch state {
    case .recording, .transcribing:
      startTimer()
    case .idle:
      stopTimer()
    case .success, .error:
      stopTimer()
      let work = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.state = self.resting()
      }
      revert = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
    draw()
    button?.toolTip = toolTip
  }

  private func startTimer() {
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
      self?.tick += 1
      self?.draw()
    }
    timer.tolerance = 0.02
    // Common modes, so the icon keeps moving while the menu is open.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func stopTimer() {
    timer?.invalidate()
    timer = nil
    levels.removeAll(keepingCapacity: true)
  }

  private func draw() {
    button?.image = StatusItemIcon.image(for: state, levels: levels, tick: tick)
  }

  private var toolTip: String {
    switch state {
    case .idle: return "vox"
    case .recording: return "vox is recording"
    case .transcribing: return "vox is transcribing"
    case .success: return "Text is ready"
    case .error: return "vox had a problem"
    }
  }
}
