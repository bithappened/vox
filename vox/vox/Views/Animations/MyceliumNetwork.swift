// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import simd

// MARK: - Network

/// The threads in the earth.
///
/// They lie on the two cut faces that the viewer sees, unrolled into one strip: x runs
/// from the far end of the left face (-1.9) over the corner in front (0) to the far end
/// of the right face (1.9), and y is the height above the desk.
///
/// A network is grown once, the way veins grow in a leaf: food is scattered over the
/// strip, every bit of it pulls the nearest thread toward itself, and it is eaten when a
/// thread arrives. That fills the space evenly and lets no thread cross another. A
/// phrase later uncovers the next piece of what is already there.
struct MyceliumNetwork {
  /// A short straight part of a thread. Every pair holds the values at its two ends.
  struct Piece {
    var from: SIMD2<Float>
    var to: SIMD2<Float>
    var radius: SIMD2<Float>
    /// The way to the heart, measured along the threads.
    var run: SIMD2<Float>
    /// How far the network has to be grown for the thread to reach this place.
    var birth: SIMD2<Float>
  }

  /// What one phrase adds: a length of thread with its side threads. Shoot number `n`
  /// grows while the growth goes from `n` to `n + 1`.
  struct Shoot {
    var parent: Int?
    /// The way from the heart to where it starts and to its furthest tip.
    var start: Float
    var tip: Float
    /// One bit for each shoot on the way from the heart to this one, itself included.
    var path: UInt64
    /// Where its furthest tip lies on the strip.
    var end: SIMD2<Float>
  }

  private(set) var pieces: [Piece] = []
  private(set) var shoots: [Shoot] = []

  /// Where all threads begin: at the corner in front, just below the moss.
  static let heart = SIMD2<Float>(0, 0.665)
  /// Half the length of the strip, and how high the earth reaches.
  static let halfLength: Float = 1.9
  static let height: Float = 1.0
  /// A pulse knows its way by one bit for each shoot, so there can't be more.
  static let mostShoots = 64

  /// The networks a dictation can get. Each can also be mirrored.
  static let all = [7, 21, 64].map { MyceliumNetwork(seed: $0) }

  init(seed: UInt64) {
    var sprout = Sprout(seed: seed)
    sprout.grow()
    sprout.prune()
    sprout.relax()
    sprout.measure()
    (pieces, shoots) = sprout.cut()
  }
}

// MARK: - Growing

/// A network in the making: points with a parent each.
private struct Sprout {
  struct Node {
    var at: SIMD2<Float>
    var parent: Int
    var children: [Int] = []
    var run: Float = 0
    var radius: Float = 0
    /// The longest way from here to a tip.
    var ahead: Float = 0
    var shoot = 0
  }

  private var nodes = [Node(at: MyceliumNetwork.heart, parent: -1)]
  private var random: SeededRNG
  /// How far a thread grows in one step.
  private let stride: Float = 0.024

  init(seed: UInt64) { random = SeededRNG(seed: seed) }

  private mutating func chance(_ range: ClosedRange<Float>) -> Float { Float.random(in: range, using: &random) }

  @discardableResult
  private mutating func add(_ at: SIMD2<Float>, after parent: Int) -> Int {
    nodes.append(Node(at: at, parent: parent))
    nodes[parent].children.append(nodes.count - 1)
    return nodes.count - 1
  }

  /// Food in a loose, even scatter. It thins out toward the lower corners, so the full
  /// network ends in a soft outline and not in a box.
  private mutating func scatter() -> [SIMD2<Float>] {
    var food: [SIMD2<Float>] = []
    for _ in 0..<5200 {
      let at = SIMD2(chance(-1.84...1.84), chance(0.06...0.93))
      let far = abs(at.x) / 1.84
      guard at.y > 0.06 + 0.20 * pow(far, 5) else { continue }
      let gap = 0.096 + 0.020 * far
      if !food.contains(where: { distance_squared($0, at) < gap * gap }) { food.append(at) }
    }
    return food
  }

