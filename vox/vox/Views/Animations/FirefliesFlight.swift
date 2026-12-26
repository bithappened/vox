// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import simd

// MARK: - Jar

/// The inside of the jar, for everything that moves in it. The shader draws the same
/// shape (see `hollow` in FirefliesShader.swift). Lengths are in units of the scene: the
/// jar is about two wide, and its foot stands on y = 0.
enum FirefliesJar {
  static let radius: Float = 0.875
  static let middle: Float = 0.865
  /// How far a firefly's center keeps from the glass, so that no wing touches it.
  static let clearance: Float = 0.17
  /// Above it the neck bends the picture of their wings into streaks.
  static let ceiling: Float = 1.45

  /// Half the width of the hollow at a height.
  static func width(at y: Float) -> Float {
    let part = min(abs(y - middle) / radius, 1)
    return radius * max(1 - part * part * part * part, 0).squareRoot().squareRoot()
  }

  /// The height of the moss without its bumps.
  static func moss(_ x: Float, _ z: Float) -> Float {
    0.29 + 0.15 * (1 - (x * x + z * z) / 0.75) + 0.05 * x - 0.04 * z + 0.085
  }

  /// The nearest place to `p` where a firefly has room.
  static func room(for p: SIMD3<Float>) -> SIMD3<Float> {
    var q = p
    q.y = max(0.42, min(ceiling, q.y))
    let most = width(at: q.y) - clearance, out = length(SIMD2(q.x, q.z))
    if out > most {
      q.x *= most / out
      q.z *= most / out
    }
    return q
  }
}

// MARK: - Heart

/// The outline the fireflies draw when the text has arrived.
enum FirefliesHeart {
  static let middle = SIMD3<Float>(0, 1.0, 0.10)
  private static let points: [SIMD2<Float>] = {
    let fine = (0...720).map { index -> SIMD2<Float> in
      let a = Float(index) / 720 * 2 * .pi
      let side = sin(a)
      return SIMD2(16 * side * side * side, 13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a) + 2.5) * 0.0345
    }
    // Equal steps along the line, so that everybody flies equally fast.
    var length: [Float] = [0]
    for index in 1..<fine.count { length.append(length[index - 1] + distance(fine[index], fine[index - 1])) }
    var index = 0
    return (0..<120).map { step in
      let goal = length[720] * Float(step) / 120
      while length[index + 1] < goal { index += 1 }
      let part = (goal - length[index]) / max(length[index + 1] - length[index], 1e-6)
      return fine[index] + (fine[index + 1] - fine[index]) * part
    }
  }()

  /// A point of the outline. `part` runs from 0 to 1, clockwise from the notch at the top.
  static func point(_ part: Float) -> SIMD2<Float> {
    let place = (part - part.rounded(.down)) * 120
    let index = min(Int(place), 119)
    return points[index] + (points[(index + 1) % 120] - points[index]) * (place - Float(index))
  }
}

// MARK: - Firefly

/// One insect: where it is, where it looks and how bright it shines. The scene tells it
/// where to go. It flies there on a spring, so it never stops or turns at once.
struct Firefly {
  /// What makes it different from the others.
  struct Nature {
    var size: Float
    /// Its way around the jar: distance from the middle, height, start, direction and pace.
    var orbit: Float
    var height: Float
    var start: Float
    var pace: Float
    var phases: SIMD4<Float>
    /// Seconds from one flash to the next in silence.
    var rhythm: Float
    /// Seconds after which it wakes, and after which it hears a sound.
    var delay: Float
    var hearing: Int
  }

  /// Where one can sit: on a blade of grass, or on the moss.
  struct Perch {
    var blade: Int?
    var at: SIMD3<Float>

    /// Where it is now that the wind has moved the grass.
    func now(_ blades: [GrassBlade]) -> SIMD3<Float> {
      blade.map { blades[$0].point(0.52) + [0, 0, 0.055] } ?? at
    }
  }

