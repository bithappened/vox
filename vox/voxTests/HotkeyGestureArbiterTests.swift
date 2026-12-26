import Foundation
import XCTest

@testable import vox

/// The gesture decision table: tap vs hold vs debounce across the three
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

  private func press(
    _ behavior: HotkeyBehavior = .auto, isRecording: Bool, isLive: Bool = true, at time: TimeInterval
  ) -> HotkeyGestureArbiter.Action {
    arbiter.pressed(behavior: behavior, isRecording: isRecording, isLive: isLive, now: at(time))
  }

  /// Presses at 0, with the mic live a moment later unless the test says when.
  private func press(liveAt live: TimeInterval = 0.05) -> Date {
    XCTAssertEqual(press(isRecording: false, at: 0), .startRecording)
    return at(live)
  }

  // MARK: - Auto behavior

  func testAuto_TapStartsAndLatches() {
    let live = press()
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: live, now: at(0.1)), .ignore)
  }

  func testAuto_SecondTapStops() {
    let live = press()
    _ = arbiter.released(behavior: .auto, liveSince: live, now: at(0.1))
    XCTAssertEqual(press(isRecording: true, at: 3), .stopAndTranscribe)
    // The stop-press's own release must not re-trigger anything, even if a
    // recording is somehow live again by then.
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: live, now: at(3.1)), .ignore)
  }

  func testAuto_HoldReleaseTranscribes() {
    let live = press()
    XCTAssertEqual(
      arbiter.released(behavior: .auto, liveSince: live, now: at(2)), .stopAndTranscribe)
  }

  func testAuto_ThresholdSeparatesTapFromHold() {
    // Bracket the 0.35 s threshold from both sides rather than asserting on
    // the boundary instant, which Double time arithmetic can't represent.
    var live = press(liveAt: 0)
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: live, now: at(0.34)), .ignore)

    arbiter = HotkeyGestureArbiter()
    live = press(liveAt: 0)
    XCTAssertEqual(
      arbiter.released(behavior: .auto, liveSince: live, now: at(0.36)), .stopAndTranscribe)
  }

  func testAuto_SpuriousSecondReleaseDoesNotReadAsHold() {
    let live = press()
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: live, now: at(0.1)), .ignore)
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: live, now: at(0.6)), .ignore)
  }

  // MARK: - A mic that is slow to start

  /// The bug behind the "network errors": the mic was live at 0.44 s, the release
  /// was handled at 0.48 s, and the 0.04 s in between was sent to OpenAI.
  func testAuto_ReleaseJustAfterASlowStart_KeepsRecording() {
    let live = press(liveAt: 0.44)
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: live, now: at(0.48)), .ignore)
  }

  func testAuto_HoldThroughASlowStart_StillTranscribes() {
    let live = press(liveAt: 0.5)
    XCTAssertEqual(
      arbiter.released(behavior: .auto, liveSince: live, now: at(2)), .stopAndTranscribe)
  }

  func testAuto_ReleaseBeforeTheMicIsLive_KeepsRecording() {
    _ = press()
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: nil, now: at(0.4)), .ignore)
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .auto), .ignore)
    // The consumed gesture must not resurface on a later stray release.
    XCTAssertEqual(arbiter.released(behavior: .auto, liveSince: at(0.5), now: at(3)), .ignore)
  }

  func testHold_ReleaseBeforeTheMicIsLive_Cancels() {
    _ = press()
    XCTAssertEqual(arbiter.released(behavior: .hold, liveSince: nil, now: at(0.4)), .ignore)
    // Hold mode must not stay latched, and nothing was heard to transcribe.
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold), .cancelRecording)
  }

  /// A Bluetooth mic that needs two seconds. vox went on to record the room after the user
  /// had said everything and let go.
  func testALongHoldThatEndsBeforeTheMicIsLive_IsGivenUpOn() {
    for behavior in [HotkeyBehavior.auto, .hold] {
      arbiter = HotkeyGestureArbiter()
      _ = press(behavior, isRecording: false, at: 0)
      XCTAssertEqual(arbiter.released(behavior: behavior, liveSince: nil, now: at(2)), .giveUpOnMic)
      XCTAssertEqual(arbiter.recordingDidStart(behavior: behavior), .ignore)

      arbiter = HotkeyGestureArbiter()
      _ = press(behavior, isRecording: false, at: 0)
      XCTAssertEqual(arbiter.released(behavior: behavior, liveSince: at(1.9), now: at(2)), .giveUpOnMic)
    }
  }

  /// Hold to Talk with a mic that needs half a second. The second press used to be read
  /// as "stop", and the recording was cancelled while the user was talking.
  func testHold_ATapThenAHoldBeforeTheMicIsLive_Records() {
    XCTAssertEqual(press(.hold, isRecording: false, at: 0), .startRecording)
    XCTAssertEqual(arbiter.released(behavior: .hold, liveSince: nil, now: at(0.1)), .ignore)
    XCTAssertEqual(press(.hold, isRecording: true, isLive: false, at: 0.3), .ignore)
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold), .ignore)
    XCTAssertEqual(
      arbiter.released(behavior: .hold, liveSince: at(0.5), now: at(2)), .stopAndTranscribe)
  }

  func testAuto_ASecondTapBeforeTheMicIsLive_Stops() {
    _ = press(isRecording: false, at: 0)
    _ = arbiter.released(behavior: .auto, liveSince: nil, now: at(0.1))
    XCTAssertEqual(press(isRecording: true, isLive: false, at: 0.3), .stopAndTranscribe)
  }

  func testRecordingDidStart_KeyStillDown_Waits() {
    let live = press()
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold), .ignore)
    // The eventual release still resolves normally.
    XCTAssertEqual(
      arbiter.released(behavior: .hold, liveSince: live, now: at(1)), .stopAndTranscribe)
  }

  // MARK: - Toggle behavior

  func testToggle_ReleaseNeverActs() {
    let live = press()
    XCTAssertEqual(arbiter.released(behavior: .toggle, liveSince: live, now: at(5)), .ignore)
    XCTAssertEqual(press(isRecording: true, at: 6), .stopAndTranscribe)
  }

  // MARK: - Hold behavior

  func testHold_ShortTapCancels() {
    let live = press()
    XCTAssertEqual(
      arbiter.released(behavior: .hold, liveSince: live, now: at(0.2)), .cancelRecording)
  }

  func testHold_LongHoldTranscribes() {
    let live = press()
    XCTAssertEqual(
      arbiter.released(behavior: .hold, liveSince: live, now: at(1)), .stopAndTranscribe)
  }

  // MARK: - Debounce

  func testDebounce_RapidSecondPressIgnored() {
    _ = press()
    XCTAssertEqual(press(isRecording: true, at: 0.2), .ignore)
  }

  func testDebounce_RepeatStormNeverBreaksThrough() {
    _ = press()
    // Simulated key auto-repeat at ~12 Hz for two seconds: every repeat lands
    // inside the refreshed debounce window.
    var time = 0.08
    while time < 2 {
      XCTAssertEqual(press(isRecording: true, at: time), .ignore)
      time += 0.08
    }
  }

  func testDebounce_DeliberateSecondTapActs() {
    _ = press()
    XCTAssertEqual(press(isRecording: true, at: 0.5), .stopAndTranscribe)
  }

  // MARK: - Teardown invalidation

  func testRecordingDidEnd_ClearsPendingGesture() {
    let live = press()
    arbiter.recordingDidEnd()  // e.g. Esc cancelled, or the start failed
    XCTAssertEqual(arbiter.released(behavior: .hold, liveSince: live, now: at(1)), .ignore)
    XCTAssertEqual(arbiter.recordingDidStart(behavior: .hold), .ignore)
  }
}
