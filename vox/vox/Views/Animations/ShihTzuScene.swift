// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import simd

// MARK: - Scene

/// A shih tzu who sits with you while you talk. She is a real 3D figure whose coat is
/// made of about a hundred thousand hairs (see FurShader.swift), and this is her
/// acting: what she does in each frame, from what vox is doing and how loud the voice is.
///
/// She dozes until the mic is live. She tilts her head while she listens, and holds out a
/// paw when she hears nothing. While the text is on its way she licks her nose. When it
/// is there she jumps, pants and waves, and when it failed she makes the eyes that no one
/// can be angry with.
struct ShihTzuScene {
  static let designSize = CGSize(width: 176, height: 200)
  static let headroom: CGFloat = 6
  static let closingTime: TimeInterval = 0.24
  static let portrait = (center: CGPoint(x: 93, y: 68), height: CGFloat(98))
  /// Seconds of silence after which she holds out a paw.
  static let patience: Float = 2.6

  let joints: ShihTzuAnatomy
  /// What the shader draws, next to `trailing`, `presence` and `breath`.
  private(set) var pose = ShihTzuPose()
  /// Her bones as the tips of the hairs know them: a moment late, and swinging.
  private(set) var trailing: [ShihTzuBone] = []
  private(set) var voice = VoiceMeter()
  /// 0 gone, 1 full size.
  private(set) var presence: Float = 0
  private(set) var isAsking = false

  private var time: TimeInterval?
  private var clock: Float = 0
  private var phase: IndicatorPhase = .listening
  private var sincePhase: Float = 0
  private var closing: Float = 0
  private var awake: Float = 0
  private var calm = false
  private var chance: SeededRNG

  // Listening
  private var silentFor: Float = 0
  private var spokenFor: Float = 0
  private var sinceSniff: Float = 10
  private var attitude = 0
  private var nextAttitude: Float = 1.5
  /// Which paw she uses, -1 left or 1 right.
  private var hand: Float = 1

  // Eyes
  private var sinceBlink: Float = 10
  private var nextBlink: Float = 1.6
  private var glance = SIMD2<Float>.zero
  private var nextGlance: Float = 0.9
  private var lids = SIMD2<Float>(1, 1)

  /// Seconds since she began to crouch for a jump. Nil when she sits.
  private var jumping: Float?
  /// Where in its swing the tail is, so that it can get faster without a jolt.
  private var wag: Float = 0
  private var pant: Float = 0
  private var breath: Float = 0

  // Springs
  private var size = Spring<Float>(0.25)
  private var stretch = Spring<Float>(0.70)
  private var at = Spring<SIMD3<Float>>(.zero)
  private var lean = Spring<SIMD3<Float>>(.zero)
  private var head = Spring<SIMD3<Float>>([0.05, 0.42, 0.10])
  private var headAt = Spring<SIMD3<Float>>([0, -0.04, 0])
  private var ears = Spring<SIMD2<Float>>(.zero)
  private var earsBack = Spring<Float>(0)
  private var leftPaw = Spring<SIMD3<Float>>(.zero)
  private var rightPaw = Spring<SIMD3<Float>>(.zero)
  private var pawTurns = Spring<SIMD4<Float>>(.zero)
  private var tail = Spring<SIMD3<Float>>(.zero)
  private var gaze = Spring<SIMD2<Float>>(.zero)
  private var face = Spring<SIMD4<Float>>(.zero)
  private var tongue = Spring<SIMD3<Float>>([0, -1.6, 0])
  private var rows: [Spring<SIMD4<Float>>] = []

