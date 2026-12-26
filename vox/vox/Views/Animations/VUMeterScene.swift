import Foundation
import Metal
import simd

// MARK: - Scene

/// VU Deck: a level meter from a tape machine of the 1970s, made of walnut, brushed metal
/// and glass. Its needle follows the voice, and rests on 0 VU when the text is ready.
/// While the mic is starting, the dial is dark. At the end the light goes out and the
/// meter fades.
///
/// The scene decides where the needle is and which lamps are on. VUMeterShader.swift draws
/// the meter, VUMeterDial.swift prints its scale.
struct VUMeterScene {
  /// The case is 172 points wide. The space around it is for its shadow and for the glow
  /// of the lamps.
  static let designSize = CGSize(width: 190, height: 140)
  /// The caption may cover this much of the bottom. Only the faint end of the shadow is there.
  static let headroom: CGFloat = 16
  static let closingTime: TimeInterval = 0.25
  static let portrait = (center: CGPoint(x: 95, y: 69), height: CGFloat(156))
  /// Where the needle leans while vox waits for the text, a little below -3 VU.
  static let thinkingAt: Float = 0.46

  /// The needle on the dial: 0 is rest and 1 is +3 VU.
  private(set) var needle = Spring<Float>(0)
  /// How hot the wires of the two bulbs behind the dial are: 0 is cold, 1 is the usual light.
  private(set) var heat: Float = 0
  /// Color and brightness of the lamp on the left.
  private(set) var lamp = SIMD4<Float>(VUMeterScene.color(of: .listening), 0)
  /// Brightness of the PEAK lamp.
  private(set) var peak: Float = 0
  /// 0 gone, 1 solid.
  private(set) var presence: Float = 0
  private(set) var gain = VUGain()

  private var time: TimeInterval?
  private var clock: Float = 0
  private var phase: IndicatorPhase = .listening
  private var sincePhase: Float = 0
  private var sincePeak: Float = 10
  private var closing: Float = 0
  private var calm = false
  private var size = Spring<Float>(0.92)
  /// Yaw and pitch of the camera.
  private var view = Spring<SIMD2<Float>>([-0.05, 0.27])

  init() {}

  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // After a pause, for example when the Mac was busy, go on from where it was.
    let step = Float(min(max(now - (time ?? now), 0), 0.05))
    time = now
    clock += step
    sincePhase = input.phase == phase ? sincePhase + step : 0
    phase = input.phase
    calm = input.reduceMotion