  let nature: Nature
  private(set) var body: Spring<SIMD3<Float>>
  private(set) var yaw: Float
  private(set) var pitch: Float
  private(set) var roll: Float = 0
  /// 0 folded, 1 beating.
  private(set) var wings: Float = 0
  var light: Float = 0
  /// How much it is awake, 0 to 1.
  var awake: Float = 0
  /// How much its light lingers behind it even when it is slow, 0 to 1. In a ring or a
  /// heart this turns twelve dots into one line.
  var lingering: Float = 0
  /// Its own time along its way around the jar.
  var way: Float = 0
  /// The last places its lantern came through, newest first, with the light it left.
  private(set) var trail: [SIMD4<Float>]

  var at: SIMD3<Float> { body.value }

  init(_ nature: Nature, on perch: Perch) {
    self.nature = nature
    body = Spring(perch.at)
    // On a blade it climbs with its back to the viewer.
    yaw = perch.blade == nil ? nature.phases.x : .pi
    pitch = perch.blade == nil ? 0.12 : Self.climbing
    trail = [SIMD4<Float>](repeating: SIMD4(perch.at, 0), count: 6)
  }
  private static let climbing: Float = 1.0
  /// The most it flies in a second.
  private static let fastest: Float = 5

  /// Where it would be if nothing happened.
  var drifting: SIMD3<Float> {
    let p = nature.phases
    let angle = nature.start + nature.pace * way + 0.55 * sin(0.61 * way + p.x)
    let out = nature.orbit + 0.15 * sin(0.83 * way + p.y)
    let height = nature.height + 0.17 * sin(0.71 * way + p.z) + 0.045 * sin(2.6 * way + p.w)
    return [cos(angle) * out, height, sin(angle) * out * 0.92]
  }

  /// A flash in the dark: up fast, down slowly, then a long pause.
  func flash(at clock: Float) -> Float {
    let time = (clock + nature.phases.w).truncatingRemainder(dividingBy: nature.rhythm)
    return ramp(time, 0, 0.26) * (1 - ramp(time, 0.50, 1.55))
  }

  mutating func push(_ kick: SIMD3<Float>) { body.velocity += kick }

  /// Flies on toward `goal`. With a perch it folds its wings once it has arrived there.
  mutating func fly(
    to goal: SIMD3<Float>, frequency: Float, damping: Float, perch: Perch? = nil, _ step: Float
  ) {
    let before = body.value
    body.move(to: goal, frequency: frequency, damping: damping, step)
    let speed = length(body.velocity), way = distance(body.value, before)
    if speed > Self.fastest { body.velocity *= Self.fastest / speed }
    if way > Self.fastest * step { body.value = before + (body.value - before) * (Self.fastest * step / way) }
    let kept = FirefliesJar.room(for: body.value)
    if kept != body.value {
      // Along the glass, not into it.
      let out = normalize(body.value - kept)
      body.velocity -= out * max(dot(body.velocity, out), 0)
      body.value = kept
    }
    guard step > 0 else { return }
    let arrived = distance(body.value, goal) < 0.05 ? perch : nil
    wings.approach(arrived == nil ? 1 : 0, in: 0.06, step)
    look(along: (body.value - before) / step, arrived, step)
    leaveLight(step)
  }

  private mutating func look(along velocity: SIMD3<Float>, _ perch: Perch?, _ step: Float) {
    let ground = length(SIMD2(velocity.x, velocity.z)), climbs = perch?.blade != nil
    var turn = (climbs ? .pi : atan2(velocity.x, velocity.z)) - yaw
    turn -= (turn / (2 * .pi)).rounded() * 2 * .pi
    // On the moss and in slow air it looks where it looked before.
    let eager = climbs ? 0.5 : perch == nil ? ramp(ground, 0.02, 0.35) : 0
    let rate = max(-10, min(10, turn * 7 * eager))
    yaw += rate * step
    if abs(yaw) > 2 * .pi { yaw -= (yaw / (2 * .pi)).rounded() * 2 * .pi }
    roll.approach(perch != nil ? 0 : max(-0.5, min(0.5, -rate * 0.09)), in: 0.12, step)
    // It hangs in the air with its lantern low. Seen from the front or from behind the
    // body would hide the light, so it sits up more.
    let upright = 0.42 + 0.55 * abs(cos(yaw))
    let climb = 0.7 * atan2(velocity.y, ground + 0.5)
    let still: Float = climbs ? Self.climbing : 0.12
    pitch.approach(perch != nil ? still : max(-0.7, min(1.25, upright + climb)), in: 0.11, step)
  }