  init() { self.init(.real) }
  init(_ joints: ShihTzuAnatomy = .real, seed: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000)) {
    self.joints = joints
    chance = SeededRNG(seed: seed)
  }

  var bones: [ShihTzuBone] { pose.bones(joints) }

  var eyesAreOpen: Bool { pose.lids.min() > 0.85 }

  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // After a pause, for example when the Mac was busy, go on from where she was.
    let step = Float(min(max(now - (time ?? now), 0), 0.05))
    time = now
    clock += step
    sincePhase += step
    calm = input.reduceMotion

    if input.phase != phase { change(to: input.phase) }
    listen(to: input, at: now, step)
    let goal = target(input)
    comeAndGo(input, step)
    move(to: goal, step)
    look(goal, input, step)
    follow(step)
  }

  // MARK: What happens

  private mutating func change(to next: IndicatorPhase) {
    phase = next
    sincePhase = 0
    isAsking = false
    // Once she is in the air she has to come down, whatever happens next.
    if let time = jumping, time < Jump.start { jumping = nil }
    switch next {
    case .listening: (silentFor, spokenFor, sinceSniff) = (0, 0, 10)
    case .transcribing: blink()
    case .success:
      if !calm, jumping == nil { jumping = 0 }
      // Nobody blinks in the middle of a jump, or of a wave.
      nextBlink = max(nextBlink, 1.9)
      // The paw away from the tail, so that it is seen.
      hand = 1
    case .error: blink()
    }
  }

  private mutating func listen(to input: IndicatorInput, at now: TimeInterval, _ step: Float) {
    let isListening = input.phase == .listening && input.isLive && !input.isLeaving
    voice.listen(to: isListening ? input.level : 0, at: now, step)
    sinceSniff += step
    guard isListening else { return }

    if voice.value > 0.22 {
      if isAsking { blink() }
      isAsking = false
      spokenFor += step
      silentFor = 0
    } else {
      silentFor += step
      // In a pause she sniffs the air: is there more?
      if silentFor > 0.35, spokenFor > 0.8, sinceSniff > 2.6 { sinceSniff = 0 }
      if silentFor > 0.5 { spokenFor = 0 }
      if silentFor > Self.patience, !isAsking {
        isAsking = true
        hand = Bool.random(using: &chance) ? 1 : -1
      }
    }

    nextAttitude -= step
    if nextAttitude < 0 {
      nextAttitude = Float.random(in: 1.6...3.2, using: &chance)
      attitude = (attitude + Int.random(in: 1...3, using: &chance)) % 4
      if Bool.random(using: &chance) { blink() }
    }
  }
}

// MARK: Poses

extension ShihTzuScene {
  private func target(_ input: IndicatorInput) -> ShihTzuPose {
    switch input.phase {
    case .listening: return input.isLive ? (isAsking ? asking() : listening()) : asleep()
    case .transcribing: return thinking()
    case .success: return celebrating()
    case .error: return sorry()
    }
  }

  private func asleep() -> ShihTzuPose {
    var pose = ShihTzuPose()
    pose.head = [0.04, 0.24, 0.10]
    pose.headAt = [0, -0.05, 0]
    pose.stretch = 0.965
    pose.lids = [0, 0]
    pose.browsSad = 0.15
    return pose
  }

  private func listening() -> ShihTzuPose {
    var pose = ShihTzuPose()
    // The head tilt is how a dog says: tell me more.
    switch attitude {
    case 0: pose.head = [0, -0.17, 0]
    case 1:
      pose.head = [-0.10, -0.15, 0.31]
      pose.headAt.x = -0.04
    case 2:
      pose.head = [0.10, -0.15, -0.31]
      pose.headAt.x = 0.04
    default:
      pose.head = [0.04, -0.22, 0.06]
      pose.lean = [0, 0.06, 0]
      pose.headAt.z = 0.05
      // So taken with your words that she forgets her tongue.
      (pose.tongue, pose.tongueBend) = (0.34, -1.25)
    }
    let loud = voice.value
    pose.browsUp = 0.25 + 0.75 * loud
    pose.smile = 0.25 + 0.45 * loud
    pose.ears = SIMD2(repeating: 0.05 + 0.13 * loud)
    if attitude == 1 { pose.ears.y += 0.07 }
    if attitude == 2 { pose.ears.x += 0.07 }
    pose.head.y -= 0.05 * loud
    if !calm { pose.stretch = 1 + 0.022 * loud }
    if sinceSniff < 0.75, !calm {
      pose.sniff = max(0, sin(sinceSniff * 26)) * (1 - sinceSniff / 0.75)
      pose.head.y -= 0.07
      pose.browsUp = 0.7
    }
    return pose
  }

  /// A paw in the air and a tilted head: did you say something?
  private func asking() -> ShihTzuPose {
    var pose = ShihTzuPose()
    pose.head = [-0.10 * hand, -0.18, 0.30 * hand]
    pose.headAt.x = -0.04 * hand
    pose.browsUp = 1
    pose.browsSad = 0.35
    pose.ears = [0.08, 0.08]
    pose.lean = [0, 0, 0.035 * hand]
    let beg = calm ? 0 : 0.035 * sin(sincePhase * 5.2) * (sin(sincePhase * 1.1) > 0 ? 1 : 0.25)
    raise(&pose, to: joints.begging + [0, beg, 0], bend: -0.50, roll: 0)
    return pose
  }

