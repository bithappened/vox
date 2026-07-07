// swift-format-ignore-file
// swiftlint:disable identifier_name
// Layer plumbing for the Aurora ambient style; shares the animation files'
// compact conventions (short geometry names, one-line layer configuration).

import AppKit
import QuartzCore

// MARK: - Aurora view (pure Core Animation)
//
// Builds the choreography from Aurora.swift into a stack of gradient layers.
// Idle motion (drift, breathing) is repeating CAAnimations that run entirely
// on the render server — vsynced and GPU-composited, with zero per-frame CPU.
// Voice and phase arrive as sparse events and retarget the model through
// short CATransactions, so the light glides between states instead of
// stepping. Each lobe is a reactive container (voice: opacity + height)
// holding an autonomous gradient (idle drift + breathing) — two hands that
// never fight over the same property.

final class AuroraView: NSView {

  private struct LobeLayers {
    let container: CALayer
    let gradient: CAGradientLayer
    let spec: AuroraChoreography.Lobe
  }

  private var lobes: [LobeLayers] = []
  private var horizonSoft = CAGradientLayer()
  private var horizonCore = CAGradientLayer()
  private var builtSize: CGSize = .zero
  private var phase: IndicatorPhase = .listening
  private var energy: CGFloat = 0
  private var reduceMotion = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  // MARK: Public API

  func start(phase: IndicatorPhase) {
    reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let firstBuild = lobes.isEmpty || builtSize != bounds.size
    buildIfNeeded()
    // Only a fresh build snaps into place; a re-show glides like setPhase.
    apply(phase: phase, initial: firstBuild)
  }

  func stop() {
    for lobe in lobes {
      lobe.gradient.removeAllAnimations()
      lobe.container.removeAllAnimations()
    }
    horizonCore.removeAllAnimations()
  }

  func setPhase(_ newPhase: IndicatorPhase) {
    guard newPhase != phase else { return }
    apply(phase: newPhase, initial: false)
  }

  func setLevel(_ value: Float) {
    // The recorder reports ~20 Hz; a fast attack keeps speech onsets visible
    // while the slow decay lets the curtain settle rather than flicker.
    let lv = CGFloat(max(0, min(1, value)))
    energy += (lv - energy) * (lv > energy ? 0.5 : 0.14)
    guard phase == .listening else { return }
    retarget(duration: reduceMotion ? 0.30 : 0.14)
  }

  // MARK: Build

  private func buildIfNeeded() {
    guard let root = layer else { return }
    if builtSize == bounds.size && !lobes.isEmpty { return }
    builtSize = bounds.size
    root.sublayers?.forEach { $0.removeFromSuperlayer() }
    lobes = []

    let size = bounds.size

    // Horizon line — a defined lit edge under the curtains, soft over sharp.
    for (line, height) in [(horizonSoft, size.height * 0.12), (horizonCore, CGFloat(34))] {
      line.frame = CGRect(x: 0, y: 0, width: size.width, height: height)
      line.startPoint = CGPoint(x: 0.5, y: 0)
      line.endPoint = CGPoint(x: 0.5, y: 1)
      root.addSublayer(line)
    }

    for spec in AuroraChoreography.lobes() {
      let r = AuroraChoreography.radius(of: spec, in: size)
      let container = CALayer()
      container.frame = bounds

      let gradient = CAGradientLayer()
      gradient.type = .radial
      gradient.frame = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
      gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
      gradient.endPoint = CGPoint(x: 1, y: 1)
      gradient.position = AuroraChoreography.center(of: spec, in: size)
      // Curtains are wide along their edge, tall across it.
      let horizontal = spec.edge == .bottom
      gradient.transform = CATransform3DMakeScale(
        horizontal ? spec.stretch : 1, horizontal ? 1 : spec.stretch, 1)

      container.addSublayer(gradient)
      root.addSublayer(container)
      lobes.append(LobeLayers(container: container, gradient: gradient, spec: spec))

      if !reduceMotion { addIdleMotion(to: gradient, spec: spec, in: size) }
    }
  }

  /// Idle drift + breathing, decorrelated per lobe by its spec periods. These
  /// animate the inner gradient only; voice retargets never touch it.
  private func addIdleMotion(to gradient: CAGradientLayer, spec: AuroraChoreography.Lobe, in size: CGSize) {
    let drift = CABasicAnimation(keyPath: "position")
    let c = AuroraChoreography.center(of: spec, in: size)
    let span = (spec.edge == .bottom ? size.width : size.height) * spec.driftSpan
    let from = CGPoint(x: c.x - (spec.edge == .bottom ? span : 0), y: c.y - (spec.edge == .bottom ? 0 : span))
    let to = CGPoint(x: c.x + (spec.edge == .bottom ? span : 0), y: c.y + (spec.edge == .bottom ? 0 : span))
    drift.fromValue = from
    drift.toValue = to
    drift.duration = spec.driftPeriod
    drift.autoreverses = true
    drift.repeatCount = .infinity
    drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    drift.timeOffset = spec.driftPeriod * Double(spec.colorIndex) / 3
    gradient.add(drift, forKey: "aurora.drift")

    let breathe = CABasicAnimation(keyPath: "transform.scale.xy")
    breathe.fromValue = 0.88
    breathe.toValue = 1.14
    breathe.duration = spec.breathePeriod
    breathe.autoreverses = true
    breathe.repeatCount = .infinity
    breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    breathe.isAdditive = false
    breathe.timeOffset = spec.breathePeriod * spec.along
    gradient.add(breathe, forKey: "aurora.breathe")
  }

