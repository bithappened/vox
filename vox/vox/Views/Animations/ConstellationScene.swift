// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import simd

// MARK: - Scene

/// Constellation: a glass ball with a piece of the night sky in it. Each phrase lights the
/// next star of a real constellation, and the lines between them draw themselves. A shader
/// draws the ball (see ConstellationShader.swift). This decides in each frame which stars
/// burn and how far the lines have grown, from what vox is doing and how loud the voice is.
/// Light may flare up in an instant, but nothing gets from one place to another without
/// the way between.
///
/// While the mic is starting the sky is dark. At the end the ball shrinks away.
struct ConstellationScene {
  /// The space at the sides is for the shadow and the light on the desk.
  static let designSize = CGSize(width: 210, height: 200)
  static let headroom: CGFloat = 14
  static let closingTime: TimeInterval = 0.25
  static let portrait = (center: CGPoint(x: 105, y: 99), height: CGFloat(188))
  /// Seconds of silence after which the next star begins to beckon.
  static let patience: Float = 2.2

  private(set) var figure: StarFigure
  private(set) var voice = VoiceMeter()
  /// 0 gone, 1 full size.
  private(set) var presence: Float = 0
  private(set) var comet = Comet()
  private(set) var ring = Ring()
  private(set) var meteors: [Meteor?] = [nil, nil, nil]

  /// The session: it deals the figure and turns phrases into stars.
  private let field: ConstellationField
  private var chance: SeededRNG

  private var time: TimeInterval?
  private var clock: Float = 0
  private var phase: IndicatorPhase = .listening
  private var sincePhase: Float = 0
  private var calm = false
  private var nextSample: Float = 0
  private var silentFor: Float = 0

  // Coming and going
  private var size = Spring<Float>(0.3)
  private var closing: Float = 0
  /// The light of the whole figure. It goes out before the next figure takes its place.
  private var figureLight: Float = 0
  private var isNextFigureDue = false

  // The sky
  private var dawn: Float = 0
  private var gold: Float = 0
  private var error: Float = 0
  private var turn: Float
  private var turnSpeed: Float = 0
  private var sway: Float = 0

  // The signature
  private var drawn: Float = 0
  private var drawingLight: Float = 0
  private var nameLight: Float = 0
  private var written: Float = 0

  init() { self.init(field: ConstellationField(), seed: UInt64(Date().timeIntervalSince1970 * 1000)) }
  init(seed: UInt64) { self.init(field: ConstellationField(deck: FigureDeck()), seed: seed) }

  private init(field: ConstellationField, seed: UInt64) {
    self.field = field
    chance = SeededRNG(seed: seed)
    field.beginSession(seed: chance.next())
    figure = StarFigure(field.chart)
    turn = Float.random(in: 0..<(2 * .pi), using: &chance)
  }

  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // After a pause, for example when the Mac was busy, go on from where it was.
    let step = Float(min(max(now - (time ?? now), 0), 0.05))
    time = now
    clock += step
    sincePhase += step
    calm = input.reduceMotion

