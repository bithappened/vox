// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import Metal
import simd

// MARK: - Scene

/// Fireflies: a glass jar with a dozen fireflies on a summer night. They wake when the mic
/// is live, shine with the voice, circle while vox transcribes and draw a heart when the
/// text is ready.
///
/// The scene decides where each of them flies and how bright it shines.
/// FirefliesFlight.swift says how they fly, FirefliesShader.swift draws them.
struct FirefliesScene {
  /// The space around the jar is for its light on the desk and for the cork, which pops.
  static let designSize = CGSize(width: 200, height: 190)
  /// Only the jar's shadow reaches there.
  static let headroom: CGFloat = 10
  static let closingTime: TimeInterval = 0.24
  static let portrait = (center: CGPoint(x: 100, y: 100), height: CGFloat(158))
  static let count = 12

  private(set) var flies: [Firefly] = []
  private var perches: [Firefly.Perch] = []
  private(set) var voice = VoiceMeter()
  /// 0 gone, 1 full size.
  private(set) var presence: Float = 0
  /// How far the cork is above its place.
  private(set) var lid: Float = 0
  /// Golden sparks from the open jar: x, y, direction, light.
  private(set) var sparks: [SIMD4<Float>] = []

  private var time: TimeInterval?
  private var clock: Float = 0
  private var phase: IndicatorPhase = .listening
  private var sincePhase: Float = 10
  private var closing: Float = 0
  private var calm = false
  private var chance: SeededRNG

  // Listening
  /// Seconds since the mic went live. Nil while it starts.
  private var sinceLive: Float?
  /// How stirred up they are after a loud word, 0 to 1.
  private var stir: Float = 0
  private var sinceStir: Float = 10

  // Ring and heart
  /// Each firefly's place in the ring or on the heart, in turns.
  private var places = [Float](repeating: 0, count: count)
  private var turned: Float = 0
  private var turning: Float = 0
  private var wave: Float = 0

  // Success and error
  private var popped = true
  private var lidSpeed: Float = 0
  private var lidTurn = Spring<Float>(0)
  private var drift: [SIMD3<Float>] = []
  private var lastOneOn = 0

  // The jar and the light in it
  private var size = Spring<Float>(0.25)
  private var stretch = Spring<Float>(0.8)
  private var tilt = Spring<Float>(0)
  private var gust = Spring<Float>(0)
  private let meadow: [GrassBlade]
  private(set) var blades: [GrassBlade] = []
  private var color = FirefliesScene.color(for: .listening)
  private var dusk: Float = 0.2

  init() { self.init(seed: UInt64(Date().timeIntervalSince1970 * 1000)) }
  init(seed: UInt64) {
    chance = SeededRNG(seed: seed)
    meadow = GrassBlade.meadow(&chance)
    blades = meadow
    perches = Self.perches(in: meadow)
    flies = zip(Self.swarm(&chance), perches).map { Firefly($0, on: $1) }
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
    listen(to: input, at: now, step)
    comeAndGo(input, step)
    blades = meadow.map { $0.swaying(calm ? 0 : clock, gust: gust.value) }
    turn(step)
    for index in flies.indices {
      steer(index, step)
      shine(index, step)
    }
    keepApart(step)
    if phase == .success, !popped, sincePhase > Success.gather { pop() }
    fall(step)
  }

  // MARK: What happens

  private mutating func change(to next: IndicatorPhase) {
    phase = next
    sincePhase = 0
    switch next {
    case .listening: break
    case .transcribing: takePlaces(around: [0, 1, 0], [1, 0, 0], [0, 0, 1])
    case .success:
      popped = calm
      takePlaces(around: FirefliesHeart.middle, [0, 1, 0], [1, 0, 0])
    case .error:
      lastOneOn = Int.random(in: 0..<Self.count, using: &chance)
      choosePerches()
      if !calm { tilt.velocity += 1.1 }
    }
  }

  /// Everybody takes the place on the ring or the heart that lies next to where they are,
  /// so nobody has to cross the way of another. `zero` and `quarter` say where the first
  /// place is and which way it goes around.
  private mutating func takePlaces(around middle: SIMD3<Float>, _ zero: SIMD3<Float>, _ quarter: SIMD3<Float>) {
    let turns = flies.map { fly -> Float in
      let p = fly.at - middle
      let turn = atan2(dot(p, quarter), dot(p, zero)) / (2 * .pi)
      return turn - turn.rounded(.down)
    }
    let order = turns.indices.sorted { turns[$0] < turns[$1] }
    let share = 1 / Float(Self.count)
    let offset = order.enumerated().reduce(Float(0)) { $0 + turns[$1.element] - Float($1.offset) * share } * share
    for (place, index) in order.enumerated() { places[index] = Float(place) * share + offset }
    turned = 0
  }

