// swift-format-ignore-file
// swiftlint:disable identifier_name file_length
// Mycelial choreography: compact math notation and dense layer configuration
// are deliberate — authored like art directions, same as the other art files.

import AppKit
import SwiftUI

// MARK: - Mycelium
//
// The substrate: a living luminous network — the connective tissue beneath
// everything. Three strata deep: a grounding pool of night and two dim
// sibling webs recede behind the live one, bokeh spores drift in front of
// it, so the canvas reads as a place, not a diagram. The session's web
// pre-exists as a heart node and a few primary threads (see MyceliumField);
// each voice onset grows it outward and a comet of light rides from the
// heart to the new tip. Transcribing reverses the flow — staggered signals
// ride the longest threads home. Success is the whole network agreeing at
// once: a shockwave of gold from the heart, blooms cascading outward
// generation by generation, tips releasing spores. Error drains the light
// back toward the heart and settles to an ember. Idle breathing and every
// drift are repeating Core Animations anchored to a shared epoch, so the
// per-phase view swap lands on the same web mid-breath.

// MARK: - Layer view

final class MyceliumView: NSView {
  private struct Thread {
    let under: CAShapeLayer      // ink seat
    let glowOuter: CAShapeLayer  // wide spill
    let glowInner: CAShapeLayer  // tight halo
    let body: CAShapeLayer       // luminous flesh
    let core: CAShapeLayer       // white-hot filament
    let node: CALayer
    let depth: Int
    var hasChildren: Bool
    var glowLayers: [CAShapeLayer] { [glowOuter, glowInner] }
  }

  private struct StrataStroke {
    let layer: CAShapeLayer
    let depth: Int
    let ink: Bool
    let fade: CGFloat
  }

  private var threads: [Int: Thread] = [:]  // keyed by segment id
  private var poolLayer = CALayer()     // the dark between the threads
  private var nebulaGroup = CALayer()   // depth-fog washes
  private var strataGroup = CALayer()   // the webs beyond the web
  private var inkGroup = CALayer()      // dark seats — never breathe
  private var lightGroup = CALayer()    // voice lifts this floor
  private var breathGroup = CALayer()   // the idle 4.6 s breath rides here
  private var glowGroup = CALayer()
  private var strokesGroup = CALayer()
  private var nodesGroup = CALayer()
  private var ridersGroup = CALayer()   // comets, spores — always on top
  private var motesGroup = CALayer()    // near-field bokeh, above everything
  private var heartNode: CALayer?
  private var heartHalo: CALayer?
  private var heartAura: CALayer?
  private var carriers: [CALayer] = []
  private var strataGroups: [(layer: CALayer, level: Float)] = []
  private var strataStrokes: [StrataStroke] = []
  private var nebulaLayers: [CALayer] = []
  private var moteLayers: [CALayer] = []
  private var phase: IndicatorPhase = .listening
  private var built = false
  private var spriteCache: [String: CGImage] = [:]
  private var sporeRNG = SeededRNG(seed: UInt64(Date().timeIntervalSince1970 * 613))
  var reduceMotion = false
  /// Indicator-size multiplier: unit-space geometry scales with bounds for
  /// free, but stroke widths and sprites are authored in points and must be
  /// scaled by hand or the web goes wiry at Full Screen.
  var scale: CGFloat = 1 {
    didSet { if built, scale != oldValue { spriteCache = [:]; rebuild() } }
  }

  /// Shared media-time epoch (the fireflies' trick): breaths, shimmers,
  /// drifts, and carriers are functions of absolute time, so the view swap
  /// at each phase change lands on the same web mid-breath instead of
  /// restarting it.
  private static let choreographyEpoch: CFTimeInterval = CACurrentMediaTime()

  /// Session-scoped voice energy (fireflies pattern): the lifted light
  /// floor and the heart's halo must survive the view swap, then relax on
  /// purpose — never snap.
  private static var sharedEnergy: CGFloat = 0

  private let field = MyceliumField.shared

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  override func layout() {
    super.layout()
    rebuild()
  }

  private func point(_ unit: CGPoint) -> CGPoint {
    // The field authors y up, and so does this layer tree (AppKit,
    // unflipped) — no inversion, or the web hangs by its canopy.
    CGPoint(x: unit.x * bounds.width, y: unit.y * bounds.height)
  }