  private func thinking() -> ShihTzuPose {
    var pose = ShihTzuPose()
    pose.head = [0.16, -0.30, -0.10]
    pose.gaze = [0.45, 0.70]
    pose.browsUp = 0.55
    pose.ears = [0.03, 0.03]
    guard !calm else { return pose }
    // She looks along the line that is being written, and back to its start.
    let line = (sincePhase * 0.62).truncatingRemainder(dividingBy: 1)
    let along = ramp(line, 0, 0.80) - ramp(line, 0.84, 1)
    pose.gaze.x = -0.45 + 0.95 * along
    pose.head.x = -0.10 + 0.26 * along
    pose.head.z = 0.09 - 0.18 * along
    // And licks her nose.
    let lick = (sincePhase + 0.95).truncatingRemainder(dividingBy: 1.75)
    if lick < 0.52 {
      let out = ramp(lick, 0, 0.14) * (1 - ramp(lick, 0.34, 0.50))
      pose.tongue = 0.95 * out
      pose.tongueBend = 2.45
      pose.tongueSide = 0.5 * cos(lick * 9)
      pose.mouth = 0.34 * out
      pose.browsUp = 0.9
      pose.sniff = 0.4 * out
    }
    return pose
  }

  /// A crouch, a jump, a landing. Then she pants and waves.
  private func celebrating() -> ShihTzuPose {
    var pose = ShihTzuPose()
    pose.smile = 1
    pose.squint = 0.45
    pose.browsUp = 0.7
    pose.mouth = 0.85
    pose.tongue = 0.62
    pose.tongueBend = -1.45
    pose.head = [0, -0.22, 0]
    let t = sincePhase
    guard !calm else { return pose }
    if t < Jump.start {
      pose.stretch = 0.84
      pose.head.y = 0
      return pose
    }
    if t < Jump.end + 0.08 {
      pose.head.y = -0.34
      pose.ears = [0.42, 0.42]
      pose.left = .init(offset: joints.flying * [-1, 1, 1], bend: -0.5, roll: 0)
      pose.right = .init(offset: joints.flying, bend: -0.5, roll: 0)
      return pose
    }
    pose.tongue += 0.10 * sin(pant)
    pose.mouth += 0.08 * sin(pant)
    pose.stretch = 1 + 0.010 * sin(pant)
    pose.head = [0.06 * hand, -0.20, -0.14 * hand]
    if t < 2.9 {
      let wave = sin((t - Jump.end) * 14)
      raise(&pose, to: joints.waving, bend: -1.15, roll: 0.30 * wave)
      pose.lean = [0, -0.02, 0.05 * hand]
      pose.head.z = 0.12 * hand
    }
    return pose
  }

  /// She shakes herself, then she looks up at you with her ears down.
  private func sorry() -> ShihTzuPose {
    var pose = ShihTzuPose()
    pose.browsSad = 1
    pose.smile = -0.5
    pose.earsBack = 1
    pose.lids = [0.92, 0.92]
    pose.head = [0.05, 0.10, 0.10]
    pose.headAt = [0, -0.07, 0]
    pose.stretch = 0.93
    pose.gaze = [-0.05, 0.62]
    guard !calm else { return pose }
    if sincePhase < 0.80 {
      let part = sincePhase / 0.80
      pose.head.x = 0.34 * sin(sincePhase * 25) * (1 - part)
      pose.head.z = 0.24 * sin(sincePhase * 25 + 0.9) * (1 - part)
      pose.head.y = 0.02
      pose.gaze = .zero
      pose.earsBack = 0
      pose.lids = [0.35, 0.35]
      return pose
    }
    // A sigh, and one paw that asks to be forgiven.
    let sigh = ramp(sincePhase, 1.3, 1.8) * (1 - ramp(sincePhase, 1.9, 2.9))
    pose.stretch += 0.03 * sigh
    if sincePhase > 1.7 {
      raise(&pose, to: [-0.02, 0.13 + 0.02 * sin(sincePhase * 3), 0.10], bend: -0.25, roll: 0)
    }
    return pose
  }

  /// Raises the paw she uses. `offset` is for the right one.
  private func raise(_ pose: inout ShihTzuPose, to offset: SIMD3<Float>, bend: Float, roll: Float) {
    let paw = ShihTzuPose.Paw(offset: offset * [hand, 1, 1], bend: bend, roll: roll)
    if hand < 0 { pose.left = paw } else { pose.right = paw }
  }
}

// MARK: Motion

extension ShihTzuScene {
  fileprivate enum Jump {
    static let start: Float = 0.14
    static let airtime: Float = 0.40
    static let end = start + airtime
    static let height: Float = 0.17
  }

