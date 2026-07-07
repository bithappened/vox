// swift-format-ignore-file
// swiftlint:disable identifier_name
// Firefly choreography: compact math notation and dense layer configuration
// are deliberate — authored like art directions, same as the other art files.

import AppKit
import SwiftUI

// MARK: - Fireflies
//
// A small drift of fireflies gathers to listen. Each mote is an ink-dark
// little body with a warm glowing tail — the ink reads over white documents,
// the glow reads over dark desktops. Wander and blink run as repeating Core
// Animation loops on the render server; the voice reaches in through short
// transactions (brighter tails, the swarm leaning inward). Success is one
// synchronized flash; on error the light cools and the whole swarm slows —
// literally, via the container layer's timing speed.

private struct MoteSeed {
  let home: CGPoint      // unit-space anchor of its wander loop
  let loopR: CGFloat     // wander loop radius (unit space)
  let period: Double     // seconds per lap
  let blinkPeriod: Double
  let size: CGFloat      // body scale
}

private func moteSeeds() -> [MoteSeed] {
  // Hand-placed anchors — a loose, natural scatter (no RNG: the swarm should
  // look composed, and Reduce Motion shows these positions verbatim).
  let homes: [CGPoint] = [
    CGPoint(x: 0.18, y: 0.30), CGPoint(x: 0.36, y: 0.62), CGPoint(x: 0.52, y: 0.26),
    CGPoint(x: 0.66, y: 0.55), CGPoint(x: 0.82, y: 0.32), CGPoint(x: 0.26, y: 0.78),
    CGPoint(x: 0.74, y: 0.78), CGPoint(x: 0.48, y: 0.84), CGPoint(x: 0.90, y: 0.62)
  ]
  return homes.enumerated().map { i, home in
    MoteSeed(home: home,
             loopR: 0.06 + 0.035 * CGFloat((i * 3) % 3),
             period: 8.0 + 1.9 * Double((i * 5) % 4),
             blinkPeriod: 1.9 + 0.5 * Double((i * 7) % 5),
             size: 0.85 + 0.1 * CGFloat(i % 3))
  }
}

// MARK: - Layer view

final class FirefliesView: NSView {
  private struct Mote {
    let container: CALayer  // voice-reactive halo & gather live here
    let traveler: CALayer   // autonomous wander
    let body: CALayer
    let glow: CALayer
    let halo: CALayer
  }

  private var motes: [Mote] = []
  private var swarm = CALayer()          // phase tint / gather / slowdown
  private var phase: IndicatorPhase = .listening
  private var energy: CGFloat = 0
  var reduceMotion = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  override func layout() {
    super.layout()
    if motes.isEmpty { build() }
  }

  // MARK: Build

  private func unitPoint(_ p: CGPoint) -> CGPoint {
    CGPoint(x: p.x * bounds.width, y: (1 - p.y) * bounds.height)
  }

  private func build() {
    guard let root = layer, bounds.width > 10 else { return }
    root.sublayers?.forEach { $0.removeFromSuperlayer() }
    motes = []

    swarm = CALayer()
    swarm.frame = bounds
    root.addSublayer(swarm)

    for seed in moteSeeds() {
      let mote = makeMote(seed: seed)
      swarm.addSublayer(mote.container)
      motes.append(mote)
      if !reduceMotion { addWander(mote, seed: seed) }
      if !reduceMotion && phase != .error { addBlink(mote, seed: seed) }
    }
    applyPhase(initial: true)
  }

