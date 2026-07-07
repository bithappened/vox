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

  /// Success seals the figure: the farthest-apart unlinked pair joins —
  /// preferring a seam that doesn't graze a third star, because a closing
  /// line through someone's halo reads as a mistake, not a figure.
  func closeLoop() -> Link? {
    guard !closedLoop, stars.count >= 3 else { return nil }
    closedLoop = true
    var best: (Link, CGFloat) = (Link(from: 0, to: stars.count - 1), -1)
    var bestClean: (Link, CGFloat)?
    for i in stars.indices {
      for j in stars.indices where j > i && !links.contains(Link(from: j, to: i)) && !links.contains(Link(from: i, to: j)) {
        let d = hypot(stars[i].x - stars[j].x, stars[i].y - stars[j].y)
        if d > best.1 { best = (Link(from: i, to: j), d) }
        let clean = stars.indices.allSatisfy { k in
          k == i || k == j || Self.pointToSegment(stars[k], stars[i], stars[j]) > 0.07
        }
        if clean, d > (bestClean?.1 ?? -1) { bestClean = (Link(from: i, to: j), d) }
      }
    }
    let choice = bestClean ?? best
    links.append(choice.0)
    return choice.0
  }

  private static func pointToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
    let len2 = ab.x * ab.x + ab.y * ab.y
    guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
    let t = max(0, min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / len2))
    return hypot(p.x - (a.x + t * ab.x), p.y - (a.y + t * ab.y))
  }
}

// MARK: - Star sprites

/// Pre-rendered starlight: ink seat → halo → hot core, plus a whisper of a
/// diffraction cross on the primaries. CALayer discs with borders read as
/// buttons and layer shadows never read as light — a painted sprite does.
private enum StarTier { case primary, secondary, minor }

private struct StarLook {
  let core: NSColor; let halo: NSColor; let ink: NSColor
}

private func starSpriteRadius(_ tier: StarTier) -> CGFloat {
  switch tier {
  case .primary: return 11
  case .secondary: return 8
  case .minor: return 6.5
  }
}

private func starSprite(tier: StarTier, look: StarLook) -> CGImage? {
  let R = starSpriteRadius(tier)
  let px = Int(R * 4)  // 2× for Retina
  guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { return nil }
  ctx.scaleBy(x: 2, y: 2)
  let c = CGPoint(x: R, y: R)
  func radial(_ color: NSColor, _ stops: [(CGFloat, CGFloat)], radius: CGFloat) {
    let colors = stops.map { color.withAlphaComponent($0.1).cgColor } as CFArray
    var locs = stops.map { $0.0 }
    guard let grad = CGGradient(colorsSpace: space, colors: colors, locations: &locs) else { return }
    ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0,
                           endCenter: c, endRadius: radius, options: [])
  }
  // The ink seat keeps the star legible over white — a soft-edged dark
  // grounding, never a hard border ring.
  radial(look.ink, [(0, 0.42), (0.55, 0.28), (1, 0)], radius: R * 0.62)
  radial(look.halo, [(0, 0.70), (0.35, 0.36), (1, 0)], radius: R)
  if tier == .primary {  // diffraction cross, barely there
    let armColors = [look.core.withAlphaComponent(0.38).cgColor,
                     look.core.withAlphaComponent(0).cgColor] as CFArray
    var armLocs: [CGFloat] = [0, 1]
    if let arm = CGGradient(colorsSpace: space, colors: armColors, locations: &armLocs) {
      for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: c.x + (dx < 0 ? -R * 0.85 : (dx > 0 ? 0.35 : -0.35)),
                            y: c.y + (dy < 0 ? -R * 0.85 : (dy > 0 ? 0.35 : -0.35)),
                            width: dx == 0 ? 0.7 : R * 0.85 - 0.35,
                            height: dy == 0 ? 0.7 : R * 0.85 - 0.35))
        ctx.drawLinearGradient(arm, start: c,
                               end: CGPoint(x: c.x + CGFloat(dx) * R * 0.85,
                                            y: c.y + CGFloat(dy) * R * 0.85), options: [])
        ctx.restoreGState()
      }
    }
  }
  radial(look.core, [(0, 1.0), (0.55, 0.85), (1, 0)], radius: R * 0.30)
  return ctx.makeImage()
}

// MARK: - Layer view