    if input.phase != phase { change(to: input.phase) }
    dealNextFigure(step)
    listen(to: input, at: now, step)
    comeAndGo(input, step)
    travel(step)
    spread(step)
    shine(step)
    sign(step)
    fly(step)
    turnSky(input, step)
  }

  // MARK: What happens

  private mutating func change(to next: IndicatorPhase) {
    phase = next
    sincePhase = 0
    switch next {
    case .listening:
      isNextFigureDue = true
    case .transcribing:
      // Still visible from a moment ago: it goes on from where it is.
      if !calm, comet.light < 0.02 { comet = Comet(at: figure.latest) }
    case .success:
      guard !calm, ring.isOver else { break }
      let start = comet.light > 0.3 ? comet.place(in: figure) : figure.center
      ring = Ring(center: start)
    case .error:
      break
    }
  }

  /// A new dictation gets a new figure. The old one goes dark first, so that no star
  /// is seen to jump.
  private mutating func dealNextFigure(_ step: Float) {
    guard isNextFigureDue else {
      figureLight = min(1, figureLight + step / 0.3)
      return
    }
    figureLight = max(0, figureLight - step / 0.2)
    guard figureLight == 0, drawingLight < 0.01, nameLight < 0.01 else { return }
    isNextFigureDue = false
    field.beginSession(seed: chance.next())
    figure = StarFigure(field.chart)
    comet = Comet()
    (drawn, written, silentFor) = (0, 0, 0)
  }

  private mutating func listen(to input: IndicatorInput, at now: TimeInterval, _ step: Float) {
    let isListening = input.phase == .listening && input.isLive && !input.isLeaving
    voice.listen(to: isListening ? input.level : 0, at: now, step)
    silentFor = voice.value > 0.22 || !isListening ? 0 : silentFor + step
    guard isListening, !isNextFigureDue else { return }
    // The gate counts samples, so it gets them at the pace of the mic and not of the
    // screen.
    guard clock >= nextSample else { return }
    nextSample = clock + 1.0 / 30
    let heard = field.ingest([AudioSample(level: voice.value, time: TimeInterval(clock))])
    for star in heard.ignited { figure.light(star) }
    for _ in 0..<heard.meteors { sendMeteor() }
  }
}

// MARK: Light

extension ConstellationScene {
  private mutating func shine(_ step: Float) {
    let isFailing = phase == .error
    error.approach(isFailing ? 1 : 0, in: 0.16, step)
    gold.approach(phase == .success ? 1 : 0, in: phase == .success ? 0.16 : 0.12, step)

    for index in figure.stars.indices {
      let star = figure.stars[index]
      var goal: Float = star.isLit ? 1 : 0
      if isFailing, star.isLit { goal = sincePhase > goingOut(star: index) ? 0.34 : 1 }
      if calm, phase == .transcribing {
        // Without a traveling light, the stars brighten in turn.
        goal = 0.55 + 0.45 * sin(sincePhase * 1.8 - Float(index) * 0.7)
      }
      if phase == .listening, index == beckoning { goal = max(goal, 0.42 * beckon) }
      let isGolden = phase == .success && (calm || star.isGolden)
      figure.stars[index].shine(goal, gold: isGolden ? 1 : 0, isCalm: calm, step)
    }
    for index in figure.lines.indices {
      let isOut = isFailing && sincePhase > goingOut(line: index)
      figure.lines[index].grow(isOut: isOut, isCalm: calm, step)
    }
  }

  /// When a line goes out after an error. The youngest goes first.
  private func goingOut(line: Int) -> Float {
    0.12 + 0.09 * Float(figure.lines.count - 1 - (figure.lines[line].order ?? 0))
  }

  /// A star falls to embers once its last line is out.
  private func goingOut(star: Int) -> Float {
    let own = figure.lines.indices.filter { figure.lines[$0].a == star || figure.lines[$0].b == star }
    return own.map(goingOut(line:)).max() ?? 0.2
  }

  /// The star that the next phrase will light. It pulses softly after a while of
  /// silence and says: go on.
  private var beckoning: Int? {
    let order = figure.chart.igniteOrder
    return field.litCount < order.count ? order[field.litCount] : nil
  }
  private var beckon: Float {
    let wait = ramp(silentFor, Self.patience, Self.patience + 0.6)
    return wait * (calm ? 0.7 : 0.5 - 0.5 * cos((silentFor - Self.patience) * 2.6))
  }

  /// The ring of a success. Where it passes, stars turn to gold, and those your words
  /// left dark light up.
  private mutating func spread(_ step: Float) {
    ring.run(step)
    guard phase == .success else { return }
    for index in figure.stars.indices where !figure.stars[index].isGolden {
      let star = figure.stars[index]
      guard calm || ring.radius > distance(star.place, ring.center) else { continue }
      figure.stars[index].isGolden = true
      if !star.isLit { figure.light(index, within: 0.16) }
      figure.stars[index].spark()
    }
  }