  private func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }

  // MARK: Palette

  private var pal: MyceliumPalette { .palette(for: phase) }

  private var phaseClass: String {
    switch phase {
    case .listening: return "teal"
    case .transcribing: return "blue"
    case .success: return "gold"
    case .error: return "ember"
    }
  }

  private static let underWidths: [CGFloat] = [4.8, 4.0, 3.3, 2.7]
  private static let glowOuterWidths: [CGFloat] = [10.5, 8.8, 7.2, 5.8]
  private static let glowInnerWidths: [CGFloat] = [5.8, 4.9, 4.0, 3.3]
  private static let bodyWidths: [CGFloat] = [3.0, 2.5, 2.05, 1.65]
  private static let coreWidths: [CGFloat] = [1.35, 1.15, 0.95, 0.8]
  private static let tipRadii: [CGFloat] = [4.6, 4.0, 3.4, 2.9]
  private static let heartRadius: CGFloat = 13
  private static let heartHaloRadius: CGFloat = 25
  private static let heartAuraRadius: CGFloat = 42

  private func inkColor() -> CGColor { pal.ink.withAlphaComponent(0.46).cgColor }
  private func glowOuterColor(_ d: Int) -> CGColor {
    pal.glow(d).withAlphaComponent(phase == .success ? 0.17 : 0.11).cgColor
  }
  private func glowInnerColor(_ d: Int) -> CGColor {
    pal.glow(d).withAlphaComponent(phase == .success ? 0.30 : 0.22).cgColor
  }
  private func bodyColor(_ d: Int) -> CGColor { pal.body(d).withAlphaComponent(0.82).cgColor }
  private func coreColor(_ d: Int) -> CGColor { pal.filament(d).withAlphaComponent(0.95).cgColor }

  private func sprite(_ kind: String, radius: CGFloat) -> CGImage? {
    let key = "\(kind)-\(phaseClass)-\(Int((radius * 2).rounded()))"
    if let hit = spriteCache[key] { return hit }
    let p = pal
    let image: CGImage?
    switch kind {
    case "tip": image = MyceliumSprites.node(radius: radius, ink: p.ink, halo: p.hot, core: p.core)
    case "knot": image = MyceliumSprites.node(radius: radius, ink: p.ink, halo: p.body(1),
                                              core: p.core, coreStrength: 0.22)
    case "heart": image = MyceliumSprites.node(radius: radius, ink: p.ink, halo: p.mid, core: p.core)
    case "washDeep": image = MyceliumSprites.bloom(radius: radius, color: p.deep)
    case "washMid": image = MyceliumSprites.bloom(radius: radius, color: p.mid, strength: 0.8)
    case "bloomMid": image = MyceliumSprites.bloom(radius: radius, color: p.mid)
    case "mote": image = MyceliumSprites.bloom(radius: radius, color: p.hot)
    case "pool": image = MyceliumSprites.pool(radius: radius, ink: p.ink)
    default: image = nil
    }
    spriteCache[key] = image
    return image
  }

  private func cometSprite(length: CGFloat, girth: CGFloat) -> CGImage? {
    let key = "comet-\(phaseClass)-\(Int(length.rounded()))"
    if let hit = spriteCache[key] { return hit }
    let image = MyceliumSprites.comet(length: length, girth: girth, hot: pal.hot, core: pal.core)
    spriteCache[key] = image
    return image
  }
}

// MARK: - Building and state

extension MyceliumView {

  private func rebuild() {
    guard let root = layer, bounds.width > 10 else { return }
    root.sublayers?.forEach { $0.removeFromSuperlayer() }
    threads = [:]; carriers = []
    strataGroups = []; strataStrokes = []; nebulaLayers = []; moteLayers = []
    heartNode = nil; heartHalo = nil; heartAura = nil
    built = true

    poolLayer = CALayer(); nebulaGroup = CALayer(); strataGroup = CALayer()
    inkGroup = CALayer(); lightGroup = CALayer(); breathGroup = CALayer()
    glowGroup = CALayer(); strokesGroup = CALayer(); nodesGroup = CALayer()
    ridersGroup = CALayer(); motesGroup = CALayer()
    for group in [nebulaGroup, strataGroup, inkGroup, lightGroup, breathGroup,
                  glowGroup, strokesGroup, nodesGroup, ridersGroup, motesGroup] {
      group.frame = bounds
    }
    root.addSublayer(poolLayer)
    root.addSublayer(nebulaGroup)
    root.addSublayer(strataGroup)
    root.addSublayer(inkGroup)
    root.addSublayer(lightGroup)
    lightGroup.addSublayer(breathGroup)
    breathGroup.addSublayer(glowGroup)
    breathGroup.addSublayer(strokesGroup)
    breathGroup.addSublayer(nodesGroup)
    breathGroup.addSublayer(ridersGroup)
    root.addSublayer(motesGroup)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    addPool()
    addNebula()
    addStrata()
    addHeart()
    for seg in field.segments { addThread(seg, growIn: false) }
    addMotes()
    CATransaction.commit()
    addBreath()
    applyPhaseTint(initial: true)
    // Pick up the light exactly where the previous view left it.
    applyEnergy(Self.sharedEnergy, duration: 0)
  }

  /// The dark between the threads — the substrate's own night, so the light
  /// has something to glow against on a bright desktop (the Black Hole's
  /// space-backing lesson: painted dark first, luminous accents second).
  private func addPool() {
    // Tight to the web, not a stage: a whole-canvas pool reads as a grey
    // smudge over light content (the Black Hole learned this the hard way).
    poolLayer.bounds = CGRect(x: 0, y: 0, width: bounds.width * 0.70, height: bounds.height * 0.66)
    poolLayer.position = point(MyceliumRules.heart)
    poolLayer.contents = sprite("pool", radius: 150)
    poolLayer.contentsScale = 2
  }

  /// Depth fog: two vast soft washes on their own slow clocks — the network
  /// recedes into space instead of sitting on glass.
  private func addNebula() {
    struct Wash { let u: CGPoint; let rw: CGFloat; let alpha: Float
                  let kind: String; let drift: CGSize; let period: Double }
    let plans = [
      Wash(u: CGPoint(x: 0.33, y: 0.60), rw: 0.58, alpha: 0.17, kind: "washDeep",
           drift: CGSize(width: 7, height: -4), period: 26),
      Wash(u: CGPoint(x: 0.72, y: 0.40), rw: 0.46, alpha: 0.12, kind: "washMid",
           drift: CGSize(width: -6, height: 5), period: 33)
    ]
    for plan in plans {
      let wash = CALayer()
      let r = plan.rw * bounds.width
      wash.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
      wash.position = point(plan.u)
      wash.contents = sprite(plan.kind, radius: 150)
      wash.contentsScale = 2
      wash.opacity = plan.alpha
      nebulaGroup.addSublayer(wash)
      nebulaLayers.append(wash)
      guard !reduceMotion else { continue }
      let p = wash.position
      let dx = plan.drift.width * scale, dy = plan.drift.height * scale
      let drift = CAKeyframeAnimation(keyPath: "position")
      drift.values = [NSValue(point: p),
                      NSValue(point: NSPoint(x: p.x + dx, y: p.y + dy)),
                      NSValue(point: NSPoint(x: p.x - dx * 0.6, y: p.y - dy * 0.6)),
                      NSValue(point: p)]
      drift.duration = plan.period
      drift.calculationMode = .cubicPaced
      drift.repeatCount = .infinity
      drift.beginTime = Self.choreographyEpoch
      wash.add(drift, forKey: "drift")
    }
  }

