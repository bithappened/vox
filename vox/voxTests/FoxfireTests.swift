// swiftlint:disable identifier_name
// Exercises the Foxfire engine using its math-notation conventions.

import AppKit
import XCTest

@testable import vox

final class FoxfireTests: XCTestCase {

  /// The engine must survive a long, phase-switching session without trapping
  /// (guards the spark spawn/branch/trail index handling) and always produce a
  /// frame.
  func testEngineSurvivesLongSession() {
    let engine = FoxfireEngine(width: 320, height: 220, transparent: true)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for i in 0..<800 {
      engine.tick(level: CGFloat((sin(Double(i) * 0.1) + 1) / 2), phase: phases[(i / 60) % phases.count])
    }
    XCTAssertNotNil(engine.image)
  }

  /// The live view's background render loop should build an engine, tick it, and
  /// push a frame to the layer's contents.
  @MainActor
  func testLiveViewProducesFrames() {
    let view = FoxfireView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    view.start(phase: .listening)
    view.setLevel(0.6)
    let exp = expectation(description: "frame rendered")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
      XCTAssertNotNil(view.layer?.contents, "render loop should have set layer contents")
      view.stop()
      exp.fulfill()
    }
    wait(for: [exp], timeout: 2.0)
  }
}