  /// The drawing and the name of the figure, for a moment, once it is complete.
  private mutating func sign(_ step: Float) {
    let isWhole = figure.isComplete && !isNextFigureDue
    let isWon = phase == .success && isWhole && sincePhase > 0.28
    let isNamed = isWon || phase == .listening && isWhole
    if isWon {
      drawn = calm ? 1 : min(1, drawn + step / 0.75)
      drawingLight.approach(sincePhase > 1.5 ? 0.55 : 1, in: calm ? 0.4 : 0.12, step)
    } else {
      drawingLight.approach(0, in: 0.07, step)
      if drawingLight < 0.01 { drawn = 0 }
    }
    if isNamed {
      written = calm ? 1 : min(1, written + step / 0.6)
      nameLight.approach(1, in: calm ? 0.4 : 0.1, step)
    } else {
      nameLight.approach(0, in: 0.07, step)
      if nameLight < 0.01 { written = 0 }
    }
  }
}

// MARK: Motion

extension ConstellationScene {
  private mutating func comeAndGo(_ input: IndicatorInput, _ step: Float) {
    if input.isLeaving {
      closing = min(1, closing + step / Float(Self.closingTime))
    } else {
      closing = max(0, closing - step / 0.12)
    }
    size.move(to: 1, frequency: 2.4, damping: 0.70, step)
    // The window fades when motion is reduced. The ball keeps its size.
    presence = calm ? 1 : max(0.001, size.value * (1 - ramp(closing, 0.10, 1)))

    let isAwake = input.phase != .listening || input.isLive
    dawn.approach(isAwake ? 1 : 0, in: isAwake ? 0.28 : 0.12, step)
  }

  /// The point of light that goes from star to star while vox transcribes.
  private mutating func travel(_ step: Float) {
    let isTraveling = phase == .transcribing && !calm
    comet.light.approach(isTraveling ? 1 : 0, in: isTraveling ? 0.10 : 0.07, step)
    guard comet.light > 0.01 else { return }
    let arrived = comet.move(in: &figure, step, using: &chance)
    if let arrived { figure.stars[arrived].spark(0.6) }
  }

  private mutating func turnSky(_ input: IndicatorInput, _ step: Float) {
    let goal: Float
    switch input.phase {
    case .listening: goal = input.isLive ? 0.045 + 0.03 * voice.value : 0.02
    case .transcribing: goal = 0.26
    case .success: goal = 0.10
    case .error: goal = 0.015
    }
    turnSpeed.approach(calm ? 0 : goal, in: calm ? 0.05 : 0.5, step)
    if !calm { turn = (turn + turnSpeed * step).truncatingRemainder(dividingBy: 2 * .pi) }
    sway.approach(calm ? 0 : 1, in: 0.8, step)
  }

  /// A shooting star, for a phrase that finds the figure complete.
  private mutating func sendMeteor() {
    guard !calm, let free = meteors.firstIndex(where: { $0 == nil }) else { return }
    meteors[free] = Meteor(using: &chance)
  }

  private mutating func fly(_ step: Float) {
    for index in meteors.indices {
      meteors[index]?.age += step
      if let meteor = meteors[index], meteor.age >= Meteor.life { meteors[index] = nil }
    }
  }
}

// MARK: - Frame

/// What the shader needs to know about one frame. Mirrors `Uniforms` in
/// ConstellationShader.swift: same fields, same order.
struct ConstellationUniforms {
  /// A turn and a move, as three rows with the offset in w.
  struct Rows { var x, y, z: SIMD4<Float> }

  var resolution = SIMD2<Float>(0, 0)
  var time: Float = 0
  var presence: Float = 1

  var camera = SIMD4<Float>(0.14, 10, ConstellationUniforms.halfHeight, 1.02)
  var mood: SIMD4<Float>
  var toSky: Rows
  var toFigure: Rows
  var comet: SIMD4<Float>
  var ring: SIMD4<Float>
  var signature: SIMD4<Float>
  var name: SIMD4<Float>

  /// Half of what the picture shows of the ball's world, from top to bottom. The ball
  /// has a radius of 1.
  static let halfHeight: Float = 1.32
  static let stars = 10
  static let lines = 10
}

