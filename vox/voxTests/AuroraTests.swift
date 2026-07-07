// swiftlint:disable identifier_name
// Exercises the Aurora choreography and layer view using the art files'
// compact conventions.

import AppKit
import XCTest

@testable import vox

final class AuroraTests: XCTestCase {

  /// Every lobe must hug its edge: centers sit just off-screen so only the
  /// soft upper body of the glow shows and the middle of the display stays
  /// untouched — the property that retired the Foxfire veil.
  func testLobesHugTheEdges() {
    let sizes = [CGSize(width: 1728, height: 1117), CGSize(width: 3840, height: 2160),
                 CGSize(width: 1280, height: 800)]
    for size in sizes {
      for lobe in AuroraChoreography.lobes() {
        let c = AuroraChoreography.center(of: lobe, in: size)
        let r = AuroraChoreography.radius(of: lobe, in: size)
        switch lobe.edge {
        case .bottom:
          XCTAssertLessThan(c.y, 0, "bottom lobe centers sit below the screen")
          XCTAssertLessThan(c.y + r, size.height * 0.55, "glow must not reach mid-screen")
        case .left:
          XCTAssertLessThan(c.x, 0)
          XCTAssertLessThan(c.x + r, size.width * 0.5)
        case .right:
          XCTAssertGreaterThan(c.x, size.width)
          XCTAssertGreaterThan(c.x - r, size.width * 0.5)
        }
      }
    }
  }

  func testChoreographyIsDeterministic() {
    XCTAssertEqual(AuroraChoreography.lobes(), AuroraChoreography.lobes())
  }

  /// Each phase wears its own light; success and error must not just be
  /// recolors of each other.
  func testPalettesDifferPerPhase() {
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    let palettes = phases.map { AuroraChoreography.palette(for: $0) }
    for palette in palettes { XCTAssertEqual(palette.count, 4) }
    for i in 0..<palettes.count {
      for j in (i + 1)..<palettes.count {
        XCTAssertNotEqual(palettes[i], palettes[j])
      }
    }
    // Error additionally collapses the curtain, not just its color.
    XCTAssertLessThan(
      AuroraChoreography.curtainHeightScale(for: .error),
      AuroraChoreography.curtainHeightScale(for: .listening))
  }

  func testEnergyRisesWithVoice() {
    let quiet = AuroraChoreography.energyTarget(for: .listening, level: 0.05)
    let loud = AuroraChoreography.energyTarget(for: .listening, level: 0.9)
    XCTAssertGreaterThan(loud, quiet)
    XCTAssertGreaterThan(quiet, 0, "silence still glows — the aurora never dies out")
    XCTAssertLessThanOrEqual(loud, 1)
  }

  /// The view must build its layer stack and survive a full phase cycle plus
  /// a burst of level updates — the whole lifecycle a recording session runs.
  @MainActor
  func testViewSurvivesSessionLifecycle() {
    let view = AuroraView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    view.start(phase: .listening)
    XCTAssertGreaterThan(view.layer?.sublayers?.count ?? 0, 6,
                         "curtain, horizon, and crest layers should exist")
    for i in 0..<120 {
      view.setLevel(Float((sin(Double(i) * 0.3) + 1) / 2))
    }
    for phase in [IndicatorPhase.transcribing, .success, .error, .listening] {
      view.setPhase(phase)
    }
    view.stop()
    view.start(phase: .listening)  // restart after stop must be clean
    XCTAssertNotNil(view.layer?.sublayers)
  }
}