  private mutating func listen(to input: IndicatorInput, at now: TimeInterval, _ step: Float) {
    let isListening = input.phase == .listening && input.isLive && !input.isLeaving
    let before = voice.value
    voice.listen(to: isListening ? input.level : 0, at: now, step)
    sinceLive = input.phase != .listening || input.isLive ? (sinceLive ?? 0) + step : nil

    // A loud word makes them start.
    sinceStir += step
    stir.approach(0, in: 0.45, step)
    guard isListening, !calm, sinceStir > 0.5, voice.value > 0.72, before <= 0.72 else { return }
    sinceStir = 0
    stir = 1
    gust.velocity += 1.2
    for index in flies.indices where flies[index].awake > 0.5 {
      let out = flies[index].at - [0, 0.9, 0]
      let any = SIMD3<Float>.random(in: -0.5...0.5, using: &chance)
      flies[index].push((out / max(length(out), 0.2) + any) * Float.random(in: 0.35...0.9, using: &chance))
    }
  }

  private mutating func comeAndGo(_ input: IndicatorInput, _ step: Float) {
    if input.isLeaving {
      closing = min(1, closing + step / Float(Self.closingTime))
    } else {
      closing = max(0, closing - step / 0.12)
    }
    size.move(to: 1, frequency: 2.6, damping: 0.72, step)
    // The window fades when motion is reduced. The jar keeps its size.
    presence = calm ? 1 : max(0.001, size.value * (1 - ramp(closing, 0.20, 1)))
    stretch.move(to: calm ? 1 : 1 - 0.16 * ramp(closing, 0, 0.5), frequency: 4.2, damping: calm ? 1 : 0.34, step)
    tilt.move(to: 0, frequency: 4.4, damping: calm ? 1 : 0.16, step)
    gust.move(to: phase == .success && !calm && sincePhase > Success.gather ? 0.75 : 0, frequency: 1.6, damping: 0.5, step)
    dusk.approach(sinceLive == nil ? 0.24 : 0.72, in: 0.22, step)
    color += (Self.color(for: phase) - color) * (1 - exp(-step / 0.11))
  }
}

// MARK: Flight

extension FirefliesScene {
  private enum Success {
    /// They draw together for a moment before they shoot out.
    static let gather: Float = 0.14
    static let flash: Float = 0.42
  }

  private mutating func turn(_ step: Float) {
    let pace: Float
    switch phase {
    case .transcribing: pace = calm ? 0 : 0.30
    // Around the heart fast at first, so their trails draw it, then at leisure.
    case .success: pace = calm ? 0 : 0.20 + 0.26 * exp(-max(sincePhase - Success.gather, 0) * 2.6)
    default: pace = 0
    }
    turning.approach(pace, in: 0.16, step)
    turned += turning * step
    wave += (calm ? 0.35 : 0.85) * step
    if wave > 1 { wave -= 1 }
  }

  private var isAwake: Bool { sinceLive != nil }

  private mutating func steer(_ index: Int, _ step: Float) {
    let nature = flies[index].nature
    let isUp = phase != .error && (sinceLive ?? -1) >= (calm ? 0 : nature.delay)
    flies[index].awake.approach(isUp ? 1 : 0, in: 0.09, step)
    flies[index].way += step * (calm ? 0.35 : 1 + 2.2 * stir)

    guard isUp else {
      // They sink like leaves, swaying, and land in the grass.
      let perch = perches[index], bed = perch.now(blades)
      let height = max(flies[index].at.y - bed.y, 0)
      let sway = calm ? 0 : 0.16 * min(height * 2, 1) * sin(clock * 3.4 + nature.phases.x)
      flies[index].fly(to: bed + [sway, 0, 0], frequency: calm ? 0.22 : 0.50, damping: 1, perch: perch, step)
      return
    }
    let isDrawing = !calm && (phase == .transcribing || phase == .success)
    flies[index].lingering.approach(isDrawing ? (phase == .success ? 1 : 0.5) : 0, in: 0.15, step)
    var goal = flies[index].drifting
    var frequency: Float = calm ? 0.22 : 0.75
    var damping: Float = 1
    if !calm {
      switch phase {
      case .transcribing:
        goal = ring(places[index] + turned)
        (frequency, damping) = (1.5, 0.85)
      case .success:
        if sincePhase < Success.gather {
          goal = FirefliesHeart.middle + (flies[index].at - FirefliesHeart.middle) * 0.55
          (frequency, damping) = (2.4, 0.9)
        } else {
          let beat = heartbeat
          let p = FirefliesHeart.point(places[index] + turned) * (1 + 0.075 * beat)
          goal = FirefliesHeart.middle + [p.x, p.y, 0]
          (frequency, damping) = (3.1, 0.74)
        }
      default:
        // The ones that flash rise with it, which draws the light into a J.
        goal.y += 0.11 * flies[index].flash(at: clock)
      }
    }
    flies[index].fly(to: goal, frequency: frequency, damping: damping, step)
  }

