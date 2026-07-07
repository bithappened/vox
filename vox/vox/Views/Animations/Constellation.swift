// swift-format-ignore-file
// swiftlint:disable identifier_name
// Star-map choreography: compact math notation and dense layer configuration
// are deliberate — authored like art directions, same as the other art files.

import AppKit
import SwiftUI

// MARK: - Constellation Scribe
//
// Every voice onset ignites a star; each star links to its nearest neighbor,
// so an utterance literally draws that night's constellation. Transcribing
// sends a comet retracing the figure; success closes the loop in gold; error
// dims the sky to embers. All motion is Core Animation — pop-ins, strokeEnd
// line draws, and the comet run on the render server.
//
// The map itself lives in `ConstellationField` (a session-scoped model), not
// in the view: SwiftUI swaps the indicator view at every phase change, and
// the constellation must survive listening → transcribing → success.

private struct SeededRNG: RandomNumberGenerator {
  private var state: UInt64
  init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
  mutating func next() -> UInt64 {
    state = state &+ 0x9E3779B97F4A7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    return z ^ (z >> 31)
  }
}

// MARK: Pure layout + onset rules (testable)

enum ConstellationRules {
  /// Stars keep at least this fraction of the smaller canvas side apart.
  static let minSeparation: CGFloat = 0.13
  static let maxStars = 24
  /// A star ignites on a rising envelope crossing, at most ~3.5/s.
  static let igniteThreshold: CGFloat = 0.30
  static let releaseThreshold: CGFloat = 0.22
  static let refractory: TimeInterval = 0.28

  /// Place a new star in unit space, far from its siblings: rejection-sample
  /// a handful of candidates and keep the one that lands farthest from the
  /// existing sky. Deterministic per seed.
  static func place(existing: [CGPoint], rng: inout some RandomNumberGenerator) -> CGPoint {
    var best = CGPoint(x: CGFloat.random(in: 0.10...0.90, using: &rng),
                       y: CGFloat.random(in: 0.12...0.88, using: &rng))
    var bestDist: CGFloat = -1
    for _ in 0..<12 {
      let p = CGPoint(x: CGFloat.random(in: 0.10...0.90, using: &rng),
                      y: CGFloat.random(in: 0.12...0.88, using: &rng))
      let d = existing.map { hypot($0.x - p.x, $0.y - p.y) }.min() ?? 10
      if d > bestDist { bestDist = d; best = p }
      if d >= minSeparation * 2 { break }
    }
    return best
  }

  /// A new star links to its nearest neighbor; every fourth star also joins
  /// its second-nearest, giving the figure closed shapes instead of a bare
  /// tree.
  static func linkTargets(newIndex: Int, points: [CGPoint]) -> [Int] {
    guard newIndex > 0 else { return [] }
    let p = points[newIndex]
    let ranked = (0..<newIndex).sorted {
      hypot(points[$0].x - p.x, points[$0].y - p.y) < hypot(points[$1].x - p.x, points[$1].y - p.y)
    }
    var targets = [ranked[0]]
    if newIndex % 4 == 0 && ranked.count > 1 { targets.append(ranked[1]) }
    return targets
  }
}

/// Rising-edge onset detector with a refractory period, so syllables ignite
/// stars but a sustained tone doesn't strobe the sky.
struct OnsetGate {
  private var envelope: CGFloat = 0
  private var armed = true
  private var lastFire: TimeInterval = -10

  mutating func feed(level: CGFloat, time: TimeInterval) -> Bool {
    let lv = max(0, min(1, level))
    // Release must outrun speech's inter-word gaps (~0.3 s at 20 Hz), or the
    // gate never re-arms and a whole phrase ignites a single star.
    envelope += (lv - envelope) * (lv > envelope ? 0.55 : 0.30)
    if envelope < ConstellationRules.releaseThreshold { armed = true }
    guard armed,
          envelope >= ConstellationRules.igniteThreshold,
          time - lastFire >= ConstellationRules.refractory
    else { return false }
    armed = false
    lastFire = time
    return true
  }
}

