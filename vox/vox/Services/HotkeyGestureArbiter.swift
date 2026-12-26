import Foundation

/// Decides what each press and release of the record hotkey means — tap
/// toggles, hold is push-to-talk — per the user's `HotkeyBehavior`. Pure state +
/// arithmetic (callers supply the times), so the rules stay unit-testable away
/// from Carbon.
struct HotkeyGestureArbiter {
  enum Action: Equatable {
    case startRecording
    case stopAndTranscribe
    case cancelRecording
    /// The user spoke while the mic was still starting, and has finished.
    case giveUpOnMic
    case ignore
  }

  /// Presses closer together than this are treated as key-repeat noise.
  /// Carbon hotkeys shouldn't auto-repeat, but guarding costs one timestamp.
  static let pressDebounce: TimeInterval = 0.25

  /// A press-to-release span longer than this reads as an intentional
  /// hold-to-talk; anything shorter is a tap.
  static let holdThreshold: TimeInterval = 0.35

  /// A hold only counts once the mic has been live this long. An external mic
  /// can take half a second to start, and a tap used to be read as a hold
  /// because of that wait: vox stopped at once and sent 0.04 s of audio, which
  /// came back as an error or as empty text.
  static let minimumHeardTime: TimeInterval = 0.3

  /// Nobody taps for this long. Whoever lets go after it has said something, whether the
  /// mic was live or not.
  static let certainHold: TimeInterval = 1

  private(set) var isKeyDown = false
  private var lastPressAt: Date?

  /// Set while a press has started (or is still starting) a recording and its
  /// release hasn't been accounted for.
  private var pressStartedRecordingAt: Date?

  /// `isLive` is false while the mic is still starting.
  mutating func pressed(
    behavior: HotkeyBehavior, isRecording: Bool, isLive: Bool, now: Date
  ) -> Action {
    isKeyDown = true
    // Stamp even rejected presses: a key-repeat storm then keeps resetting
    // the window and can never break through, however long the key is held.
    if let last = lastPressAt, now.timeIntervalSince(last) < Self.pressDebounce {
      lastPressAt = now
      return .ignore
    }
    lastPressAt = now

    if behavior == .hold, isRecording, !isLive, pressStartedRecordingAt != nil {
      // A tap, and then the hold that was meant, before a slow mic is live. Nobody
      // presses twice to stop in this mode, so the start that is under way is for this press.
      pressStartedRecordingAt = now
      return .ignore
    }
    if isRecording {
      // This press stops the recording; its own release must not re-trigger.
      pressStartedRecordingAt = nil
      return .stopAndTranscribe
    }
    pressStartedRecordingAt = now
    return .startRecording
  }

  /// `liveSince` is when the mic began delivering sound, or nil while it is
  /// still starting. `now` is when the key physically came up.
  mutating func released(behavior: HotkeyBehavior, liveSince: Date?, now: Date) -> Action {
    isKeyDown = false
    guard behavior != .toggle else { return .ignore }
    guard let pressedAt = pressStartedRecordingAt else { return .ignore }
    let held = now.timeIntervalSince(pressedAt)
    let heard = liveSince.map { now.timeIntervalSince($0) } ?? 0
    if held > Self.certainHold && heard < Self.minimumHeardTime {
      // Listening from now on would record a room in which nobody dictates anymore.
      pressStartedRecordingAt = nil
      return .giveUpOnMic
    }
    // The mic isn't live yet: keep the stamp so `recordingDidStart` can settle
    // the gesture once it is.
    guard liveSince != nil else { return .ignore }
    pressStartedRecordingAt = nil

    if held > Self.holdThreshold && heard >= Self.minimumHeardTime { return .stopAndTranscribe }
    // A tap: auto latches (toggle semantics); hold mode never stays running.
    return behavior == .hold ? .cancelRecording : .ignore
  }

  /// The mic starts asynchronously, so a release can arrive before there is a
  /// recording to act on. Called once the mic is live to settle what that early
  /// release meant. Nothing was heard before now, so there is never anything to
  /// transcribe: auto keeps listening, hold mode lets go.
  mutating func recordingDidStart(behavior: HotkeyBehavior) -> Action {
    guard !isKeyDown, pressStartedRecordingAt != nil else { return .ignore }
    pressStartedRecordingAt = nil
    return behavior == .hold ? .cancelRecording : .ignore
  }

  /// Any teardown — stop, cancel, a start that failed or was blocked —
  /// invalidates a pending gesture.
  mutating func recordingDidEnd() {
    pressStartedRecordingAt = nil
  }
}
