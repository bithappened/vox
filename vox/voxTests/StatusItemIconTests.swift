import AppKit
import XCTest

@testable import vox

final class StatusItemIconTests: XCTestCase {

  func testAllStatesProduceValidImages() {
    let states: [StatusIconState] = [.idle, .recording, .transcribing, .success, .error]
    for state in states {
      let image = StatusItemIcon.image(for: state, levels: [0.2, 0.8, 0.5], tick: 7)
      XCTAssertTrue(image.isValid, "state \(state) should render a valid image")
    }
  }

  func testRecordingIsColored_OthersAreTemplates() {
    XCTAssertFalse(
      StatusItemIcon.image(for: .recording, levels: [0.5], tick: 0).isTemplate,
      "the red waveform is deliberately non-template")
    XCTAssertTrue(StatusItemIcon.image(for: .idle, levels: [], tick: 0).isTemplate)
    XCTAssertTrue(StatusItemIcon.image(for: .transcribing, levels: [], tick: 3).isTemplate)
    XCTAssertTrue(StatusItemIcon.image(for: .success, levels: [], tick: 0).isTemplate)
    XCTAssertTrue(StatusItemIcon.image(for: .error, levels: [], tick: 0).isTemplate)
  }

  func testWaveformSurvivesEmptyAndShortLevelBuffers() {
    // Levels arrive after the state flips to recording, so the buffer can be
    // empty or shorter than the bar sampling window — must not trap.
    XCTAssertTrue(StatusItemIcon.image(for: .recording, levels: [], tick: 0).isValid)
    XCTAssertTrue(StatusItemIcon.image(for: .recording, levels: [0.9], tick: 1).isValid)
  }
}
