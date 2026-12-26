// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import simd

// MARK: - Scene

/// Rover Buddy: a small robot who listens, thinks and cheers. He is a real 3D figure. A
/// shader draws him with light and shadow (see RoverShader.swift), and this is his acting:
/// what he does in each frame, from what vox is doing and how loud the voice is. Springs
/// carry him from pose to pose, so nothing he does starts or stops at once.
///
/// While the mic is starting his eyes are closed. At the end he ducks away.
struct RoverScene {
  /// The empty space around him is for raised arms and jumps.
  static let designSize = CGSize(width: 164, height: 200)
  static let headroom: CGFloat = 16
  static let closingTime: TimeInterval = 0.24
  static let portrait = (center: CGPoint(x: 82, y: 81), height: CGFloat(114))
  /// Seconds of silence after which he leans in and holds a hand to his ear.
  static let patience: Float = 2.6

  /// What the shader draws. `frame` adds what follows from it.
  private(set) var pose = RoverPose()
  private(set) var voice = VoiceMeter()
  /// 0 gone, 1 full size.
  private(set) var presence: Float = 0
  private(set) var isCuppingEar = false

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
  private var sinceNod: Float = 10
  private var attitude = 0
  private var nextAttitude: Float = 1.6

  // Eyes
  private var sinceBlink: Float = 10
  private var nextBlink: Float = 1.4
  private var glance = SIMD2<Float>.zero
  private var nextGlance: Float = 0.8
  /// 0 while the eyes are shut, for a blink or because the mic isn't live.
  private var openness: Float = 0

  // Celebration
  /// Seconds since he began to crouch for a jump. Nil when both wheels are on the
  /// desk and stay there.
  private var jumping: Float?
  private var spins = false
  private(set) var confetti: [SIMD4<Float>] = []
  private var drift: [SIMD3<Float>] = []

  // Springs
  private var size = Spring<Float>(0.25)
  private var stretch = Spring<Float>(0.62)
  private var at = Spring<SIMD3<Float>>(.zero)
  private var lean = Spring<SIMD3<Float>>(.zero)
  private var head = Spring<SIMD3<Float>>([0, 0.30, 0])
  private var gaze = Spring<SIMD2<Float>>(.zero)
  private var leftWrist = Spring<SIMD3<Float>>(RoverPose().left.wrist)
  private var rightWrist = Spring<SIMD3<Float>>(RoverPose().right.wrist)
  private var leftHand = Aim(RoverPose().left)
  private var rightHand = Aim(RoverPose().right)
  private var antenna = Spring<SIMD3<Float>>([0, 3, 0])
  private var hasAntenna = false

  private var accent = RoverAccent(for: .listening)
  private var bulb: Float = 0
  private var ears: Float = 0
  private var signs = SIMD4<Float>(1, 0, 0, 0)

  init() { self.init(seed: UInt64(Date().timeIntervalSince1970 * 1000)) }
  init(seed: UInt64) { chance = SeededRNG(seed: seed) }

  var eyesAreOpen: Bool { min(frame.lids.x, frame.lids.y) > 0.75 }

  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) {
    // After a pause, for example when the Mac was busy, go on from where he was.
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
    light(input, step)
    swingAntenna(goal, step)
    flutter(step)
  }

  // MARK: What happens

  private mutating func change(to next: IndicatorPhase) {
    phase = next
    sincePhase = 0
    isCuppingEar = false
    // Once he is in the air he has to come down, whatever happens next.
    if let time = jumping, time < Jump.start { jumping = nil }
    switch next {
    case .listening:
      (silentFor, spokenFor, sinceNod) = (0, 0, 10)
    case .transcribing: blink()
    case .success:
      guard !calm, jumping == nil else { break }
      jumping = 0
      confetti = []
      spins = Float.random(in: 0...1, using: &chance) < 0.35
    case .error: blink()
    }
  }

  private mutating func listen(to input: IndicatorInput, at now: TimeInterval, _ step: Float) {
    let isListening = input.phase == .listening && input.isLive && !input.isLeaving
    voice.listen(to: isListening ? input.level : 0, at: now, step)
    sinceNod += step
    guard isListening else { return }

    if voice.value > 0.22 {
      if isCuppingEar { blink() }
      isCuppingEar = false
      spokenFor += step
      silentFor = 0
    } else {
      silentFor += step
      // People nod when the other one pauses. It says: go on.
      if silentFor > 0.30, spokenFor > 0.8, sinceNod > 2.4 { sinceNod = 0 }
      if silentFor > 0.5 { spokenFor = 0 }
      if silentFor > Self.patience { isCuppingEar = true }
    }

    nextAttitude -= step
    if nextAttitude < 0 {
      nextAttitude = Float.random(in: 1.7...3.4, using: &chance)
      attitude = (attitude + Int.random(in: 1...3, using: &chance)) % 4
      if Bool.random(using: &chance) { blink() }
    }
  }
}