  private func makeMote(seed: MoteSeed) -> Mote {
    let home = unitPoint(seed.home)
    let s = seed.size

    let container = CALayer()
    container.frame = swarm.bounds

    let traveler = CALayer()
    traveler.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
    traveler.position = home
    container.addSublayer(traveler)

    // The ink body — a tiny tilted capsule, legible on white like a real
    // silhouette against the sky at dusk.
    let body = CALayer()
    body.bounds = CGRect(x: 0, y: 0, width: 5.6 * s, height: 3.0 * s)
    body.position = CGPoint(x: 7, y: 7)
    body.cornerRadius = 1.5 * s
    body.backgroundColor = NSColor(red: 0.16, green: 0.13, blue: 0.10, alpha: 0.92).cgColor
    traveler.addSublayer(body)

    // The lantern: a warm tail-tip dot whose shadow is the glow.
    let glow = CALayer()
    let gr = 2.1 * s
    glow.bounds = CGRect(x: 0, y: 0, width: gr * 2, height: gr * 2)
    glow.position = CGPoint(x: 7 + 2.6 * s, y: 7)
    glow.cornerRadius = gr
    traveler.addSublayer(glow)

    // A wide halo the voice inflates — separate from the blink so the two
    // never fight over one property.
    let halo = CALayer()
    let hr = 7.0 * s
    halo.bounds = CGRect(x: 0, y: 0, width: hr * 2, height: hr * 2)
    halo.position = glow.position
    halo.cornerRadius = hr
    halo.opacity = 0
    traveler.insertSublayer(halo, below: body)

    return Mote(container: container, traveler: traveler, body: body, glow: glow, halo: halo)
  }

  private func addWander(_ mote: Mote, seed: MoteSeed) {
    let home = unitPoint(seed.home)
    let r = seed.loopR * min(bounds.width, bounds.height)
    // A lazy figure-of-sorts loop; rotateAuto keeps the body nose-first.
    let path = CGMutablePath()
    path.move(to: CGPoint(x: home.x + r, y: home.y))
    path.addCurve(to: CGPoint(x: home.x - r, y: home.y),
                  control1: CGPoint(x: home.x + r, y: home.y - r * 1.6),
                  control2: CGPoint(x: home.x - r, y: home.y + r * 1.4))
    path.addCurve(to: CGPoint(x: home.x + r, y: home.y),
                  control1: CGPoint(x: home.x - r, y: home.y - r * 1.5),
                  control2: CGPoint(x: home.x + r, y: home.y + r * 1.7))
    let travel = CAKeyframeAnimation(keyPath: "position")
    travel.path = path
    travel.duration = seed.period
    travel.repeatCount = .infinity
    travel.calculationMode = .paced
    travel.rotationMode = .rotateAuto
    travel.timeOffset = seed.period * Double(seed.home.x)  // decorrelate
    mote.traveler.add(travel, forKey: "wander")
  }

  private func addBlink(_ mote: Mote, seed: MoteSeed) {
    let blink = CAKeyframeAnimation(keyPath: "opacity")
    blink.values = [0.25, 1.0, 0.85, 0.25]
    blink.keyTimes = [0, 0.35, 0.55, 1]
    blink.duration = seed.blinkPeriod
    blink.repeatCount = .infinity
    blink.timeOffset = seed.blinkPeriod * Double(seed.home.y)
    mote.glow.add(blink, forKey: "blink")
  }

  // MARK: Applying state

  func apply(samples: [AudioSample], phase newPhase: IndicatorPhase) {
    if motes.isEmpty { build() }

    if newPhase == .listening {
      let lv = latestLevel(samples)
      energy += (lv - energy) * (lv > energy ? 0.5 : 0.12)
      retargetVoice()
    }

    guard newPhase != phase else { return }
    let old = phase
    phase = newPhase
    applyPhase(initial: false)
    if newPhase == .success && old != .success { flashTogether() }
  }

  private func glowColor() -> NSColor {
    switch phase {
    case .listening: return NSColor(red: 0.84, green: 0.95, blue: 0.42, alpha: 1)
    case .transcribing: return NSColor(red: 0.55, green: 0.88, blue: 0.95, alpha: 1)
    case .success: return NSColor(red: 1.0, green: 0.93, blue: 0.55, alpha: 1)
    case .error: return NSColor(red: 0.58, green: 0.64, blue: 0.74, alpha: 1)
    }
  }

