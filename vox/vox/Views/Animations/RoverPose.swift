import simd

// MARK: - Pose

/// How Rover stands in one frame. Lengths are in units of his own: he is about 2.8
/// tall. Left and right are the viewer's. Angles are yaw, pitch and roll in radians;
/// a positive yaw turns him to the right, a positive pitch looks down, a positive
/// roll tips him to the left.
struct RoverPose {
  struct Hand {
    var wrist: SIMD3<Float>
    /// Where the fingers point, and where the thumb is.
    var point: SIMD3<Float>
    var thumb: SIMD3<Float>
    /// 0 an open hand, 2 a fist.
    var curl: Float = 0.7
    /// 1 puts the thumb straight up, away from the fingers.
    var thumbsUp: Float = 0
    /// 1 stretches the index finger, whatever the others do.
    var pointing: Float = 0
  }

  var at = SIMD3<Float>.zero
  var lean = SIMD3<Float>.zero
  /// Above 1 he is stretched, below 1 squashed.
  var stretch: Float = 1
  var head = SIMD3<Float>.zero
  /// -1...1, left to right and down to up.
  var gaze = SIMD2<Float>.zero
  var eyes = SIMD2<Float>(0.126, 0.178)
  var lids = SIMD2<Float>(1, 1)
  var happy: Float = 0
  var sad: Float = 0
  /// 1 smiles, -1 frowns.
  var smile: Float = 0.5
  var mouthOpen: Float = 0
  var left = Hand(wrist: [-0.67, 0.47, 0.10], point: [-0.05, -1, 0.12], thumb: [0.35, 0, 1])
  var right = Hand(wrist: [0.67, 0.47, 0.10], point: [0.05, -1, 0.12], thumb: [-0.35, 0, 1])
  /// How far the antenna hangs to the side.
  var droop: Float = 0
}

// MARK: - Helpers

/// Turns a hand's fingers and thumb smoothly.
struct Aim {
  private var point: Spring<SIMD3<Float>>
  private var thumb: Spring<SIMD3<Float>>
  private var shape: Spring<SIMD3<Float>>

  init(_ hand: RoverPose.Hand) {
    point = Spring(normalize(hand.point))
    thumb = Spring(normalize(hand.thumb))
    shape = Spring([hand.curl, hand.thumbsUp, hand.pointing])
  }

  mutating func move(to hand: RoverPose.Hand, _ step: Float) {
    point.move(to: normalize(hand.point), frequency: 3.2, damping: 0.8, step)
    thumb.move(to: normalize(hand.thumb), frequency: 3.2, damping: 0.8, step)
    shape.move(to: [hand.curl, hand.thumbsUp, hand.pointing], frequency: 4, damping: 0.9, step)
  }

  func hand(at wrist: SIMD3<Float>) -> RoverPose.Hand {
    .init(
      wrist: wrist, point: point.value, thumb: thumb.value,
      curl: shape.value.x, thumbsUp: shape.value.y, pointing: shape.value.z)
  }
}

/// The color of everything on him that shines.
struct RoverAccent {
  var color: SIMD3<Float>

  init(for phase: IndicatorPhase) {
    switch phase {
    case .listening: color = [0.10, 0.82, 0.92]
    case .transcribing: color = [0.22, 0.46, 1.0]
    case .success: color = [0.14, 0.88, 0.36]
    case .error: color = [1.0, 0.40, 0.06]
    }
  }

  mutating func approach(_ goal: SIMD3<Float>, _ step: Float) {
    color += (goal - color) * (1 - exp(-step / 0.09))
  }
}
