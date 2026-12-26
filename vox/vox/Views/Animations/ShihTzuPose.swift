// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import CoreGraphics
import simd

// MARK: - Pose

/// How the dog sits in one frame. Lengths are in units of her own: she is about 2.2 tall.
/// Left and right are the viewer's. Angles are yaw, pitch and roll in radians; a positive
/// yaw turns her to the right, a positive pitch looks down, a positive roll tips her to
/// the left.
struct ShihTzuPose: Equatable {
  struct Paw: Equatable {
    /// How far it is from where it stands.
    var offset = SIMD3<Float>.zero
    /// Pitch of the wrist. A negative one shows the pads.
    var bend: Float = 0
    var roll: Float = 0
  }

  var at = SIMD3<Float>.zero
  var lean = SIMD3<Float>.zero
  /// Above 1 she is stretched, below 1 squashed.
  var stretch: Float = 1
  var head = SIMD3<Float>(0, -0.16, 0)
  var headAt = SIMD3<Float>.zero
  /// How far each ear is lifted away from the head: 0 hangs, 1 flies.
  var ears = SIMD2<Float>.zero
  /// 1 folds both ears back, as a sad dog does.
  var earsBack: Float = 0
  var left = Paw()
  var right = Paw()
  /// Side to side, up, and rolled.
  var tail = SIMD3<Float>.zero

  /// -1...1, left to right and down to up.
  var gaze = SIMD2<Float>.zero
  /// 1 open, 0 shut.
  var lids = SIMD2<Float>(1, 1)
  /// How far the lower lids push up, as in a smile.
  var squint: Float = 0
  var browsUp: Float = 0
  var browsSad: Float = 0
  var smile: Float = 0
  var sniff: Float = 0
  /// 1 opens the mouth as wide as for panting.
  var mouth: Float = 0
  /// How far the tongue is out, how it bends (positive is up), and where to.
  var tongue: Float = 0
  var tongueBend: Float = -1.6
  var tongueSide: Float = 0
}

// MARK: - Bones

/// A turn, a scale and a move, as three rows with the offset in w.
struct ShihTzuBone {
  var x, y, z: SIMD4<Float>

  static let identity = ShihTzuBone(.identity, .zero)

  /// Turns by `turn` around `pivot`, then moves by `move`.
  init(_ turn: simd_float3x3, around pivot: SIMD3<Float> = .zero, _ move: SIMD3<Float>) {
    let rows = turn.transpose, offset = pivot - turn * pivot + move
    (x, y, z) = (SIMD4(rows[0], offset.x), SIMD4(rows[1], offset.y), SIMD4(rows[2], offset.z))
  }

  init(rows x: SIMD4<Float>, _ y: SIMD4<Float>, _ z: SIMD4<Float>) { (self.x, self.y, self.z) = (x, y, z) }

  static func * (left: ShihTzuBone, right: ShihTzuBone) -> ShihTzuBone {
    let a = left.turn, b = right.turn
    return ShihTzuBone(a * b, a * right.offset + left.offset)
  }

  var turn: simd_float3x3 {
    simd_float3x3(rows: [SIMD3(x.x, x.y, x.z), SIMD3(y.x, y.y, y.z), SIMD3(z.x, z.y, z.z)])
  }
  var offset: SIMD3<Float> { [x.w, y.w, z.w] }
}

extension simd_float3x3 {
  fileprivate static let identity = simd_float3x3(diagonal: [1, 1, 1])
}

/// Where a dog's joints are, and how she is looked at. The right side; the left is its
/// mirror image.
struct ShihTzuAnatomy: Equatable {
  var neck: SIMD3<Float>
  var headSize: Float
  var jaw, ear, wrist, tail, eye: SIMD3<Float>
  /// Where the front legs swing from. Nil if they only bend, which a long coat hides.
  var shoulder: SIMD3<Float>?
  /// How far up an ear can fly, in radians.
  var earSwing: Float
  /// How far a paw goes from the desk when she holds it out, waves it, and in a jump.
  var begging, waving, flying: SIMD3<Float>
  /// How much more than the real one she is stretched and squashed.
  var bounce: Float
  /// Half the height of the part of her world that the picture shows.
  var halfHeight: Float
  /// The middle of the picture.
  var target: SIMD3<Float>

  static let real = ShihTzuAnatomy(
    neck: [0, 1.36, 0],
    // A little larger than life. It makes her face easier to read when she is small.
    headSize: 1.08,
    jaw: [0, 1.48, 0.10], ear: [0.335, 1.86, 0.03], wrist: [0.29, 0.16, 0.27], tail: [-0.16, 0.20, -0.50],
    eye: [0.203, 1.690, 0.338], shoulder: nil, earSwing: 1.15, begging: [0.015, 0.33, 0.15], waving: [0.17, 0.74, 0.22],
    flying: [0.10, 0.26, 0.10], bounce: 1, halfHeight: 1.40, target: [-0.06, 1.15, 0])

  static let toon = ShihTzuAnatomy(
    neck: [0, 1.00, 0], headSize: 1, jaw: [0, 1.15, 0.12], ear: [0.480, 1.70, -0.02], wrist: [0.23, 0.17, 0.25],
    tail: [-0.14, 0.22, -0.40], eye: [0.285, 1.425, 0.405], shoulder: [0.20, 0.54, 0.08], earSwing: 0.50,
    begging: [0.03, 0.27, 0.20], waving: [0.35, 0.56, 0.12], flying: [0.14, 0.22, 0.14], bounce: 1.7, halfHeight: 1.34, target: [-0.05, 1.06, 0])
}