  /// Each place follows the one before it, which gives a soft line behind the lantern.
  private mutating func leaveLight(_ step: Float) {
    let speed = length(body.velocity)
    trail[0] = SIMD4(lantern, light * max(ramp(speed, 0.6, 2.2), 0.75 * lingering))
    let follow = 1 - exp(-step / (0.040 + 0.030 * lingering))
    for index in 1..<trail.count { trail[index] += (trail[index - 1] - trail[index]) * follow }
  }

  // MARK: Pose

  var ahead: SIMD3<Float> { [sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)] }
  var up: SIMD3<Float> {
    let straight = SIMD3<Float>(-sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
    return straight * cos(roll) + cross(ahead, straight) * sin(roll)
  }
  var lantern: SIMD3<Float> { body.value - ahead * 0.23 * nature.size }
}

// MARK: - Grass

/// A blade of grass: a curve from the moss through a bend to a tip.
struct GrassBlade {
  var root: SIMD3<Float>
  var bend: SIMD3<Float>
  var tip: SIMD3<Float>
  var width: Float
  var hue: Float
  var phase: Float

  /// The blade in the air of this moment. `gust` blows it away from the middle.
  func swaying(_ clock: Float, gust: Float) -> GrassBlade {
    var blade = self
    let out = tip - [0, tip.y, 0]
    let away = out / max(length(out), 0.05)
    let sway = SIMD3<Float>(sin(clock * 0.9 + phase), 0, 0.6 * cos(clock * 0.7 + phase)) * 0.022
    let push = away * gust * 0.26 - SIMD3(0, gust * 0.10, 0)
    blade.tip = Self.inside(tip + sway + push)
    blade.bend = Self.inside(bend + (sway + push) * 0.4)
    return blade
  }

  func point(_ t: Float) -> SIMD3<Float> {
    root * (1 - t) * (1 - t) + bend * 2 * t * (1 - t) + tip * t * t
  }

  private static func inside(_ p: SIMD3<Float>) -> SIMD3<Float> {
    let most = FirefliesJar.width(at: p.y) - 0.07, out = length(SIMD2(p.x, p.z))
    return out > most ? [p.x * most / out, p.y, p.z * most / out] : p
  }

  /// Three tufts. The middle stays free for what the fireflies draw there.
  static func meadow(_ chance: inout SeededRNG) -> [GrassBlade] {
    let tufts: [(at: SIMD2<Float>, blades: [(lean: SIMD2<Float>, height: Float)])] = [
      ([-0.36, -0.12], [([-0.20, 0.02], 0.98), ([0.10, -0.12], 1.16), ([-0.34, 0.18], 0.66), ([0.24, 0.10], 0.74), ([-0.06, 0.26], 0.56)]),
      ([0.40, -0.02], [([0.16, -0.04], 1.06), ([-0.14, -0.10], 0.86), ([0.30, 0.16], 0.70), ([-0.24, 0.16], 0.58)]),
      ([-0.04, 0.38], [([-0.20, 0.06], 0.46), ([0.14, 0.08], 0.52), ([0.02, 0.10], 0.47)])
    ]
    func jitter(_ most: Float) -> Float { Float.random(in: -most...most, using: &chance) }
    return tufts.flatMap { tuft in
      tuft.blades.map { blade in
        let root = SIMD3(tuft.at.x + blade.lean.x * 0.25, 0.26, tuft.at.y + blade.lean.y * 0.25)
        let lean = SIMD3(blade.lean.x + jitter(0.05), 0, blade.lean.y + jitter(0.05))
        let height = blade.height * (1 + jitter(0.07))
        return GrassBlade(
          root: root, bend: root + lean * 0.35 + [0, height * 0.72, 0],
          tip: root + lean * 1.35 + [0, height * 0.96, 0],
          width: 0.028 + 0.012 * height + jitter(0.003), hue: 0.5 + jitter(0.5), phase: jitter(.pi))
      }
    }
  }
}
