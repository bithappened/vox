// swift-format-ignore-file
// swiftlint:disable identifier_name
// Firefly choreography: compact math notation and dense layer configuration
// are deliberate — authored like art directions, same as the other art files.

import AppKit
import SwiftUI

// MARK: - Fireflies
//
// A small drift of fireflies gathers to listen. Each mote is an ink-dark
// little body with a painted lantern — a real radial-gradient sprite, hot
// core into saturated amber, so the light reads over dark desktops and the
// warm mid-tones plus the ink body read over white. Wander, bob and blink
// run as repeating Core Animation loops on the render server; the voice
// reaches in through short transactions (lanterns swell, the swarm leans
// inward). Transcribing passes a blink around the swarm; success is one
// synchronized flash; on error the light cools and everything slows —
// literally, via the container layer's timing speed.

private struct MoteSeed {
  let home: CGPoint      // unit-space anchor of its wander loop
  let loopR: CGFloat     // wander loop radius (unit space)
  let period: Double     // seconds per lap
  let blinkPeriod: Double
  let depth: Int         // 0 back … 2 front
}

private func moteSeeds() -> [MoteSeed] {
  // Hand-placed anchors — a loose, natural scatter (no RNG: the swarm should
  // look composed, and Reduce Motion shows these positions verbatim). Depth
  // varies so the drift has air: back motes small and faint, front motes
  // bright and near.
  let homes: [(home: CGPoint, depth: Int)] = [
    (CGPoint(x: 0.16, y: 0.28), 1), (CGPoint(x: 0.34, y: 0.60), 2),
    (CGPoint(x: 0.54, y: 0.22), 0), (CGPoint(x: 0.67, y: 0.52), 1),
    (CGPoint(x: 0.84, y: 0.30), 0), (CGPoint(x: 0.24, y: 0.76), 0),
    (CGPoint(x: 0.73, y: 0.79), 2), (CGPoint(x: 0.47, y: 0.85), 1),
    (CGPoint(x: 0.90, y: 0.60), 1), (CGPoint(x: 0.09, y: 0.52), 0)
  ]
  return homes.enumerated().map { i, spec in
    MoteSeed(home: spec.home,
             loopR: 0.055 + 0.030 * CGFloat((i * 3) % 3),
             period: 7.0 + 1.7 * Double((i * 5) % 4),
             blinkPeriod: 2.2 + 0.55 * Double((i * 7) % 5),
             depth: spec.depth)
  }
}

// MARK: - Lantern sprites

/// A painted lantern: saturated warm body first (the part a white desktop
/// keeps), hot core second (the part the night keeps). CALayer shadows never
/// made anyone believe in a firefly.
private struct LanternLook { let hot: NSColor; let deep: NSColor }

private func lanternSprite(radius R: CGFloat, look: LanternLook) -> CGImage? {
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
  radial(look.deep, [(0, 0.30), (0.42, 0.26), (0.72, 0.16), (1, 0)], radius: R)
  radial(look.hot, [(0, 0.95), (0.38, 0.60), (0.72, 0.16), (1, 0)], radius: R * 0.78)
  return ctx.makeImage()
}

// MARK: - Layer view

final class FirefliesView: NSView {
  private struct Mote {
    let container: CALayer  // voice-reactive halo & gather live here
    let traveler: CALayer   // autonomous wander + bob
    let body: CALayer
    let glow: CALayer
    let halo: CALayer
    let seed: MoteSeed
  }

  private var motes: [Mote] = []
  private var swarm = CALayer()          // phase tint / gather / slowdown
  private var phase: IndicatorPhase = .listening
  private var spriteCache: [String: CGImage] = [:]
  var reduceMotion = false

  /// Session-scoped voice energy (like the constellation's shared field):
  /// the gather lean and halo bloom must survive the view swap at each
  /// phase change, then relax on purpose — never snap.
  private static var sharedEnergy: CGFloat = 0

