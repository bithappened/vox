import Foundation
import simd

// MARK: - Scene

/// Mycelium: a small block of forest floor. Under its glowing mushrooms a network of
/// threads grows while you speak. It is a real 3D scene. A shader draws it with light and
/// shadow (see MyceliumShader.swift), and this decides in each frame how far the threads
/// have grown, where light runs in them, and what the mushrooms do.
///
/// While the mic is starting nothing glows and the caps are closed. At the end the block
/// shrinks away.
struct MyceliumScene {
  /// The empty space above is for stretched caps and spores.
  static let designSize = CGSize(width: 210, height: 200)
  static let headroom: CGFloat = 12
  static let closingTime: TimeInterval = 0.24
  static let portrait = (center: CGPoint(x: 105, y: 108), height: CGFloat(178))
  /// No thread is further from the heart than this.
  static let furthest: Float = 2.3

  private(set) var mushrooms = MyceliumMushroom.all.map(MyceliumMushroom.init)
  private(set) var voice = VoiceMeter()
  /// 0 gone, 1 full size.
  private(set) var presence: Float = 0
  /// How many shoots of the network have grown. The fraction is the one that grows now.
  private(set) var growth: Float = 0
  /// Which network this dictation has, and 1 or -1 for mirrored.
  private(set) var network = 0
  private(set) var side: Float = 1
  private(set) var pulses: [Pulse?] = Array(repeating: nil, count: 6)
  private(set) var spores: [Spore?] = Array(repeating: nil, count: Self.accentSpores + Self.goldSpores)

  private var time: TimeInterval?
  private var clock: Float = 0
  private var phase: IndicatorPhase = .listening
  private var sincePhase: Float = 0
  private var closing: Float = 0
  private var calm = false
  private var chance: SeededRNG

  // Growing
  private var goal: Float = 0
  /// True while the threads of the last dictation draw back.
  private var isWithdrawing = false

  // Words
  private var quietest: Float = 0
  private var sinceWord: Float = 10
  private var sinceShout: Float = 10
  /// How loud the speaker usually is. A loud word is one that stands out from this.
  private var usual: Float = 0.45

  // Light
  private var accent = Self.color(for: .listening)
  private var power: Float = 0
  private var reach: Float = -0.1
  private var ember: Float = 0
  private var goldFront: Float = 0
  private var gold: Float = 0
  /// 1 when something failed: the lamps of the studio go down too.
  private var gloom: Float = 0
  private var nextPulse: Float = 0
  private var nextMushroom = 0
  private var hasPuffed = false

  // Springs
  private var size = Spring<Float>(0.25)
  private var stretch = Spring<Float>(0.70)

  init() { self.init(seed: UInt64(Date().timeIntervalSince1970 * 1000)) }
  init(seed: UInt64) {
    chance = SeededRNG(seed: seed)
    chooseNetwork()
  }

  private var shoots: [MyceliumNetwork.Shoot] { MyceliumNetwork.all[network].shoots }

  private mutating func chooseNetwork() {
    network = Int.random(in: 0..<MyceliumNetwork.all.count, using: &chance)
    side = Bool.random(using: &chance) ? 1 : -1
  }

  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // With reduced motion it doesn't pop up. It is simply there, and the window fades in.
    if time == nil, input.reduceMotion { (size, stretch) = (Spring(1), Spring(1)) }
    // After a pause, for example when the Mac was busy, go on from where it was.
    let step = Float(min(max(now - (time ?? now), 0), 0.05))
    time = now
    clock += step
    sincePhase += step
    calm = input.reduceMotion

    if input.phase != phase { change(to: input.phase) }
    listen(to: input, at: now, step)
    grow(input, step)
    runPulses(step)
    light(input, step)
    pose(input, step)
    float(step)
    comeAndGo(input, step)
  }
}

// MARK: What happens

extension MyceliumScene {
  private mutating func change(to next: IndicatorPhase) {
    phase = next
    sincePhase = 0
    nextPulse = 0
    hasPuffed = false
    // A new dictation gets a network of its own.
    if next == .listening { isWithdrawing = true }
  }