  /// A ring that leans toward the viewer and wobbles like a coin.
  private func ring(_ part: Float) -> SIMD3<Float> {
    let a = part * 2 * .pi, radius: Float = 0.60
    let lean = 0.44 + 0.07 * sin(clock * 1.3), side = 0.13 * sin(clock * 0.95)
    let flat = SIMD3(cos(a) * radius, 0.03 * sin(3 * a + clock * 2.4), sin(a) * radius)
    let turn = simd_quatf(angle: lean, axis: [1, 0, 0]) * simd_quatf(angle: side, axis: [0, 0, 1])
    return SIMD3(0, 1.0, 0) + turn.act(flat)
  }

  /// Two beats and a pause.
  private var heartbeat: Float {
    let time = (sincePhase - 0.62).truncatingRemainder(dividingBy: 0.95)
    guard !calm, sincePhase > 0.62 else { return 0 }
    return ramp(time, 0, 0.09) * (1 - ramp(time, 0.09, 0.24)) + 0.65 * ramp(time, 0.24, 0.32) * (1 - ramp(time, 0.32, 0.55))
  }

  /// Two that come close make room for each other.
  private mutating func keepApart(_ step: Float) {
    guard phase == .listening || calm else { return }
    for a in flies.indices {
      for b in flies.indices where b > a {
        let gap = flies[a].at - flies[b].at, far = length(gap)
        guard far < 0.27, far > 1e-3, flies[a].wings > 0.5, flies[b].wings > 0.5 else { continue }
        let push = gap / far * (0.27 - far) * (calm ? 4 : 22) * step
        flies[a].push(push)
        flies[b].push(-push)
      }
    }
  }
}

// MARK: Light

extension FirefliesScene {
  private static func color(for phase: IndicatorPhase) -> SIMD3<Float> {
    switch phase {
    case .listening: return [1.0, 0.86, 0.16]
    case .transcribing: return [0.50, 1.0, 0.46]
    case .success: return [1.0, 0.62, 0.10]
    case .error: return [1.0, 0.13, 0.03]
    }
  }

  private mutating func shine(_ index: Int, _ step: Float) {
    let fly = flies[index]
    var goal: Float
    var time: Float = 0.10
    switch phase {
    case .listening:
      // The sound spreads through the swarm, each hears it a moment later than the last.
      let loud = voice.past(6, every: 0.022)[fly.nature.hearing]
      goal = 0.20 + 0.62 * fly.flash(at: clock) * (1 - 0.7 * loud) + 1.15 * loud + 0.35 * stir
      if loud > 0.1 { time = 0.035 }
    case .transcribing:
      let place = calm ? fly.at.x * 0.6 : places[index] + turned
      let behind = wave - place
      let lag = behind - behind.rounded(.down)
      goal = 0.13 + 1.45 * exp(-lag * 4.6) * ramp(lag, 0, 0.05)
      time = 0.05
    case .success:
      let flash = exp(-pow((sincePhase - Success.flash) / 0.16, 2))
      goal = calm ? 1.0 + 0.2 * sin(sincePhase * 2.4) : 0.92 + 0.80 * flash + 0.40 * heartbeat
      if !calm, sincePhase < Success.gather { goal = 0.5 }
      time = 0.05
    case .error:
      goal = 0.13
      if index == lastOneOn {
        // A lamp with a loose contact.
        let beat = sin(clock * 13) + sin(clock * 21.7 + 1) + sin(clock * 5.3 + 2)
        goal = calm ? 0.40 : 0.18 + 0.62 * ramp(beat, 0.1, 1.1)
      }
      time = index == lastOneOn ? 0.04 : 0.28
    }
    if phase != .error { goal *= fly.awake }
    if phase == .listening, !isAwake { goal = 0 }
    let light = fly.light / max(1 - ramp(closing, 0, 0.5), 0.02)
    var next = min(light, 1.8)
    next.approach(goal, in: time, step)
    flies[index].light = next * (1 - ramp(closing, 0, 0.5))
  }
}

// MARK: Cork and sparks

extension FirefliesScene {
  private static let gravity: Float = 9.5