extension ShihTzuPose {
  static let boneCount = 15

  private static func turn(_ angles: SIMD3<Float>) -> simd_float3x3 {
    simd_float3x3(
      simd_quatf(angle: angles.x, axis: [0, 1, 0]) * simd_quatf(angle: angles.y, axis: [1, 0, 0])
        * simd_quatf(angle: angles.z, axis: [0, 0, 1]))
  }

  /// In the order of the constants in FurTools.swift.
  func bones(_ joints: ShihTzuAnatomy) -> [ShihTzuBone] {
    func at(_ side: Float, _ joint: SIMD3<Float>) -> SIMD3<Float> { [side * joint.x, joint.y, joint.z] }
    let wide = 1 / stretch.squareRoot()
    let ground = ShihTzuBone(simd_float3x3(diagonal: [1, 1, 1]), self.at)
    let body = ShihTzuBone(
      Self.turn(lean) * simd_float3x3(diagonal: [wide, stretch, wide]), around: [0, 0.05, -0.20], self.at)
    // The head turns with the body, but doesn't get squashed with it.
    let unsquashed = simd_float3x3(diagonal: [1 / wide, 1 / stretch, 1 / wide])
    let head = body * ShihTzuBone(joints.headSize * unsquashed * Self.turn(self.head), around: joints.neck, headAt)
    let jaw = head * ShihTzuBone(Self.turn([0, 0.40 * mouth, 0]), around: joints.jaw, .zero)

    func ear(_ side: Float, _ lift: Float) -> ShihTzuBone {
      head * ShihTzuBone(
        Self.turn([side * 0.22 * earsBack, 0.18 * earsBack, side * joints.earSwing * lift]), around: at(side, joints.ear),
        [0, 0, -0.03 * earsBack])
    }
    func paw(_ side: Float, _ paw: Paw) -> ShihTzuBone {
      ground * ShihTzuBone(Self.turn([0, paw.bend, paw.roll]), around: at(side, joints.wrist), paw.offset)
    }
    // The leg follows the paw: it turns around the shoulder until it points there.
    func arm(_ side: Float, _ paw: Paw) -> ShihTzuBone {
      guard let shoulder = joints.shoulder else { return body }
      let from = at(side, joints.wrist) - at(side, shoulder), to = from + paw.offset
      // As long as it has to be to reach the paw.
      let size = simd_float3x3(diagonal: SIMD3(repeating: length(to) / length(from)))
      return body * ShihTzuBone(size * simd_float3x3(simd_quatf(from: normalize(from), to: normalize(to))), around: at(side, shoulder), .zero)
    }
    let tailBone = body * ShihTzuBone(
      Self.turn([tail.x, 0, 0]) * Self.turn([0, 0, -tail.y]) * Self.turn([tail.z, 0, 0]), around: joints.tail, .zero)
    func lid(_ side: Float, _ angle: Float) -> ShihTzuBone {
      head * ShihTzuBone(Self.turn([0, angle, 0]), around: at(side, joints.eye), .zero)
    }
    let shut: Float = 0.40
    let upper = SIMD2(shut, shut) + (SIMD2<Float>(-0.92, -0.92) - shut) * lids
    let lower = SIMD2(repeating: 0.82 - 0.86 * squint) * lids + SIMD2(repeating: shut) * (1 - lids)
    return [
      body, head, jaw, ear(-1, ears.x), ear(1, ears.y), paw(-1, left), paw(1, right), tailBone,
      lid(-1, upper.x), lid(1, upper.y), lid(-1, lower.x), lid(1, lower.y), ground,
      arm(-1, left), arm(1, right)
    ]
  }
}

// MARK: - Frame

/// What the shader needs to know about one frame, without the bones. Mirrors `Uniforms`
/// in FurShader.swift: same fields, same order, with the bones after `head`.
struct ShihTzuExpression {
  var gaze: SIMD4<Float>
  var face: SIMD4<Float>
  var tongue: SIMD4<Float>
  var mouth: SIMD4<Float>
  var light: SIMD4<Float>
}

extension ShihTzuPose {
  /// Everything the shader reads, as bytes.
  func bytes(
    _ joints: ShihTzuAnatomy, size: CGSize, time: Float, presence: Float, breath: Float, wind: SIMD2<Float>,
    trailing: [ShihTzuBone]
  ) -> [UInt8] {
    var head = FurRenderer.Head(
      resolution: [Float(size.width), Float(size.height)], time: time, presence: presence,
      camera: [-0.07, 0.30, 6, joints.halfHeight], target: SIMD4(joints.target, at.y))
    var face = ShihTzuExpression(
      gaze: [gaze.x, gaze.y, 0.52 + 0.14 * browsSad + 0.05 * browsUp, max(0, browsSad)], face: [browsUp, browsSad, smile, sniff],
      tongue: [0.36 * tongue, tongueBend, tongueSide, 0.064], mouth: [mouth, breath, wind.x, wind.y],
      light: [1, 1, 0, 0])
    var bytes = withUnsafeBytes(of: &head) { Array($0) }
    bones(joints).withUnsafeBytes { bytes.append(contentsOf: $0) }
    trailing.withUnsafeBytes { bytes.append(contentsOf: $0) }
    withUnsafeBytes(of: &face) { bytes.append(contentsOf: $0) }
    return bytes
  }
}
