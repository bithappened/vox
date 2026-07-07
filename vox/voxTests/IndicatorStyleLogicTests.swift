// swiftlint:disable identifier_name
// Pure-logic tests for the newer indicator styles: the VU needle spring and
// the constellation's onset/layout rules. Same compact conventions as the
// art files they exercise.

import Foundation
import XCTest

@testable import vox

final class VUNeedleMathTests: XCTestCase {

  /// A sustained full-scale input must settle the needle near 1 — the
  /// impulse-response weights are normalized against real sample spacing.
  func testSustainedInputSettlesAtUnity() {
    let now: TimeInterval = 100
    let samples = stride(from: 0.0, through: 2.0, by: 0.05).map {
      AudioSample(level: 1.0, time: now - 2.0 + $0)
    }
    let settled = VUNeedleMath.needle(samples: samples, now: now)
    XCTAssertEqual(settled, 1.0, accuracy: 0.12)
  }

  /// The whole point of the spring: a sharp transient overshoots before it
  /// settles, like real meter hardware.
  func testTransientOvershoots() {
    let now: TimeInterval = 100
    // Silence, then a step to full 0.25 s ago — the ring should be mid-flight.
    var samples: [AudioSample] = []
    for t in stride(from: -1.0, through: 0.0, by: 0.05) {
      samples.append(AudioSample(level: t > -0.25 ? 1.0 : 0.0, time: now + t))
    }
    var peak = 0.0
    for probe in stride(from: 0.0, through: 0.5, by: 0.01) {
      peak = max(peak, VUNeedleMath.needle(samples: samples.map {
        AudioSample(level: $0.level, time: $0.time - probe)
      }, now: now))
    }
    XCTAssertGreaterThan(peak, 1.05, "an underdamped needle must overshoot a step")
  }

  func testSilenceRestsAtZero() {
    let now: TimeInterval = 50
    let samples = stride(from: 0.0, through: 2.0, by: 0.05).map {
      AudioSample(level: 0, time: now - 2.0 + $0)
    }
    XCTAssertEqual(VUNeedleMath.needle(samples: samples, now: now), 0, accuracy: 0.001)
  }

  /// Reduce Motion swaps in a critically damped needle: no overshoot at all.
  func testCalmNeedleNeverOvershoots() {
    let now: TimeInterval = 100
    let samples = stride(from: 0.0, through: 2.0, by: 0.05).map {
      AudioSample(level: 1.0, time: now - 2.0 + $0)
    }
    for probe in stride(from: 0.0, through: 1.0, by: 0.02) {
      let v = VUNeedleMath.needle(samples: samples, now: now + probe, calm: true)
      XCTAssertLessThanOrEqual(v, 1.02)
    }
    XCTAssertEqual(VUNeedleMath.stepResponse(3.0, calm: true), 1.0, accuracy: 0.01)
  }

  func testStepResponseSettles() {
    XCTAssertEqual(VUNeedleMath.stepResponse(2.0), 1.0, accuracy: 0.02)
    XCTAssertEqual(VUNeedleMath.stepResponse(0), 0)
  }
}

final class ConstellationChartTests: XCTestCase {

  /// Every chart in the catalog must be drawable: stars inside the canvas
  /// (clear of the name band at the top), a real primary, valid deduplicated
  /// edges, and an ignite order that is a connected walk of the figure.
  func testEveryChartIsWellFormed() {
    var names = Set<String>()
    for chart in ConstellationCatalog.charts {
      XCTAssertFalse(chart.name.isEmpty)
      XCTAssertTrue(names.insert(chart.name).inserted, "chart names must be unique")
      XCTAssertGreaterThanOrEqual(chart.stars.count, 5)
      for star in chart.stars {
        XCTAssertTrue((0.05...0.95).contains(star.x), "\(chart.name): x out of canvas")
        XCTAssertTrue((0.05...0.88).contains(star.y), "\(chart.name): y out of canvas")
        XCTAssertTrue((0...2).contains(star.tier), "\(chart.name): unknown tier")
      }
      XCTAssertTrue(chart.stars.contains { $0.tier == 0 }, "\(chart.name) needs a primary")

      var seen = Set<[Int]>()
      for edge in chart.edges {
        XCTAssertTrue(chart.stars.indices.contains(edge.a) && chart.stars.indices.contains(edge.b),
                      "\(chart.name): edge off the chart")
        XCTAssertNotEqual(edge.a, edge.b)
        XCTAssertTrue(seen.insert([min(edge.a, edge.b), max(edge.a, edge.b)]).inserted,
                      "\(chart.name): duplicate edge")
      }

      XCTAssertEqual(chart.igniteOrder.sorted(), Array(chart.stars.indices),
                     "\(chart.name): ignite order must be a permutation")
      var lit = Set([chart.igniteOrder[0]])
      for star in chart.igniteOrder.dropFirst() {
        let connected = chart.edges.contains {
          ($0.a == star && lit.contains($0.b)) || ($0.b == star && lit.contains($0.a))
        }
        XCTAssertTrue(connected, "\(chart.name): star \(star) ignites disconnected")
        lit.insert(star)
      }

      // Figures only read when stars keep their distance.
      for i in chart.stars.indices {
        for j in chart.stars.indices where j > i {
          let d = hypot(chart.stars[i].x - chart.stars[j].x, chart.stars[i].y - chart.stars[j].y)
          XCTAssertGreaterThan(d, 0.07, "\(chart.name): stars \(i)/\(j) crowd each other")
        }
      }
    }
  }