  private mutating func pop() {
    popped = true
    // The next one waits until the last one is over.
    if lid <= 0 {
      lidSpeed = 2.15
      lidTurn.velocity = Float.random(in: 2.2...3.2, using: &chance) * (Bool.random(using: &chance) ? 1 : -1)
    }
    stretch.velocity += 1.5
    guard sparks.allSatisfy({ $0.w <= 0.02 }) else { return }
    // Half of them to each side of the cork.
    sparks = (0..<16).map { index in
      [(index.isMultiple(of: 2) ? 1 : -1) * Float.random(in: 0.25...0.52, using: &chance), 2.0, -.pi / 2, 1]
    }
    drift = sparks.map { spark in
      [spark.x * Float.random(in: 1.2...4.2, using: &chance), Float.random(in: 1.3...3.0, using: &chance),
       Float.random(in: 0.50...1.0, using: &chance)]
    }
  }

  private mutating func fall(_ step: Float) {
    if lid > 0 || lidSpeed > 0 {
      lidSpeed -= Self.gravity * step
      lid += lidSpeed * step
      if lid <= 0 {
        // It lands in the neck, bounces once and pushes the jar down a little.
        lid = 0
        stretch.velocity += max(lidSpeed, -3) * 0.55
        lidSpeed = lidSpeed < -1.2 ? -lidSpeed * 0.28 : 0
      }
    }
    lidTurn.move(to: 0, frequency: lid > 0.02 ? 1.5 : 5, damping: lid > 0.02 ? 0.3 : 0.7, step)

    for index in sparks.indices where sparks[index].w > 0 {
      drift[index].x *= exp(-step * 1.8)
      drift[index].y = drift[index].y * exp(-step * 1.8) - 2.4 * step
      sparks[index].x += drift[index].x * step
      sparks[index].y += drift[index].y * step
      sparks[index].z = atan2(-drift[index].y, -drift[index].x)
      sparks[index].w = max(0, sparks[index].w - step / drift[index].z)
    }
  }
}

// MARK: Who they are

extension FirefliesScene {
  /// Some sit on grass, the others spread over the moss.
  private static func perches(in meadow: [GrassBlade]) -> [Firefly.Perch] {
    let grass = [0, 1, 5, 6].map { blade in
      Firefly.Perch(blade: blade, at: meadow[blade].point(0.52) + [0, 0, 0.055])
    }
    let moss: [SIMD2<Float>] = [
      [-0.58, 0.22], [-0.10, 0.16], [0.18, 0.42], [0.55, 0.30], [-0.36, 0.48], [0.10, -0.22], [0.34, 0.58], [-0.16, 0.62]
    ]
    return grass + moss.map { Firefly.Perch(blade: nil, at: [$0.x, FirefliesJar.moss($0.x, $0.y) + 0.075, $0.y]) }
  }

  /// Gives everybody a perch close by, so that they come down side by side.
  private mutating func choosePerches() {
    var free = perches
    for index in flies.indices.sorted(by: { flies[$0].at.y < flies[$1].at.y }) {
      let at = flies[index].at
      let nearest = free.indices.min { distance(free[$0].at, at) < distance(free[$1].at, at) } ?? 0
      perches[index] = free.remove(at: nearest)
    }
  }

  private static func swarm(_ chance: inout SeededRNG) -> [Firefly.Nature] {
    return (0..<count).map { index in
      let share = Float(index) / Float(count)
      let height = [0.80, 1.30, 1.05, 1.40, 0.92, 1.18][index % 6]
      return .init(
        size: Float.random(in: 0.205...0.265, using: &chance),
        orbit: [0.52, 0.30, 0.56, 0.38][index % 4] + Float.random(in: -0.04...0.04, using: &chance),
        height: Float(height) + Float.random(in: -0.05...0.05, using: &chance),
        start: share * 2 * .pi * 5 + Float.random(in: -0.3...0.3, using: &chance),
        pace: (index.isMultiple(of: 3) ? -1 : 1) * Float.random(in: 0.42...0.66, using: &chance),
        phases: SIMD4<Float>.random(in: 0...6.28, using: &chance),
        rhythm: Float.random(in: 3.0...4.9, using: &chance),
        delay: 0.055 * Float((index * 5) % count),
        hearing: (index * 7) % 6)
    }
  }
}

// MARK: - Frame

/// What the shader needs to know about one frame. Mirrors `Uniforms` in
/// FirefliesShader.swift: same fields, same order.
struct FirefliesUniforms {
  /// A turn and a move, as three rows with the offset in w.
  struct Rows { var x, y, z: SIMD4<Float> }

