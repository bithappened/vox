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

final class ConstellationRulesTests: XCTestCase {

  private struct FixedRNG: RandomNumberGenerator {
    var state: UInt64 = 42
    mutating func next() -> UInt64 {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return state
    }
  }

  func testPlacementStaysInsideCanvasAndSpreadsOut() {
    var rng = FixedRNG()
    var points: [CGPoint] = []
    for _ in 0..<ConstellationRules.maxStars {
      let p = ConstellationRules.place(existing: points, rng: &rng)
      XCTAssertTrue((0.05...0.95).contains(p.x) && (0.05...0.95).contains(p.y))
      points.append(p)
    }
    // The picker maximizes spacing among candidates; even a full sky should
    // keep meaningful distance between most neighbors.
    let tooClose = points.indices.flatMap { i in
      points.indices.filter { j in
        j > i && hypot(points[i].x - points[j].x, points[i].y - points[j].y) < 0.04
      }
    }
    XCTAssertLessThan(tooClose.count, 3)
  }

  func testLinksAlwaysPointToEarlierStars() {
    var rng = FixedRNG()
    var points: [CGPoint] = []
    for i in 0..<12 {
      points.append(ConstellationRules.place(existing: points, rng: &rng))
      for target in ConstellationRules.linkTargets(newIndex: i, points: points) {
        XCTAssertLessThan(target, i, "links must reference already-ignited stars")
      }
    }
    XCTAssertTrue(ConstellationRules.linkTargets(newIndex: 0, points: [.zero]).isEmpty)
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
    var t: TimeInterval = Date().timeIntervalSinceReferenceDate
    // Five spoken words at the recorder's real 20 Hz cadence: six voiced
    // samples then eight of gap — the gate must re-arm in between.
    var samples: [AudioSample] = []
    for burst in 0..<5 {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02,
                                   time: t + Double(burst) * 0.7 + Double(i) * 0.05))
      }
    }
    _ = field.ingest(samples)
    XCTAssertGreaterThanOrEqual(field.stars.count, 3)
    XCTAssertGreaterThanOrEqual(field.links.count, field.stars.count - 1)

    let closing = field.closeLoop()
    XCTAssertNotNil(closing)
    XCTAssertNil(field.closeLoop(), "the loop closes once")

    field.beginSession()
    XCTAssertTrue(field.stars.isEmpty && field.links.isEmpty)
    t += 100
  }
}