// MARK: Poses

extension RoverScene {
  private func target(_ input: IndicatorInput) -> RoverPose {
    var goal: RoverPose
    switch input.phase {
    case .listening: goal = input.isLive ? (isCuppingEar ? cuppingEar() : listening()) : asleep()
    case .transcribing: goal = thinking()
    case .success: goal = celebrating()
    case .error: goal = sorry()
    }
    // Breathing never stops.
    if !calm { goal.stretch += 0.010 * sin(clock * 2 * .pi / 3.6) }
    return goal
  }

  private func asleep() -> RoverPose {
    var pose = RoverPose()
    pose.head = [0, 0.16, 0.05]
    pose.lids = [0, 0]
    pose.smile = 0.2
    return pose
  }

  private func listening() -> RoverPose {
    var pose = RoverPose()
    // He leans toward whoever speaks, and changes how he holds his head now and then.
    pose.at.z = 0.16
    pose.lean = [-0.08, 0.035, 0]
    switch attitude {
    case 0: pose.head = [0.04, -0.03, 0]
    case 1: pose.head = [-0.16, -0.02, 0.15]
    case 2: pose.head = [0.18, 0.0, -0.13]
    default:
      pose.head = [0.02, 0.05, -0.04]
      pose.lean.y = 0.09
    }
    let loud = voice.value
    pose.head.y -= 0.05 * loud
    pose.stretch = 1 + (calm ? 0 : 0.035 * loud)
    pose.eyes *= SIMD2(1 + 0.05 * loud, 1 + 0.10 * loud)
    pose.smile = 0.55 + 0.35 * loud
    pose.left.wrist += [-0.05 * loud, 0.05 * loud, 0.04 * loud]
    pose.right.wrist += [0.05 * loud, 0.05 * loud, 0.04 * loud]
    if sinceNod < 0.62 {
      // Down twice, the second time less.
      let part = sinceNod / 0.62
      pose.head.y += 0.24 * abs(sin(part * 2 * .pi)) * (1 - 0.45 * part)
      pose.smile = 1
    }
    return pose
  }

  private func cuppingEar() -> RoverPose {
    var pose = RoverPose()
    pose.at.z = 0.30
    pose.lean = [-0.20, 0.10, -0.05]
    pose.head = [-0.42, 0.03, -0.17]
    pose.gaze = [0.85, 0.15]
    pose.lids = [0.80, 1.06]
    pose.smile = 0.1
    pose.right = .init(
      wrist: [1.09, 1.27, 0.30], point: [-0.10, 1, 0.05], thumb: [-0.94, 0, -0.35], curl: 0.75)
    return pose
  }

