import Foundation
import XCTest

@testable import vox

/// The ⌘⇧R gesture decision table: tap vs hold vs debounce across the three
/// behaviors, driven by synthetic clocks so the thresholds are tested exactly.
final class HotkeyGestureArbiterTests: XCTestCase {
  private var arbiter = HotkeyGestureArbiter()
  private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

  override func setUp() {
    super.setUp()
    arbiter = HotkeyGestureArbiter()
  }

  private func at(_ offset: TimeInterval) -> Date {
    t0.addingTimeInterval(offset)
  }

  // MARK: - Auto behavior

  func testAuto_TapStartsAndLatches() {
    XCTAssertEqual(arbiter.pressed(isRecording: false, now: at(0)), .startRecording)
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: true, now: at(0.1)), .ignore)
  }

  func testAuto_SecondTapStops() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    _ = arbiter.released(behavior: .auto, isRecording: true, now: at(0.1))
    XCTAssertEqual(arbiter.pressed(isRecording: true, now: at(3)), .stopAndTranscribe)
    // The stop-press's own release must not re-trigger anything, even if a
    // recording is somehow live again by then.
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: true, now: at(3.1)), .ignore)
  }

  func testAuto_HoldReleaseTranscribes() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(
      arbiter.released(behavior: .auto, isRecording: true, now: at(2)), .stopAndTranscribe)
  }

  func testAuto_ThresholdSeparatesTapFromHold() {
    // Bracket the 0.35 s threshold from both sides rather than asserting on
    // the boundary instant, which Double time arithmetic can't represent.
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: true, now: at(0.34)), .ignore)

    arbiter = HotkeyGestureArbiter()
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(
      arbiter.released(behavior: .auto, isRecording: true, now: at(0.36)), .stopAndTranscribe)
  }

  func testAuto_SpuriousSecondReleaseDoesNotReadAsHold() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: true, now: at(0.1)), .ignore)
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: true, now: at(0.6)), .ignore)
  }

  // MARK: - Toggle behavior

  func testToggle_ReleaseNeverActs() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.released(behavior: .toggle, isRecording: true, now: at(5)), .ignore)
    XCTAssertEqual(arbiter.pressed(isRecording: true, now: at(6)), .stopAndTranscribe)
  }

  // MARK: - Hold behavior

  func testHold_ShortTapCancels() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(
      arbiter.released(behavior: .hold, isRecording: true, now: at(0.2)), .cancelRecording)
  }

  func testHold_LongHoldTranscribes() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(
      arbiter.released(behavior: .hold, isRecording: true, now: at(1)), .stopAndTranscribe)
  }

  // MARK: - Debounce

  func testDebounce_RapidSecondPressIgnored() {
    XCTAssertEqual(arbiter.pressed(isRecording: false, now: at(0)), .startRecording)
    XCTAssertEqual(arbiter.pressed(isRecording: true, now: at(0.2)), .ignore)
  }

  func testDebounce_RepeatStormNeverBreaksThrough() {
    XCTAssertEqual(arbiter.pressed(isRecording: false, now: at(0)), .startRecording)
    // Simulated key auto-repeat at ~12 Hz for two seconds: every repeat lands
    // inside the refreshed debounce window.
    var time = 0.08
    while time < 2 {
      XCTAssertEqual(arbiter.pressed(isRecording: true, now: at(time)), .ignore)
      time += 0.08
    }
  }

  func testDebounce_DeliberateSecondTapActs() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.pressed(isRecording: true, now: at(0.5)), .stopAndTranscribe)
  }

  // MARK: - Async start races

  func testHold_FastTapReleaseBeforeStartSettlesToCancel() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    // Release lands before the recorder's async start: nothing to act on yet.
    XCTAssertEqual(arbiter.released(behavior: .hold, isRecording: false, now: at(0.05)), .ignore)
    // Once recording is live, hold mode must not stay latched.
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold, now: at(0.1)), .cancelRecording)
  }

  func testAuto_FastTapReleaseBeforeStartLatches() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: false, now: at(0.05)), .ignore)
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .auto, now: at(0.1)), .ignore)
    // The consumed gesture must not resurface on a later stray release.
    XCTAssertEqual(arbiter.released(behavior: .auto, isRecording: true, now: at(1)), .ignore)
  }

  func testHold_ReleaseDuringPermissionDialogSettlesToTranscribe() {
    // First run: the user holds and speaks while the permission dialog delays
    // the actual start; the settled gesture still honors the hold.
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.released(behavior: .hold, isRecording: false, now: at(2)), .ignore)
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold, now: at(4)), .stopAndTranscribe)
  }

  func testRecordingDidStart_KeyStillDown_Waits() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold, now: at(0.01)), .ignore)
    // The eventual release still resolves normally.
    XCTAssertEqual(
      arbiter.released(behavior: .hold, isRecording: true, now: at(1)), .stopAndTranscribe)
  }

  // MARK: - Teardown invalidation

  func testRecordingDidEnd_ClearsPendingGesture() {
    _ = arbiter.pressed(isRecording: false, now: at(0))
    arbiter.recordingDidEnd()  // e.g. Esc cancelled, or the start failed
    XCTAssertEqual(arbiter.released(behavior: .hold, isRecording: true, now: at(1)), .ignore)
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold, now: at(1.5)), .ignore)
  }
}