// MARK: Session model

/// The utterance's sky. Star positions are unit-space so any view size or
/// indicator scale renders the same figure.
final class ConstellationField {
  static let shared = ConstellationField()

  struct Link: Equatable { let from: Int; let to: Int }

  private(set) var stars: [CGPoint] = []
  private(set) var links: [Link] = []
  private(set) var closedLoop = false
  var lastPhase: IndicatorPhase?

  private var rng: any RandomNumberGenerator = SeededRNG(seed: 0xC0FFEE)
  private var gate = OnsetGate()
  private var lastSampleTime: TimeInterval = -1

  /// A fresh sky for a fresh recording; seeded by the wall clock so every
  /// utterance draws a different figure.
  func beginSession() {
    stars = []
    links = []
    closedLoop = false
    gate = OnsetGate()
    lastSampleTime = -1
    rng = SeededRNG(seed: UInt64(Date().timeIntervalSince1970 * 1000))
  }

  /// Feeds unseen samples through the onset gate; returns indices of stars
  /// ignited by this batch.
  func ingest(_ samples: [AudioSample]) -> [Int] {
    var ignited: [Int] = []
    for sample in samples where sample.time > lastSampleTime {
      lastSampleTime = sample.time
      guard gate.feed(level: CGFloat(sample.level), time: sample.time),
            stars.count < ConstellationRules.maxStars else { continue }
      stars.append(ConstellationRules.place(existing: stars, rng: &rng))
      let index = stars.count - 1
      for target in ConstellationRules.linkTargets(newIndex: index, points: stars) {
        links.append(Link(from: index, to: target))
      }
      ignited.append(index)
    }
    return ignited
  }

  /// Success seals the figure: the two farthest-apart leaf stars join.
  func closeLoop() -> Link? {
    guard !closedLoop, stars.count >= 3 else { return nil }
    closedLoop = true
    var best: (Link, CGFloat) = (Link(from: 0, to: stars.count - 1), -1)
    for i in stars.indices {
      for j in stars.indices where j > i && !links.contains(Link(from: j, to: i)) && !links.contains(Link(from: i, to: j)) {
        let d = hypot(stars[i].x - stars[j].x, stars[i].y - stars[j].y)
        if d > best.1 { best = (Link(from: i, to: j), d) }
      }
    }
    links.append(best.0)
    return best.0
  }
}

// MARK: - Layer view

final class ConstellationView: NSView {
  private var starLayers: [CALayer] = []
  private var linkLayers: [CAShapeLayer] = []
  private var underLayers: [CAShapeLayer] = []
  private var comet: CALayer?
  private var phase: IndicatorPhase = .listening
  private var built = false
  var reduceMotion = false

  private let field = ConstellationField.shared

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  override func layout() {
    super.layout()
    rebuild(animated: false)
  }

  private func point(_ unit: CGPoint) -> CGPoint {
    CGPoint(x: unit.x * bounds.width, y: (1 - unit.y) * bounds.height)
  }

  // MARK: Applying state

  func apply(samples: [AudioSample], phase newPhase: IndicatorPhase) {
    // A listening view after a finished (or absent) session starts a new sky.
    if newPhase == .listening,
       field.lastPhase == nil || field.lastPhase == .success || field.lastPhase == .error {
      field.beginSession()
      rebuild(animated: false)
    }
    field.lastPhase = newPhase

    if !built { rebuild(animated: false) }

    if newPhase == .listening {
      for index in field.ingest(samples) { igniteStar(index) }
    }

    guard newPhase != phase else { return }
    let old = phase
    phase = newPhase
    switch newPhase {
    case .listening: break
    case .transcribing: startComet()
    case .success: if old != .success { celebrate() }
    case .error: mourn()
    }
  }

  // MARK: Building

  private func rebuild(animated: Bool) {
    guard let root = layer, bounds.width > 10 else { return }
    root.sublayers?.forEach { $0.removeFromSuperlayer() }
    starLayers = []; linkLayers = []; underLayers = []; comet = nil
    built = true

    for link in field.links { addLinkLayers(link, animated: false) }
    for (i, _) in field.stars.enumerated() { addStarLayer(i, popIn: false) }
    applyPhaseTint()
  }