  private func thinking() -> RoverPose {
    var pose = RoverPose()
    pose.lean = [0.10, -0.02, 0]
    pose.head = [0.20, -0.13, -0.10]
    pose.gaze = [0.55, 0.80]
    if !calm {
      // The eyes go along the line he is writing, and back to its start.
      let line = (sincePhase * 0.9).truncatingRemainder(dividingBy: 1)
      pose.gaze.x = -0.25 + 1.1 * ramp(line, 0, 0.82) - 1.1 * ramp(line, 0.86, 1) + 0.25
      pose.head.x += 0.05 * sin(sincePhase * 2.0)
      pose.head.z += 0.03 * sin(sincePhase * 1.4)
    }
    pose.lids = [0.86, 1.02]
    pose.smile = 0.05
    // A finger taps the chin.
    let tap = calm ? 0 : max(0, sin(sincePhase * 11)) * (sin(sincePhase * 1.7) > -0.2 ? 1 : 0)
    pose.right = .init(
      wrist: [0.44, 0.92 + 0.02 * tap, 0.62], point: [-0.42, 1, -0.10], thumb: [-0.7, -0.2, 0.6],
      curl: 2, pointing: 1)
    pose.left = .init(wrist: [-0.52, 0.55, 0.22], point: [0.75, -0.35, 0.35], thumb: [0.2, 0.9, 0.5], curl: 0.9)
    return pose
  }

  /// A crouch, a jump, a landing, and then a thumbs up.
  private func celebrating() -> RoverPose {
    var pose = RoverPose()
    pose.happy = 1
    pose.smile = 1
    pose.mouthOpen = 0.9
    pose.head = [0, -0.08, 0]
    guard !calm else { return thumbsUp(pose) }
    let t = sincePhase
    if t < Jump.start {
      pose.stretch = 0.78
      pose.head.y = 0.12
      pose.left.wrist = [-0.62, 0.42, -0.10]
      pose.right.wrist = [0.62, 0.42, -0.10]
      return pose
    }
    if t < Jump.end + 0.10 {
      pose.head.y = -0.16
      pose.left = .init(wrist: [-0.86, 1.24, 0.16], point: [-0.35, 1, 0.1], thumb: [1, 0.3, 0.2], curl: 0.05)
      pose.right = .init(wrist: [0.86, 1.24, 0.16], point: [0.35, 1, 0.1], thumb: [-1, 0.3, 0.2], curl: 0.05)
      return pose
    }
    pose = thumbsUp(pose)
    pose.head.z += 0.05 * sin(t * 7)
    pose.lean.z = 0.02 * sin(t * 7 + 0.6)
    return pose
  }

  private func thumbsUp(_ start: RoverPose) -> RoverPose {
    var pose = start
    pose.mouthOpen = 0.35
    pose.head = [0.08, 0, 0.11]
    pose.lean = [-0.06, 0, 0]
    pose.right = .init(
      wrist: [0.66, 0.86, 0.46], point: [-1, 0.05, 0.25], thumb: [0, 1, 0], curl: 2, thumbsUp: 1)
    return pose
  }

  /// A shake of the head, then everything hangs.
  private func sorry() -> RoverPose {
    var pose = RoverPose()
    pose.sad = 1
    pose.smile = -0.8
    pose.lids = [0.92, 0.92]
    pose.droop = 1
    pose.head = [0.03, 0.24, 0.07]
    pose.lean = [0, 0.05, 0]
    pose.gaze = [-0.10, -0.55]
    pose.stretch = 0.955
    pose.left.wrist = [-0.59, 0.40, 0.17]
    pose.right.wrist = [0.59, 0.40, 0.17]
    guard !calm else { return pose }
    if sincePhase < 0.85 {
      pose.head.x = 0.40 * sin(sincePhase * 14.5) * (1 - sincePhase / 0.85)
      pose.head.y = 0.08
      pose.gaze = .zero
    }
    // A sigh: up, and slowly down.
    let sigh = ramp(sincePhase, 1.3, 1.8) * (1 - ramp(sincePhase, 1.9, 2.9))
    pose.stretch += 0.045 * sigh
    pose.head.y -= 0.05 * sigh
    return pose
  }
}

// MARK: Motion

extension RoverScene {
  fileprivate enum Jump {
    /// How long he pushes himself off the desk before he leaves it.
    static let push: Float = 0.055
    static let start: Float = 0.15
    static let airtime: Float = 0.46
    static let end = start + airtime
    static let height: Float = 0.38
  }