  /// One media-time epoch for every FirefliesView this process creates.
  /// SwiftUI swaps the indicator view at each phase change; with all
  /// repeating choreography anchored here, a rebuilt view lands on exactly
  /// the swarm the last view showed — same positions, same headings,
  /// mid-wingbeat — instead of teleporting everyone home.
  private static let choreographyEpoch: CFTimeInterval = CACurrentMediaTime()

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) unused") }

  override func layout() {
    super.layout()
    if motes.isEmpty { build() }
  }

  // MARK: Sprites

  private func look() -> LanternLook {
    switch phase {
    case .listening: return LanternLook(hot: NSColor(red: 0.93, green: 0.98, blue: 0.60, alpha: 1),
                                        deep: NSColor(red: 0.48, green: 0.54, blue: 0.10, alpha: 1))
    case .transcribing: return LanternLook(hot: NSColor(red: 0.64, green: 0.93, blue: 0.98, alpha: 1),
                                           deep: NSColor(red: 0.10, green: 0.42, blue: 0.55, alpha: 1))
    case .success: return LanternLook(hot: NSColor(red: 1.0, green: 0.88, blue: 0.45, alpha: 1),
                                      deep: NSColor(red: 0.66, green: 0.40, blue: 0.06, alpha: 1))
    case .error: return LanternLook(hot: NSColor(red: 0.74, green: 0.79, blue: 0.86, alpha: 1),
                                    deep: NSColor(red: 0.28, green: 0.33, blue: 0.42, alpha: 1))
    }
  }

  private func glowSprite(depth: Int) -> CGImage? {
    let cls: String
    switch phase {
    case .listening: cls = "leaf"
    case .transcribing: cls = "ice"
    case .success: cls = "gold"
    case .error: cls = "ash"
    }
    let key = "glow-\(depth)-\(cls)"
    if let hit = spriteCache[key] { return hit }
    let image = lanternSprite(radius: [4.2, 5.6, 7.2][depth], look: look())
    spriteCache[key] = image
    return image
  }

  private func haloSprite(depth: Int) -> CGImage? {
    let key = "halo-\(depth)"
    if let hit = spriteCache[key] { return hit }
    // The voice halo stays leaf-warm in every phase; only its opacity moves.
    let warm = LanternLook(hot: NSColor(red: 0.95, green: 1.0, blue: 0.72, alpha: 1),
                           deep: NSColor(red: 0.55, green: 0.62, blue: 0.20, alpha: 1))
    let image = lanternSprite(radius: [9, 12, 15.5][depth], look: warm)
    spriteCache[key] = image
    return image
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

    // Back motes first so the near ones paint over them.
    for seed in moteSeeds().sorted(by: { $0.depth < $1.depth }) {
      let mote = makeMote(seed: seed)
      swarm.addSublayer(mote.container)
      motes.append(mote)
      if !reduceMotion {
        addWander(mote)
        addBob(mote)
      }
      if !reduceMotion && phase == .listening { addBlink(mote) }
    }
    applyPhase(initial: true)
    // Pick up the gather exactly where the previous view left it.
    applyEnergy(Self.sharedEnergy, duration: 0)
  }

  private func makeMote(seed: MoteSeed) -> Mote {
    let home = unitPoint(seed.home)
    let s: CGFloat = [0.70, 1.0, 1.28][seed.depth]

    let container = CALayer()
    container.frame = swarm.bounds

    let traveler = CALayer()
    traveler.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
    traveler.position = home
    container.addSublayer(traveler)

    // rotateAuto points local +x along the flight direction: the ink head
    // leads, the lit abdomen trails — a firefly, not a badge on a ball.
    let lanternX = 8 - 1.6 * s

    // A wide halo the voice inflates — separate from the blink so the two
    // never fight over one property.
    let halo = CALayer()
    let hr: CGFloat = [9, 12, 15.5][seed.depth]
    halo.bounds = CGRect(x: 0, y: 0, width: hr * 2, height: hr * 2)
    halo.position = CGPoint(x: lanternX, y: 8)
    halo.contents = haloSprite(depth: seed.depth)
    halo.contentsScale = 2
    halo.opacity = 0
    traveler.addSublayer(halo)

    // The ink body — a tiny tilted capsule, legible on white like a real
    // silhouette against the sky at dusk. Its head pokes out past the glow.
    let body = CALayer()
    body.bounds = CGRect(x: 0, y: 0, width: 6.0 * s, height: 2.8 * s)
    body.position = CGPoint(x: 8 + 1.0 * s, y: 8)
    body.cornerRadius = 1.4 * s
    body.backgroundColor = NSColor(red: 0.17, green: 0.13, blue: 0.09,
                                   alpha: seed.depth == 0 ? 0.62 : 0.90).cgColor
    traveler.addSublayer(body)

    // The lantern overlaps the body's rear half — the abdomen is the light.
    let glow = CALayer()
    let gr: CGFloat = [4.2, 5.6, 7.2][seed.depth]
    glow.bounds = CGRect(x: 0, y: 0, width: gr * 2, height: gr * 2)
    glow.position = CGPoint(x: lanternX, y: 8)
    glow.contents = glowSprite(depth: seed.depth)
    glow.contentsScale = 2
    glow.opacity = seed.depth == 0 ? 0.72 : 1.0
    traveler.addSublayer(glow)

    return Mote(container: container, traveler: traveler, body: body,
                glow: glow, halo: halo, seed: seed)
  }

  private func addWander(_ mote: Mote) {
    let seed = mote.seed
    let home = unitPoint(seed.home)
    let r = seed.loopR * min(bounds.width, bounds.height) * [0.8, 1.0, 1.25][seed.depth]
    // A lazy loop; rotateAuto keeps the body nose-first, lantern trailing.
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
    travel.beginTime = Self.choreographyEpoch
    mote.traveler.add(travel, forKey: "wander")
  }

  /// A second, smaller rhythm layered additively over the loop — real
  /// insects never fly a clean ellipse.
  private func addBob(_ mote: Mote) {
    let seed = mote.seed
    let bob = CAKeyframeAnimation(keyPath: "position.y")
    let amp = 2.2 + 1.4 * Double(seed.depth)
    bob.values = [0, amp, 0, -amp * 0.8, 0]
    bob.keyTimes = [0, 0.28, 0.52, 0.78, 1]
    bob.duration = 1.7 + Double((seed.home.x * 13).truncatingRemainder(dividingBy: 1.3))
    bob.repeatCount = .infinity
    bob.isAdditive = true
    bob.timeOffset = Double(seed.home.y) * 2
    bob.beginTime = Self.choreographyEpoch
    mote.traveler.add(bob, forKey: "bob")
  }

  /// The firefly waveform: a fast bloom, a slow fade, a long dark.
  private func addBlink(_ mote: Mote) {
    let blink = CAKeyframeAnimation(keyPath: "opacity")
    let floorGlow: Float = mote.seed.depth == 0 ? 0.16 : 0.22
    blink.values = [floorGlow, 1.0, 0.52, floorGlow, floorGlow]
    blink.keyTimes = [0, 0.12, 0.32, 0.66, 1]
    blink.timingFunctions = [CAMediaTimingFunction(name: .easeOut),
                             CAMediaTimingFunction(name: .easeIn),
                             CAMediaTimingFunction(name: .easeOut),
                             CAMediaTimingFunction(name: .linear)]
    blink.duration = mote.seed.blinkPeriod
    blink.repeatCount = .infinity
    blink.timeOffset = mote.seed.blinkPeriod * Double(mote.seed.home.y)
    blink.beginTime = Self.choreographyEpoch
    mote.glow.add(blink, forKey: "blink")
  }

  /// Transcribing: the blink travels the swarm mote to mote, like a word
  /// being passed along.
  private func addCascade() {
    guard !reduceMotion else { return }
    let ordered = motes.sorted {
      let a = unitPoint($0.seed.home), b = unitPoint($1.seed.home)
      return atan2(a.y - bounds.midY, a.x - bounds.midX) < atan2(b.y - bounds.midY, b.x - bounds.midX)
    }
    let lap = 1.7
    let now = CACurrentMediaTime()
    for (rank, mote) in ordered.enumerated() {
      // Hand the opacity from blink to cascade without a snap: freeze the
      // presentation value into the model, glide to the cascade floor, and
      // only then let the wave arrive.
      let current = mote.glow.presentation()?.opacity ?? mote.glow.opacity
      mote.glow.removeAnimation(forKey: "blink")
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      mote.glow.opacity = current
      CATransaction.commit()
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.30)
      mote.glow.opacity = 0.20
      CATransaction.commit()
      let pulse = CAKeyframeAnimation(keyPath: "opacity")
      pulse.values = [0.20, 1.0, 0.20, 0.20]
      pulse.keyTimes = [0, 0.14, 0.42, 1]
      pulse.duration = lap
      pulse.repeatCount = .infinity
      pulse.beginTime = now + 0.35 + lap * Double(rank) / Double(motes.count)
      mote.glow.add(pulse, forKey: "cascade")
    }
  }

  // MARK: Applying state

  func apply(samples: [AudioSample], phase newPhase: IndicatorPhase) {
    if motes.isEmpty { build() }

    if newPhase == .listening {
      let lv = latestLevel(samples)
      Self.sharedEnergy += (lv - Self.sharedEnergy) * (lv > Self.sharedEnergy ? 0.5 : 0.12)
      applyEnergy(Self.sharedEnergy, duration: reduceMotion ? 0.4 : 0.15)
    }

    guard newPhase != phase else { return }
    let old = phase
    phase = newPhase
    applyPhase(initial: false)
    // The swarm un-gathers deliberately once the listening is over.
    Self.sharedEnergy = 0
    applyEnergy(0, duration: 0.6)
    switch newPhase {
    case .transcribing: addCascade()
    case .success: if old != .success { flashTogether() }
    default: break
    }
  }

  private func applyPhase(initial: Bool) {
    CATransaction.begin()
    CATransaction.setAnimationDuration(initial ? 0 : 0.5)
    for mote in motes {
      mote.glow.contents = glowSprite(depth: mote.seed.depth)  // crossfades
      mote.body.opacity = phase == .error ? 0.7 : 1
    }
    // Error stuns the swarm: everything keeps moving, at half tempo, dim.
    swarm.timeOffset = swarm.convertTime(CACurrentMediaTime(), from: nil)
    swarm.beginTime = CACurrentMediaTime()
    swarm.speed = phase == .error ? 0.35 : 1.0
    CATransaction.commit()

    switch phase {
    case .error:
      for mote in motes {
        let current = mote.glow.presentation()?.opacity ?? mote.glow.opacity
        mote.glow.removeAnimation(forKey: "blink")
        mote.glow.removeAnimation(forKey: "cascade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mote.glow.opacity = current
        CATransaction.commit()
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.5)
        mote.glow.opacity = 0.38
        CATransaction.commit()
      }
    case .listening:
      for mote in motes {
        mote.glow.removeAnimation(forKey: "cascade")
        mote.glow.opacity = mote.seed.depth == 0 ? 0.72 : 1.0
      }
      if !reduceMotion {
        for mote in motes where mote.glow.animation(forKey: "blink") == nil {
          addBlink(mote)
        }
      }
    default:
      break
    }
  }

  /// Voice: lanterns swell and brighten, halos bloom, and the whole swarm
  /// leans gently toward the middle — gathering to listen. Duration 0 means
  /// "resume exactly here", used when a fresh view inherits the session.
  private func applyEnergy(_ e: CGFloat, duration: TimeInterval) {
    CATransaction.begin()
    CATransaction.setAnimationDuration(duration)
    if duration == 0 { CATransaction.setDisableActions(true) }
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
    for mote in motes {
      mote.halo.opacity = e > 0.01 ? Float(0.06 + 0.60 * e) : 0
      let swell = 1.0 + 0.30 * e
      mote.glow.setAffineTransform(CGAffineTransform(scaleX: swell, y: swell))
    }
    let lean = 1.0 - 0.11 * e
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
      // The flash launches from wherever the lantern is right now and
      // leaves it resting bright — no snap in, no snap out.
      let current = mote.glow.presentation()?.opacity ?? mote.glow.opacity
      mote.glow.removeAnimation(forKey: "blink")
      mote.glow.removeAnimation(forKey: "cascade")
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      mote.glow.opacity = 0.85
      CATransaction.commit()
      let flash = CAKeyframeAnimation(keyPath: "opacity")
      flash.values = [Double(current), 1.0, 0.55, 1.0, 0.85]
      flash.keyTimes = [0, 0.16, 0.40, 0.60, 1]
      flash.duration = 0.9
      flash.beginTime = now  // the same instant for every mote — the point
      flash.fillMode = .backwards
      mote.glow.add(flash, forKey: "cheer")
      let pop = CAKeyframeAnimation(keyPath: "transform.scale")
      pop.values = [1.0, 1.35, 1.0]
      pop.keyTimes = [0, 0.3, 1]
      pop.duration = 0.9
      pop.beginTime = now
      mote.glow.add(pop, forKey: "cheerPop")
      let swell = CAKeyframeAnimation(keyPath: "opacity")
      swell.values = [0, 0.75, 0.2]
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