  /// A full-grown sibling web, deterministic per session: synthetic speech
  /// drives the same tested growth model the live web uses, so the strata
  /// are believable mycelium, not scatter.
  private func grownWeb(seed: UInt64) -> [MyceliumSegment] {
    let web = MyceliumField()
    web.beginSession(seed: seed)
    var samples: [AudioSample] = []
    var t: TimeInterval = 1
    for _ in 0..<24 {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02, time: t))
        t += 0.05
      }
    }
    _ = web.ingest(samples)
    return web.segments
  }

  /// The webs beyond the web: two dim strata of the same organism, scaled
  /// about the heart and melting toward the frame edge — the network
  /// continues past what the voice has lit.
  private func addStrata() {
    struct Stratum { let factor: CGFloat; let level: Float; let salt: UInt64; let breath: Double }
    let plans = [Stratum(factor: 1.18, level: 0.42, salt: 0xA11CE, breath: 6.8),
                 Stratum(factor: 1.52, level: 0.22, salt: 0xBEE5, breath: 8.9)]
    let heart = MyceliumRules.heart
    for plan in plans {
      let group = CALayer()
      group.frame = bounds
      group.opacity = plan.level
      strataGroup.addSublayer(group)
      strataGroups.append((group, plan.level))
      for seg in grownWeb(seed: field.sessionSeed &+ plan.salt) {
        let mapUnit = { (u: CGPoint) -> CGPoint in
          CGPoint(x: heart.x + (u.x - heart.x) * plan.factor,
                  y: heart.y + (u.y - heart.y) * plan.factor)
        }
        let midU = mapUnit(CGPoint(x: (seg.from.x + seg.to.x) / 2, y: (seg.from.y + seg.to.y) / 2))
        let fade = 1 - smoothstep(0.30, 0.52, hypot(midU.x - heart.x, midU.y - heart.y))
        guard fade > 0.05 else { continue }
        let path = threadPath(seg) { self.point(mapUnit($0)) }
        let depth = min(seg.depth, 3)
        for ink in [true, false] {
          let stroke = CAShapeLayer()
          stroke.path = path
          stroke.fillColor = nil
          stroke.lineCap = .round
          stroke.lineWidth = (ink ? Self.underWidths[depth] * 0.45
                                  : Self.bodyWidths[depth] * 0.75) * scale
          group.addSublayer(stroke)
          strataStrokes.append(StrataStroke(layer: stroke, depth: depth, ink: ink, fade: fade))
        }
      }
      guard !reduceMotion else { continue }
      let breath = CAKeyframeAnimation(keyPath: "opacity")
      breath.values = [plan.level, plan.level * 0.76, plan.level]
      breath.keyTimes = [0, 0.5, 1]
      breath.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut),
                                CAMediaTimingFunction(name: .easeInEaseOut)]
      breath.duration = plan.breath
      breath.repeatCount = .infinity
      breath.beginTime = Self.choreographyEpoch
      group.add(breath, forKey: "breath")
    }
  }

  private func addHeart() {
    let s = scale
    let aura = CALayer()
    let ar = Self.heartAuraRadius * s
    aura.bounds = CGRect(x: 0, y: 0, width: ar * 2, height: ar * 2)
    aura.position = point(MyceliumRules.heart)
    aura.contents = sprite("bloomMid", radius: ar)
    aura.contentsScale = 2
    aura.opacity = 0.16
    nodesGroup.addSublayer(aura)
    heartAura = aura

    let halo = CALayer()
    let hr = Self.heartHaloRadius * s
    halo.bounds = CGRect(x: 0, y: 0, width: hr * 2, height: hr * 2)
    halo.position = point(MyceliumRules.heart)
    halo.contents = sprite("bloomMid", radius: hr)
    halo.contentsScale = 2
    halo.opacity = 0.42
    nodesGroup.addSublayer(halo)
    heartHalo = halo

    let heart = CALayer()
    let R = Self.heartRadius * s
    heart.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
    heart.position = point(MyceliumRules.heart)
    heart.contents = sprite("heart", radius: R)
    heart.contentsScale = 2
    nodesGroup.addSublayer(heart)
    heartNode = heart
  }

  /// Foreground bokeh: a handful of spores adrift between the viewer and
  /// the web — near-field depth. Seeded wanders, epoch-anchored.
  private func addMotes() {
    var rng = SeededRNG(seed: field.sessionSeed &+ 0x50C7E)
    for _ in 0..<8 {
      let mote = CALayer()
      let R = CGFloat.random(in: 2.6...6.4, using: &rng) * scale
      mote.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
      mote.position = point(CGPoint(x: CGFloat.random(in: 0.08...0.92, using: &rng),
                                    y: CGFloat.random(in: 0.14...0.90, using: &rng)))
      mote.contents = sprite("mote", radius: max(R, 3))
      mote.contentsScale = 2
      let base = Float(CGFloat.random(in: 0.10...0.20, using: &rng))
      mote.opacity = base
      motesGroup.addSublayer(mote)
      moteLayers.append(mote)
      guard !reduceMotion else { continue }
      let p = mote.position
      let sway = CGFloat.random(in: 7...16, using: &rng) * scale
      let drift = CAKeyframeAnimation(keyPath: "position")
      drift.values = [NSValue(point: p),
                      NSValue(point: NSPoint(x: p.x + sway, y: p.y + sway * 0.6)),
                      NSValue(point: NSPoint(x: p.x + sway * 0.2, y: p.y - sway * 0.7)),
                      NSValue(point: NSPoint(x: p.x - sway * 0.8, y: p.y + sway * 0.3)),
                      NSValue(point: p)]
      drift.duration = Double.random(in: 17...30, using: &rng)
      drift.calculationMode = .cubicPaced
      drift.repeatCount = .infinity
      drift.beginTime = Self.choreographyEpoch
      mote.add(drift, forKey: "drift")
      let twinkle = CAKeyframeAnimation(keyPath: "opacity")
      twinkle.values = [base, min(1, base * 1.8), base * 0.55, base]
      twinkle.keyTimes = [0, 0.35, 0.7, 1]
      twinkle.duration = Double.random(in: 5...9, using: &rng)
      twinkle.repeatCount = .infinity
      twinkle.beginTime = Self.choreographyEpoch
      twinkle.timeOffset = Double.random(in: 0..<4, using: &rng)
      mote.add(twinkle, forKey: "twinkle")
    }
  }

  // MARK: Thread geometry

  /// A thread meanders — one gentle S per segment, seeded by id, so the
  /// strokes and every rider that later travels this thread agree on the
  /// same curve forever.
  private func meanderControls(_ seg: MyceliumSegment, from: CGPoint, to: CGPoint) -> (CGPoint, CGPoint) {
    let dx = to.x - from.x, dy = to.y - from.y
    let d = hypot(dx, dy)
    guard d > 1 else { return (from, to) }
    let n = CGPoint(x: -dy / d, y: dx / d)
    var rng = SeededRNG(seed: UInt64(seg.id) &* 0x9E37_79B9_7F4A_7C15 &+ 0xB5)
    let a1 = CGFloat.random(in: 0.06...0.15, using: &rng) * d * (Bool.random(using: &rng) ? 1 : -1)
    let a2 = CGFloat.random(in: 0.05...0.13, using: &rng) * d * (Bool.random(using: &rng) ? 1 : -1)
    return (CGPoint(x: from.x + dx * 0.30 + n.x * a1, y: from.y + dy * 0.30 + n.y * a1),
            CGPoint(x: from.x + dx * 0.72 + n.x * a2, y: from.y + dy * 0.72 + n.y * a2))
  }

  private func threadPath(_ seg: MyceliumSegment, map: (CGPoint) -> CGPoint) -> CGPath {
    let from = map(seg.from), to = map(seg.to)
    let c = meanderControls(seg, from: from, to: to)
    let path = CGMutablePath()
    path.move(to: from)
    path.addCurve(to: to, control1: c.0, control2: c.1)
    return path
  }

  /// The path a signal rides: heart → tip, or reversed for the way home.
  /// Chains the same meander curves the strokes use.
  private func riderPath(_ chain: [MyceliumSegment], homeward: Bool) -> CGPath {
    let path = CGMutablePath()
    if homeward {
      guard let tip = chain.last else { return path }
      path.move(to: point(tip.to))
      for seg in chain.reversed() {
        let from = point(seg.from), to = point(seg.to)
        let c = meanderControls(seg, from: from, to: to)
        path.addCurve(to: from, control1: c.1, control2: c.0)
      }
    } else {
      path.move(to: point(MyceliumRules.heart))
      for seg in chain {
        let from = point(seg.from), to = point(seg.to)
        let c = meanderControls(seg, from: from, to: to)
        path.addCurve(to: to, control1: c.0, control2: c.1)
      }
    }
    return path
  }

  // MARK: Threads

  private func addThread(_ seg: MyceliumSegment, growIn: Bool) {
    guard threads[seg.id] == nil else { return }
    let path = threadPath(seg) { point($0) }
    let depth = min(seg.depth, Self.tipRadii.count - 1)
    func stroke(_ width: CGFloat, _ color: CGColor, in group: CALayer) -> CAShapeLayer {
      let l = CAShapeLayer()
      l.path = path
      l.strokeColor = color
      l.fillColor = nil
      l.lineWidth = width * scale
      l.lineCap = .round
      group.addSublayer(l)
      return l
    }
    let under = stroke(Self.underWidths[depth], inkColor(), in: inkGroup)
    let glowO = stroke(Self.glowOuterWidths[depth], glowOuterColor(depth), in: glowGroup)
    let glowI = stroke(Self.glowInnerWidths[depth], glowInnerColor(depth), in: glowGroup)
    let body = stroke(Self.bodyWidths[depth], bodyColor(depth), in: strokesGroup)
    let core = stroke(Self.coreWidths[depth], coreColor(depth), in: strokesGroup)

    let node = CALayer()
    let R = Self.tipRadii[depth] * scale
    node.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
    node.position = point(seg.to)
    node.contents = sprite("tip", radius: R)
    node.contentsScale = 2
    nodesGroup.addSublayer(node)

    let thread = Thread(under: under, glowOuter: glowO, glowInner: glowI,
                        body: body, core: core, node: node, depth: depth, hasChildren: false)
    threads[seg.id] = thread
    demoteParentTip(of: seg, animated: growIn)
    addShimmer(to: core, id: seg.id)
    if growIn { animateGrowth(thread) }
  }

  /// A tip that just branched is no longer the growing edge — its node
  /// calms from white-hot star to a sleeping interior knot.
  private func demoteParentTip(of seg: MyceliumSegment, animated: Bool) {
    guard let parentID = seg.parent, var parent = threads[parentID], !parent.hasChildren else { return }
    parent.hasChildren = true
    threads[parentID] = parent
    CATransaction.begin()
    CATransaction.setAnimationDuration(animated ? 0.6 : 0)
    if !animated { CATransaction.setDisableActions(true) }
    parent.node.contents = sprite("knot", radius: Self.tipRadii[parent.depth] * scale)
    parent.node.opacity = 0.62
    parent.node.setAffineTransform(CGAffineTransform(scaleX: 0.72, y: 0.72))
    CATransaction.commit()
  }

  private func animateGrowth(_ thread: Thread) {
    if reduceMotion {
      // Calm growth: the thread simply comes up, no draw, no pop.
      for grown in [thread.under, thread.glowOuter, thread.glowInner,
                    thread.body, thread.core, thread.node] {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.5
        grown.add(fade, forKey: "grow")
      }
      return
    }
    for shape in [thread.under, thread.glowOuter, thread.glowInner, thread.body, thread.core] {
      let draw = CABasicAnimation(keyPath: "strokeEnd")
      draw.fromValue = 0
      draw.toValue = 1
      draw.duration = 0.5
      draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
      shape.add(draw, forKey: "draw")
    }
    // The tip lands once the thread reaches it.
    let pop = CAKeyframeAnimation(keyPath: "transform.scale")
    pop.values = [0.02, 1.3, 0.95, 1.0]
    pop.keyTimes = [0, 0.45, 0.75, 1]
    pop.duration = 0.45
    pop.beginTime = CACurrentMediaTime() + 0.30
    pop.fillMode = .backwards
    pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
    thread.node.add(pop, forKey: "pop")
  }

  /// Energy flows through the network even at rest: each filament's core
  /// swells and dims on its own slow cycle, decorrelated by id.
  private func addShimmer(to core: CAShapeLayer, id: Int) {
    guard !reduceMotion else { return }
    var rng = SeededRNG(seed: UInt64(id) &* 0x9E37_79B9_7F4A_7C15 &+ 0x51)
    let shimmer = CAKeyframeAnimation(keyPath: "opacity")
    shimmer.values = [1.0, 0.66, 1.0]
    shimmer.keyTimes = [0, 0.5, 1]
    shimmer.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut),
                               CAMediaTimingFunction(name: .easeInEaseOut)]
    shimmer.duration = Double.random(in: 3.4...6.2, using: &rng)
    shimmer.repeatCount = .infinity
    shimmer.beginTime = Self.choreographyEpoch
    shimmer.timeOffset = Double.random(in: 0..<3, using: &rng)
    core.add(shimmer, forKey: "shimmer")
  }

  /// The idle breath: the whole light layer swells and settles over ~4.6 s.
  /// Epoch-anchored so every view of this session breathes as one.
  private func addBreath() {
    guard !reduceMotion, phase != .error else { return }
    let breath = CAKeyframeAnimation(keyPath: "opacity")
    breath.values = [1.0, 0.84, 1.0]
    breath.keyTimes = [0, 0.5, 1]
    breath.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut),
                              CAMediaTimingFunction(name: .easeInEaseOut)]
    breath.duration = 4.6
    breath.repeatCount = .infinity
    breath.beginTime = Self.choreographyEpoch
    breathGroup.add(breath, forKey: "breath")
  }

  // MARK: Applying state

  func apply(samples: [AudioSample], phase newPhase: IndicatorPhase) {
    // A listening view after a finished (or absent) session wakes a new web.
    if newPhase == .listening,
       field.lastPhase == nil || field.lastPhase == .success || field.lastPhase == .error {
      field.beginSession()
      spriteCache = [:]
      rebuild()
    }
    field.lastPhase = newPhase

    if !built { rebuild() }

    if newPhase == .listening {
      let lv = latestLevel(samples)
      Self.sharedEnergy += (lv - Self.sharedEnergy) * (lv > Self.sharedEnergy ? 0.5 : 0.12)
      applyEnergy(Self.sharedEnergy, duration: reduceMotion ? 0.4 : 0.15)
      let result = field.ingest(samples)
      for seg in result.grown { addThread(seg, growIn: true) }
      for tip in result.pulseTips.prefix(2) { sendPulse(to: tip) }
    }

    guard newPhase != phase else { return }
    let old = phase
    phase = newPhase
    // The lifted light relaxes deliberately once the listening is over.
    if old == .listening {
      Self.sharedEnergy = 0
      applyEnergy(0, duration: 0.6)
    }
    switch newPhase {
    case .listening:
      clearCarriers()
      applyPhaseTint(initial: false)
    case .transcribing:
      startCarriers()
    case .success:
      if old != .success { celebrate() }
    case .error:
      mourn()
    }
  }

  /// Voice: the light floor lifts and the heart wakes — halo swelling,
  /// aura brightening. Duration 0 means "resume exactly here", used when a
  /// fresh view inherits the session.
  private func applyEnergy(_ e: CGFloat, duration: TimeInterval) {
    CATransaction.begin()
    CATransaction.setAnimationDuration(duration)
    if duration == 0 { CATransaction.setDisableActions(true) }
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
    lightGroup.opacity = Float(0.84 + 0.16 * e)
    heartAura?.opacity = Float(0.16 + 0.30 * e)
    if let halo = heartHalo {
      halo.opacity = Float(0.42 + 0.45 * e)
      let s = 1.0 + 0.30 * e
      halo.setAffineTransform(CGAffineTransform(scaleX: s, y: s))
    }
    CATransaction.commit()
  }

  private func applyPhaseTint(initial: Bool) {
    CATransaction.begin()
    CATransaction.setAnimationDuration(initial ? 0 : 0.5)
    if initial { CATransaction.setDisableActions(true) }
    for thread in threads.values {
      let kind = thread.hasChildren ? "knot" : "tip"
      thread.node.contents = sprite(kind, radius: Self.tipRadii[thread.depth] * scale)  // crossfades
      thread.under.strokeColor = inkColor()
      thread.glowOuter.strokeColor = glowOuterColor(thread.depth)
      thread.glowInner.strokeColor = glowInnerColor(thread.depth)
      thread.body.strokeColor = bodyColor(thread.depth)
      thread.core.strokeColor = coreColor(thread.depth)
      if phase != .error {
        for lit in [thread.glowOuter, thread.glowInner, thread.body, thread.core] { lit.opacity = 1 }
        thread.node.opacity = thread.hasChildren ? 0.62 : 1
      }
    }
    for s in strataStrokes {
      // Color-forward, ink-light: grey-dominant strata read as dead branches
      // over a bright desktop instead of far light.
      s.layer.strokeColor = s.ink ? pal.ink.withAlphaComponent(0.16 * s.fade).cgColor
                                  : pal.body(s.depth).withAlphaComponent(0.42 * s.fade).cgColor
    }
    for (i, wash) in nebulaLayers.enumerated() {
      wash.contents = sprite(i == 0 ? "washDeep" : "washMid", radius: 150)
    }
    poolLayer.contents = sprite("pool", radius: 150)
    for mote in moteLayers {
      mote.contents = sprite("mote", radius: max(mote.bounds.width / 2, 3))
    }
    heartNode?.contents = sprite("heart", radius: Self.heartRadius * scale)
    heartHalo?.contents = sprite("bloomMid", radius: Self.heartHaloRadius * scale)
    heartAura?.contents = sprite("bloomMid", radius: Self.heartAuraRadius * scale)
    CATransaction.commit()

    if phase != .error && !reduceMotion && breathGroup.animation(forKey: "breath") == nil {
      addBreath()
    }
  }
}