  private mutating func comeAndGo(_ input: IndicatorInput, _ step: Float) {
    if input.isLeaving {
      closing = min(1, closing + step / Float(Self.closingTime))
    } else {
      closing = max(0, closing - step / 0.12)
    }
    size.move(to: 1, frequency: 2.6, damping: 0.72, step)
    // The window fades when motion is reduced. He keeps his size.
    presence = calm ? 1 : max(0.001, size.value * (1 - ramp(closing, 0.15, 1)))
  }

  private mutating func move(to goal: RoverPose, _ step: Float) {
    // Calm moves arrive without overshoot.
    let bounce: Float = calm ? 1 : 0
    func damping(_ lively: Float) -> Float { max(lively, bounce) }

    let leaving = ramp(closing, 0, 0.6)
    if let time = jumping, time > Jump.start - Jump.push {
      // Fast means long and thin.
      let part = max(0, (time - Jump.start) / Jump.airtime)
      var next = stretch.value
      next.approach(1 + 0.15 * abs(1 - 2 * part), in: 0.03, step)
      stretch = Spring(min(next, stretch.value + 9 * step))
    } else {
      stretch.move(to: goal.stretch - 0.30 * leaving, frequency: 3.4, damping: damping(0.36), step)
    }
    at.move(to: goal.at, frequency: 1.7, damping: damping(0.85), step)
    lean.move(to: goal.lean, frequency: 2.0, damping: damping(0.6), step)
    let isQuick = phase == .error && sincePhase < 0.85 || sinceNod < 0.62
    head.move(to: goal.head, frequency: isQuick ? 5.5 : 2.5, damping: damping(isQuick ? 0.7 : 0.58), step)
    let isFast = phase == .success && sincePhase < Jump.end
    leftWrist.move(to: goal.left.wrist, frequency: isFast ? 4.4 : 2.7, damping: damping(0.56), step)
    rightWrist.move(to: goal.right.wrist, frequency: isFast ? 4.4 : 2.9, damping: damping(0.58), step)
    leftHand.move(to: goal.left, step)
    rightHand.move(to: goal.right, step)

    pose.at = at.value
    pose.lean = lean.value
    pose.stretch = max(0.5, min(1.3, stretch.value))
    pose.head = head.value
    pose.left = leftHand.hand(at: leftWrist.value)
    pose.right = rightHand.hand(at: rightWrist.value)
    jump(step)
  }

  /// The flight is a real throw, not a spring: weight is what the eye checks first.
  private mutating func jump(_ step: Float) {
    guard let time = jumping.map({ $0 + step }) else { return }
    jumping = time
    let part = (time - Jump.start) / Jump.airtime
    if part >= 1 {
      jumping = nil
      stretch.velocity = -4.6
      head.velocity.y = 3.2
    } else if part > 0 {
      pose.at.y = 4 * Jump.height * part * (1 - part)
      if spins { pose.lean.x += 2 * .pi * ramp(part, 0.02, 0.98) }
      if confetti.isEmpty, part > 0.15 { throwConfetti() }
    }
  }
}

// MARK: Face

extension RoverScene {
  private mutating func blink() { if sinceBlink > 0.3 { sinceBlink = 0 } }