    let isRecording = phase == .listening && input.isLive && !input.isLeaving
    gain.listen(to: isRecording ? input.level : 0, step)
    moveNeedle(isRecording ? VUScale.deflection(gain.volume(of: input.level)) : 0, step)
    light(isOn: !input.isLeaving && (phase != .listening || input.isLive), step)
    comeAndGo(isLeaving: input.isLeaving, step)
  }

  // MARK: Needle

  private mutating func moveNeedle(_ voice: Float, _ step: Float) {
    var goal = min(voice, 1.12)
    // A VU meter shows a sudden tone after 300 ms, and swings a little too far.
    var frequency: Float = 1.8, damping: Float = 0.70
    switch phase {
    case .listening: break
    case .transcribing:
      goal = Self.thinkingAt
      if !calm { goal += 0.030 * sin(sincePhase * 2.3) + 0.013 * sin(sincePhase * 5.2) }
      (frequency, damping) = (1.1, 0.85)
    case .success:
      // The needle first moves back a little, which makes the swing look deliberate.
      let isWindingUp = sincePhase < 0.11 && !calm
      goal = isWindingUp ? 0.26 : VUScale.deflection(0)
      (frequency, damping) = isWindingUp ? (2.4, 0.9) : (2.3, 0.38)
    case .error:
      // Without current only the spring pulls, and nothing brakes the needle.
      goal = 0
      (frequency, damping) = (1.5, 0.18)
    }
    if calm { (frequency, damping) = (1.3, 1) }
    needle.move(to: goal, frequency: frequency, damping: damping, step)

    // A pin at each end of the scale stops it. After a hard hit it bounces.
    for (pin, side) in [(Float(0), Float(-1)), (VUScale.stop, 1)] where (needle.value - pin) * side > 0 {
      needle.value = pin
      let isHard = abs(needle.velocity) > 1.6 && !calm
      needle.velocity = isHard ? needle.velocity * -0.36 : 0
    }
  }

  // MARK: Light

  private mutating func light(isOn: Bool, _ step: Float) {
    var goal: Float = 0
    var brightness: Float = isOn ? 1 : 0
    switch phase {
    // The louder the voice, the brighter the bulbs.
    case .listening: goal = 0.94 + 0.17 * needle.value
    case .transcribing:
      goal = 0.97
      brightness *= calm ? 0.85 : 0.62 + 0.45 * cos(sincePhase * 2 * .pi / 1.1)
    case .success:
      goal = 1
      if !calm {
        goal += 0.24 * ramp(sincePhase, 0.10, 0.30) * exp(-max(0, sincePhase - 0.30) / 0.45)
        brightness *= 1 + 0.9 * exp(-sincePhase / 0.22)
      }
    // The light is cut, except for a dark red glow.
    case .error: goal = 0.31
    }
    if !isOn { goal = 0 }
    heat.approach(goal, in: goal > heat ? 0.085 : isOn ? 0.13 : 0.05, step)

    var color = SIMD4(Self.color(of: phase), brightness)
    color -= lamp
    lamp += color * (1 - exp(-step / (brightness > lamp.w ? 0.035 : 0.055)))

    // PEAK stays on for a moment after a loud syllable, or it would flicker.
    let isLoud = phase == .listening && isOn && gain.volume(of: gain.heard) > 2
    sincePeak = isLoud ? 0 : sincePeak + step
    if sincePeak < 0.14 && isOn {
      peak.approach(1, in: 0.02, step)
    } else {
      peak.approach(0, in: isOn ? 0.26 : 0.05, step)
    }
  }

  private static func color(of phase: IndicatorPhase) -> SIMD3<Float> {
    switch phase {
    case .listening, .error: return [1, 0.035, 0.015]
    case .transcribing: return [1, 0.34, 0.02]
    case .success: return [0.05, 0.85, 0.16]
    }
  }

  // MARK: Coming and going

  private mutating func comeAndGo(isLeaving: Bool, _ step: Float) {
    if isLeaving {
      // First the light goes out, then the meter itself.
      closing += step
      let end = Float(Self.closingTime)
      if closing > 0.3 * end { presence = max(0, presence - step / (0.66 * end)) }
    } else {
      closing = 0
      presence = min(1, presence + step / 0.12)
    }
    size.move(
      to: isLeaving ? 0.86 : 1, frequency: isLeaving ? 2.6 : 3, damping: isLeaving ? 1 : 0.62, step)

    // The camera drifts a little, so that the reflections on the glass and the metal move.
    let drift = SIMD2<Float>(0.024 * sin(clock * 0.62), 0.17 + 0.008 * sin(clock * 0.83 + 1))
    view.move(to: calm ? [0, 0.17] : drift, frequency: 1.7, damping: 0.75, step)
  }
}

// MARK: - Gain

/// Turns the level from the mic into volume units.
///
/// People and mics differ in loudness. A sound engineer turns the gain until the voice
/// plays just below 0 VU. `VUGain` does the same: it follows how loud the speaker usually is.
struct VUGain {
  /// A level from 0 to 1 covers this many decibels.
  private static let decibels: Float = 50

  /// The level that this speaker reaches in most words.
  private(set) var usual: Float = 0.47
  /// The level now, without the gaps between syllables.
  private(set) var heard: Float = 0
  private var loudness: Float = 1
  private var spokenFor: Float = 0

