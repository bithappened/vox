import Foundation

/// The network drifts even in silence. Distant parts respond to the same
/// syllable, first a few at a time and then together.
struct EmergenceScene: ShaderScene {
  static let designSize = CGSize(width: 246, height: 224)
  static let headroom: CGFloat = 15
  static let closingTime: TimeInterval = 0.42
  static let portrait = (center: CGPoint(x: 123, y: 107), height: CGFloat(201))
  static let painter = ShaderPainter(
    .init(
      source: EmergenceShader.source,
      detail: { min(3, max(0.85, sqrt(3_200_000 / ($0.width * $0.height)))) },
      renderer: { device, library, _ in EmergenceRenderer(device, library) },
      framesPerSecond: 60))

  private var lastTime: TimeInterval?
  private var clock: TimeInterval = 0
  private var phase: IndicatorPhase = .listening
  private var age: Float = 0
  private var presence: Float = 0
  private var meter = VoiceMeter()
  private var breath = Spring<Float>(0)
  private(set) var frame = EmergenceUniforms()

  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    let step = Float(min(0.05, max(0, now - (lastTime ?? now))))
    lastTime = now
    clock += Double(step)
    age = input.phase == phase ? age + step : 0
    phase = input.phase
    let awake = !input.isLeaving && (input.isLive || phase != .listening)
    let hearing = awake && phase == .listening
    meter.listen(to: hearing ? input.level : 0, at: clock, step)
    frame.voice = meter.value
    frame.fillsDisplay = input.fillsDisplay ? 1 : 0
    frame.motion.approach(input.reduceMotion ? 0 : 1, in: 0.14, step)
    frame.light.approach(awake ? 1 : 0, in: awake ? 0.12 : 0.11, step)
    frame.working.approach(phase == .transcribing ? 1 : 0, in: 0.27, step)
    frame.fault.approach(phase == .error ? 1 : 0, in: 0.23, step)
    frame.done.approach(phase == .success ? 1 : 0, in: 0.25, step)
    let levels = meter.past(16, every: 0.053)
    for index in levels.indices {
      frame.echo[index].approach(levels[index], in: 0.044, step)
    }

    if hearing {
      frame.order.approach(1, in: 2.3, step * meter.value)
    } else if phase == .listening || input.isLeaving {
      frame.order.approach(0, in: 0.22, step)
    }
    let pulse = ramp(age, 0, 0.27) * (1 - ramp(age, 0.27, 0.88))
    frame.release.approach(phase == .success ? pulse : 0, in: 0.041, step)
    if phase == .success { frame.wave = ramp(age, 0.03, 0.86) }

    let speed = frame.light * (1 - 0.94 * frame.fault) * (1 - 0.71 * frame.done)
    frame.drift += step * speed * frame.motion * (1 + 0.22 * meter.value)
    frame.flow += step * speed * (0.14 + 0.86 * frame.motion) * (1 + 0.32 * meter.value + 0.82 * frame.working)
    breath.move(to: meter.value, frequency: 1.95, damping: 0.86, step)
    frame.breath = breath.value * frame.motion
    presence = min(1, max(0, presence + step * (input.isLeaving ? -1 / Float(Self.closingTime) : 4)))
    frame.opacity = ramp(presence, 0, 1)
  }

  func uniforms(for size: CGSize) -> [UInt8] {
    var values = frame
    values.resolution = [Float(size.width), Float(size.height)]
    return withUnsafeBytes(of: &values) { Array($0) }
  }
}

struct EmergenceUniforms {
  var resolution = SIMD2<Float>.zero
  var opacity: Float = 0
  var fillsDisplay: Float = 0
  var light: Float = 0
  var motion: Float = 0
  var voice: Float = 0
  var breath: Float = 0
  var drift: Float = 0
  var flow: Float = 0
  var order: Float = 0
  var working: Float = 0
  var done: Float = 0
  var release: Float = 0
  var wave: Float = 0
  var fault: Float = 0
  var echo = SIMD16<Float>.zero
}