  // MARK: Phase + energy application

  private func apply(phase newPhase: IndicatorPhase, initial: Bool) {
    let old = phase
    phase = newPhase
    energy = AuroraChoreography.energyTarget(for: newPhase, level: energy)
    retarget(duration: initial ? 0 : 0.5, recolor: true)
    if newPhase == .success && old != .success { runSurge() }
  }

  /// Pushes the current phase palette + energy into the layer model inside a
  /// single transaction, so every property glides together.
  private func retarget(duration: TimeInterval, recolor: Bool = false) {
    let palette = AuroraChoreography.palette(for: phase)
    let e = max(0, min(1, AuroraChoreography.energyTarget(for: phase, level: energy)))
    let height = AuroraChoreography.curtainHeightScale(for: phase)

    CATransaction.begin()
    CATransaction.setAnimationDuration(duration)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))

    for lobe in lobes {
      let color = palette[lobe.spec.colorIndex % max(1, palette.count - 1)]
      if recolor {
        lobe.gradient.colors = [
          color.withAlphaComponent(0.92).cgColor,
          color.withAlphaComponent(0.40).cgColor,
          color.withAlphaComponent(0).cgColor]
        lobe.gradient.locations = [0, 0.42, 1]
      }
      lobe.container.opacity = Float(lobe.spec.baseOpacity * (0.45 + 0.75 * e))
      // Voice (and phase) swells the curtain height without disturbing the
      // gradient's own idle breathing.
      let swell = height * (0.85 + 0.35 * e)
      lobe.container.transform = CATransform3DMakeScale(1, swell, 1)
    }

    if let horizon = palette.last {
      if recolor {
        horizonSoft.colors = [
          horizon.withAlphaComponent(0.60).cgColor, horizon.withAlphaComponent(0).cgColor]
        horizonCore.colors = [
          horizon.withAlphaComponent(0.95).cgColor, horizon.withAlphaComponent(0).cgColor]
      }
      horizonSoft.opacity = Float(0.35 + 0.65 * e)
      horizonCore.opacity = Float(0.45 + 0.55 * e)
    }
    CATransaction.commit()
  }

  /// The landing: the curtain itself surges — a heartbeat that starts under
  /// the middle of the horizon and rolls outward through light that is
  /// already there, then exhales back to rest. Nothing races the perimeter;
  /// real aurorae brighten in place. The surge waits for the gold recolor to
  /// land (0.45 s), so each one-shot starts exactly on its resting value —
  /// no snap on entry, and the settle-back is masked by the window's fade.
  /// Reduce Motion keeps the calm full-curtain lift instead.
  private func runSurge() {
    guard !reduceMotion else {
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.6)
      for lobe in lobes { lobe.container.opacity = 1 }
      CATransaction.commit()
      return
    }

    let now = CACurrentMediaTime()
    let settle = 0.45
    let e = AuroraChoreography.energyTarget(for: .success, level: 0)
    let height = AuroraChoreography.curtainHeightScale(for: .success)
    let ease = [CAMediaTimingFunction(name: .easeOut),
                CAMediaTimingFunction(name: .easeInEaseOut)]

    for lobe in lobes {
      let delay: TimeInterval
      switch lobe.spec.edge {
      case .bottom: delay = abs(Double(lobe.spec.along) - 0.5) * 0.55
      case .left, .right: delay = 0.36 + Double(lobe.spec.along) * 0.18
      }
      let rest = Float(lobe.spec.baseOpacity * (0.45 + 0.75 * e))
      let swell = height * (0.85 + 0.35 * e)

      let beat = CAKeyframeAnimation(keyPath: "opacity")
      beat.values = [rest, min(1, rest * 1.35 + 0.10), rest]
      beat.keyTimes = [0, 0.24, 1]
      beat.duration = 1.2
      beat.timingFunctions = ease
      beat.beginTime = now + settle + delay
      lobe.container.add(beat, forKey: "aurora.surge")

      let rise = CAKeyframeAnimation(keyPath: "transform.scale.y")
      rise.values = [swell, swell * 1.10, swell]
      rise.keyTimes = [0, 0.24, 1]
      rise.duration = 1.2
      rise.timingFunctions = ease
      rise.beginTime = now + settle + delay
      lobe.container.add(rise, forKey: "aurora.surgeRise")
    }

    // The horizon answers under the first beat.
    let horizonRest = Float(0.45 + 0.55 * e)
    let answer = CAKeyframeAnimation(keyPath: "opacity")
    answer.values = [horizonRest, min(1, horizonRest + 0.22), horizonRest]
    answer.keyTimes = [0, 0.24, 1]
    answer.duration = 1.2
    answer.timingFunctions = ease
    answer.beginTime = now + settle
    horizonCore.add(answer, forKey: "aurora.surge")
  }
}

// MARK: - Window controller
//
// Presents Aurora full-screen (transparent, mouse-ignoring) on the active
// display. Same panel mechanics as the retired Foxfire window: recreated per
// session so it follows the display you're working on, fades via alpha, and
// rebuilds when screens change.

final class AuroraWindowController: NSObject {
  private var panel: NSPanel?
  private var view: AuroraView?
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

    let aurora = AuroraView(frame: NSRect(origin: .zero, size: screen.frame.size))
    aurora.autoresizingMask = [.width, .height]
    panel.contentView = aurora
    self.view = aurora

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