// MARK: - Phase choreography

extension MyceliumView {

  // MARK: Signals

  /// An onset's signal: a comet riding a thread from the heart to a tip —
  /// the word entering the network. One-shot, self-removing.
  private func sendPulse(to tipID: Int) {
    guard !reduceMotion else { return }
    let chain = field.chain(toTipOf: tipID)
    guard !chain.isEmpty else { return }
    let rider = makeComet(length: 24 * scale)
    rider.position = point(MyceliumRules.heart)
    ridersGroup.addSublayer(rider)

    let duration = 0.5 + 0.16 * Double(chain.count)
    let travel = CAKeyframeAnimation(keyPath: "position")
    travel.path = riderPath(chain, homeward: false)
    travel.duration = duration
    travel.calculationMode = .paced
    travel.rotationMode = .rotateAuto
    travel.timingFunction = CAMediaTimingFunction(name: .easeOut)
    let flare = CAKeyframeAnimation(keyPath: "opacity")
    flare.values = [0, 0.95, 0.85, 0]
    flare.keyTimes = [0, 0.15, 0.72, 1]
    flare.duration = duration
    CATransaction.begin()
    CATransaction.setCompletionBlock { rider.removeFromSuperlayer() }
    rider.add(travel, forKey: "ride")
    rider.add(flare, forKey: "flare")
    CATransaction.commit()
  }