  private mutating func listen(to input: IndicatorInput, at now: TimeInterval, _ step: Float) {
    let isListening = input.phase == .listening && input.isLive && !input.isLeaving
    voice.listen(to: isListening ? input.level : 0, at: now, step)
    sinceWord += step
    sinceShout += step
    guard isListening else { return }

    // A word begins where the voice rises out of a dip. Somebody who speaks without a
    // pause still gets a new thread now and then.
    let level = voice.value
    quietest = min(quietest, level)
    let isRise = level > 0.34 && level > quietest + 0.24 && sinceWord > 0.30
    if isRise || level > 0.34 && sinceWord > 1.3 { hearWord() }
    if level < 0.2 { quietest = min(quietest, level) }

    if level > 0.3 { usual.approach(input.level, in: 2.5, step) }
    if input.level > max(0.55, usual + 0.18), sinceShout > 0.7, !calm {
      sinceShout = 0
      for index in mushrooms.indices {
        mushrooms[index].bounce(Float.random(in: 0.55...1, using: &chance))
      }
      for _ in 0..<Int.random(in: 2...3, using: &chance) { releaseSpore() }
    }
  }

  private mutating func hearWord() {
    sinceWord = 0
    quietest = voice.value
    guard !isWithdrawing, !shoots.isEmpty else { return }
    let most = Float(shoots.count)
    let isFull = goal >= most
    // The first words add much, later ones less, so a long dictation still has
    // something to grow.
    goal = min(goal + max(0.45, 2.0 - goal / 22), most)
    let target = isFull ? Int.random(in: 0..<shoots.count, using: &chance) : Int((goal - 0.01).rounded(.down))
    send(through: max(target, 0), homeward: false)
  }

  private mutating func grow(_ input: IndicatorInput, _ step: Float) {
    if isWithdrawing {
      growth = max(0, growth - max(growth, 4) * step / 0.10)
      guard growth < 0.02 else { return }
      isWithdrawing = false
      (growth, goal) = (0, 0)
      reach = min(reach, 0)
      pulses = pulses.map { _ in nil }
      chooseNetwork()
    }
    // The first threads are there as soon as the mic is.
    if input.phase == .listening, input.isLive { goal = max(goal, 1) }
    let speed = max(1.9, (goal - growth) * 2.2)
    growth = min(goal, growth + speed * step)
  }
}

// MARK: Pulses

extension MyceliumScene {
  /// Light on its way through the threads, between the heart and a tip.
  struct Pulse {
    var shoot: Int
    var isHomeward: Bool
    /// How far from the heart it is, along the threads.
    var at: Float
    var strength: Float
  }

  private mutating func send(through shoot: Int, homeward: Bool) {
    guard !calm, let slot = pulses.firstIndex(where: { $0 == nil }) else { return }
    let tip = shoots[shoot].tip
    pulses[slot] = Pulse(shoot: shoot, isHomeward: homeward, at: homeward ? tip : 0, strength: 0)
  }

  private mutating func runPulses(_ step: Float) {
    if phase == .transcribing, !calm, !isWithdrawing {
      nextPulse -= step
      if nextPulse < 0 {
        nextPulse = 0.30
        let grown = shoots.indices.filter { Float($0 + 1) <= growth + 0.5 && shoots[$0].tip > 0.4 }
        if let shoot = grown.randomElement(using: &chance) {
          send(through: shoot, homeward: true)
        } else {
          mushrooms[takeTurn()].receivePulse()
        }
      }
    }
    for index in pulses.indices {
      guard var pulse = pulses[index] else { continue }
      let isWanted = pulse.isHomeward ? phase == .transcribing : phase == .listening && !isWithdrawing
      let tip = shoots.indices.contains(pulse.shoot) ? shoots[pulse.shoot].tip : 0
      pulse.strength.approach(isWanted && !calm ? 1 : 0, in: isWanted ? 0.04 : 0.07, step)
      let speed = 1.5 + 0.9 * tip
      let wasOut = pulse.at > 0
      pulse.at += (pulse.isHomeward ? -speed : speed) * step
      if pulse.isHomeward, wasOut, pulse.at <= 0, isWanted { mushrooms[takeTurn()].receivePulse() }
      let isOver = pulse.isHomeward ? pulse.at < -0.5 : pulse.at > tip + 0.8
      pulses[index] = isOver || !isWanted && pulse.strength < 0.01 ? nil : pulse
    }
  }

  /// The mushrooms get their pulses one after another, the largest first.
  private mutating func takeTurn() -> Int {
    defer { nextMushroom = (nextMushroom + 1) % 4 }
    return nextMushroom
  }
}

// MARK: Light

