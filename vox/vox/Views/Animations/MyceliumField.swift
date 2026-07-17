// swift-format-ignore-file
// swiftlint:disable identifier_name
// The Mycelium's living network as data: growth rules and the session model.
// Pure logic — unit-tested; the art lives in Mycelium.swift.

import Foundation

// MARK: Growth rules (testable)

enum MyceliumRules {
  /// The heart node — the network's origin, a touch below center so the
  /// canopy has air to spread upward.
  static let heart = CGPoint(x: 0.5, y: 0.52)
  /// Segment length by depth: primaries reach, twigs shorten.
  static let lengths: [CGFloat] = [0.14, 0.11, 0.09, 0.07]
  static let maxDepth = 3
  /// Past this many threads the network is grown; onsets become pure
  /// signal traffic (pulses) instead.
  static let segmentCap = 26
  /// A child thread heads roughly onward from its parent — within ±40°.
  static let headingJitter: CGFloat = 0.70
  /// The canvas the network may occupy (unit space, y up). The bottom
  /// margin leaves the caption chip its band.
  static let xRange: ClosedRange<CGFloat> = 0.06...0.94
  static let yRange: ClosedRange<CGFloat> = 0.10...0.92
}

/// One thread of the network. Unit space, y up — the view does NOT flip.
struct MyceliumSegment {
  let id: Int
  let parent: Int?     // nil for the primaries rooted at the heart
  let from: CGPoint
  let to: CGPoint
  let depth: Int       // 0 primary stub … 3 finest twig
}

// MARK: Session model

/// Tonight's network. The web pre-exists as a heart and a few primary
/// stubs — the voice wakes it. Each onset grows one or two threads from
/// the least-branched growth points until the cap; every onset also sends
/// a pulse of light from the heart to a tip. Unit-space throughout, so any
/// view size or indicator scale renders the same web.
final class MyceliumField {
  static let shared = MyceliumField()

  private(set) var segments: [MyceliumSegment] = []
  /// Success ran its bloom already — a re-entered success view (live style
  /// switching) must not replay the celebration.
  var celebrationDone = false
  var lastPhase: IndicatorPhase?
  /// The session's seed, kept so the view can grow deterministic background
  /// strata that survive the per-phase view swap.
  private(set) var sessionSeed: UInt64 = 0x5F02E

  private var rng: any RandomNumberGenerator = SeededRNG(seed: 0x5F02E)
  private var gate = OnsetGate()
  private var lastSampleTime: TimeInterval = -1
  private var childCount: [Int: Int] = [:]

  struct Ingest {
    var grown: [MyceliumSegment] = []
    /// One entry per onset: the segment whose tip the pulse rides to —
    /// the freshly grown thread while the network grows, any leaf after.
    var pulseTips: [Int] = []
  }

  /// A fresh network for a fresh recording: the heart plus 4–5 primary
  /// stubs, spread around the compass with jitter. `seed` pins the RNG for
  /// tests; live sessions draw from the clock.
  func beginSession(seed: UInt64? = nil) {
    sessionSeed = seed ?? UInt64(Date().timeIntervalSince1970 * 1000)
    rng = SeededRNG(seed: sessionSeed)
    segments = []
    childCount = [:]
    celebrationDone = false
    gate = OnsetGate()
    lastSampleTime = -1
    let stubs = Int.random(in: 4...5, using: &rng)
    let spin = CGFloat.random(in: 0..<(2 * .pi), using: &rng)
    for i in 0..<stubs {
      let heading = spin + CGFloat(i) * 2 * .pi / CGFloat(stubs)
        + CGFloat.random(in: -0.35...0.35, using: &rng)
      addSegment(parent: nil, from: MyceliumRules.heart, heading: heading, depth: 0)
    }
  }

  var leaves: [MyceliumSegment] {
    segments.filter { childCount[$0.id, default: 0] == 0 }
  }

  /// The deepest, farthest leaves — the long threads the transcribing
  /// signals ride home. Deterministic given the web, so a swapped-in view
  /// picks the same carriers.
  func deepLeaves(_ count: Int) -> [Int] {
    let ranked = leaves.sorted {
      (($0.depth, distanceFromHeart($0.to)) > ($1.depth, distanceFromHeart($1.to)))
    }
    return ranked.prefix(count).map(\.id)
  }