  private mutating func look(_ goal: RoverPose, _ input: IndicatorInput, _ step: Float) {
    sinceBlink += step
    nextBlink -= step
    if nextBlink < 0 {
      // Now and then twice in a row.
      nextBlink = Float.random(in: 0...1, using: &chance) < 0.18
        ? 0.32 : Float.random(in: 2.0...4.6, using: &chance)
      blink()
    }
    nextGlance -= step
    if nextGlance < 0 {
      nextGlance = Float.random(in: 0.6...1.9, using: &chance)
      glance = Bool.random(using: &chance) ? .zero : [
        Float.random(in: -0.22...0.22, using: &chance), Float.random(in: -0.12...0.16, using: &chance)
      ]
    }
    let wander = input.phase == .listening && !isCuppingEar ? glance : glance * 0.4
    // Eyes get there before the head does.
    gaze.move(to: goal.gaze + wander, frequency: 6.5, damping: 0.9, step)
    pose.gaze = gaze.value

    // Shut in a twentieth of a second, open in twice that.
    let shut = ramp(sinceBlink, 0, 0.055) * (1 - ramp(sinceBlink, 0.085, 0.20))
    awake.approach(input.phase != .listening || input.isLive ? 1 : 0, in: 0.05, step)
    let isSmiling = goal.happy > 0.5
    for eye in 0..<2 {
      let open = goal.lids[eye] == 0 ? 1 : goal.lids[eye]
      pose.lids[eye].approach(open, in: 0.07, step)
    }
    openness = awake * (isSmiling ? 1 : 1 - 0.96 * shut)

    pose.eyes += (goal.eyes - pose.eyes) * (1 - exp(-step / 0.05))
    pose.happy.approach(goal.happy, in: 0.05, step)
    pose.sad.approach(goal.sad, in: 0.10, step)
    pose.smile.approach(goal.smile, in: 0.09, step)
    pose.mouthOpen.approach(goal.mouthOpen, in: 0.06, step)
    pose.droop.approach(goal.droop, in: 0.25, step)
  }

  private mutating func light(_ input: IndicatorInput, _ step: Float) {
    accent.approach(RoverAccent(for: input.phase).color, step)
    let isLit = input.phase != .listening || input.isLive
    let goal: Float
    switch input.phase {
    case .listening: goal = 0.55 + 0.75 * voice.value
    case .transcribing: goal = calm ? 0.8 : 0.35 + 0.85 * pow(0.5 + 0.5 * sin(sincePhase * 9), 2)
    case .success: goal = 1.15
    case .error: goal = 0.45
    }
    bulb.approach(isLit ? goal : 0, in: 0.05, step)
    let glow: Float = input.phase == .listening ? 0.12 + 0.95 * voice.value : goal * 0.75
    ears.approach(isLit ? glow : 0, in: 0.05, step)

    // The sign on his chest: level bars, dots, a check mark or an exclamation mark.
    let shown: Int
    switch input.phase {
    case .listening: shown = 0
    case .transcribing: shown = 1
    case .success: shown = 2
    case .error: shown = 3
    }
    for sign in 0..<4 { signs[sign].approach(sign == shown && isLit ? 1 : 0, in: 0.05, step) }
  }

  /// The tip of the antenna is a weight on a spring. It is left behind when he starts
  /// to move and swings on when he stops.
  private mutating func swingAntenna(_ goal: RoverPose, _ step: Float) {
    let up = headTurn * SIMD3<Float>(0.20 * pose.droop, 0.42 - 0.10 * pose.droop, 0.10 * pose.droop)
    let rest = headTop + up
    if !hasAntenna {
      hasAntenna = true
      antenna = Spring(rest)
    }
    antenna.move(to: rest, frequency: 4.0, damping: calm ? 1 : 0.17, step)
  }

  private mutating func throwConfetti() {
    // The shader draws every other piece behind him, so the sides change by twos.
    confetti = (0..<18).map { piece in
      let side: Float = (piece / 2).isMultiple(of: 2) ? 1 : -1
      return [side * Float.random(in: 0.3...0.75, using: &chance), Float.random(in: 1.7...2.3, using: &chance),
              Float.random(in: 0...6.28, using: &chance), 0]
    }
    drift = confetti.map { piece in
      [(piece.x > 0 ? 1 : -1) * Float.random(in: 0.5...2.3, using: &chance), Float.random(in: 1.3...3.3, using: &chance),
       Float.random(in: -9...9, using: &chance)]
    }
  }

  private mutating func flutter(_ step: Float) {
    for index in confetti.indices {
      // Paper: the air stops it almost at once, then it sways down.
      drift[index].x *= exp(-step * 2.6)
      drift[index].y = drift[index].y * exp(-step * 2.6) - 2.6 * step
      confetti[index].x += (drift[index].x + 0.25 * sin(clock * 5 + Float(index))) * step
      confetti[index].y += drift[index].y * step
      confetti[index].z += drift[index].z * step
      confetti[index].w += step
    }
  }
}