extension MyceliumScene {
  static func color(for phase: IndicatorPhase) -> SIMD3<Float> {
    switch phase {
    case .listening: return [0.05, 0.84, 0.74]
    case .transcribing: return [0.10, 0.42, 1.0]
    case .success: return [1.0, 0.47, 0.045]
    case .error: return [1.0, 0.24, 0.05]
    }
  }

  private mutating func light(_ input: IndicatorInput, _ step: Float) {
    let isLit = input.phase != .listening || input.isLive
    // Success brings its color along as a wave, so the threads ahead of it keep theirs.
    if input.phase != .success {
      accent += (Self.color(for: input.phase) - accent) * (1 - exp(-step / 0.13))
    }

    let goal: Float
    switch input.phase {
    case .listening: goal = 0.95
    case .transcribing: goal = 0.62
    case .success: goal = 1.15
    case .error: goal = calm ? 0.05 : 0.30
    }
    power.approach(isLit ? goal : 0, in: 0.12, step)
    ember.approach(input.phase == .error ? 0.55 : 0, in: 0.2, step)
    gloom.approach(input.phase == .error ? 1 : 0, in: 0.25, step)

    // Light spreads from the heart. When something fails, it drains back into it.
    let isReaching = isLit && (input.phase != .error || calm)
    if isReaching {
      reach = min(Self.furthest + 0.3, reach + (calm ? 30 : 4.2) * step)
    } else {
      reach += (-0.12 - reach) * (1 - exp(-step / (calm ? 0.5 : 0.24)))
    }

    gold.approach(input.phase == .success ? 1 : 0, in: input.phase == .success ? 0.04 : 0.12, step)
    if input.phase == .success {
      goldFront = min(Self.furthest + 0.4, goldFront + (calm ? 100 : 5.0) * step)
    } else if gold < 0.01 {
      goldFront = 0
    }
  }

  // MARK: Mushrooms

  private mutating func pose(_ input: IndicatorInput, _ step: Float) {
    let past = voice.past(mushrooms.count, every: 0.035)
    for index in mushrooms.indices {
      let delay = Float(index) * 0.05
      var goal = MyceliumMushroom.Goal()
      let breath = calm ? 0 : sin(clock * 2 * .pi / 4.4 - Float(index) * 0.7)
      if !calm {
        let turn = clock * 0.9 + Float(index) * 1.9
        goal.sway = [0.030 * sin(turn), 0.020 * sin(turn * 0.7)]
      }
      switch input.phase {
      case .listening where !input.isLive:
        goal.open = 0
        goal.stretch = 0.97 + 0.01 * breath
      case .listening:
        goal.open = 0.97 + 0.025 * breath + (calm ? 0 : 0.09 * past[index])
        goal.stretch = 1 + 0.012 * breath + (calm ? 0 : 0.03 * past[index])
        goal.light = 0.40 + 0.05 * breath + 0.72 * past[index]
      case .transcribing:
        goal.open = 0.93 + 0.02 * breath
        goal.light = calm ? 0.55 : 0.46 + 0.04 * breath
      case .success:
        goal = celebrating(goal, delay, breath)
      case .error:
        goal = drooping(goal, index, delay)
      }
      mushrooms[index].move(to: goal, isCalm: calm, step)
    }
    if phase == .success, !calm, !hasPuffed, sincePhase > 0.20 {
      hasPuffed = true
      puff()
    }
  }

  /// They duck, spring open, and settle.
  private func celebrating(
    _ start: MyceliumMushroom.Goal, _ delay: Float, _ breath: Float
  ) -> MyceliumMushroom.Goal {
    var goal = start
    goal.isGolden = sincePhase > 0.03 + delay * 0.6
    goal.light = goal.isGolden ? 1.05 : 0.5
    guard !calm else { return goal }
    if sincePhase < 0.15 + delay {
      (goal.open, goal.stretch) = (0.62, 0.74)
    } else if sincePhase < 0.42 + delay {
      (goal.open, goal.stretch, goal.light) = (1.30, 1.16, 1.35)
    } else {
      goal.open = 1.07 + 0.02 * breath
      goal.light = 0.95 + 0.05 * breath
    }
    return goal
  }