extension ConstellationScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(
      source: ConstellationShader.source, separatesGlow: true,
      detail: { size in
        // Twice as fine as the screen, up to what a GPU draws in a few milliseconds. A
        // slower one gets less from the stage.
        max(0.75, min(2, (5_500_000 / (size.width * size.height)).squareRoot()))
      },
      textures: ConstellationSky.textures, framesPerSecond: 60))

  func uniforms(for size: CGSize) -> [UInt8] {
    var frame = self.frame
    frame.resolution = SIMD2(Float(size.width), Float(size.height))
    var bytes = withUnsafeBytes(of: &frame) { Array($0) }
    lists.withUnsafeBytes { bytes.append(contentsOf: $0) }
    return bytes
  }

  /// The figure sways a little, so its stars shift against each other and against the
  /// sky behind them.
  private var figureTurn: simd_float3x3 {
    simd_float3x3(
      simd_quatf(angle: sway * 0.20 * sin(clock * 0.55), axis: [0, 1, 0])
        * simd_quatf(angle: sway * 0.06 * sin(clock * 0.41 + 1), axis: [1, 0, 0]))
  }

  var frame: ConstellationUniforms {
    // The sky turns around the axis of its bright band, so the band keeps its place.
    let axis = simd_quatf(from: [0, 0, 1], to: normalize([-0.40, 0.86, 0.30]))
    let toSky = simd_float3x3(simd_quatf(angle: -turn, axis: [0, 0, 1]) * axis.inverse)
    let toFigure = figureTurn.transpose
    return ConstellationUniforms(
      time: clock, presence: presence,
      mood: [dawn * (1 - ramp(closing, 0, 0.9)), voice.value, gold, error],
      toSky: Self.rows(toSky, .zero),
      toFigure: Self.rows(toFigure, -(toFigure * figure.center)),
      comet: SIMD4(figureTurn * (comet.place(in: figure) - figure.center) + figure.center, comet.light * figureLight),
      ring: SIMD4(ring.center, ring.radius),
      signature: [ring.light, drawingLight, drawn, figureLight],
      name: [
        Float(figure.number), nameLight, written,
        Float(ConstellationName.lines[figure.number].width / ConstellationName.letterHeight)
      ])
  }

  /// The lists that follow the fixed part: stars, their light, lines, their light, the
  /// shooting stars and the voice of the last moments.
  private var lists: [SIMD4<Float>] {
    let turn = figureTurn
    func fill(_ list: [SIMD4<Float>], _ count: Int) -> [SIMD4<Float>] {
      list + [SIMD4<Float>](repeating: .zero, count: count - list.count)
    }
    let stars = figure.stars.map { SIMD4(turn * ($0.place - figure.center) + figure.center, $0.size) }
    let lights = figure.stars.map { SIMD4($0.glow, $0.flash, $0.gold, 1) }
    let lines = figure.lines.map { line in
      let grown = line.isBackward ? SIMD2(1 - line.drawn, 1) : SIMD2(0, line.drawn)
      return SIMD4(Float(line.a), Float(line.b), grown.x, grown.y)
    }
    let trails = figure.lines.indices.map { index in
      let pass = comet.passed(index)
      return SIMD4(figure.lines[index].light, pass.x, pass.y, figure.lines[index].length)
    }
    let flights = meteors.flatMap { $0?.ends ?? [.zero, .zero] }
    let heard = voice.past(16, every: 0.04)
    let voices = (0..<4).map { SIMD4(heard[$0 * 4], heard[$0 * 4 + 1], heard[$0 * 4 + 2], heard[$0 * 4 + 3]) }
    return fill(stars, ConstellationUniforms.stars) + fill(lights, ConstellationUniforms.stars)
      + fill(lines, ConstellationUniforms.lines) + fill(trails, ConstellationUniforms.lines) + flights + voices
  }

  private static func rows(_ turn: simd_float3x3, _ offset: SIMD3<Float>) -> ConstellationUniforms.Rows {
    let t = turn.transpose
    return .init(x: SIMD4(t[0], offset.x), y: SIMD4(t[1], offset.y), z: SIMD4(t[2], offset.z))
  }
}