final class ConstellationView: NSView {
  private var starLayers: [CALayer] = []
  private var linkLayers: [CAShapeLayer] = []
  private var underLayers: [CAShapeLayer] = []
  private var comet: CALayer?
  private var cometTrailer: CALayer?
  private var phase: IndicatorPhase = .listening
  private var built = false
  private var spriteCache: [String: CGImage] = [:]
  var reduceMotion = false

  /// Shared media-time epoch (same trick as the fireflies): twinkle phases
  /// are functions of absolute time, so the view swap at each phase change
  /// can't make the whole sky blink in unison.
  private static let choreographyEpoch: CFTimeInterval = CACurrentMediaTime()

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

  private func tier(_ index: Int) -> StarTier {
    index % 5 == 0 ? .primary : (index % 3 == 1 ? .minor : .secondary)
  }

  private func sprite(_ tier: StarTier) -> CGImage? {
    let cls: String
    switch phase {
    case .success: cls = "gold"
    case .error: cls = "ember"
    default: cls = "cool"
    }
    let key = "\(tier)-\(cls)"
    if let hit = spriteCache[key] { return hit }
    let look: StarLook
    switch phase {
    case .success:
      look = StarLook(core: NSColor(red: 1, green: 0.98, blue: 0.88, alpha: 1),
                      halo: NSColor(red: 1, green: 0.85, blue: 0.45, alpha: 1),
                      ink: NSColor(red: 0.20, green: 0.13, blue: 0.03, alpha: 1))
    case .error:
      look = StarLook(core: NSColor(red: 1, green: 0.80, blue: 0.70, alpha: 1),
                      halo: NSColor(red: 1, green: 0.48, blue: 0.32, alpha: 1),
                      ink: NSColor(red: 0.18, green: 0.06, blue: 0.04, alpha: 1))
    default:
      look = StarLook(core: .white,
                      halo: NSColor(red: 0.62, green: 0.78, blue: 1.0, alpha: 1),
                      ink: NSColor(red: 0.07, green: 0.10, blue: 0.22, alpha: 1))
    }
    let image = starSprite(tier: tier, look: look)
    spriteCache[key] = image
    return image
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
    starLayers = []; linkLayers = []; underLayers = []; comet = nil; cometTrailer = nil
    built = true

    for link in field.links { addLinkLayers(link, animated: false) }
    for i in field.stars.indices { addStarLayer(i, popIn: false) }
    applyPhaseTint()
  }

  private func addStarLayer(_ index: Int, popIn: Bool) {
    guard let root = layer, index < field.stars.count else { return }
    let starTier = tier(index)
    let R = starSpriteRadius(starTier)
    let star = CALayer()
    star.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
    star.position = point(field.stars[index])
    star.contents = sprite(starTier)
    star.contentsScale = 2
    root.addSublayer(star)
    starLayers.append(star)
    addTwinkle(star, index: index)

    guard popIn && !reduceMotion else {
      if popIn { star.opacity = 1 }
      return
    }
    let pop = CAKeyframeAnimation(keyPath: "transform.scale")
    pop.values = [0.1, 1.5, 0.92, 1.0]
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

  /// Real skies breathe. A slow decorrelated flicker per star — deep enough
  /// to feel alive, shallow enough to never distract from the figure.
  private func addTwinkle(_ star: CALayer, index: Int) {
    guard !reduceMotion, phase != .error else { return }
    let twinkle = CAKeyframeAnimation(keyPath: "opacity")
    twinkle.values = [1.0, 0.72, 0.94, 0.80, 1.0]
    twinkle.keyTimes = [0, 0.30, 0.55, 0.80, 1]
    twinkle.duration = 3.2 + Double((index * 37) % 17) / 10
    twinkle.repeatCount = .infinity
    twinkle.timeOffset = Double(index) * 0.61
    twinkle.beginTime = Self.choreographyEpoch
    star.add(twinkle, forKey: "twinkle")
  }

  private func addLinkLayers(_ link: ConstellationField.Link, animated: Bool) {
    guard let root = layer,
          link.from < field.stars.count, link.to < field.stars.count else { return }
    // Chart lines stop short of the stars — the figure connects glows, it
    // never stabs through them.
    let from = point(field.stars[link.to])
    let to = point(field.stars[link.from])
    let d = hypot(to.x - from.x, to.y - from.y)
    guard d > 1 else { return }
    let ux = (to.x - from.x) / d, uy = (to.y - from.y) / d
    let insetFrom = starSpriteRadius(tier(link.to)) * 0.55 + 2.0
    let insetTo = starSpriteRadius(tier(link.from)) * 0.55 + 2.0
    guard d > insetFrom + insetTo + 2 else { return }
    let path = CGMutablePath()
    path.move(to: CGPoint(x: from.x + ux * insetFrom, y: from.y + uy * insetFrom))
    path.addLine(to: CGPoint(x: to.x - ux * insetTo, y: to.y - uy * insetTo))

    // Ink under-stroke then light over-stroke, near-matched widths so the
    // pair reads as one line with a dark edge — never tram tracks.
    let under = CAShapeLayer()
    under.path = path
    under.strokeColor = NSColor(red: 0.08, green: 0.11, blue: 0.24, alpha: 0.30).cgColor
    under.fillColor = nil
    under.lineWidth = 1.4
    under.lineCap = .round
    let over = CAShapeLayer()
    over.path = path
    over.strokeColor = NSColor(red: 0.78, green: 0.86, blue: 1.0, alpha: 0.62).cgColor
    over.fillColor = nil
    over.lineWidth = 0.8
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
    if phase == .error {
      // Freeze each twinkle where it is before removing it, so the dim-down
      // glides from the current brightness instead of snapping to full.
      for star in starLayers {
        let current = star.presentation()?.opacity ?? star.opacity
        star.removeAnimation(forKey: "twinkle")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        star.opacity = current
        CATransaction.commit()
      }
    }
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.5)
    for (i, star) in starLayers.enumerated() {
      star.contents = sprite(tier(i))  // contents swap crossfades in CA
      star.opacity = phase == .error ? 0.7 : 1
    }
    let overColor = phase == .success
      ? NSColor(red: 1, green: 0.88, blue: 0.55, alpha: 0.82)
      : phase == .error
        ? NSColor(red: 1, green: 0.55, blue: 0.38, alpha: 0.45)
        : NSColor(red: 0.78, green: 0.86, blue: 1.0, alpha: 0.62)
    for line in linkLayers {
      line.strokeColor = overColor.cgColor
    }
    CATransaction.commit()

    if phase != .error && !reduceMotion {
      for (i, star) in starLayers.enumerated() where star.animation(forKey: "twinkle") == nil {
        addTwinkle(star, index: i)
      }
    }
  }

