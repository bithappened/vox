// swiftlint:disable identifier_name
// Pure-logic tests for the newer indicator styles: the VU needle spring, the
// constellation's onset/layout rules, and the mycelium's growth model. Same
// compact conventions as the art files they exercise.

import AppKit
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

final class IndicatorSizeTests: XCTestCase {

  /// Persisted raw values are forever, and the fixed tiers' multipliers are
  /// part of the shipped look — neither may drift.
  func testRawValuesAndFixedTiersAreStable() {
    XCTAssertEqual(IndicatorSize.allCases.map(\.rawValue),
                   ["small", "medium", "large", "extra_large", "full_screen"])
    for style in RecordingAnimationStyle.allCases {
      XCTAssertEqual(IndicatorSize.small.scale(for: style), 0.75)
      XCTAssertEqual(IndicatorSize.medium.scale(for: style), 1.0)
      XCTAssertEqual(IndicatorSize.large.scale(for: style), 1.35)
      XCTAssertEqual(IndicatorSize.extraLarge.scale(for: style), 1.7)
    }
  }

  /// Full Screen means it: every character's scaled frame stays within the
  /// visible frame yet claims most of its tighter axis.
  func testFullScreenScalesToTheDisplay() throws {
    guard let screen = NSScreen.main else { throw XCTSkip("no display attached") }
    let visible = screen.visibleFrame.size
    for style in RecordingAnimationStyle.allCases where style.isCharacter {
      let s = IndicatorSize.fullScreen.scale(for: style)
      XCTAssertGreaterThanOrEqual(s, 1.7, style.displayName)
      let w = style.recordingFrameSize.width * s
      let h = style.recordingFrameSize.height * s
      XCTAssertLessThanOrEqual(w, visible.width * 0.93, style.displayName)
      XCTAssertLessThanOrEqual(h, visible.height * 0.85, style.displayName)
      XCTAssertTrue(w >= visible.width * 0.91 || h >= visible.height * 0.83,
                    "\(style.displayName) should claim most of one screen axis")
    }
  }
}

final class MyceliumFieldTests: XCTestCase {

  /// Spoken words at the recorder's real 20 Hz cadence: six voiced samples
  /// then eight of gap, so the onset gate re-arms between bursts.
  private func speech(bursts: Int, from t: TimeInterval) -> [AudioSample] {
    var samples: [AudioSample] = []
    for burst in 0..<bursts {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02,
                                   time: t + Double(burst) * 0.7 + Double(i) * 0.05))
      }
    }
    return samples
  }

  /// The network pre-exists: a handful of primary stubs rooted at the
  /// heart, full length (the heart sits far enough from every wall).
  func testSessionBeginsWithHeartStubs() {
    let field = MyceliumField.shared
    for seed in [1, 7, 42, 0xBEEF] as [UInt64] {
      field.beginSession(seed: seed)
      XCTAssertTrue((4...5).contains(field.segments.count), "4–5 primary stubs")
      for seg in field.segments {
        XCTAssertNil(seg.parent)
        XCTAssertEqual(seg.depth, 0)
        XCTAssertEqual(seg.from, MyceliumRules.heart)
        XCTAssertEqual(hypot(seg.to.x - seg.from.x, seg.to.y - seg.from.y),
                       MyceliumRules.lengths[0], accuracy: 0.0001)
      }
      XCTAssertFalse(field.celebrationDone)
    }
  }

  /// Every grown thread hangs off an existing one — the web is connected,
  /// bounded, and never deeper than the twig cap.
  func testOnsetsGrowConnectedThreads() {
    let field = MyceliumField.shared
    field.beginSession(seed: 3)
    let stubs = field.segments.count
    let result = field.ingest(speech(bursts: 6, from: 100))
    XCTAssertTrue((6...12).contains(result.grown.count), "each onset grows 1–2 threads")
    XCTAssertEqual(field.segments.count, stubs + result.grown.count)
    XCTAssertEqual(result.pulseTips.count, 6, "every onset sends a pulse")
    for seg in result.grown {
      guard let parentID = seg.parent else {
        return XCTFail("grown thread \(seg.id) has no parent")
      }
      let parent = field.segments[parentID]
      XCTAssertEqual(seg.from, parent.to, "threads grow from their parent's tip")
      XCTAssertEqual(seg.depth, parent.depth + 1)
      XCTAssertLessThanOrEqual(seg.depth, MyceliumRules.maxDepth)
      XCTAssertTrue(MyceliumRules.xRange.contains(seg.to.x))
      XCTAssertTrue(MyceliumRules.yRange.contains(seg.to.y))
    }
    for tip in result.pulseTips {
      XCTAssertTrue(field.segments.indices.contains(tip))
    }
  }

  /// Past the cap the network stops growing but keeps carrying: onsets
  /// still send pulses along existing threads.
  func testGrowthCapsAndTrafficContinues() {
    let field = MyceliumField.shared
    field.beginSession(seed: 9)
    let first = field.ingest(speech(bursts: 40, from: 200))
    XCTAssertLessThanOrEqual(field.segments.count, MyceliumRules.segmentCap)
    XCTAssertEqual(first.pulseTips.count, 40)
    let more = field.ingest(speech(bursts: 3, from: 300))
    XCTAssertTrue(more.grown.isEmpty, "a full web only carries traffic")
    XCTAssertEqual(more.pulseTips.count, 3)
  }

  /// The chain a pulse rides is a real walk: heart → … → tip.
  func testChainWalksHeartToTip() {
    let field = MyceliumField.shared
    field.beginSession(seed: 11)
    _ = field.ingest(speech(bursts: 10, from: 400))
    for seg in field.segments {
      let chain = field.chain(toTipOf: seg.id)
      XCTAssertEqual(chain.first?.from, MyceliumRules.heart)
      XCTAssertEqual(chain.last?.id, seg.id)
      for (a, b) in zip(chain, chain.dropFirst()) {
        XCTAssertEqual(b.from, a.to, "chain links must join tip to tip")
        XCTAssertEqual(b.depth, a.depth + 1)
      }
    }
  }

  /// The transcribing carriers ride real leaves, picked deterministically
  /// so a swapped-in view chooses the same threads.
  func testDeepLeavesAreLeavesAndDeterministic() {
    let field = MyceliumField.shared
    field.beginSession(seed: 21)
    _ = field.ingest(speech(bursts: 8, from: 500))
    let leafIDs = Set(field.leaves.map(\.id))
    let picked = field.deepLeaves(2)
    XCTAssertEqual(picked.count, min(2, leafIDs.count))
    for id in picked { XCTAssertTrue(leafIDs.contains(id)) }
    XCTAssertEqual(picked, field.deepLeaves(2))
  }

  func testSessionResets() {
    let field = MyceliumField.shared
    field.beginSession(seed: 5)
    _ = field.ingest(speech(bursts: 12, from: 600))
    field.celebrationDone = true
    field.beginSession(seed: 6)
    XCTAssertTrue((4...5).contains(field.segments.count))
    XCTAssertTrue(field.segments.allSatisfy { $0.depth == 0 })
    XCTAssertFalse(field.celebrationDone)
    XCTAssertEqual(field.leaves.count, field.segments.count,
                   "a fresh web is all stubs — every thread is a leaf")
  }
}