  mutating func listen(to level: Float, _ step: Float) {
    loudness.approach(pow(10, level * Self.decibels / 20), in: 0.10, step)
    heard = log10(loudness) * 20 / Self.decibels
    // Noise and pauses say nothing about the speaker.
    guard heard > 0.18, heard > usual - 0.20 else { return }
    spokenFor += step
    // The first words set the gain quickly. After them it changes slowly, so that a single
    // loud word still goes into the red.
    let up: Float = spokenFor > 0.8 ? 1.5 : 0.35
    let down = min(1 + 1.2 * spokenFor, 8)
    usual.approach(heard, in: heard > usual ? up : down, step)
    usual = min(max(usual, 0.30), 0.72)
  }

  /// The usual level reads -2 VU, so that most words stay out of the red.
  func volume(of level: Float) -> Float { (level - usual) * Self.decibels - 2 }
}

// MARK: - Frame

/// What the shader needs to know about one frame. Mirrors `Uniforms` in
/// VUMeterShader.swift: same fields, same order.
struct VUMeterUniforms {
  var resolution = SIMD2<Float>(0, 0)
  var size: Float
  var opacity: Float

  var camera: SIMD4<Float>
  var target = SIMD4<Float>(0, 0.985, 0, 0)
  var needle: SIMD4<Float>
  var bulbs: SIMD4<Float>
  var state: SIMD4<Float>
  var peak: SIMD4<Float>
}

extension VUMeterScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(
      source: VUMeterShader.source, separatesGlow: true,
      // Thin bright edges next to black ones need many samples.
      detail: { size in max(0.75, min(4, (5_500_000 / (size.width * size.height)).squareRoot())) },
      textures: { device, library, queue in
        [
          VUDial.texture(device, queue), VULettering.texture(device, queue),
          VUMaterials.texture(device, library, queue)
        ]
      },
      framesPerSecond: 60))

  func uniforms(for size: CGSize) -> [UInt8] {
    var frame = self.frame
    frame.resolution = SIMD2(Float(size.width), Float(size.height))
    return withUnsafeBytes(of: &frame) { Array($0) }
  }

  /// This frame for a picture of any size.
  var frame: VUMeterUniforms {
    let angle = VUScale.angle(needle.value)
    // A hotter wire is brighter, and yellow instead of red.
    let yellow = ramp(heat, 0.15, 1.05)
    // When the text is ready, a light passes over the glass.
    let pass = (sincePhase - 0.16) / 0.62
    let isPassing = phase == .success && !calm && pass > 0 && pass < 1
    return VUMeterUniforms(
      size: calm ? 1 : size.value, opacity: ramp(presence, 0, 1),
      camera: SIMD4(lowHalf: view.value, highHalf: [9.5, 1.4]),
      needle: SIMD4(sin(angle), cos(angle), -0.75 + 1.5 * pass, isPassing ? sin(pass * .pi) : 0),
      bulbs: SIMD4(1, 0.68 * yellow, 0.16 * yellow * yellow, heat * heat),
      state: lamp, peak: SIMD4(1, 0.42, 0.04, peak))
  }
}

// MARK: - Materials

/// Wood grain, brushed metal and paper, computed once by the GPU.
enum VUMaterials {
  static func texture(
    _ device: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue
  ) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: 2048, height: 1024, mipmapped: true)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    guard let texture = device.makeTexture(descriptor: descriptor),
      let function = library.makeFunction(name: "makeMaterials"),
      let pipeline = try? device.makeComputePipelineState(function: function),
      let buffer = queue.makeCommandBuffer(), let compute = buffer.makeComputeCommandEncoder()
    else { return nil }
    compute.setComputePipelineState(pipeline)
    compute.setTexture(texture, index: 0)
    compute.dispatchThreadgroups(
      MTLSize(width: 128, height: 64, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    compute.endEncoding()
    guard let blit = buffer.makeBlitCommandEncoder() else { return nil }
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    buffer.commit()
    return texture
  }
}
