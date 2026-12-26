import AppKit

/// Store the center of the artwork, since both the panel and its invisible
/// caption margins can change width when the user switches styles.
struct IndicatorPlacement: Codable, Equatable {
  let display: UInt32
  let xFraction: CGFloat
  let yFraction: CGFloat

  init(center: CGPoint, visibleFrame: CGRect, display: UInt32) {
    self.display = display
    xFraction = (center.x - visibleFrame.minX) / max(1, visibleFrame.width)
    yFraction = (center.y - visibleFrame.minY) / max(1, visibleFrame.height)
  }

  func origin(in area: CGRect, stage: StageLayout) -> CGPoint {
    let xCenter = area.minX + area.width * xFraction
    let yCenter = area.minY + area.height * yFraction
    let xOffset = stage.figure.midX
    let yOffset = stage.size.height - stage.figure.midY
    let left = area.minX + StageLayout.padding - stage.figure.minX
    let right = area.maxX - StageLayout.padding - stage.figure.maxX
    return CGPoint(
      x: min(max(left, xCenter - xOffset), right),
      y: min(max(area.minY, yCenter - yOffset), area.maxY - stage.size.height))
  }
}

extension NSScreen {
  var indicatorDisplayID: UInt32 {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
}

extension NSWindow {
  /// AppKit can keep a pending animation until its display wakes.
  var displayIsAsleep: Bool {
    guard let target = screen ?? NSScreen.main else { return true }
    return CGDisplayIsAsleep(target.indicatorDisplayID) != 0
  }
}

/// A nonactivating panel lets the user move a dictation without taking
/// keyboard focus away from the document that will receive the text.
final class IndicatorPanel: NSPanel {
  var onDrop: ((NSPoint) -> Void)?
  private var start: (mouse: NSPoint, origin: NSPoint)?
  private var moved = false

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  override func sendEvent(_ event: NSEvent) {
    guard !ignoresMouseEvents else {
      start = nil
      return super.sendEvent(event)
    }
    switch event.type {
    case .leftMouseDown:
      start = (convertPoint(toScreen: event.locationInWindow), frame.origin)
      moved = false
    case .leftMouseDragged:
      guard let start else { return }
      let mouse = convertPoint(toScreen: event.locationInWindow)
      let delta = CGPoint(x: mouse.x - start.mouse.x, y: mouse.y - start.mouse.y)
      guard moved || hypot(delta.x, delta.y) > 2 else { return }
      moved = true
      setFrameOrigin(CGPoint(x: start.origin.x + delta.x, y: start.origin.y + delta.y))
    case .leftMouseUp:
      if start != nil && moved { onDrop?(convertPoint(toScreen: event.locationInWindow)) }
      start = nil
      moved = false
    default:
      super.sendEvent(event)
    }
  }
}