  func testOnsetGateFiresOnSyllablesNotPlateaus() {
    var gate = OnsetGate()
    var fires = 0
    var t: TimeInterval = 0
    // Three syllables with dips between them.
    for _ in 0..<3 {
      for _ in 0..<8 { if gate.feed(level: 0.9, time: t) { fires += 1 }; t += 0.05 }
      for _ in 0..<8 { if gate.feed(level: 0.02, time: t) { fires += 1 }; t += 0.05 }
    }
    XCTAssertEqual(fires, 3, "each rise should ignite exactly one star")

    // A long sustained tone: one fire only, no strobing.
    gate = OnsetGate()
    fires = 0
    for _ in 0..<200 { if gate.feed(level: 0.95, time: t) { fires += 1 }; t += 0.05 }
    XCTAssertEqual(fires, 1)
  }

  func testFieldSessionLifecycle() {
    let field = ConstellationField.shared
    field.beginSession()
    XCTAssertEqual(field.litCount, 0)
    XCTAssertFalse(field.fieldStars.isEmpty, "the background sky seeds with the session")
    let t: TimeInterval = Date().timeIntervalSinceReferenceDate
    // Five spoken words at the recorder's real 20 Hz cadence: six voiced
    // samples then eight of gap — the gate must re-arm in between.
    var samples: [AudioSample] = []
    for burst in 0..<5 {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02,
                                   time: t + Double(burst) * 0.7 + Double(i) * 0.05))
      }
    }
    let result = field.ingest(samples)
    XCTAssertEqual(result.ignited.count, 5, "five words kindle five stars")
    XCTAssertEqual(field.litCount, 5)
    XCTAssertEqual(result.meteors, 0)

    // Links only ever join stars that already burn.
    let lit = Set(field.litStars)
    for link in field.links {
      XCTAssertTrue(lit.contains(link.a) && lit.contains(link.b))
    }

    let remaining = field.completeFigure()
    XCTAssertEqual(field.litCount, field.chart.igniteOrder.count)
    XCTAssertEqual(remaining.count, field.chart.stars.count - 5)
    XCTAssertEqual(field.links.count, field.chart.edges.count,
                   "completion lights every chart edge exactly once")
    XCTAssertTrue(field.completeFigure().isEmpty, "completion is idempotent")

    field.beginSession()
    XCTAssertEqual(field.litCount, 0)
    XCTAssertTrue(field.links.isEmpty)
  }

  /// Onsets past a whole figure fall as meteors, never extra stars.
  func testOnsetsAfterCompletionBecomeMeteors() {
    let field = ConstellationField.shared
    field.beginSession()
    let t: TimeInterval = Date().timeIntervalSinceReferenceDate
    let starCount = field.chart.stars.count
    var samples: [AudioSample] = []
    for burst in 0..<(starCount + 3) {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02,
                                   time: t + Double(burst) * 0.7 + Double(i) * 0.05))
      }
    }
    let result = field.ingest(samples)
    XCTAssertEqual(field.litCount, starCount)
    XCTAssertTrue(field.figureComplete)
    XCTAssertEqual(result.meteors, 3)
  }

  func testDeckDealsEveryChart() {
    // Two decks' worth of sessions always spans at least one full deal,
    // wherever the deck pointer starts — so every figure must appear.
    let field = ConstellationField.shared
    var seen = Set<String>()
    for _ in 0..<(ConstellationCatalog.charts.count * 2) {
      field.beginSession()
      seen.insert(field.chart.name)
    }
    XCTAssertEqual(seen.count, ConstellationCatalog.charts.count,
                   "the deck must deal every figure")
  }
}