  /// A signal made flesh: hot head, melting tail, oriented along its path
  /// by `rotationMode` — plasma in the thread, never a floating dot.
  private func makeComet(length: CGFloat) -> CALayer {
    let girth = length * 0.30
    let rider = CALayer()
    rider.bounds = CGRect(x: 0, y: 0, width: length, height: girth)
    rider.contents = cometSprite(length: length, girth: girth)
    rider.contentsScale = 2
    rider.anchorPoint = CGPoint(x: 0.82, y: 0.5)  // the head rides the path
    rider.opacity = 0
    return rider
  }

  private func makeSpore(radius: CGFloat) -> CALayer {
    let spore = CALayer()
    spore.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
    spore.contents = sprite("mote", radius: max(radius, 3))
    spore.contentsScale = 2
    spore.opacity = 0
    return spore
  }

  /// Transcribing: two staggered signals ride the longest threads home,
  /// tip → heart, on repeat — the network carrying the words back.
  private func startCarriers() {
    applyPhaseTint(initial: false)
    guard !reduceMotion, carriers.isEmpty else { return }
    let lap: Double = 1.6
    for (k, tipID) in field.deepLeaves(2).enumerated() {
      let chain = field.chain(toTipOf: tipID)
      guard let tip = chain.last else { continue }
      let rider = makeComet(length: 28 * scale)
      rider.position = point(tip.to)
      rider.opacity = 0.92  // model value: snapshots see the carrier at its tip
      ridersGroup.addSublayer(rider)
      carriers.append(rider)

      let travel = CAKeyframeAnimation(keyPath: "position")
      travel.path = riderPath(chain, homeward: true)
      travel.duration = lap
      travel.repeatCount = .infinity
      travel.calculationMode = .paced
      travel.rotationMode = .rotateAuto
      travel.timeOffset = lap * Double(k) / 2  // staggered, epoch-anchored
      travel.beginTime = Self.choreographyEpoch
      rider.add(travel, forKey: "carry")
      // The loop seam (heart → back to the tip) hides inside the dark ends.
      let mask = CAKeyframeAnimation(keyPath: "opacity")
      mask.values = [0, 0.92, 0.92, 0]
      mask.keyTimes = [0, 0.16, 0.80, 1]
      mask.duration = lap
      mask.repeatCount = .infinity
      mask.timeOffset = lap * Double(k) / 2
      mask.beginTime = Self.choreographyEpoch
      rider.add(mask, forKey: "flare")
    }
  }

