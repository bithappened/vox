import Foundation

/// Speech lights the network from the inside out. While the text is on its
/// way, pulses travel inward and the loops draw together around one point.
struct SingularityScene: ShaderScene {
  static let designSize = CGSize(width: 246, height: 224)
  static let portrait = (center: CGPoint(x: 123, y: 112), height: CGFloat(202))
  static let headroom: CGFloat = 20
  static let closingTime: TimeInterval = 0.38
  static let painter = ShaderPainter(
    .init(
      source: SingularityShader.source,
      detail: { min(3, max(1, sqrt(2_600_000 / ($0.width * $0.height)))) },
      renderer: { device, library, _ in SingularityRenderer(device, library) },
      framesPerSecond: 60))

  private var previous: TimeInterval?
  private var clock: TimeInterval = 0
  private var phase: IndicatorPhase = .listening
  private var age: Float = 0
  private var meter = VoiceMeter()
  private var focus = Spring<Float>(0)
  private var presence: Float = 0
  private(set) var frame = SingularityUniforms()

  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    let step = Float(min(0.05, max(0, now - (previous ?? now))))
    previous = now
    clock += Double(step)
    age = input.phase == phase ? age + step : 0
    phase = input.phase
    let live = !input.isLeaving && (phase != .listening || input.isLive)
    let hearing = live && phase == .listening
    meter.listen(to: hearing ? input.level : 0, at: clock, step)
    frame.voice = meter.value
    let levels = meter.past(16, every: 0.043)
    for index in levels.indices {
      frame.echo[index].approach(levels[index], in: 0.035, step)
    }

    frame.light.approach(live ? 1 : 0, in: live ? 0.11 : 0.07, step)
    frame.motion.approach(input.reduceMotion ? 0 : 1, in: 0.14, step)
    frame.working.approach(phase == .transcribing ? 1 : 0, in: 0.15, step)
    frame.error.approach(phase == .error ? 1 : 0, in: 0.16, step)
    frame.done.approach(phase == .success ? 1 : 0, in: 0.16, step)
    // The network remembers the time spent speaking, including across pauses.
    if hearing {
      frame.growth.approach(1, in: 2.4, step * meter.value)
    } else if phase == .listening || input.isLeaving {
      frame.growth.approach(0, in: 0.13, step)
    }

    let charge = phase == .success ? 1 - ramp(age, 0.12, 0.34) : 0
    focus.move(to: phase == .transcribing ? 0.67 : charge, frequency: 2.35, damping: 0.74, step)
    frame.focus = max(0, focus.value) * frame.motion
    let burst = phase == .success ? ramp(age, 0.08, 0.22) * (1 - ramp(age, 0.22, 0.83)) : 0
    frame.flare.approach(burst, in: 0.035, step)
    if phase == .success { frame.wave = ramp(age, 0.10, 0.78) }

    let flow = (1 + 0.67 * meter.value + 1.25 * frame.working) * frame.light * (1 - 0.92 * frame.error)
    frame.orbit += flow * step * frame.motion
    frame.current += flow * step * (0.13 + 0.87 * frame.motion)
    presence = min(1, max(0, presence + step * (input.isLeaving ? -1 / Float(Self.closingTime) : 5)))
    frame.opacity = ramp(presence, 0, 1)
    frame.scale = 1 + frame.motion * (0.045 * meter.value + 0.075 * frame.flare - 0.82 * (1 - frame.opacity))
  }

  func uniforms(for size: CGSize) -> [UInt8] {
    var values = frame
    values.resolution = [Float(size.width), Float(size.height)]
    return withUnsafeBytes(of: &values) { Array($0) }
  }
}

struct SingularityUniforms {
  var resolution = SIMD2<Float>.zero
  var opacity: Float = 0
  var scale: Float = 1
  var light: Float = 0
  var motion: Float = 0
  var voice: Float = 0
  var growth: Float = 0
  var orbit: Float = 0
  var current: Float = 0
  var focus: Float = 0
  var working: Float = 0
  var done: Float = 0
  var flare: Float = 0
  var wave: Float = 0
  var error: Float = 0
  var echo = SIMD16<Float>.zero
}
