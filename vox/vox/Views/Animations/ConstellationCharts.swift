// swift-format-ignore-file
// swiftlint:disable identifier_name
// The Constellation's sky as data: real star charts, the onset gate, and
// the session model. Pure logic — unit-tested; ConstellationScene.swift turns
// it into light.

import Foundation

/// How loud it was at a moment.
struct AudioSample: Equatable {
  let level: Float
  let time: TimeInterval
}

struct SeededRNG: RandomNumberGenerator {
  private var state: UInt64
  init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
  mutating func next() -> UInt64 {
    state = state &+ 0x9E3779B97F4A7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    return z ^ (z >> 31)
  }
}

// MARK: Star charts (the real sky)

struct ChartStar {
  let x: CGFloat   // unit space, y up (the view flips)
  let y: CGFloat
  let tier: Int    // 0 primary · 1 secondary · 2 minor — from real magnitudes
}

struct ChartEdge: Equatable {
  let a: Int
  let b: Int
}

struct StarChart {
  let name: String          // "Orion" — uppercased for the sky signature
  let stars: [ChartStar]
  let edges: [ChartEdge]    // the classic stick figure
  /// The order the voice kindles the stars. Authored so every new star
  /// (after the first) shares an edge with one already burning — the
  /// figure draws, it never scatters.
  let igniteOrder: [Int]
}

/// Eight figures everyone has met at least once, normalized into the
/// canvas. Positions are the real configurations, gently squared up to
/// read at 248 px wide.
enum ConstellationCatalog {
  private static func S(_ x: CGFloat, _ y: CGFloat, _ t: Int) -> ChartStar { ChartStar(x: x, y: y, tier: t) }
  private static func E(_ a: Int, _ b: Int) -> ChartEdge { ChartEdge(a: a, b: b) }

  static let charts: [StarChart] = [
    // Orion — the hourglass: shoulders, belt, feet. Betelgeuse and Rigel blaze.
    StarChart(name: "Orion",
      stars: [S(0.30, 0.78, 0), S(0.62, 0.82, 1), S(0.38, 0.50, 1), S(0.47, 0.53, 1),
              S(0.56, 0.56, 2), S(0.34, 0.16, 1), S(0.68, 0.20, 0)],
      edges: [E(0, 1), E(0, 2), E(1, 4), E(2, 3), E(3, 4), E(2, 5), E(4, 6), E(5, 6)],
      igniteOrder: [0, 1, 4, 3, 2, 5, 6]),
    // The Big Dipper — bowl first, then the handle swings out.
    StarChart(name: "The Big Dipper",
      stars: [S(0.13, 0.64, 0), S(0.15, 0.40, 1), S(0.33, 0.38, 1), S(0.32, 0.60, 2),
              S(0.49, 0.64, 0), S(0.65, 0.70, 1), S(0.83, 0.62, 1)],
      edges: [E(0, 1), E(1, 2), E(2, 3), E(3, 0), E(3, 4), E(4, 5), E(5, 6)],
      igniteOrder: [0, 1, 2, 3, 4, 5, 6]),
    // Cassiopeia — the W, drawn left to right from Caph.
    StarChart(name: "Cassiopeia",
      stars: [S(0.16, 0.72, 1), S(0.31, 0.42, 0), S(0.50, 0.62, 0), S(0.67, 0.38, 1),
              S(0.84, 0.60, 2)],
      edges: [E(0, 1), E(1, 2), E(2, 3), E(3, 4)],
      igniteOrder: [1, 0, 2, 3, 4]),
    // Cygnus — the Northern Cross; Deneb crowns it, Albireo at the foot.
    StarChart(name: "Cygnus",
      stars: [S(0.46, 0.84, 0), S(0.50, 0.58, 1), S(0.58, 0.12, 2), S(0.22, 0.68, 1),
              S(0.78, 0.44, 1)],
      edges: [E(0, 1), E(1, 2), E(1, 3), E(1, 4)],
      igniteOrder: [0, 1, 4, 3, 2]),
    // Lyra — Vega and the little parallelogram of the harp.
    StarChart(name: "Lyra",
      stars: [S(0.36, 0.80, 0), S(0.52, 0.84, 2), S(0.48, 0.66, 2), S(0.64, 0.56, 2),
              S(0.58, 0.28, 1), S(0.42, 0.36, 1)],
      edges: [E(0, 1), E(1, 2), E(0, 2), E(2, 3), E(3, 4), E(4, 5), E(5, 2)],
      igniteOrder: [0, 2, 5, 4, 3, 1]),
    // Corona Borealis — the crown grows outward from Alphecca, its jewel.
    StarChart(name: "Corona Borealis",
      stars: [S(0.13, 0.72, 2), S(0.23, 0.50, 2), S(0.37, 0.36, 1), S(0.52, 0.33, 0),
              S(0.67, 0.39, 1), S(0.79, 0.52, 2), S(0.87, 0.70, 2)],
      edges: [E(0, 1), E(1, 2), E(2, 3), E(3, 4), E(4, 5), E(5, 6)],
      igniteOrder: [3, 2, 4, 1, 5, 0, 6]),
    // Delphinus — the little dolphin: a kite of a body, then the tail flicks.
    StarChart(name: "Delphinus",
      stars: [S(0.46, 0.74, 0), S(0.38, 0.56, 1), S(0.60, 0.76, 2), S(0.54, 0.56, 2),
              S(0.24, 0.28, 1)],
      edges: [E(0, 2), E(2, 3), E(3, 1), E(1, 0), E(1, 4)],
      igniteOrder: [0, 2, 3, 1, 4]),
    // Scorpius — Antares first, then the head, then the tail curls to the sting.
    StarChart(name: "Scorpius",
      stars: [S(0.78, 0.84, 1), S(0.85, 0.71, 1), S(0.67, 0.65, 0), S(0.59, 0.51, 2),
              S(0.51, 0.37, 1), S(0.41, 0.25, 2), S(0.31, 0.17, 2), S(0.18, 0.22, 1),
              S(0.14, 0.38, 2), S(0.22, 0.51, 0)],
      edges: [E(0, 1), E(1, 2), E(2, 3), E(3, 4), E(4, 5), E(5, 6), E(6, 7), E(7, 8), E(8, 9)],
      igniteOrder: [2, 1, 0, 3, 4, 5, 6, 7, 8, 9])
  ]
}