  private func starColor() -> (core: NSColor, halo: NSColor, ring: NSColor) {
    switch phase {
    case .success: return (NSColor(red: 1, green: 0.96, blue: 0.82, alpha: 1),
                           NSColor(red: 1, green: 0.86, blue: 0.45, alpha: 1),
                           NSColor(red: 0.45, green: 0.30, blue: 0.08, alpha: 0.85))
    case .error: return (NSColor(red: 1, green: 0.78, blue: 0.68, alpha: 1),
                         NSColor(red: 1, green: 0.45, blue: 0.30, alpha: 1),
                         NSColor(red: 0.40, green: 0.12, blue: 0.08, alpha: 0.85))
    default: return (NSColor.white,
                     NSColor(red: 0.62, green: 0.78, blue: 1.0, alpha: 1),
                     NSColor(red: 0.14, green: 0.18, blue: 0.36, alpha: 0.85))
    }
  }

  private func addStarLayer(_ index: Int, popIn: Bool) {
    guard let root = layer, index < field.stars.count else { return }
    let colors = starColor()
    let r: CGFloat = index % 5 == 0 ? 3.4 : 2.5  // a few brighter primaries
    let star = CALayer()
    star.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
    star.position = point(field.stars[index])
    star.cornerRadius = r
    star.backgroundColor = colors.core.cgColor
    // The ink ring keeps the star legible over white; the shadow is its glow.
    star.borderWidth = 0.8
    star.borderColor = colors.ring.cgColor
    star.shadowColor = colors.halo.cgColor
    star.shadowOpacity = 0.95
    star.shadowRadius = 3.2
    star.shadowOffset = .zero
    root.addSublayer(star)
    starLayers.append(star)

    guard popIn && !reduceMotion else {
      if popIn { star.opacity = 1 }
      return
    }
    let pop = CAKeyframeAnimation(keyPath: "transform.scale")
    pop.values = [0.1, 1.65, 0.9, 1.0]
    pop.keyTimes = [0, 0.42, 0.75, 1]
    pop.duration = 0.5
    pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
    star.add(pop, forKey: "pop")
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0
    fade.toValue = 1
    fade.duration = 0.18
    star.add(fade, forKey: "fade")
  }

  private func addLinkLayers(_ link: ConstellationField.Link, animated: Bool) {
    guard let root = layer,
          link.from < field.stars.count, link.to < field.stars.count else { return }
    let path = CGMutablePath()
    path.move(to: point(field.stars[link.to]))
    path.addLine(to: point(field.stars[link.from]))

    // Ink under-stroke then light over-stroke: the pair reads on any desktop.
    let under = CAShapeLayer()
    under.path = path
    under.strokeColor = NSColor(red: 0.10, green: 0.14, blue: 0.30, alpha: 0.38).cgColor
    under.fillColor = nil
    under.lineWidth = 2.0
    under.lineCap = .round
    let over = CAShapeLayer()
    over.path = path
    over.strokeColor = NSColor(red: 0.80, green: 0.88, blue: 1.0, alpha: 0.95).cgColor
    over.fillColor = nil
    over.lineWidth = 0.9
    over.lineCap = .round

    // Lines live under the stars.
    root.insertSublayer(under, at: 0)
    root.insertSublayer(over, above: under)
    underLayers.append(under)
    linkLayers.append(over)

    if animated && !reduceMotion {
      for shape in [under, over] {
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.38
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
        shape.add(draw, forKey: "draw")
      }
    }
  }

  private func igniteStar(_ index: Int) {
    for link in field.links where link.from == index {
      addLinkLayers(link, animated: true)
    }
    addStarLayer(index, popIn: true)
  }

  // MARK: Phase choreography