// MARK: Bones

extension RoverScene {
  private static let shoulder = SIMD3<Float>(0.420, 0.84, 0.02)
  private static let neck = SIMD3<Float>(0, 1.14, 0)

  private static func rotation(_ angles: SIMD3<Float>) -> simd_float3x3 {
    simd_float3x3(
      simd_quatf(angle: angles.x, axis: [0, 1, 0]) * simd_quatf(angle: angles.y, axis: [1, 0, 0])
        * simd_quatf(angle: angles.z, axis: [0, 0, 1]))
  }

  private var bodyTurn: simd_float3x3 { Self.rotation(pose.lean) }
  private var headTurn: simd_float3x3 { bodyTurn * Self.rotation(pose.head) }
  /// Where the antenna leaves the head.
  private var headTop: SIMD3<Float> {
    let squash = SIMD3(1 / pose.stretch.squareRoot(), pose.stretch, 1 / pose.stretch.squareRoot())
    return pose.at + bodyTurn * (Self.neck * squash) + headTurn * SIMD3(0, 1.14, -0.05)
  }

  /// Where the elbow goes. The upper and lower arm are equally long, and the hose
  /// stretches when a hand reaches further than both.
  private static func elbow(from shoulder: SIMD3<Float>, to wrist: SIMD3<Float>, outward: Float) -> SIMD3<Float> {
    let reach = wrist - shoulder
    let distance = max(length(reach), 1e-3)
    let bone: Float = 0.265
    let height = max(bone * bone - distance * distance / 4, 0.0009).squareRoot()
    let along = reach / distance
    let hint = SIMD3<Float>(outward, -0.35, -0.55)
    let side = hint - along * dot(hint, along)
    return shoulder + reach / 2 + side / max(length(side), 1e-3) * height
  }
}

// MARK: - Frame

/// What the shader needs to know about one frame. Mirrors `Uniforms` in
/// RoverShader.swift: same fields, same order.
struct RoverUniforms {
  /// A turn and a move, as three rows with the offset in w.
  struct Rows { var x, y, z: SIMD4<Float> }

  var resolution = SIMD2<Float>(0, 0)
  var time: Float = 0
  var presence: Float = 1

  var camera = SIMD4<Float>(-0.12, 0.115, 10, RoverUniforms.halfHeight)
  var target = SIMD4<Float>(0, RoverUniforms.middle, 0, 0)

  var toRoot: Rows
  var toHead: Rows
  var stretch: SIMD4<Float>
  var neck: SIMD4<Float>
  var gaze: SIMD4<Float>
  var eyes: SIMD4<Float>
  var lids: SIMD4<Float>
  var mouth: SIMD4<Float>
  var antenna: SIMD4<Float>
  var elbowL: SIMD4<Float>
  var elbowR: SIMD4<Float>
  var toHandL: Rows
  var toHandR: Rows
  var wristL: SIMD4<Float>
  var wristR: SIMD4<Float>
  var wheel: SIMD4<Float>
  var accent: SIMD4<Float>
  var ears: SIMD4<Float>
  var bars: (SIMD4<Float>, SIMD4<Float>)
  var signs: SIMD4<Float>

  /// The part of his world the picture shows, from top to bottom: 3.74 units, enough
  /// for a jump with the antenna up.
  static let halfHeight: Float = 1.87
  static let middle: Float = 1.57
}

extension RoverScene: ShaderScene {
  static let painter = ShaderPainter(
    .init(
      source: RoverShader.source, separatesGlow: true,
      detail: { size in
        // Twice as fine as the screen, up to what a GPU draws in a few milliseconds.
        max(0.75, min(2, (2_600_000 / (size.width * size.height)).squareRoot()))
      },
      framesPerSecond: 60))