  /// The stems give way, each to its own side, and the caps close halfway.
  private func drooping(_ start: MyceliumMushroom.Goal, _ index: Int, _ delay: Float) -> MyceliumMushroom.Goal {
    var goal = start
    let side: Float = mushrooms[index].kind.lean.x < 0 ? -1 : 1
    guard sincePhase > 0.12 + delay else { return goal }
    goal.open = 0.50
    goal.stretch = 0.92
    goal.light = 0.05
    goal.sway = index == 0 ? [0.24 * side, -0.02] : [0.34 * side, 0.10]
    return goal
  }
}

// MARK: Spores

extension MyceliumScene {
  struct Spore {
    var at: SIMD3<Float>
    var speed: SIMD3<Float>
    var age: Float = 0
    var life: Float
    var brightness: Float {
      ramp(age, 0, 0.08) * (1 - ramp(age, life * 0.45, life))
    }
  }

  /// The first ones have the color of the phase, the others are golden.
  static let accentSpores = 12
  static let goldSpores = 40

  private mutating func releaseSpore() {
    guard let slot = spores[..<Self.accentSpores].firstIndex(where: { $0 == nil }) else { return }
    // Mostly from the large one.
    let index = [0, 0, 0, 1, 1, 2, 2, 3].randomElement(using: &chance) ?? 0
    let mushroom = mushrooms[index]
    let angle = Float.random(in: 0...(2 * .pi), using: &chance)
    let out = SIMD3(cos(angle), 0, sin(angle))
    spores[slot] = Spore(
      at: mushroom.top + out * mushroom.kind.cap.x * 0.95 - [0, 0.08, 0],
      speed: out * Float.random(in: 0.10...0.30, using: &chance)
        + [0, Float.random(in: 0.35...0.70, using: &chance), 0],
      life: Float.random(in: 1.5...2.6, using: &chance))
  }

  private mutating func puff() {
    let shares = [16, 9, 7, 5, 3]
    var slots = spores.indices.dropFirst(Self.accentSpores).filter { spores[$0] == nil }[...]
    for (mushroom, share) in zip(mushrooms, shares) {
      for number in 0..<share {
        guard let slot = slots.popFirst() else { return }
        let angle = (Float(number) + Float.random(in: 0.1...0.9, using: &chance)) / Float(share) * 2 * .pi
        let out = SIMD3(cos(angle), 0, sin(angle))
        // All at the same distance would look like two heaps, left and right.
        let far = Float.random(in: 0.15...1, using: &chance)
        spores[slot] = Spore(
          at: mushroom.top + out * mushroom.kind.cap.x * (0.3 + 0.5 * far),
          speed: out * (0.2 + 1.9 * far)
            + [0, Float.random(in: 0.9...3.0, using: &chance), 0],
          life: Float.random(in: 1.0...1.9, using: &chance))
      }
    }
  }

  /// 1 inside the picture and 0 at its edge, so that no spore is cut off there.
  private static func room(at place: SIMD3<Float>) -> Float {
    let (yaw, pitch) = (MyceliumUniforms.yaw, MyceliumUniforms.pitch)
    let right = place.x * cos(yaw) - place.z * sin(yaw)
    let near = place.x * sin(yaw) + place.z * cos(yaw)
    let height = place.y - MyceliumUniforms.middle
    let up = height * cos(pitch) - near * sin(pitch)
    // What is nearer to the camera appears further out.
    let away = MyceliumUniforms.distance - near * cos(pitch) - height * sin(pitch)
    let size = MyceliumUniforms.distance / max(away, 1)
    let wide = Float(designSize.width / designSize.height)
    return 1 - ramp(max(abs(right) / wide, abs(up)) * size / MyceliumUniforms.halfHeight, 0.74, 0.94)
  }

  /// Dust: the air stops it almost at once, then it floats.
  private mutating func float(_ step: Float) {
    for index in spores.indices {
      guard var spore = spores[index] else { continue }
      spore.age += step * (calm ? 4 : 1)
      let rest = SIMD3(0.10 * sin(clock * 1.7 + Float(index)), 0.16, 0.10 * cos(clock * 1.3 + Float(index) * 2))
      spore.speed += (rest - spore.speed) * (1 - exp(-step * 3.4))
      spore.at += spore.speed * step
      spores[index] = spore.age < spore.life ? spore : nil
    }
  }

  // MARK: Coming and going

