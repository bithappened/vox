// swift-format-ignore-file
// swiftlint:disable identifier_name
// Render-loop plumbing for the Foxfire engine; shares its compact math conventions
// (w/h buffer dims, lv/ph state snapshots, one-line lock sections).

import AppKit

// MARK: - Foxfire view (layer-backed, own render loop)
//
// Hosts a `FoxfireEngine` and drives it at ~60fps on a background queue, pushing
// each rendered frame to the layer's contents on the main thread. The engine
// renders at a capped internal resolution and the layer scales it to fill the
// screen — the glow is soft, so this is imperceptible and keeps full-screen
// rendering cheap.

final class FoxfireView: NSView {
  private var engine: FoxfireEngine?
  private let renderQueue = DispatchQueue(label: "vox.foxfire.render", qos: .userInitiated)
  private var timer: DispatchSourceTimer?

  private let stateLock = NSLock()
  private var level: CGFloat = 0
  private var phase: IndicatorPhase = .listening
  private var pixelSize: (w: Int, h: Int) = (0, 0)

  /// Largest internal buffer dimension; the layer upscales to the display.
  private let maxBufferDimension: CGFloat = 1440

  /// Foxfire's bioluminescence only reads on a dark field, so the overlay lays
  /// down its own near-black veil behind the light. The desktop ghosts faintly
  /// through (alpha < 1) so it reads as an overlay, not a blackout. Without this
  /// the faint scaffold turns into grey scribbles over light desktops.
  static let veilColor = CGColor(red: 0.012, green: 0.020, blue: 0.016, alpha: 0.92)

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.contentsGravity = .resize
    layer?.isOpaque = false
    layer?.backgroundColor = Self.veilColor
    layerContentsRedrawPolicy = .never
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  // MARK: Public API

  func setLevel(_ value: Float) {
    stateLock.lock(); level = CGFloat(max(0, min(1, value))); stateLock.unlock()
  }

  func setPhase(_ value: IndicatorPhase) {
    stateLock.lock(); phase = value; stateLock.unlock()
  }

  func start(phase: IndicatorPhase) {
    setPhase(phase)
    computePixelSize()
    guard timer == nil else { return }
    let t = DispatchSource.makeTimerSource(queue: renderQueue)
    t.schedule(deadline: .now(), repeating: 1.0 / 60.0, leeway: .milliseconds(2))
    t.setEventHandler { [weak self] in self?.renderTick() }
    timer = t
    t.resume()
  }

  func stop() {
    timer?.cancel()
    timer = nil
    renderQueue.async { [weak self] in self?.engine = nil }
  }

  // MARK: Internals

  private func computePixelSize() {
    let w = max(64, bounds.width), h = max(64, bounds.height)
    let s = min(1, maxBufferDimension / max(w, h))
    pixelSize = (Int(w * s), Int(h * s))
  }

  private func renderTick() {
    let size = pixelSize
    guard size.w > 0, size.h > 0 else { return }
    if engine == nil || engine?.width != size.w || engine?.height != size.h {
      engine = FoxfireEngine(width: size.w, height: size.h, transparent: true)
    }
    stateLock.lock(); let lv = level, ph = phase; stateLock.unlock()
    engine?.tick(level: lv, phase: ph)
    let image = engine?.image
    DispatchQueue.main.async { [weak self] in self?.layer?.contents = image }
  }
}

// MARK: - Window controller

/// Presents Foxfire full-screen on the active display. Re-created each session
/// so it follows wherever you're working, rather than blanketing every screen.
final class FoxfireWindowController: NSObject {
  private var panel: NSPanel?
  private var view: FoxfireView?
  private var isShowing = false
  private var screenObserver: NSObjectProtocol?
  private var hideWorkItem: DispatchWorkItem?

  override init() {
    super.init()
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.rebuildForCurrentScreens() }
  }

  deinit {
    if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
  }

  // MARK: Public API

  func show(phase: IndicatorPhase = .listening) {
    hideWorkItem?.cancel(); hideWorkItem = nil
    isShowing = true
    ensurePanel()
    guard let panel, let view else { return }
    view.start(phase: phase)
    panel.orderFrontRegardless()
    animate(panel: panel, alpha: 1, duration: 0.26)
  }

  func hide() {
    hideWorkItem?.cancel(); hideWorkItem = nil
    guard isShowing || panel != nil else { return }
    isShowing = false
    guard let panel else { return }
    animate(panel: panel, alpha: 0, duration: 0.30) { [weak self] in
      guard let self, !self.isShowing else { return }
      panel.orderOut(nil)
      self.view?.stop()
      // Release so the next recording re-targets the active display.
      if self.panel === panel { self.panel = nil; self.view = nil }
    }
  }

  func hide(after delay: TimeInterval) {
    hideWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.hide() }
    hideWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  func setPhase(_ phase: IndicatorPhase) {
    guard isShowing else { show(phase: phase); return }
    hideWorkItem?.cancel(); hideWorkItem = nil
    view?.setPhase(phase)
  }

  func update(level: Float) {
    guard isShowing else { return }
    view?.setLevel(level)
  }

  // MARK: Internals

  private func ensurePanel() {
    guard panel == nil else { return }
    guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
    panel = makePanel(for: screen)
  }

  private func rebuildForCurrentScreens() {
    view?.stop()
    panel?.orderOut(nil)
    panel = nil
    view = nil
    guard isShowing else { return }
    ensurePanel()
    guard let panel, let view else { return }
    view.start(phase: .listening)
    panel.alphaValue = 1
    panel.orderFrontRegardless()
  }

  private func makePanel(for screen: NSScreen) -> NSPanel {
    // `screen:` makes `contentRect` screen-local, so use a zero origin and pin
    // the global frame explicitly (see the original Voice Wave fix).
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: screen.frame.size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false, screen: screen
    )
    panel.isFloatingPanel = true
    panel.level = .statusBar
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.alphaValue = 0

    let foxfire = FoxfireView(frame: NSRect(origin: .zero, size: screen.frame.size))
    foxfire.autoresizingMask = [.width, .height]
    panel.contentView = foxfire
    self.view = foxfire

    panel.setFrame(screen.frame, display: false)
    return panel
  }

  private func animate(panel: NSPanel, alpha: CGFloat, duration: TimeInterval, completion: (() -> Void)? = nil) {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      panel.alphaValue = alpha
      completion?()
      return
    }
    NSAnimationContext.runAnimationGroup({ ctx in
      ctx.duration = duration
      ctx.timingFunction = CAMediaTimingFunction(name: alpha > panel.alphaValue ? .easeOut : .easeIn)
      panel.animator().alphaValue = alpha
    }, completionHandler: completion)
  }
}