  private mutating func comeAndGo(_ input: IndicatorInput, _ step: Float) {
    if input.isLeaving {
      closing = min(1, closing + step / Float(Self.closingTime))
    } else {
      closing = max(0, closing - step / 0.12)
    }
    size.move(to: 1, frequency: 2.6, damping: 0.72, step)
    // The window fades when motion is reduced. She keeps her size.
    presence = calm ? 1 : max(0.001, size.value * (1 - ramp(closing, 0.15, 1)))
  }

  private mutating func move(to goal: ShihTzuPose, _ step: Float) {
    // Calm moves arrive without overshoot.
    let bounce: Float = calm ? 1 : 0
    func damping(_ lively: Float) -> Float { max(lively, bounce) }

    let leaving = ramp(closing, 0, 0.6)
    let isShaking = phase == .error && sincePhase < 0.80
    let isJumping = phase == .success && sincePhase < Jump.end
    stretch.move(to: 1 + (goal.stretch - 1) * joints.bounce - 0.22 * leaving, frequency: 3.2, damping: damping(0.42), step)
    at.move(to: goal.at, frequency: 1.7, damping: damping(0.85), step)
    lean.move(to: goal.lean, frequency: 1.9, damping: damping(0.65), step)
    head.move(to: goal.head, frequency: isShaking ? 7 : 2.3, damping: damping(isShaking ? 0.7 : 0.60), step)
    headAt.move(to: goal.headAt, frequency: 2.3, damping: damping(0.65), step)
    ears.move(to: goal.ears, frequency: 3.0, damping: damping(0.40), step)
    earsBack.move(to: goal.earsBack, frequency: 2.4, damping: 0.9, step)
    let speed: Float = isJumping ? 4.6 : 3.0
    leftPaw.move(to: goal.left.offset, frequency: speed, damping: damping(0.62), step)
    rightPaw.move(to: goal.right.offset, frequency: speed, damping: damping(0.62), step)
    pawTurns.move(
      to: [goal.left.bend, goal.left.roll, goal.right.bend, goal.right.roll], frequency: 4.2, damping: 0.8, step)
    tongue.move(to: [goal.tongue, goal.tongueBend, goal.tongueSide], frequency: 6.5, damping: damping(0.75), step)
    swingTail(step)
    breathe(step)

    pose.stretch = max(0.6, min(1.2, stretch.value))
    pose.at = at.value
    pose.lean = lean.value
    pose.head = head.value
    pose.headAt = headAt.value
    pose.ears = simd_clamp(ears.value, SIMD2(repeating: -0.2), SIMD2(repeating: 0.8))
    // Ears hang straight down, whichever way the head is tilted. One leaves the cheek,
    // the other one lies on it.
    let tilt = pose.head.z + pose.lean.z
    pose.ears += SIMD2(max(tilt * 0.55, tilt * 0.40), max(-tilt * 0.55, -tilt * 0.40)) * 0.87
    pose.earsBack = earsBack.value
    // A paw can't go through the desk.
    pose.left = .init(offset: simd_max(leftPaw.value, [-1, 0, -1]), bend: pawTurns.value.x, roll: pawTurns.value.y)
    pose.right = .init(offset: simd_max(rightPaw.value, [-1, 0, -1]), bend: pawTurns.value.z, roll: pawTurns.value.w)
    pose.tongue = max(0, min(1, tongue.value.x))
    pose.tongueBend = tongue.value.y
    pose.tongueSide = tongue.value.z
    pose.mouth.approach(max(goal.mouth, goal.tongue * 0.3), in: 0.06, step)
    jump(step)
  }

  /// The tail says how she feels: a slow swing while she listens, faster with the voice,
  /// and all of it when the text is there.
  private mutating func swingTail(_ step: Float) {
    var speed: Float = 0, reach: Float = 0, lift: Float = 0
    switch phase {
    case .listening: (speed, reach, lift) = (1.3 + 1.6 * voice.value, 0.10 + 0.26 * voice.value, 0.10 * voice.value)
    case .transcribing: (speed, reach, lift) = (0.8, 0.16, 0.05)
    case .success: (speed, reach, lift) = sincePhase < 3 ? (3.6, 0.46, 0.34) : (2.0, 0.26, 0.15)
    case .error: (speed, reach, lift) = (0.4, 0.02, -0.02)
    }
    reach *= awake
    if calm { reach = 0 }
    wag += step * speed * 2 * .pi
    // It swings further toward her than away from her, where the picture ends.
    tail.move(
      to: [reach * (0.45 + 0.85 * sin(wag)), lift, 0.6 * reach * sin(wag - 0.9)], frequency: 5, damping: calm ? 1 : 0.7, step)
    pose.tail = tail.value
  }