  private func clearCarriers() {
    carriers.forEach { $0.removeFromSuperlayer() }
    carriers = []
  }

  // MARK: Landing and losing

  /// Success: the network agrees at once — a shockwave of gold from the
  /// heart, blooms cascading outward generation by generation, tips
  /// releasing spores, the strata answering — then a warm settled ember.
  private func celebrate() {
    clearCarriers()
    let alreadyDone = field.celebrationDone
    field.celebrationDone = true
    applyPhaseTint(initial: false)

    guard !reduceMotion else {
      // One gentle whole-network brighten instead of the cascade.
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.8)
      lightGroup.opacity = 1
      CATransaction.commit()
      return
    }
    // A re-entered success view (live style switch): already bloomed.
    guard !alreadyDone else { return }

    let now = CACurrentMediaTime()
    shockwave(at: now)
    if let heart = heartNode {
      let pop = CAKeyframeAnimation(keyPath: "transform.scale")
      pop.values = [1, 1.4, 1]
      pop.duration = 0.5
      pop.beginTime = now + 0.05
      pop.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      heart.add(pop, forKey: "bloom")
    }
    if let halo = heartHalo {
      let flash = CAKeyframeAnimation(keyPath: "opacity")
      flash.values = [0.32, 0.9, 0.38]
      flash.keyTimes = [0, 0.25, 1]
      flash.duration = 1.0
      flash.beginTime = now + 0.05
      halo.add(flash, forKey: "bloom")
    }
    bloomThreads(at: now)
    releaseSpores(at: now)
    // The substrate answers: the far webs brighten a breath behind the live one.
    for (group, level) in strataGroups {
      let answer = CAKeyframeAnimation(keyPath: "opacity")
      answer.values = [level, min(1, level * 1.7), level]
      answer.keyTimes = [0, 0.3, 1]
      answer.duration = 1.2
      answer.beginTime = now + 0.25
      answer.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      group.add(answer, forKey: "answer")
    }
  }

  /// One exhale of light swelling from the heart across the whole web — an
  /// agreement, not a firework.
  private func shockwave(at now: CFTimeInterval) {
    let wave = CALayer()
    let R = Self.heartAuraRadius * scale
    wave.bounds = CGRect(x: 0, y: 0, width: R * 2, height: R * 2)
    wave.position = point(MyceliumRules.heart)
    wave.contents = sprite("bloomMid", radius: R)
    wave.contentsScale = 2
    wave.opacity = 0
    ridersGroup.addSublayer(wave)
    let swell = CABasicAnimation(keyPath: "transform.scale")
    swell.fromValue = 0.35
    swell.toValue = max(bounds.width, bounds.height) / R * 0.62
    swell.duration = 1.05
    swell.beginTime = now + 0.05
    swell.fillMode = .backwards
    swell.timingFunction = CAMediaTimingFunction(name: .easeOut)
    let flare = CAKeyframeAnimation(keyPath: "opacity")
    flare.values = [0, 0.55, 0]
    flare.keyTimes = [0, 0.18, 1]
    flare.duration = 1.05
    flare.beginTime = now + 0.05
    flare.fillMode = .backwards
    CATransaction.begin()
    CATransaction.setCompletionBlock { wave.removeFromSuperlayer() }
    wave.add(swell, forKey: "swell")
    wave.add(flare, forKey: "flare")
    CATransaction.commit()
  }

  private func bloomThreads(at now: CFTimeInterval) {
    for thread in threads.values {
      let at = now + 0.12 + 0.09 * Double(thread.depth + 1)
      let pop = CAKeyframeAnimation(keyPath: "transform.scale")
      pop.values = [1, 1.35, 1]
      pop.duration = 0.55
      pop.beginTime = at
      pop.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      thread.node.add(pop, forKey: "bloom")
      // The light swelling through the thread itself.
      for (shape, w) in [(thread.body, Self.bodyWidths[thread.depth]),
                         (thread.core, Self.coreWidths[thread.depth]),
                         (thread.glowInner, Self.glowInnerWidths[thread.depth])] {
        let surge = CAKeyframeAnimation(keyPath: "lineWidth")
        surge.values = [w * scale, w * 1.7 * scale, w * scale]
        surge.duration = 0.55
        surge.beginTime = at
        surge.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shape.add(surge, forKey: "surge")
      }
    }
  }

  /// Spores: a few tips exhale motes that drift up and fade.
  private func releaseSpores(at now: CFTimeInterval) {
    let leaves = field.leaves.shuffled(using: &sporeRNG)
    for seg in leaves.prefix(Int.random(in: 4...6, using: &sporeRNG)) {
      let spore = makeSpore(radius: 3.0 * scale)
      let tip = point(seg.to)
      spore.position = tip
      ridersGroup.addSublayer(spore)
      let begin = now + 0.25 + 0.09 * Double(seg.depth + 1)
        + Double.random(in: 0...0.15, using: &sporeRNG)
      let rise = CABasicAnimation(keyPath: "position.y")
      rise.fromValue = tip.y
      rise.toValue = tip.y + CGFloat.random(in: 8...12, using: &sporeRNG) * scale  // y up: drift up
      rise.duration = 0.9
      rise.beginTime = begin
      rise.fillMode = .backwards
      rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [0, 0.85, 0]
      fade.keyTimes = [0, 0.25, 1]
      fade.duration = 0.9
      fade.beginTime = begin
      fade.fillMode = .backwards
      CATransaction.begin()
      CATransaction.setCompletionBlock { spore.removeFromSuperlayer() }
      spore.add(rise, forKey: "rise")
      spore.add(fade, forKey: "flare")
      CATransaction.commit()
    }
  }

  /// Error: the light drains home — twigs dim first, then the limbs, down
  /// to an ember around the heart, and the whole web droops a breath.
  private func mourn() {
    clearCarriers()
    // Freeze the breath where it is, then still it: removing a running
    // animation snaps to the model otherwise.
    let breathing = breathGroup.presentation()?.opacity ?? breathGroup.opacity
    breathGroup.removeAnimation(forKey: "breath")
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    breathGroup.opacity = breathing
    CATransaction.commit()
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.5)
    breathGroup.opacity = 1
    CATransaction.commit()

    applyPhaseTint(initial: false)

    if reduceMotion {
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.5)
      for thread in threads.values {
        thread.glowLayers.forEach { $0.opacity = 0.15 }
        thread.body.opacity = 0.35
        thread.core.opacity = 0.30
        thread.node.opacity = 0.42
      }
      heartHalo?.opacity = 0.12
      heartAura?.opacity = 0.08
      moteLayers.forEach { $0.opacity = 0.04 }
      CATransaction.commit()
      return
    }

    let now = CACurrentMediaTime()
    for thread in threads.values {
      // Leaves lose their light first — the drain runs inward. The idle
      // shimmer must go before the dim or it fights the drain.
      thread.core.removeAnimation(forKey: "shimmer")
      let begin = now + 0.07 * Double(MyceliumRules.maxDepth - thread.depth)
      thread.glowLayers.forEach { dim($0, to: 0.15, at: begin) }
      dim(thread.body, to: 0.35, at: begin)
      dim(thread.core, to: 0.30, at: begin)
      dim(thread.node, to: 0.42, at: begin)
    }
    let heartAt = now + 0.07 * Double(MyceliumRules.maxDepth + 1)
    dim(heartHalo, to: 0.12, at: heartAt)
    dim(heartAura, to: 0.08, at: heartAt)
    for mote in moteLayers { dim(mote, to: 0.04, at: now + 0.2) }
    for (group, level) in strataGroups {
      group.removeAnimation(forKey: "breath")
      dim(group, to: level * 0.5, at: now + 0.15)
    }

    if let root = layer {
      let droop = CABasicAnimation(keyPath: "transform.translation.y")
      droop.fromValue = 0
      droop.toValue = -2.5 * scale  // y up: the web sinks, not lifts
      droop.duration = 0.8
      droop.timingFunction = CAMediaTimingFunction(name: .easeOut)
      droop.isRemovedOnCompletion = false
      droop.fillMode = .forwards
      root.add(droop, forKey: "droop")
    }
  }

  /// A staggered, snap-free dim: the model takes the target now, the glide
  /// starts on cue from wherever the layer currently is.
  private func dim(_ layer: CALayer?, to target: Float, at begin: CFTimeInterval) {
    guard let layer else { return }
    let current = layer.presentation()?.opacity ?? layer.opacity
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = target
    CATransaction.commit()
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = current
    fade.toValue = target
    fade.duration = 0.5
    fade.beginTime = begin
    fade.fillMode = .backwards
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(fade, forKey: "drain")
  }
}

