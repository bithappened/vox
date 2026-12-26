// swiftlint:disable identifier_name
// Pure-logic tests for the constellation's onset/layout rules. Same compact
// conventions as the art files they exercise.

import AppKit
import Foundation
import XCTest

@testable import vox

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
