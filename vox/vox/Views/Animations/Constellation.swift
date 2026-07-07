// swift-format-ignore-file
// swiftlint:disable identifier_name
// Star-map choreography: compact math notation and dense layer configuration
// are deliberate — authored like art directions, same as the other art files.

import AppKit
import SwiftUI

// MARK: - Constellation Scribe
//
// Every recording is granted one of the real constellations (see
// ConstellationCharts.swift). Each voice onset kindles the figure's next
// star — in an authored order, so the figure grows connectedly, the way a
// hand would draw it — and the chart lines follow once both of their stars
// burn. Finish the figure and your remaining words become meteors.
// Transcribing sends a comet retracing what you drew; success completes
// whatever you left unfinished, turns the figure gold, and signs it with
// the constellation's name; error dims the sky to embers. All motion is
// Core Animation — pop-ins, strokeEnd line draws, comet and meteors run on
// the render server.
//
// The sky itself lives in `ConstellationField` (a session-scoped model),
// not in the view: SwiftUI swaps the indicator view at every phase change,
// and the constellation must survive listening → transcribing → success.

// MARK: - Star sprites

/// Pre-rendered starlight: ink seat → halo → hot core, plus a whisper of a
/// diffraction cross on the primaries. CALayer discs with borders read as
/// buttons and layer shadows never read as light — a painted sprite does.
private enum StarTier { case primary, secondary, minor, field }

private struct StarLook {
  let core: NSColor; let halo: NSColor; let ink: NSColor
}