  mutating func grow() {
    // A handful of threads leave the heart on their own, or all food together would
    // pull out a single one.
    for angle in [-2.86, -2.05, -1.34, -0.42, 0.62, 2.45] as [Float] {
      var heading = angle + chance(-0.22...0.22), last = 0
      for _ in 0..<4 {
        heading += chance(-0.20...0.20)
        last = add(nodes[last].at + SIMD2(cos(heading), sin(heading)) * stride, after: last)
      }
    }

    let offset = SIMD2(chance(0...40), chance(0...40))
    var food = scatter().map { (at: $0, nearest: 0, distance: Float.infinity) }
    var seen = 0
    let reach: Float = 0.044
    for _ in 0..<260 {
      for index in food.indices {
        for node in seen..<nodes.count {
          let distance = distance_squared(food[index].at, nodes[node].at)
          if distance < food[index].distance { (food[index].nearest, food[index].distance) = (node, distance) }
        }
      }
      seen = nodes.count
      food.removeAll { $0.distance < reach * reach }
      guard !food.isEmpty else { break }

      var pull: [Int: SIMD2<Float>] = [:]
      for bit in food { pull[bit.nearest, default: .zero] += normalize(bit.at - nodes[bit.nearest].at) }
      for (index, direction) in pull.sorted(by: { $0.key < $1.key }) {
        let node = nodes[index]
        // Threads don't like to turn, and they never run quite straight.
        let onward = node.parent < 0 ? .zero : normalize(node.at - nodes[node.parent].at)
        let bend = 0.62 * Self.wander(node.at * 5.5 + offset)
        let wander = SIMD2(-onward.y, onward.x) * bend + SIMD2(chance(-0.2...0.2), chance(-0.2...0.2))
        let heading = normalize(direction / max(length(direction), 1e-4) + onward * 0.85 + wander)
        let next = node.at + heading * stride
        // Food on two sides can hold a tip in place forever.
        if nodes.contains(where: { distance_squared($0.at, next) < 0.3 * stride * stride }) {
          food.removeAll { $0.nearest == index }
        } else {
          add(next, after: index)
        }
      }
    }
  }

  /// Smooth chance, -1...1: threads that pass the same place bend the same way.
  private static func wander(_ p: SIMD2<Float>) -> Float {
    (sin(p.x * 1.7 + 1.3 * sin(p.y * 1.1)) + sin(p.y * 2.3 + 1.7 * sin(p.x * 0.9 + 2)) + sin((p.x + p.y) * 3.1)) / 3
  }

  /// Drops side threads so short that they look like thorns.
  mutating func prune() {
    measure()
    var isKept = [Bool](repeating: true, count: nodes.count)
    for index in 1..<nodes.count {
      let node = nodes[index], parent = nodes[node.parent]
      let isSide = parent.children.contains { nodes[$0].ahead > node.ahead }
      isKept[index] = isKept[node.parent] && !(isSide && node.ahead < 0.055)
    }
    var place = [Int](repeating: 0, count: nodes.count), kept: [Node] = []
    for index in nodes.indices where isKept[index] {
      place[index] = kept.count
      kept.append(Node(at: nodes[index].at, parent: index == 0 ? -1 : place[nodes[index].parent]))
      if index > 0 { kept[place[nodes[index].parent]].children.append(place[index]) }
    }
    nodes = kept
  }

  /// Takes out the corners that growing in steps leaves.
  mutating func relax() {
    for _ in 0..<3 {
      let before = nodes
      for index in 1..<nodes.count {
        let node = before[index]
        guard let next = node.children.first else { continue }
        nodes[index].at = node.at * 0.4 + (before[node.parent].at + before[next].at) * 0.3
      }
    }
  }

  /// Lengths, and a thickness that follows from how many tips a thread feeds.
  mutating func measure() {
    for index in 1..<nodes.count {
      let parent = nodes[nodes[index].parent]
      nodes[index].run = parent.run + distance(parent.at, nodes[index].at)
    }
    var tips = [Float](repeating: 0, count: nodes.count)
    for index in nodes.indices.reversed() {
      if nodes[index].children.isEmpty { tips[index] = 1 }
      nodes[index].radius = 0.0046 * pow(tips[index], 0.36)
      guard index > 0 else { continue }
      let parent = nodes[index].parent
      tips[parent] += tips[index]
      nodes[parent].ahead = max(
        nodes[parent].ahead, nodes[index].ahead + nodes[index].run - nodes[parent].run)
    }
  }
}

// MARK: - Shoots

extension Sprout {
  /// A length of thread that waits for its turn to grow.
  private struct Bud {
    var first: Int
    var parent: Int?
  }