  /// The thread chain a pulse rides, heart-first: chain.first grows from
  /// the heart, each link grows from the tip before it, chain.last is `id`.
  func chain(toTipOf id: Int) -> [MyceliumSegment] {
    guard segments.indices.contains(id) else { return [] }
    var chain: [MyceliumSegment] = []
    var cursor: MyceliumSegment? = segments[id]
    while let seg = cursor {
      chain.append(seg)
      cursor = seg.parent.map { segments[$0] }
    }
    return chain.reversed()
  }

  /// Feeds unseen samples through the onset gate. Onsets grow the network
  /// while it's still filling in; past the cap they are pure traffic.
  func ingest(_ samples: [AudioSample]) -> Ingest {
    var result = Ingest()
    guard !segments.isEmpty else { return result }
    for sample in samples where sample.time > lastSampleTime {
      lastSampleTime = sample.time
      guard gate.feed(level: CGFloat(sample.level), time: sample.time) else { continue }
      var grownTip: Int?
      if segments.count < MyceliumRules.segmentCap {
        let want = Int.random(in: 1...2, using: &rng)
        for _ in 0..<want where segments.count < MyceliumRules.segmentCap {
          if let grown = grow() {
            result.grown.append(grown)
            grownTip = grown.id
          }
        }
      }
      result.pulseTips.append(grownTip ?? randomLeaf().id)
    }
    return result
  }

  // MARK: Growing

  private func distanceFromHeart(_ p: CGPoint) -> CGFloat {
    hypot(p.x - MyceliumRules.heart.x, p.y - MyceliumRules.heart.y)
  }

  private func heading(of s: MyceliumSegment) -> CGFloat {
    atan2(s.to.y - s.from.y, s.to.x - s.from.x)
  }

  /// One new thread: extend a tip or fork a limb — mycelium does both.
  /// Open tips carry twice the weight of limbs that already forked once
  /// (two children is a thread's limit), so the web forks as it reaches
  /// instead of combing into chains. Among a few candidate headings, keep
  /// the one clearest of every existing tip — the "nudge away from the
  /// neighbors" that keeps the web spread instead of matted.
  private func grow() -> MyceliumSegment? {
    let eligible = segments.filter {
      $0.depth < MyceliumRules.maxDepth && childCount[$0.id, default: 0] < 2
    }
    guard !eligible.isEmpty else { return nil }
    let weights = eligible.map { 2 - childCount[$0.id, default: 0] }
    var ticket = Int.random(in: 0..<weights.reduce(0, +), using: &rng)
    var parent = eligible[0]
    for (candidate, weight) in zip(eligible, weights) {
      ticket -= weight
      if ticket < 0 {
        parent = candidate
        break
      }
    }
    let depth = parent.depth + 1
    let base = heading(of: parent)
    var bestHeading = base
    var bestClearance = -CGFloat.greatestFiniteMagnitude
    for _ in 0..<4 {
      let h = base + CGFloat.random(in: -MyceliumRules.headingJitter...MyceliumRules.headingJitter,
                                    using: &rng)
      let tip = endpoint(from: parent.to, heading: h, depth: depth)
      let clearance = segments.map { hypot($0.to.x - tip.x, $0.to.y - tip.y) }.min() ?? 1
      if clearance > bestClearance {
        bestClearance = clearance
        bestHeading = h
      }
    }
    return addSegment(parent: parent.id, from: parent.to, heading: bestHeading, depth: depth)
  }

  private func endpoint(from: CGPoint, heading: CGFloat, depth: Int) -> CGPoint {
    let len = MyceliumRules.lengths[depth]
    return CGPoint(
      x: min(max(from.x + cos(heading) * len, MyceliumRules.xRange.lowerBound),
             MyceliumRules.xRange.upperBound),
      y: min(max(from.y + sin(heading) * len, MyceliumRules.yRange.lowerBound),
             MyceliumRules.yRange.upperBound))
  }

  @discardableResult
  private func addSegment(parent: Int?, from: CGPoint, heading: CGFloat, depth: Int) -> MyceliumSegment {
    let seg = MyceliumSegment(id: segments.count, parent: parent, from: from,
                              to: endpoint(from: from, heading: heading, depth: depth),
                              depth: depth)
    segments.append(seg)
    if let parent { childCount[parent, default: 0] += 1 }
    return seg
  }

  private func randomLeaf() -> MyceliumSegment {
    let pool = leaves.isEmpty ? segments : leaves
    return pool[Int.random(in: 0..<pool.count, using: &rng)]
  }
}