// MARK: Onset rules (testable)

enum ConstellationRules {
  /// A star ignites on a rising envelope crossing, at most ~3.5/s.
  static let igniteThreshold: CGFloat = 0.30
  static let releaseThreshold: CGFloat = 0.22
  static let refractory: TimeInterval = 0.28
  /// Background sky: enough to feel inhabited, never enough to compete.
  static let fieldStarCount = 15
}

/// Rising-edge onset detector with a refractory period, so syllables ignite
/// stars but a sustained tone doesn't strobe the sky.
struct OnsetGate {
  private var envelope: CGFloat = 0
  private var armed = true
  private var lastFire: TimeInterval = -10

  mutating func feed(level: CGFloat, time: TimeInterval) -> Bool {
    let lv = max(0, min(1, level))
    // Release must outrun speech's inter-word gaps (~0.3 s at 20 Hz), or the
    // gate never re-arms and a whole phrase ignites a single star.
    envelope += (lv - envelope) * (lv > envelope ? 0.55 : 0.30)
    if envelope < ConstellationRules.releaseThreshold { armed = true }
    guard armed,
          envelope >= ConstellationRules.igniteThreshold,
          time - lastFire >= ConstellationRules.refractory
    else { return false }
    armed = false
    lastFire = time
    return true
  }
}

// MARK: Session model

/// Charts deal like a deck — every figure appears before any repeats.
final class FigureDeck {
  static let shared = FigureDeck()

  private var cards: [Int] = []
  private var last: Int?
  private let lock = NSLock()

  func deal(using rng: inout SeededRNG) -> StarChart {
    lock.lock()
    defer { lock.unlock() }
    if cards.isEmpty {
      cards = Array(ConstellationCatalog.charts.indices).shuffled(using: &rng)
      // Never deal the figure just drawn as the first of a new deck.
      if cards.last == last { cards.swapAt(0, cards.count - 1) }
    }
    let card = cards.removeLast()
    last = card
    return ConstellationCatalog.charts[card]
  }
}

/// Tonight's sky. Chart positions are unit-space so any view size or
/// indicator scale renders the same figure.
final class ConstellationField {
  static let shared = ConstellationField()