  /// Cuts the network into shoots, in the order in which they grow: from the heart
  /// outward, now here and now there.
  mutating func cut() -> ([MyceliumNetwork.Piece], [MyceliumNetwork.Shoot]) {
    // Fewer and longer shoots, if there would be too many.
    for longest in sequence(first: Float(0.46), next: { $0 * 1.12 }) {
      var copy = self
      let shoots = copy.shoots(upTo: longest)
      if shoots.count <= MyceliumNetwork.mostShoots { return (copy.pieces(of: shoots), shoots) }
    }
    return ([], [])
  }

  private mutating func shoots(upTo longest: Float) -> [MyceliumNetwork.Shoot] {
    var shoots: [MyceliumNetwork.Shoot] = []
    var buds = [Bud(first: 0)]
    var sides: [Float] = [0, 0]
    while !buds.isEmpty {
      let next = buds.indices.min { left, right in
        rank(buds[left], sides) < rank(buds[right], sides)
      } ?? 0
      let bud = buds.remove(at: next)
      let number = shoots.count
      let start = nodes[max(nodes[bud.first].parent, 0)].run
      let limit = start + (number == 0 ? 0.19 : longest * chance(0.8...1.2))
      var tip = start, end = nodes[bud.first].at

      // The main thread takes the longest way on. Short side threads come along, long
      // ones become shoots of their own.
      var stack = [bud.first]
      while let index = stack.popLast() {
        nodes[index].shoot = number
        if nodes[index].run > tip { (tip, end) = (nodes[index].run, nodes[index].at) }
        let children = nodes[index].children.sorted { nodes[$0].ahead > nodes[$1].ahead }
        for (place, child) in children.enumerated() {
          let isSide = place > 0 && number > 0
          let length = nodes[child].ahead + nodes[child].run - nodes[index].run
          if nodes[child].run > limit || isSide && length > 0.45 * longest {
            // Never leave a stub behind.
            if length < 0.35 * longest { stack.append(child) } else { buds.append(Bud(first: child, parent: number)) }
          } else {
            stack.append(child)
          }
        }
      }
      let path = bud.parent.map { shoots[$0].path } ?? 0
      shoots.append(.init(parent: bud.parent, start: start, tip: max(tip, start + 0.05), path: path | 1 << UInt64(number % 64), end: end))
      sides = [end.x * 0.5 + sides[0] * 0.5, end.y * 0.5 + sides[1] * 0.5]
      if shoots.count > MyceliumNetwork.mostShoots { break }
    }
    return shoots
  }

  private func rank(_ bud: Bud, _ last: [Float]) -> Float {
    let node = nodes[bud.first]
    // Near the heart first, and preferably somewhere else than the last ones.
    return node.run - 0.30 * min(abs(node.at.x - last[0]), 1) - 0.62 * node.ahead
  }

  private func pieces(of shoots: [MyceliumNetwork.Shoot]) -> [MyceliumNetwork.Piece] {
    func birth(_ run: Float, in shoot: Int) -> Float {
      let whole = shoots[shoot]
      return Float(shoot) + 0.995 * min(max((run - whole.start) / (whole.tip - whole.start), 0), 1)
    }
    var pieces: [MyceliumNetwork.Piece] = []
    // Every other point is enough, except where something begins, forks or ends.
    var isKept = nodes.map { $0.children.count != 1 }
    for index in 1..<nodes.count {
      let parent = nodes[index].parent
      if nodes[parent].shoot != nodes[index].shoot { isKept[parent] = true }
    }
    for index in 1..<nodes.count where !isKept[index] { isKept[index] = !isKept[nodes[index].parent] }
    isKept[0] = true
    for index in 1..<nodes.count where isKept[index] {
      var parent = nodes[index].parent
      while !isKept[parent] { parent = nodes[parent].parent }
      let (a, b) = (nodes[parent], nodes[index])
      // A side thread leaves the main one as thin as it goes on.
      let thick = min(a.radius, b.radius * 1.25)
      pieces.append(.init(
        from: a.at, to: b.at, radius: [thick, b.radius], run: [a.run, b.run],
        birth: [birth(a.run, in: b.shoot), birth(b.run, in: b.shoot)]))
    }
    return pieces
  }
}