  private mutating func breathe(_ step: Float) {
    pant += step * 2 * .pi * 3.6
    let isPanting = phase == .success && !calm
    let goal = isPanting ? 0.55 + 0.45 * sin(pant) : 0.5 + 0.5 * sin(clock * 2 * .pi / (awake < 0.5 ? 4.4 : 3.2))
    breath.approach(calm ? 0.5 : goal, in: 0.05, step)
  }

  /// The flight is a real throw, not a spring: weight is what the eye checks first.
  private mutating func jump(_ step: Float) {
    guard let time = jumping.map({ $0 + step }) else { return }
    jumping = time
    let part = (time - Jump.start) / Jump.airtime
    if part >= 1 {
      jumping = nil
      stretch.velocity = -2.6
      ears.velocity = [-4, -4]
      head.velocity.y = 2.2
    } else if part > 0 {
      pose.at.y = 4 * Jump.height * part * (1 - part)
    }
  }

  /// The hairs hang on springs of their own. They are left behind when she starts to
  /// move and swing on when she stops. That is most noticeable at her ears.
  private mutating func follow(_ step: Float) {
    let now = bones.flatMap { [$0.x, $0.y, $0.z] }
    if rows.isEmpty { rows = now.map { Spring($0) } }
    for index in rows.indices {
      rows[index].move(to: now[index], frequency: 2.9, damping: calm ? 1 : 0.34, step)
    }
    trailing = stride(from: 0, to: rows.count, by: 3).map {
      ShihTzuBone(rows: rows[$0].value, rows[$0 + 1].value, rows[$0 + 2].value)
    }
  }
}

// MARK: Face

extension ShihTzuScene {
  private mutating func blink() { if sinceBlink > 0.35 { sinceBlink = 0 } }

  private mutating func look(_ goal: ShihTzuPose, _ input: IndicatorInput, _ step: Float) {
    sinceBlink += step
    nextBlink -= step
    if nextBlink < 0 {
      nextBlink = Float.random(in: 0...1, using: &chance) < 0.15 ? 0.36 : Float.random(in: 2.2...5.0, using: &chance)
      blink()
    }
    nextGlance -= step
    if nextGlance < 0 {
      nextGlance = Float.random(in: 0.7...2.2, using: &chance)
      glance = Bool.random(using: &chance) ? .zero : [
        Float.random(in: -0.30...0.30, using: &chance), Float.random(in: -0.15...0.15, using: &chance)
      ]
    }
    let wander = input.phase == .listening && !isAsking ? glance : glance * 0.3
    // Eyes get there before the head does.
    gaze.move(to: goal.gaze + wander, frequency: 6, damping: 0.9, step)
    pose.gaze = simd_clamp(gaze.value, SIMD2(repeating: -1), SIMD2(repeating: 1))

    // Shut in a twentieth of a second, open in twice that.
    let shut = ramp(sinceBlink, 0, 0.06) * (1 - ramp(sinceBlink, 0.09, 0.22))
    awake.approach(input.phase != .listening || input.isLive ? 1 : 0, in: 0.06, step)
    for eye in 0..<2 {
      let open = goal.lids[eye] == 0 ? 1 : goal.lids[eye]
      lids[eye].approach(open, in: 0.06, step)
    }
    pose.lids = lids * awake * (1 - shut * (1 - 0.7 * goal.squint))
    pose.squint.approach(goal.squint, in: 0.07, step)

    face.move(to: [goal.browsUp, goal.browsSad, goal.smile, goal.sniff], frequency: 5, damping: 0.8, step)
    pose.browsUp = face.value.x
    pose.browsSad = face.value.y
    pose.smile = face.value.z
    pose.sniff = face.value.w
  }
}

// MARK: - Frame

extension ShihTzuScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(
      source: ShihTzuShader.source,
      detail: detail,
      renderer: { FurRenderer($0, $1, $2, short: 90_000, long: 18_000, parts: 22) },
      framesPerSecond: 60))

  /// Hair is thinner than a dot of the screen, so every bit of fineness shows.
  static func detail(_ size: CGSize) -> CGFloat {
    max(1, min(2, (6_000_000 / (size.width * size.height)).squareRoot()))
  }

  func uniforms(for size: CGSize) -> [UInt8] {
    pose.bytes(
      joints, size: size, time: calm ? 0 : clock, presence: presence, breath: breath,
      // Her coat stirs a little when you speak.
      wind: calm ? .zero : [0.010 * sin(clock * 1.3), -0.045 * voice.value * (0.7 + 0.3 * sin(clock * 21))],
      trailing: trailing.isEmpty ? bones : trailing)
  }
}