private func starSpriteRadius(_ tier: StarTier) -> CGFloat {
  switch tier {
  case .primary: return 11
  case .secondary: return 8
  case .minor: return 6.5
  case .field: return 4.5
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

/// A meteor streak, head at +x: a hot core with an ink-seated tail that
/// melts to nothing — the layer rotates to fly along its lane.
private func meteorSprite(look: StarLook) -> CGImage? {
  let W: CGFloat = 42, H: CGFloat = 10
  guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let ctx = CGContext(data: nil, width: Int(W * 2), height: Int(H * 2), bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { return nil }
  ctx.scaleBy(x: 2, y: 2)
  let head = CGPoint(x: W - H / 2, y: H / 2)
  // Tail: ink seat then light, both melting toward the origin.
  func tail(_ color: NSColor, _ peak: CGFloat, width: CGFloat) {
    let colors = [color.withAlphaComponent(0).cgColor,
                  color.withAlphaComponent(peak * 0.35).cgColor,
                  color.withAlphaComponent(peak).cgColor] as CFArray
    var locs: [CGFloat] = [0, 0.55, 1]
    guard let grad = CGGradient(colorsSpace: space, colors: colors, locations: &locs) else { return }
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 2, y: H / 2 - width / 2, width: W - H / 2 - 2, height: width))
    ctx.drawLinearGradient(grad, start: CGPoint(x: 2, y: H / 2), end: head, options: [])
    ctx.restoreGState()
  }
  tail(look.ink, 0.42, width: 2.6)
  tail(look.halo, 0.85, width: 1.6)
  func radial(_ color: NSColor, _ stops: [(CGFloat, CGFloat)], radius: CGFloat) {
    let colors = stops.map { color.withAlphaComponent($0.1).cgColor } as CFArray
    var locs = stops.map { $0.0 }
    guard let grad = CGGradient(colorsSpace: space, colors: colors, locations: &locs) else { return }
    ctx.drawRadialGradient(grad, startCenter: head, startRadius: 0,
                           endCenter: head, endRadius: radius, options: [])
  }
  radial(look.ink, [(0, 0.40), (0.6, 0.22), (1, 0)], radius: 4.6)
  radial(look.halo, [(0, 0.75), (0.4, 0.35), (1, 0)], radius: 4.2)
  radial(look.core, [(0, 1.0), (0.5, 0.8), (1, 0)], radius: 1.8)
  return ctx.makeImage()
}

// MARK: - Layer view

final class ConstellationView: NSView {
  fileprivate var starLayers: [Int: CALayer] = [:]   // keyed by chart index
  fileprivate var fieldLayers: [CALayer] = []
  fileprivate var linkLayers: [CAShapeLayer] = []
  fileprivate var underLayers: [CAShapeLayer] = []
  fileprivate var comet: CALayer?
  fileprivate var cometTrailer: CALayer?
  fileprivate var nameLayer: CATextLayer?
  fileprivate var phase: IndicatorPhase = .listening
  fileprivate var built = false
  fileprivate var spriteCache: [String: CGImage] = [:]
  fileprivate var meteorRNG = SeededRNG(seed: UInt64(Date().timeIntervalSince1970 * 977))
  var reduceMotion = false

  /// Shared media-time epoch (same trick as the fireflies): twinkle phases
  /// are functions of absolute time, so the view swap at each phase change
  /// can't make the whole sky blink in unison.
  fileprivate static let choreographyEpoch: CFTimeInterval = CACurrentMediaTime()

  fileprivate let field = ConstellationField.shared

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  override func layout() {
    super.layout()
    rebuild(animated: false)
  }

  fileprivate func point(_ unit: CGPoint) -> CGPoint {
    // Charts author y up, and so does this layer tree (AppKit, unflipped) —
    // no inversion, or every figure hangs upside down.
    CGPoint(x: unit.x * bounds.width, y: unit.y * bounds.height)
  }

  fileprivate func chartPoint(_ index: Int) -> CGPoint {
    point(CGPoint(x: field.chart.stars[index].x, y: field.chart.stars[index].y))
  }

  fileprivate func tier(_ index: Int) -> StarTier {
    switch field.chart.stars[index].tier {
    case 0: return .primary
    case 1: return .secondary
    default: return .minor
    }
  }

  fileprivate func look() -> StarLook {
    switch phase {
    case .success:
      return StarLook(core: NSColor(red: 1, green: 0.98, blue: 0.88, alpha: 1),
                      halo: NSColor(red: 1, green: 0.85, blue: 0.45, alpha: 1),
                      ink: NSColor(red: 0.20, green: 0.13, blue: 0.03, alpha: 1))
    case .error:
      return StarLook(core: NSColor(red: 1, green: 0.80, blue: 0.70, alpha: 1),
                      halo: NSColor(red: 1, green: 0.48, blue: 0.32, alpha: 1),
                      ink: NSColor(red: 0.18, green: 0.06, blue: 0.04, alpha: 1))
    default:
      return StarLook(core: .white,
                      halo: NSColor(red: 0.62, green: 0.78, blue: 1.0, alpha: 1),
                      ink: NSColor(red: 0.07, green: 0.10, blue: 0.22, alpha: 1))
    }
  }

  fileprivate func sprite(_ tier: StarTier) -> CGImage? {
    let cls: String
    switch phase {
    case .success: cls = tier == .field ? "cool" : "gold"  // the sky never golds
    case .error: cls = "ember"
    default: cls = "cool"
    }
    let key = "\(tier)-\(cls)"
    if let hit = spriteCache[key] { return hit }
    let lookFor: StarLook
    if cls == "cool" {
      lookFor = StarLook(core: .white,
                         halo: NSColor(red: 0.62, green: 0.78, blue: 1.0, alpha: 1),
                         ink: NSColor(red: 0.07, green: 0.10, blue: 0.22, alpha: 1))
    } else {
      lookFor = look()
    }
    let image = starSprite(tier: tier, look: lookFor)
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
      let result = field.ingest(samples)
      for star in result.ignited { igniteStar(star) }
      for _ in 0..<min(result.meteors, 2) { launchMeteor() }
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

  fileprivate func rebuild(animated: Bool) {
    guard let root = layer, bounds.width > 10 else { return }
    root.sublayers?.forEach { $0.removeFromSuperlayer() }
    starLayers = [:]; fieldLayers = []; linkLayers = []; underLayers = []
    comet = nil; cometTrailer = nil; nameLayer = nil
    built = true

    for (i, star) in field.fieldStars.enumerated() { addFieldStar(star, index: i) }
    for link in field.links { addLinkLayers(link, animated: false) }
    for i in field.litStars { addStarLayer(i, popIn: false) }
    buildNameLayer()
    applyPhaseTint()
  }

  /// The background sky: small, faint, and breathing more slowly than the
  /// figure — depth, not competition.
  fileprivate func addFieldStar(_ unit: CGPoint, index: Int) {
    guard let root = layer else { return }
    let star = CALayer()
    let R = starSpriteRadius(.field)
    star.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
    star.position = point(unit)
    star.contents = sprite(.field)
    star.contentsScale = 2
    star.opacity = 0.55
    root.insertSublayer(star, at: 0)
    fieldLayers.append(star)
    guard !reduceMotion, phase != .error else { return }
    let twinkle = CAKeyframeAnimation(keyPath: "opacity")
    twinkle.values = [0.55, 0.30, 0.48, 0.34, 0.55]
    twinkle.keyTimes = [0, 0.28, 0.52, 0.78, 1]
    twinkle.duration = 4.8 + Double((index * 41) % 23) / 8
    twinkle.repeatCount = .infinity
    twinkle.timeOffset = Double(index) * 0.93
    twinkle.beginTime = Self.choreographyEpoch
    star.add(twinkle, forKey: "twinkle")
  }

  fileprivate func addStarLayer(_ index: Int, popIn: Bool) {
    guard let root = layer, starLayers[index] == nil else { return }
    let starTier = tier(index)
    let R = starSpriteRadius(starTier)
    let star = CALayer()
    star.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
    star.position = chartPoint(index)
    star.contents = sprite(starTier)
    star.contentsScale = 2
    root.addSublayer(star)
    starLayers[index] = star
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
  fileprivate func addTwinkle(_ star: CALayer, index: Int) {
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

  fileprivate func addLinkLayers(_ link: ChartEdge, animated: Bool) {
    guard let root = layer,
          link.a < field.chart.stars.count, link.b < field.chart.stars.count else { return }
    // Chart lines stop short of the stars — the figure connects glows, it
    // never stabs through them.
    let from = chartPoint(link.a)
    let to = chartPoint(link.b)
    let d = hypot(to.x - from.x, to.y - from.y)
    guard d > 1 else { return }
    let ux = (to.x - from.x) / d, uy = (to.y - from.y) / d
    let insetFrom = starSpriteRadius(tier(link.a)) * 0.55 + 2.0
    let insetTo = starSpriteRadius(tier(link.b)) * 0.55 + 2.0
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

    // Lines live under the figure's stars but over the background sky.
    let fieldCount = UInt32(fieldLayers.count)
    root.insertSublayer(under, at: fieldCount)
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

  fileprivate func igniteStar(_ index: Int) {
    addStarLayer(index, popIn: true)
    for link in field.links where link.b == index && !hasLinkLayer(link) {
      addLinkLayers(link, animated: true)
    }
  }

  fileprivate func hasLinkLayer(_ link: ChartEdge) -> Bool {
    // Link layers mirror field.links order; a cheap count check suffices.
    linkLayers.count > field.links.firstIndex(of: link) ?? Int.max
  }
}

// MARK: - Phase choreography

extension ConstellationView {

  /// A meteor crosses the upper sky — the figure is complete, and the
  /// voice keeps going. Entirely one-shot; the layer removes itself.
  fileprivate func launchMeteor() {
    guard !reduceMotion, let root = layer else { return }
    let goesRight = Bool.random(using: &meteorRNG)
    let x0 = CGFloat.random(in: 0.18...0.72, using: &meteorRNG)
    let y0 = CGFloat.random(in: 0.78...0.94, using: &meteorRNG)
    let len = CGFloat.random(in: 0.30...0.44, using: &meteorRNG)
    let drop = CGFloat.random(in: 0.10...0.20, using: &meteorRNG)
    let start = point(CGPoint(x: x0, y: y0))
    let end = point(CGPoint(x: x0 + (goesRight ? len : -len), y: y0 - drop))

    let meteor = CALayer()
    meteor.bounds = CGRect(x: 0, y: 0, width: 42, height: 10)
    meteor.position = start
    meteor.contents = spriteCache["meteor"] ?? {
      let img = meteorSprite(look: look())
      spriteCache["meteor"] = img
      return img
    }()
    meteor.contentsScale = 2
    meteor.opacity = 0
    meteor.setAffineTransform(CGAffineTransform(rotationAngle: atan2(end.y - start.y, end.x - start.x)))
    root.addSublayer(meteor)

    let duration = 0.6
    let travel = CABasicAnimation(keyPath: "position")
    travel.fromValue = start
    travel.toValue = end
    travel.duration = duration
    travel.timingFunction = CAMediaTimingFunction(name: .easeOut)
    let flare = CAKeyframeAnimation(keyPath: "opacity")
    flare.values = [0, 0.9, 0.75, 0]
    flare.keyTimes = [0, 0.18, 0.62, 1]
    flare.duration = duration
    CATransaction.begin()
    CATransaction.setCompletionBlock { meteor.removeFromSuperlayer() }
    meteor.add(travel, forKey: "travel")
    meteor.add(flare, forKey: "flare")
    CATransaction.commit()
  }

  /// The sky signature: the constellation's name in letterspaced caps,
  /// revealed only when the figure completes in gold.
  fileprivate func buildNameLayer() {
    guard let root = layer else { return }
    let text = CATextLayer()
    let title = field.chart.name.uppercased()
    // A pigmented amber, not pale gold — the label must carry on a white
    // desktop where a luminous tint washes to nothing.
    text.string = NSAttributedString(string: title, attributes: [
      .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
      .kern: 3.2,
      .foregroundColor: NSColor(red: 0.86, green: 0.64, blue: 0.24, alpha: 1)
    ])
    text.alignmentMode = .center
    text.contentsScale = 2
    text.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: 14)
    text.position = CGPoint(x: bounds.midX + 1.6, y: 11)  // half the kern re-centers
    // An ink seat for the letters, not a glow: a tight dark grounding that
    // seats the caps on both backdrops, same job as the stars' ink.
    text.shadowColor = NSColor(red: 0.10, green: 0.07, blue: 0.02, alpha: 1).cgColor
    text.shadowOpacity = 0.85
    text.shadowRadius = 1.2
    text.shadowOffset = .zero
    text.opacity = phase == .success && field.celebrationDone ? 0.92 : 0
    root.addSublayer(text)
    nameLayer = text
  }

  fileprivate func applyPhaseTint() {
    if phase == .error {
      // Freeze each twinkle where it is before removing it, so the dim-down
      // glides from the current brightness instead of snapping to full.
      for star in starLayers.values {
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
    for (i, star) in starLayers {
      star.contents = sprite(tier(i))  // contents swap crossfades in CA
      star.opacity = phase == .error ? 0.7 : 1
    }
    for star in fieldLayers {
      star.contents = sprite(.field)
      star.opacity = phase == .error ? 0.35 : 0.55
    }
    let overColor = phase == .success
      ? NSColor(red: 1, green: 0.88, blue: 0.55, alpha: 0.82)
      : phase == .error
        ? NSColor(red: 1, green: 0.55, blue: 0.38, alpha: 0.45)
        : NSColor(red: 0.78, green: 0.86, blue: 1.0, alpha: 0.62)
    for line in linkLayers {
      line.strokeColor = overColor.cgColor
    }
    if phase != .success { nameLayer?.opacity = 0 }
    CATransaction.commit()

    if phase != .error && !reduceMotion {
      for (i, star) in starLayers where star.animation(forKey: "twinkle") == nil {
        addTwinkle(star, index: i)
      }
    }
  }

  /// Transcribing: a comet retraces the figure the voice drew — a bright
  /// head and a dimmer trailer a breath behind it.
  fileprivate func startComet() {
    applyPhaseTint()
    guard !reduceMotion, field.links.count >= 1, comet == nil, let root = layer else { return }
    let path = CGMutablePath()
    let start = chartPoint(field.links[0].a)
    path.move(to: start)
    for link in field.links {
      path.addLine(to: chartPoint(link.a))
      path.addLine(to: chartPoint(link.b))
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

  fileprivate func clearComet() {
    comet?.removeFromSuperlayer(); comet = nil
    cometTrailer?.removeFromSuperlayer(); cometTrailer = nil
  }

  /// Success: the sky finishes what the voice began — the figure's missing
  /// stars kindle in a quick cascade, everything turns gold star by star,
  /// and the constellation signs its name.
  fileprivate func celebrate() {
    clearComet()
    let alreadyDone = field.celebrationDone
    let remaining = field.completeFigure()
    field.celebrationDone = true
    applyPhaseTint()

    guard !reduceMotion else {
      for (star, links) in remaining {
        addStarLayer(star, popIn: true)
        for link in links { addLinkLayers(link, animated: false) }
      }
      nameLayer?.opacity = 0.92
      return
    }
    if alreadyDone && remaining.isEmpty {
      // A re-entered success view (live style switch): the figure is
      // already whole and signed — no replay.
      nameLayer?.opacity = 0.92
      return
    }

    for (k, item) in remaining.enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.10 + 0.09 * Double(k)) { [weak self] in
        guard let self, self.phase == .success else { return }
        self.addStarLayer(item.star, popIn: true)
        for link in item.links { self.addLinkLayers(link, animated: true) }
      }
    }

    let cascadeEnd = 0.10 + 0.09 * Double(remaining.count)
    for (rank, i) in field.chart.igniteOrder.enumerated() {
      guard let star = starLayers[i] else { continue }
      let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
      pulse.values = [1, 1.45, 1]
      pulse.duration = 0.6
      pulse.beginTime = CACurrentMediaTime() + cascadeEnd + Double(rank) * 0.05
      pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      star.add(pulse, forKey: "cheer")
    }

    if let name = nameLayer {
      let delay = cascadeEnd + 0.30
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 0.92
      fade.duration = 0.7
      fade.beginTime = CACurrentMediaTime() + delay
      fade.fillMode = .backwards
      let rise = CABasicAnimation(keyPath: "position.y")
      rise.fromValue = 7.0  // y up: the signature settles upward into place
      rise.toValue = 11.0
      rise.duration = 0.7
      rise.beginTime = CACurrentMediaTime() + delay
      rise.fillMode = .backwards
      rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      name.opacity = 0.92
      CATransaction.commit()
      name.add(fade, forKey: "reveal")
      name.add(rise, forKey: "rise")
    }
  }

  /// Error: the sky dims to embers and sags, quietly.
  fileprivate func mourn() {
    clearComet()
    applyPhaseTint()
    guard !reduceMotion, let root = layer else { return }
    let sag = CABasicAnimation(keyPath: "transform.translation.y")
    sag.fromValue = 0
    sag.toValue = -3  // y up: the sky sinks, not lifts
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

  static let designSize = CGSize(width: 248, height: 172)

  var body: some View {
    ConstellationHost(samples: samples, phase: phase, reduceMotion: reduceMotion)
      .frame(width: Self.designSize.width * scale,
             height: Self.designSize.height * scale)
      .accessibilityLabel(accessibilityLabel)
  }

  private var accessibilityLabel: String {
    let name = ConstellationField.shared.chart.name
    switch phase {
    case .listening: return "Recording — drawing \(name) from your words"
    case .transcribing: return "Transcribing — comet retracing \(name)"
    case .success: return "Copied — \(name) complete"
    case .error: return "Error — the sky dimmed"
    }
  }
}