  private func applyPhaseTint() {
    let colors = starColor()
    let lineAlpha: Float = phase == .error ? 0.55 : 1.0
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.5)
    for star in starLayers {
      star.backgroundColor = colors.core.cgColor
      star.shadowColor = colors.halo.cgColor
      star.borderColor = colors.ring.cgColor
      star.opacity = phase == .error ? 0.7 : 1
    }
    let overColor = phase == .success
      ? NSColor(red: 1, green: 0.88, blue: 0.55, alpha: 1)
      : phase == .error
        ? NSColor(red: 1, green: 0.55, blue: 0.38, alpha: 0.8)
        : NSColor(red: 0.80, green: 0.88, blue: 1.0, alpha: 0.95)
    for line in linkLayers {
      line.strokeColor = overColor.cgColor
      line.opacity = lineAlpha
    }
    CATransaction.commit()
  }

  /// Transcribing: a comet retraces the figure the voice drew.
  private func startComet() {
    applyPhaseTint()
    guard !reduceMotion, field.links.count >= 1, comet == nil, let root = layer else { return }
    let dot = CALayer()
    dot.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
    dot.cornerRadius = 2.5
    dot.backgroundColor = NSColor.white.cgColor
    dot.shadowColor = NSColor(red: 0.62, green: 0.85, blue: 1.0, alpha: 1).cgColor
    dot.shadowOpacity = 1
    dot.shadowRadius = 4
    dot.shadowOffset = .zero
    root.addSublayer(dot)
    comet = dot

    let path = CGMutablePath()
    path.move(to: point(field.stars[field.links[0].to]))
    for link in field.links {
      path.addLine(to: point(field.stars[link.to]))
      path.addLine(to: point(field.stars[link.from]))
    }
    let travel = CAKeyframeAnimation(keyPath: "position")
    travel.path = path
    travel.duration = max(1.6, Double(field.links.count) * 0.45)
    travel.repeatCount = .infinity
    travel.calculationMode = .paced
    dot.add(travel, forKey: "trace")
  }

  /// Success: the loop closes and the whole figure flares gold.
  private func celebrate() {
    if let closing = field.closeLoop() {
      addLinkLayers(closing, animated: true)
    }
    applyPhaseTint()
    guard !reduceMotion else { return }
    for (i, star) in starLayers.enumerated() {
      let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
      pulse.values = [1, 1.8, 1]
      pulse.duration = 0.6
      pulse.beginTime = CACurrentMediaTime() + Double(i) * 0.03  // a ripple, not a blink
      pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      star.add(pulse, forKey: "cheer")
    }
  }

  /// Error: the sky dims to embers and sags, quietly.
  private func mourn() {
    applyPhaseTint()
    guard !reduceMotion, let root = layer else { return }
    let sag = CABasicAnimation(keyPath: "transform.translation.y")
    sag.fromValue = 0
    sag.toValue = 3
    sag.duration = 0.8
    sag.timingFunction = CAMediaTimingFunction(name: .easeOut)
    sag.isRemovedOnCompletion = false
    sag.fillMode = .forwards
    root.add(sag, forKey: "sag")
  }
}

// MARK: - SwiftUI wrapper

private struct ConstellationHost: NSViewRepresentable {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  let reduceMotion: Bool

  func makeNSView(context: Context) -> ConstellationView {
    let view = ConstellationView(frame: NSRect(origin: .zero, size: ConstellationIndicator.designSize))
    view.reduceMotion = reduceMotion
    return view
  }

  func updateNSView(_ view: ConstellationView, context: Context) {
    view.reduceMotion = reduceMotion
    view.apply(samples: samples, phase: phase)
  }
}

struct ConstellationIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  var scale: CGFloat = 1

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static let designSize = CGSize(width: 208, height: 146)

  var body: some View {
    ConstellationHost(samples: samples, phase: phase, reduceMotion: reduceMotion)
      .frame(width: Self.designSize.width * scale,
             height: Self.designSize.height * scale)
      .accessibilityLabel(accessibilityLabel)
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return "Recording — Constellation drawing your words"
    case .transcribing: return "Transcribing — Constellation retracing"
    case .success: return "Copied — Constellation complete"
    case .error: return "Error — Constellation dimmed"
    }
  }
}
