import Foundation
import Metal

/// The cube and the full display share the same rain clock. Each column
/// listens to a slightly different moment in the last third of a second.
struct MatrixScene: ShaderScene {
  static let designSize = CGSize(width: 236, height: 220)
  static let headroom: CGFloat = 15
  static let closingTime: TimeInterval = 0.32
  static let portrait = (center: CGPoint(x: 118, y: 103), height: CGFloat(198))

  static let painter = ShaderPainter(
    .init(
      source: MatrixShader.source, separatesGlow: true,
      detail: { size in min(3, max(0.75, sqrt(3_000_000 / (size.width * size.height)))) },
      textures: { device, _, queue in [MatrixShader.alphabet(device, queue)] },
      framesPerSecond: 60))

  private var time: TimeInterval?
  private var clock: TimeInterval = 0
  private var phase: IndicatorPhase = .listening
  private var sincePhase: Float = 0
  private var meter = VoiceMeter()
  private var speed: Float = 0
  private var camera = Spring<SIMD2<Float>>([0.43, 0.24])
  private var motion: Float = 0
  private var presence: Float = 0
  private(set) var frame = MatrixUniforms()

  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // The rain and the sound history must lose the same time after a stalled frame.
    let step = Float(min(0.05, max(0, now - (time ?? now))))
    time = now
    clock += Double(step)
    sincePhase = input.phase == phase ? sincePhase + step : 0
    phase = input.phase
    let waking = phase == .listening && !input.isLive
    motion.approach(input.reduceMotion || waking ? 0 : 1, in: 0.12, step)
    frame.motion.approach(input.reduceMotion ? 0 : 1, in: 0.08, step)
    frame.fillsDisplay = input.fillsDisplay ? 1 : 0

    let listening = phase == .listening && input.isLive && !input.isLeaving
    meter.listen(to: listening ? input.level : 0, at: clock, step)
    let levels = meter.past(8, every: 0.049)
    for index in levels.indices {
      let response: Float = index == 0 ? 0.012 : 0.036
      frame.levels[index].approach(levels[index], in: response, step)
    }

    frame.listening.approach(listening ? 1 : 0, in: 0.07, step)
    frame.working.approach(phase == .transcribing ? 1 : 0, in: 0.10, step)
    frame.done.approach(phase == .success ? 1 : 0, in: 0.08, step)
    frame.fault.approach(phase == .error ? 1 : 0, in: 0.09, step)
    let awake = !input.isLeaving && !waking
    frame.light.approach(awake ? 1 : 0, in: awake ? 0.055 : 0.08, step)
    frame.voice = meter.value
    frame.entrance = min(1, max(0, frame.entrance + step * (awake ? 1.15 : -2)))

    let drift: Float = 0.12 + 0.88 * motion
    let fall = 0.82 + meter.value * 0.95 + 0.90 * frame.working - 0.72 * frame.fault - 0.55 * frame.done
    speed.approach(awake ? fall * drift : 0, in: 0.14, step)
    frame.rain += speed * step
    frame.turn += (0.65 + 3.9 * motion) * step * frame.working

    // The cube tips up once on success. An error brings it down and slows the rain.
    let cheer = ramp(sincePhase, 0, 0.19) * (1 - ramp(sincePhase, 0.19, 0.62))
    if phase == .success { frame.crest = ramp(sincePhase, 0, 0.66) }
    frame.flash.approach(phase == .success ? cheer : 0, in: 0.042, step)
    let yaw = 0.43 + motion * (0.085 * sin(Float(clock) * 0.87) + 0.28 * frame.working
      - 0.17 * (frame.done + frame.fault))
    let pitch = 0.24 + motion * (0.036 * sin(Float(clock) * 1.36) + 0.23 * frame.fault - 0.19 * frame.flash)
    camera.move(to: [yaw, pitch], frequency: 2.5, damping: 0.84, step)
    frame.angle = camera.value
    frame.lift = motion * (0.034 * sin(Float(clock) * 1.87) + 0.11 * frame.flash - 0.09 * frame.fault)
    presence = min(1, max(0, presence + (input.isLeaving ? -step / Float(Self.closingTime) : step / 0.15)))
    frame.opacity = ramp(presence, 0, 1)
    frame.scale = 1 - 0.15 * motion * (1 - frame.opacity)
  }

  func uniforms(for size: CGSize) -> [UInt8] {
    var values = frame
    values.resolution = [Float(size.width), Float(size.height)]
    return withUnsafeBytes(of: &values) { Array($0) }
  }
}

/// Four floats per row, in the order the Metal shader reads them.
struct MatrixUniforms {
  var resolution = SIMD2<Float>.zero
  var opacity: Float = 0
  var scale: Float = 1
  var angle = SIMD2<Float>(0.43, 0.24)
  var lift: Float = 0
  var rain: Float = 0
  var light: Float = 0
  var voice: Float = 0
  var turn: Float = 0
  var flash: Float = 0
  var listening: Float = 0
  var working: Float = 0
  var done: Float = 0
  var fault: Float = 0
  var fillsDisplay: Float = 0
  var motion: Float = 0
  var entrance: Float = 0
  var crest: Float = 0
  var levels = SIMD8<Float>.zero
}