// MARK: - SwiftUI wrapper

private struct MyceliumHost: NSViewRepresentable {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  let reduceMotion: Bool
  let scale: CGFloat

  func makeNSView(context: Context) -> MyceliumView {
    let view = MyceliumView(frame: NSRect(origin: .zero, size: MyceliumIndicator.designSize))
    view.reduceMotion = reduceMotion
    view.scale = scale
    return view
  }

  func updateNSView(_ view: MyceliumView, context: Context) {
    view.reduceMotion = reduceMotion
    view.scale = scale
    view.apply(samples: samples, phase: phase)
  }
}

struct MyceliumIndicator: View {
  let samples: [AudioSample]
  let phase: IndicatorPhase
  var scale: CGFloat = 1

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static let designSize = CGSize(width: 236, height: 170)

  var body: some View {
    MyceliumHost(samples: samples, phase: phase, reduceMotion: reduceMotion, scale: scale)
      .frame(width: Self.designSize.width * scale,
             height: Self.designSize.height * scale)
      .accessibilityLabel(accessibilityLabel)
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return "Recording — the mycelium grows with your words"
    case .transcribing: return "Transcribing — signals riding the network home"
    case .success: return "Copied — the network blooms"
    case .error: return "Error — the mycelium dimmed"
    }
  }
}