  var resolution = SIMD2<Float>(0, 0)
  var dusk: Float
  var presence: Float = 1
  var camera: SIMD4<Float>
  var target: SIMD4<Float>
  var toJar: Rows
  var toLid: Rows
  var light: SIMD4<Float>

  /// The part of the world the picture shows, from top to bottom: 3.16 units. The jar
  /// takes 2.3 of them, the rest is for the cork's jump and the light on the desk.
  static let halfHeight: Float = 1.58
  static let middle: Float = 1.23
}

extension FirefliesScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(
      source: FirefliesShader.source, separatesGlow: true,
      detail: { size in
        // Twice as fine as the screen. At Full Screen a little less, so that a frame
        // stays at a few milliseconds.
        max(0.75, min(2, (4_000_000 / (size.width * size.height)).squareRoot()))
      },
      textures: { device, library, queue in [grain(device, library, queue)] },
      framesPerSecond: 60))

  func uniforms(for size: CGSize) -> [UInt8] {
    var frame = self.frame
    frame.resolution = SIMD2(Float(size.width), Float(size.height))
    var lists: [SIMD4<Float>] = []
    lists.reserveCapacity(160)
    for fly in flies {
      lists += [SIMD4(fly.at, fly.light), SIMD4(fly.ahead, fly.wings), SIMD4(fly.up, fly.nature.size)]
    }
    for fly in flies { lists += fly.trail }
    for blade in blades {
      lists += [SIMD4(blade.root, blade.width), SIMD4(blade.bend, blade.hue), SIMD4(blade.tip, 0)]
    }
    lists += sparks.map { SIMD4($0.x, $0.y, $0.z, $0.w * $0.w * (1 - ramp(abs($0.x), 1.1, 1.5))) }
    lists += [SIMD4<Float>](repeating: .zero, count: 16 - sparks.count)
    return withUnsafeBytes(of: &frame) { Array($0) } + lists.withUnsafeBytes { Array($0) }
  }

  var frame: FirefliesUniforms {
    // A camera that is never quite still lets the reflections glide over the glass.
    let sway = calm ? 0 : clock
    let camera = SIMD4<Float>(
      -0.10 + 0.05 * sin(sway * 2 * .pi / 11), 0.19 + 0.012 * sin(sway * 2 * .pi / 17), 10, FirefliesUniforms.halfHeight)

    let high = max(0.8, min(1.2, stretch.value)), wide = 1 / high.squareRoot()
    let turn = simd_float3x3(simd_quatf(angle: tilt.value, axis: [0, 0, 1])).transpose
    // Tilted, it stands on its edge.
    let lift = SIMD3<Float>(0, 0.72 * abs(sin(tilt.value)), 0)
    let shrink = simd_float3x3(diagonal: [1 / wide, 1 / high, 1 / wide])

    let lidTilt = simd_float3x3(simd_quatf(angle: lidTurn.value * min(1, lid * 8), axis: normalize([0.35, 0, 1]))).transpose
    let lidMiddle = SIMD3<Float>(0, 0.3, 0)
    return FirefliesUniforms(
      dusk: dusk * (1 - ramp(closing, 0, 0.6)), presence: presence, camera: camera,
      target: [0, FirefliesUniforms.middle, 0, 0],
      toJar: Self.rows(shrink * turn, -(shrink * turn * lift)),
      toLid: Self.rows(lidTilt, lidMiddle - lidTilt * ([0, 1.70 + lid, 0] + lidMiddle)),
      light: SIMD4(color, 0))
  }

  private static func rows(_ turn: simd_float3x3, _ offset: SIMD3<Float>) -> FirefliesUniforms.Rows {
    let t = turn.transpose
    return .init(x: SIMD4(t[0], offset.x), y: SIMD4(t[1], offset.y), z: SIMD4(t[2], offset.z))
  }

  /// The pattern of moss, soil and cork, drawn once by the GPU.
  private static func grain(_ device: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba16Float, width: 512, height: 512, mipmapped: true)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    guard let texture = device.makeTexture(descriptor: descriptor),
      let function = library.makeFunction(name: "makeGrain"),
      let pipeline = try? device.makeComputePipelineState(function: function),
      let buffer = queue.makeCommandBuffer(), let compute = buffer.makeComputeCommandEncoder()
    else { return nil }
    compute.setComputePipelineState(pipeline)
    compute.setTexture(texture, index: 0)
    compute.dispatchThreadgroups(
      MTLSize(width: 32, height: 32, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    compute.endEncoding()
    guard let blit = buffer.makeBlitCommandEncoder() else { return nil }
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    buffer.commit()
    return texture
  }
}