  private(set) var chart: StarChart = ConstellationCatalog.charts[0]
  private(set) var litCount = 0
  /// Edges lit so far, in the order they caught — oriented old star → new
  /// star so the comet later flows the way the figure grew.
  private(set) var links: [ChartEdge] = []
  private(set) var fieldStars: [CGPoint] = []
  private(set) var figureComplete = false
  /// Success ran its cascade already — a re-entered success view (style
  /// switching) must not replay the celebration.
  var celebrationDone = false
  var lastPhase: IndicatorPhase?

  private var rng: any RandomNumberGenerator = SeededRNG(seed: 0xC0FFEE)
  private var gate = OnsetGate()
  private var lastSampleTime: TimeInterval = -1

  /// Deals the figures. Every field of the app draws from the same one.
  private let deck: FigureDeck

  init(deck: FigureDeck = .shared) { self.deck = deck }

  struct Ingest {
    var ignited: [Int] = []        // chart indices, in kindle order
    var newLinks: [ChartEdge] = []
    var meteors = 0                // onsets after the figure completed
  }

  /// A fresh sky for a fresh recording; the deck deals the next figure. `seed`
  /// pins the chance for tests, live sessions draw from the clock.
  func beginSession(seed: UInt64? = nil) {
    var rng = SeededRNG(seed: seed ?? UInt64(Date().timeIntervalSince1970 * 1000))
    chart = deck.deal(using: &rng)
    self.rng = rng
    litCount = 0
    links = []
    figureComplete = false
    celebrationDone = false
    gate = OnsetGate()
    lastSampleTime = -1
    seedFieldStars()
  }

  /// The background sky: faint stars scattered clear of the figure, so the
  /// chart never fights its own backdrop.
  private func seedFieldStars() {
    fieldStars = []
    var attempts = 0
    while fieldStars.count < ConstellationRules.fieldStarCount && attempts < 300 {
      attempts += 1
      let p = CGPoint(x: CGFloat.random(in: 0.04...0.96, using: &rng),
                      y: CGFloat.random(in: 0.06...0.94, using: &rng))
      let clearOfChart = chart.stars.allSatisfy { hypot($0.x - p.x, $0.y - p.y) > 0.10 }
      let clearOfField = fieldStars.allSatisfy { hypot($0.x - p.x, $0.y - p.y) > 0.09 }
      if clearOfChart && clearOfField { fieldStars.append(p) }
    }
  }

  var litStars: [Int] { Array(chart.igniteOrder.prefix(litCount)) }

  /// Feeds unseen samples through the onset gate. Onsets kindle the next
  /// star of the figure; once the figure is whole they become meteors.
  func ingest(_ samples: [AudioSample]) -> Ingest {
    var result = Ingest()
    for sample in samples where sample.time > lastSampleTime {
      lastSampleTime = sample.time
      guard gate.feed(level: CGFloat(sample.level), time: sample.time) else { continue }
      if litCount < chart.igniteOrder.count {
        let star = chart.igniteOrder[litCount]
        litCount += 1
        result.ignited.append(star)
        result.newLinks.append(contentsOf: catchLinks(for: star))
        if litCount == chart.igniteOrder.count { figureComplete = true }
      } else {
        result.meteors += 1
      }
    }
    links.append(contentsOf: result.newLinks)
    return result
  }

  /// Edges whose far star already burns — oriented old → new.
  private func catchLinks(for star: Int) -> [ChartEdge] {
    let lit = Set(chart.igniteOrder.prefix(litCount - 1))
    var caught: [ChartEdge] = []
    for edge in chart.edges where !links.contains(edge) && !caught.contains(edge) {
      if edge.a == star && lit.contains(edge.b) {
        caught.append(ChartEdge(a: edge.b, b: edge.a))
      } else if edge.b == star && lit.contains(edge.a) {
        caught.append(edge)
      }
    }
    return caught
  }

  /// Success finishes the figure: whatever the voice left dark kindles in a
  /// quick cascade. Returns what remains, in ignite order, with the links
  /// each new star catches. Idempotent — the model completes immediately;
  /// the view spends the returned list on choreography.
  func completeFigure() -> [(star: Int, links: [ChartEdge])] {
    guard litCount < chart.igniteOrder.count else { return [] }
    var remaining: [(Int, [ChartEdge])] = []
    while litCount < chart.igniteOrder.count {
      let star = chart.igniteOrder[litCount]
      litCount += 1
      let caught = catchLinks(for: star)
      links.append(contentsOf: caught)
      remaining.append((star, caught))
    }
    figureComplete = true
    return remaining
  }
}