  func uniforms(for size: CGSize) -> [UInt8] {
    var frame = self.frame
    frame.resolution = SIMD2(Float(size.width), Float(size.height))
    var bytes = withUnsafeBytes(of: &frame) { Array($0) }
    var pieces = confetti
    pieces += [SIMD4<Float>](repeating: [0, 0, 0, -1], count: 18 - pieces.count)
    pieces.withUnsafeBytes { bytes.append(contentsOf: $0) }
    return bytes
  }

  var frame: RoverUniforms {
    let squash = SIMD3(1 / pose.stretch.squareRoot(), pose.stretch, 1 / pose.stretch.squareRoot())
    let body = bodyTurn, headOnBody = Self.rotation(pose.head)
    let headInverse = headOnBody.transpose
    let headCenter = SIMD3<Float>(0, 0.56, 0)
    let elbowL = Self.elbow(from: Self.shoulder * [-1, 1, 1], to: pose.left.wrist, outward: -1)
    let elbowR = Self.elbow(from: Self.shoulder, to: pose.right.wrist, outward: 1)

    // The bend of the antenna as the head sees it.
    let bend = headTurn.transpose * (antenna.value - headTop)
    // When he shoots up, the tip stays behind and the rod bows backward.
    var side = SIMD2(bend.x, bend.z - 0.9 * max(0, 0.42 - bend.y))
    let most: Float = 0.30
    if length(side) > most { side *= most / length(side) }

    let past = voice.past(9, every: 0.045)
    let level = { (age: Int) in past[age] * (0.75 + 0.25 * sin(Float(age) * 2.1 + clock * 9)) }

    return RoverUniforms(
      time: clock, presence: presence,
      target: [0, RoverUniforms.middle, 0, pose.at.y],
      toRoot: Self.rows(body.transpose, -(body.transpose * pose.at)),
      toHead: Self.rows(headInverse, -(headInverse * Self.neck) - headCenter),
      // The head gives less than the body. It sits on it, so it gets the body's part too.
      stretch: SIMD4(pose.stretch, (1 + (pose.stretch - 1) * 0.6) / pose.stretch, 0, 0),
      neck: SIMD4(Self.neck + headOnBody * SIMD3(0, 0.03, 0), 0),
      gaze: [pose.gaze.x, pose.gaze.y, pose.left.pointing, pose.right.pointing],
      eyes: [pose.eyes.x, pose.eyes.y, pose.happy, pose.sad],
      lids: [pose.lids.x * openness, pose.lids.y * openness, 0, 0],
      mouth: SIMD4(pose.smile, 0.055 + 0.022 * pose.happy, pose.mouthOpen, 0.72 * awake),
      antenna: [side.x, side.y, bulb, 0],
      elbowL: SIMD4(elbowL, pose.left.thumbsUp), elbowR: SIMD4(elbowR, pose.right.thumbsUp),
      toHandL: Self.handRows(pose.left), toHandR: Self.handRows(pose.right),
      wristL: SIMD4(pose.left.wrist, pose.left.curl), wristR: SIMD4(pose.right.wrist, pose.right.curl),
      wheel: SIMD4(pose.at.z / 0.272, 0, 0, 0),
      accent: SIMD4(accent.color, 0.45 + 0.55 * awake),
      ears: SIMD4(ears, squash.x, 0, 0),
      bars: (SIMD4(level(4), level(2), level(0), level(3)), SIMD4(level(5), 0, 0, 0)),
      signs: signs)
  }

  private static func rows(_ turn: simd_float3x3, _ offset: SIMD3<Float>) -> RoverUniforms.Rows {
    let t = turn.transpose
    return .init(x: SIMD4(t[0], offset.x), y: SIMD4(t[1], offset.y), z: SIMD4(t[2], offset.z))
  }

  private static func handRows(_ hand: RoverPose.Hand) -> RoverUniforms.Rows {
    let y = normalize(hand.point)
    let x = normalize(hand.thumb - y * dot(hand.thumb, y))
    let z = cross(x, y)
    return .init(
      x: SIMD4(x, -dot(x, hand.wrist)), y: SIMD4(y, -dot(y, hand.wrist)), z: SIMD4(z, -dot(z, hand.wrist)))
  }
}
