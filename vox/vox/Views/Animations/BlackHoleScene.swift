import Foundation

/// Black Hole: a hole with a disk of hot gas around it. The picture is computed the way
/// light really travels there (see BlackHoleShader.swift), and the voice feeds the disk:
/// each sound lights it up at the rim and falls inward. While the mic is starting the
/// hole is there, but dark. At the end it swallows its disk and closes.
struct BlackHoleScene {
  static let designSize = CGSize(width: 264, height: 220)
  static let headroom: CGFloat = 44
  static let closingTime: TimeInterval = 0.42
  static let portrait = (center: CGPoint(x: 132, y: 110), height: CGFloat(158))
  /// Points per unit of the hole's mass, at scale 1. The dark disc in the middle is
  /// about ten units wide.
  private static let pointsPerM: CGFloat = 6.2

  private(set) var uniforms = BlackHoleUniforms(presence: 0, ignition: 0)
  /// The voice of the last second or so, newest first, for the shader.
  private(set) var levels = [Float](repeating: 0, count: 64)

  private var time: TimeInterval?
  private var phase: IndicatorPhase = .listening
  private var size = Spring<Float>(0)
  private var closing: Float = 0
  private var meter = VoiceMeter()
  private var voice: Float { meter.value }
  private var speed: Float = 14
  private var sinceError: Float = 10

  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // After a pause, for example when the Mac was busy, go on from where it was.
    let step = Float(min(max(now - (time ?? now), 0), 0.05))
    time = now

    if input.phase != phase {
      phase = input.phase
      if phase == .success { uniforms.flare = 0; uniforms.flarePower = 1 }
      if phase == .error { sinceError = 0 }
    }
    listen(to: input, at: now, step)
    open(input, step)
    burn(input, step)
    drift(input, now, step)
  }

  // MARK: Parts of the frame

  private mutating func listen(to input: IndicatorInput, at now: TimeInterval, _ step: Float) {
    meter.listen(to: input.phase == .listening && input.isLive ? input.level : 0, at: now, step)
    // Read back at fixed ages, so the rings glide instead of moving in steps.
    levels = meter.past(64, every: 1.0 / 48)
  }

  private mutating func open(_ input: IndicatorInput, _ step: Float) {
    if input.isLeaving {
      closing = min(1, closing + step / Float(Self.closingTime))
    } else {
      closing = max(0, closing - step / 0.15)
    }
    size.move(to: 1, frequency: 2.2, damping: 0.76, step)
    guard !input.reduceMotion else {
      // The window fades. The hole itself keeps its size.
      uniforms.presence = 1
      return
    }
    // First the disk falls in, then the ring closes behind it.
    uniforms.presence = size.value * (1 - pow(ramp(closing, 0.3, 1), 2)) + 0.012 * voice
  }

  private mutating func burn(_ input: IndicatorInput, _ step: Float) {
    let isLit = input.phase != .listening || input.isLive
    uniforms.ignition = isLit
      ? min(1, uniforms.ignition + step / 0.9) : max(0, uniforms.ignition - step / 0.3)

    let heat: Float
    let edge: Float
    let targetSpeed: Float
    switch input.phase {
    case .listening: (heat, edge, targetSpeed) = (0.86 + 0.16 * voice, 14.5, 14 + 16 * voice)
    case .transcribing: (heat, edge, targetSpeed) = (1.34, 12.6, 44)
    case .success: (heat, edge, targetSpeed) = (1.0, 14.8, 16)
    case .error: (heat, edge, targetSpeed) = (0.72, 12.4, 4)
    }
    uniforms.heat.approach(heat, in: 0.16, step)
    speed.approach(targetSpeed * (input.reduceMotion ? 0.3 : 1), in: 0.35, step)
    uniforms.diskTime += speed * step

    uniforms.outerEdge.approach(edge, in: 0.4, step)
    uniforms.churn.approach(input.phase == .transcribing && !input.reduceMotion ? 1 : 0, in: 0.3, step)
    uniforms.error.approach(input.phase == .error ? 1 : 0, in: 0.1, step)
    uniforms.voice = voice
    uniforms.voiceGain.approach(input.phase == .listening ? 1 : 0, in: 0.25, step)

    // One ring of light runs outward, once.
    uniforms.flare = min(1, uniforms.flare + step / (input.reduceMotion ? 1.4 : 0.75))
    uniforms.flarePower = input.phase == .success ? pow(1 - uniforms.flare, 1.4) : 0
    uniforms.bloom = 0.15 + 0.07 * voice + 0.10 * uniforms.flarePower
  }

  /// A camera that is never quite still is what makes the picture look deep.
  private mutating func drift(_ input: IndicatorInput, _ now: TimeInterval, _ step: Float) {
    sinceError += step
    uniforms.time = Float(now.truncatingRemainder(dividingBy: 1000))
    guard !input.reduceMotion else {
      (uniforms.tilt, uniforms.roll, uniforms.shift) = (1.47, -0.10, .zero)
      return
    }
    uniforms.tilt = 1.465 + 0.028 * Float(sin(now * 2 * .pi / 13))
    uniforms.roll = -0.10 + 0.022 * Float(sin(now * 2 * .pi / 19 + 1))
    // The shake a Mac gives a wrong password, but smaller.
    let shake = 0.55 * exp(-sinceError * 7) * sin(sinceError * 34)
    uniforms.shift = SIMD2(sinceError < 1 ? shake : 0, 0)
  }

  /// The disk as the shader should see it: while closing, its rim falls inward.
  var frame: BlackHoleUniforms {
    var frame = uniforms
    let fallen = ramp(closing, 0, 0.7)
    frame.outerEdge += (frame.innerEdge * 1.02 - frame.outerEdge) * fallen * fallen
    frame.space = ramp(frame.ignition, 0.1, 0.8) * (1 - fallen)
    return frame
  }
}

extension BlackHoleScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(source: BlackHoleShader.source, textures: { device, library, queue in
      [LightPaths.texture(device), BlackHoleGas.texture(device, library, queue)]
    }))

  func uniforms(for size: CGSize) -> [UInt8] {
    var frame = self.frame
    frame.pixelsPerM = Float(
      size.width / Self.designSize.width * Self.pointsPerM)
    return frame.bytes(levels: levels, size: size)
  }
}