  private mutating func comeAndGo(_ input: IndicatorInput, _ step: Float) {
    if input.isLeaving {
      closing = min(1, closing + step / Float(Self.closingTime))
    } else {
      closing = max(0, closing - step / 0.16)
    }
    size.move(to: 1, frequency: 2.6, damping: 0.72, step)
    // The window fades when motion is reduced. The block keeps its size.
    presence = calm ? 1 : max(0.001, size.value * (1 - ramp(closing, 0.15, 1)))
    let isDucking = phase == .success && sincePhase < 0.15
    let goal: Float = calm ? 1 : (isDucking ? 0.93 : 1) - 0.25 * ramp(closing, 0, 0.6)
    stretch.move(to: goal, frequency: 3.4, damping: calm ? 1 : 0.38, step)
  }
}

// MARK: - Frame

/// What the shader needs to know about one frame. Mirrors `Uniforms` in
/// MyceliumShader.swift: same fields, same order.
struct MyceliumUniforms {
  struct Mushroom {
    var bound: SIMD4<Float>
    var base: SIMD4<Float>
    var stem: SIMD4<Float>
    /// From the world into the cap's own space.
    var capRight: SIMD4<Float>
    var capUp: SIMD4<Float>
    var capFront: SIMD4<Float>
    var cap: SIMD4<Float>
    var light: SIMD4<Float>
    var spots: SIMD4<Float>
  }

  var resolution = SIMD2<Float>(0, 0)
  var time: Float = 0
  var presence: Float = 1
  var camera = SIMD4<Float>(
    MyceliumUniforms.yaw, MyceliumUniforms.pitch, MyceliumUniforms.distance, MyceliumUniforms.halfHeight)
  var target = SIMD4<Float>(0, MyceliumUniforms.middle, 0, 1)
  var accent: SIMD4<Float>
  var network: SIMD4<Float>
  var reach: SIMD4<Float>
  var gold: SIMD4<Float>

  /// The corner that points at the viewer is a little right of the middle, so the left
  /// face is the wider one.
  static let yaw: Float = 0.70
  static let pitch: Float = 0.285
  static let distance: Float = 9
  /// The part of the world the picture shows, from top to bottom: 3.5 units.
  static let halfHeight: Float = 1.76
  static let middle: Float = 1.10
}

extension MyceliumScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(
      source: MyceliumEarth.source + MyceliumShader.source, separatesGlow: true,
      detail: { size in
        // Twice as fine as the screen, up to what a GPU draws in a few milliseconds.
        max(0.75, min(2, (3_400_000 / (size.width * size.height)).squareRoot()))
      },
      textures: MyceliumEarth.textures, framesPerSecond: 60))

  var frame: MyceliumUniforms {
    var frame = MyceliumUniforms(
      time: clock, presence: presence,
      accent: SIMD4(accent, power),
      network: [Float(network), side, growth, calm ? 1 : 0],
      reach: [reach, ember, voice.value, 0],
      gold: [goldFront, gold, calm ? 0 : gold * max(0, 1 - goldFront / (Self.furthest + 0.4)), gloom])
    frame.target.w = max(0.5, min(1.3, stretch.value))
    if !calm {
      // A camera that is never quite still makes the picture look deep.
      frame.camera.x += 0.045 * sin(clock * 2 * .pi / 13)
      frame.camera.y += 0.014 * sin(clock * 2 * .pi / 17 + 1)
    }
    return frame
  }

  func uniforms(for size: CGSize) -> [UInt8] {
    var frame = self.frame
    frame.resolution = SIMD2(Float(size.width), Float(size.height))
    var bytes = withUnsafeBytes(of: &frame) { Array($0) }
    func add<Value>(_ values: [Value]) { values.withUnsafeBytes { bytes.append(contentsOf: $0) } }

    add(pulses.map { pulse in
      guard let pulse else { return SIMD4<Float>.zero }
      let leaving = pulse.isHomeward ? min(1, 1 + pulse.at / 0.4) : 1
      // On the way home they are longer, because then they are all there is to see.
      let length: Float = pulse.isHomeward ? 0.30 : 0.16
      return [pulse.at, pulse.strength * max(leaving, 0), pulse.isHomeward ? -1 : 1, length]
    })
    add(pulses.map { pulse in
      let way = pulse.map { shoots[$0.shoot].path } ?? 0
      return SIMD2<UInt32>(UInt32(truncatingIfNeeded: way), UInt32(way >> 32))
    })
    add(mushrooms.map(\.uniforms))
    add(spores.map { spore in spore.map { SIMD4($0.at, $0.brightness * Self.room(at: $0.at)) } ?? .zero })
    return bytes
  }
}