  /// Transcribing: a comet retraces the figure the voice drew — a bright
  /// head and a dimmer trailer a breath behind it.
  private func startComet() {
    applyPhaseTint()
    guard !reduceMotion, field.links.count >= 1, comet == nil, let root = layer else { return }
    let path = CGMutablePath()
    let start = point(field.stars[field.links[0].to])
    path.move(to: start)
    for link in field.links {
      path.addLine(to: point(field.stars[link.to]))
      path.addLine(to: point(field.stars[link.from]))
    }
    let duration = max(1.6, Double(field.links.count) * 0.45)

    func makeRider(scale: CGFloat, opacity: Float, lag: Double) -> CALayer {
      let rider = CALayer()
      let R = starSpriteRadius(.minor) * scale
      rider.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
      rider.position = start  // model value: snapshots see the path start
      rider.contents = sprite(.minor)
      rider.contentsScale = 2
      rider.opacity = opacity
      root.addSublayer(rider)
      let travel = CAKeyframeAnimation(keyPath: "position")
      travel.path = path
      travel.duration = duration
      travel.repeatCount = .infinity
      travel.calculationMode = .paced
      travel.timeOffset = lag
      rider.add(travel, forKey: "trace")
      return rider
    }
    comet = makeRider(scale: 0.85, opacity: 1, lag: 0)
    cometTrailer = makeRider(scale: 0.55, opacity: 0.45, lag: duration - 0.12)
  }

  private func clearComet() {
    comet?.removeFromSuperlayer(); comet = nil
    cometTrailer?.removeFromSuperlayer(); cometTrailer = nil
  }

  /// Success: the loop closes and the figure brightens gold, star by star —
  /// a ripple running the sky, not a camera flash.
  private func celebrate() {
    clearComet()
    if let closing = field.closeLoop() {
      addLinkLayers(closing, animated: true)
    }
    applyPhaseTint()
    guard !reduceMotion else { return }
    for (i, star) in starLayers.enumerated() {
      let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
      pulse.values = [1, 1.45, 1]
      pulse.duration = 0.6
      pulse.beginTime = CACurrentMediaTime() + Double(i) * 0.05
      pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      star.add(pulse, forKey: "cheer")
    }
  }

  /// Error: the sky dims to embers and sags, quietly.
  private func mourn() {
    clearComet()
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
