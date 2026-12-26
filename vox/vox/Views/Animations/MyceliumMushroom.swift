import simd

// MARK: - Mushroom

/// One of the mushrooms on the moss: where it grows, how it holds itself, and how much
/// light is in it. Springs carry it from one posture to the next.
struct MyceliumMushroom {
  /// What a mushroom looks like when it is fully open.
  struct Kind {
    /// Where it stands as the viewer sees it: to the right of the middle, and nearer.
    var place: SIMD2<Float>
    var ground: Float
    var height: Float
    /// Radius and height of the cap.
    var cap: SIMD2<Float>
    var thickness: Float
    /// How far the top is off the foot, to the right and nearer.
    var lean: SIMD2<Float>
    /// How the cap tips over on top of that.
    var tip: SIMD2<Float>
    var hasSkirt = false
    /// Turns the pattern of spots.
    var turn: Float
    /// Small ones are quicker.
    var speed: Float = 1
  }

  /// The posture a mushroom is on its way to.
  struct Goal {
    /// 0 closed like a bud, 1 open, 1.3 turned up like an old umbrella.
    var open: Float = 1
    /// Above 1 it is stretched, below 1 squashed.
    var stretch: Float = 1
    /// Added to how it leans, to the right and nearer.
    var sway = SIMD2<Float>.zero
    var light: Float = 0
    var isGolden = false
  }

  static let all: [Kind] = [
    .init(
      place: [0.08, -0.12], ground: 1.09, height: 0.84, cap: [0.480, 0.420], thickness: 0.112,
      lean: [-0.10, 0.00], tip: [-0.03, -0.30], hasSkirt: true, turn: 0.3, speed: 0.86),
    .init(
      place: [-0.60, 0.04], ground: 1.07, height: 0.50, cap: [0.300, 0.275], thickness: 0.080,
      lean: [-0.13, -0.02], tip: [-0.12, -0.38], hasSkirt: true, turn: 2.1),
    .init(
      place: [0.74, 0.00], ground: 1.07, height: 0.38, cap: [0.240, 0.225], thickness: 0.068,
      lean: [0.11, 0.03], tip: [0.10, -0.14], turn: 4.0, speed: 1.1),
    .init(
      place: [-0.12, 0.66], ground: 1.08, height: 0.255, cap: [0.150, 0.146], thickness: 0.046,
      lean: [-0.05, 0.02], tip: [-0.10, -0.06], turn: 1.2, speed: 1.3),
    .init(
      place: [0.44, 0.52], ground: 1.08, height: 0.190, cap: [0.108, 0.108], thickness: 0.034,
      lean: [0.04, 0.02], tip: [0.10, 0.02], turn: 5.2, speed: 1.45)
  ]

  let kind: Kind
  private(set) var open = Spring<Float>(0)
  private(set) var stretch = Spring<Float>(0.8)
  private(set) var sway = Spring<SIMD2<Float>>(.zero)
  private(set) var light: Float = 0
  private(set) var gold: Float = 0

  /// A pulse of light on its way up: 0 at the foot, 1 in the cap. Nil without one.
  private(set) var climbing: Float?
  /// The flash that a pulse leaves in the cap.
  private(set) var flash: Float = 0

  init(_ kind: Kind) { self.kind = kind }

  mutating func move(to goal: Goal, isCalm: Bool, _ step: Float) {
    func damping(_ lively: Float) -> Float { isCalm ? 1 : lively }
    open.move(to: goal.open, frequency: 2.3 * kind.speed, damping: damping(0.40), step)
    stretch.move(to: goal.stretch, frequency: 3.0 * kind.speed, damping: damping(0.30), step)
    sway.move(to: goal.sway, frequency: 1.5 * kind.speed, damping: damping(0.42), step)
    light.approach(goal.light, in: goal.light > light ? 0.045 : 0.14, step)
    gold.approach(goal.isGolden ? 1 : 0, in: goal.isGolden ? 0.06 : 0.12, step)

    flash.approach(0, in: 0.26, step)
    if let height = climbing.map({ $0 + step / 0.26 }) {
      climbing = height
      if height >= 1 {
        climbing = nil
        flash = 1
        if !isCalm { bounce(0.5) }
      }
    }
  }

  /// A soft push from below.
  mutating func bounce(_ strength: Float) {
    stretch.velocity -= 2.6 * strength
    open.velocity += 1.6 * strength
  }

  /// Lets a pulse of light climb from the foot to the cap.
  mutating func receivePulse() { if climbing == nil { climbing = 0 } }
}

// MARK: - Shape

extension MyceliumMushroom {
  /// The block is seen from one corner. These are the viewer's right and the direction
  /// toward the viewer, on the ground.
  static let right = SIMD3<Float>(cos(MyceliumUniforms.yaw), 0, -sin(MyceliumUniforms.yaw))
  static let near = SIMD3<Float>(sin(MyceliumUniforms.yaw), 0, cos(MyceliumUniforms.yaw))

  private var foot: SIMD3<Float> {
    Self.right * kind.place.x + Self.near * kind.place.y + [0, kind.ground, 0]
  }

  /// Closed ones are still short.
  private var height: Float {
    kind.height * (0.62 + 0.38 * min(max(open.value, 0), 1.15)) * squash
  }
  private var squash: Float { max(0.6, min(1.27, stretch.value)) }

  private var bend: SIMD3<Float> {
    let lean = kind.lean + sway.value * kind.height
    // It hangs over, but never lies down.
    let most = kind.height * 0.62
    let much = length(lean)
    let kept = much > most ? lean * (most / much) : lean
    return Self.right * kept.x + Self.near * kept.y
  }

  /// The way the cap looks up.
  private var axis: SIMD3<Float> {
    let tip = Self.right * kind.tip.x + Self.near * kind.tip.y
    return normalize(SIMD3(0, 1, 0) + tip + bend * (1.15 / height))
  }

  /// The middle of the cap, a little below its crown. Spores start here.
  var top: SIMD3<Float> { foot + bend + [0, height, 0] + axis * (0.3 * kind.cap.y) }

  var uniforms: MyceliumUniforms.Mushroom {
    let wide = max(-0.05, min(1.36, open.value))
    let folded = min(wide, 1), turned = max(wide - 1, 0)
    let radius = kind.cap.x * (0.60 + 0.40 * folded + 0.35 * turned) / squash.squareRoot()
    let tall = kind.cap.y * (1.12 - 0.12 * folded - 0.75 * turned) * squash
    let curl = -0.92 + 0.70 * folded + 1.55 * turned

    let up = axis
    let right = normalize(cross(up, [0, 0, 1])), front = cross(right, up)
    let origin = foot + bend + [0, height - 0.10 * tall, 0]
    let whole = SIMD2(radius + 0.5 * length(bend), 0.5 * (height + tall))
    return .init(
      bound: SIMD4(foot + bend * 0.6 + [0, whole.y, 0], length(whole) + 0.10),
      base: SIMD4(foot, height),
      stem: [bend.x, bend.z, kind.thickness, kind.hasSkirt ? 1 : 0],
      capRight: SIMD4(right, -dot(right, origin)), capUp: SIMD4(up, -dot(up, origin)),
      capFront: SIMD4(front, -dot(front, origin)),
      cap: [radius, tall, curl, max(folded, 0)],
      light: [light + 0.75 * flash, climbing == nil ? 0 : 1, climbing.map { $0 * 1.5 - 0.25 } ?? 0, gold],
      spots: [kind.turn, 0, 0, 0])
  }
}