  private func applyPhase(initial: Bool) {
    let color = glowColor()
    CATransaction.begin()
    CATransaction.setAnimationDuration(initial ? 0 : 0.5)
    for mote in motes {
      mote.glow.backgroundColor = color.cgColor
      mote.glow.shadowColor = color.cgColor
      mote.glow.shadowOpacity = phase == .error ? 0.5 : 0.95
      mote.glow.shadowRadius = phase == .error ? 2.0 : 3.6
      mote.glow.shadowOffset = .zero
      mote.halo.backgroundColor = color.withAlphaComponent(0.35).cgColor
      mote.body.opacity = phase == .error ? 0.75 : 1
    }
    // Error stuns the swarm: everything keeps moving, at half tempo, dim.
    swarm.timeOffset = swarm.convertTime(CACurrentMediaTime(), from: nil)
    swarm.beginTime = CACurrentMediaTime()
    swarm.speed = phase == .error ? 0.35 : 1.0
    CATransaction.commit()

    if phase == .error {
      for mote in motes { mote.glow.removeAnimation(forKey: "blink") }
      for mote in motes { mote.glow.opacity = 0.4 }
    } else if !reduceMotion {
      for (i, mote) in motes.enumerated() where mote.glow.animation(forKey: "blink") == nil {
        addBlink(mote, seed: moteSeeds()[i])
      }
    }
  }

  /// Voice: tails brighten, halos swell, and the swarm leans gently inward.
  private func retargetVoice() {
    let e = energy
    CATransaction.begin()
    CATransaction.setAnimationDuration(reduceMotion ? 0.4 : 0.15)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
    for mote in motes {
      mote.halo.opacity = Float(0.10 + 0.55 * e)
      mote.glow.shadowRadius = 3.6 + 3.0 * e
    }
    let lean = 1.0 - 0.06 * e
    swarm.setAffineTransform(
      CGAffineTransform(translationX: bounds.midX * (1 - lean), y: bounds.midY * (1 - lean))
        .scaledBy(x: lean, y: lean))
    CATransaction.commit()
  }

  /// Success: the swarm answers in unison — one bright synchronized flash.
  private func flashTogether() {
    guard !reduceMotion else { return }
    let now = CACurrentMediaTime() + 0.05
    for mote in motes {
      mote.glow.removeAnimation(forKey: "blink")
      let flash = CAKeyframeAnimation(keyPath: "opacity")
      flash.values = [0.3, 1.0, 0.5, 1.0, 0.8]
      flash.keyTimes = [0, 0.18, 0.42, 0.62, 1]
      flash.duration = 0.9
      flash.beginTime = now  // the same instant for every mote — the point
      flash.fillMode = .backwards
      mote.glow.add(flash, forKey: "cheer")
      let swell = CAKeyframeAnimation(keyPath: "opacity")
      swell.values = [0, 0.8, 0.2]
      swell.keyTimes = [0, 0.2, 1]
      swell.duration = 0.9
      swell.beginTime = now
      mote.halo.add(swell, forKey: "cheerHalo")
    }
  }
}

// MARK: - SwiftUI wrapper

private struct FirefliesHost: NSViewRepresentable {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  let reduceMotion: Bool

  func makeNSView(context: Context) -> FirefliesView {
    let view = FirefliesView(frame: NSRect(origin: .zero, size: FirefliesIndicator.designSize))
    view.reduceMotion = reduceMotion
    return view
  }

  func updateNSView(_ view: FirefliesView, context: Context) {
    view.reduceMotion = reduceMotion
    view.apply(samples: samples, phase: phase)
  }
}

struct FirefliesIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  var scale: CGFloat = 1

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static let designSize = CGSize(width: 192, height: 126)

  var body: some View {
    FirefliesHost(samples: samples, phase: phase, reduceMotion: reduceMotion)
      .frame(width: Self.designSize.width * scale,
             height: Self.designSize.height * scale)
      .accessibilityLabel(accessibilityLabel)
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return "Recording — fireflies listening"
    case .transcribing: return "Transcribing — fireflies carrying your words"
    case .success: return "Copied — fireflies flashing"
    case .error: return "Error — fireflies dimmed"
    }
  }
}
