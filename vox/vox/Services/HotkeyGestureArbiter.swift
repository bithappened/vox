import Foundation

/// Decides what each ⌘⇧R press and release means — tap toggles, hold is
/// push-to-talk — per the user's `HotkeyBehavior`. Pure state + arithmetic
/// (callers supply `now`), so the tap/hold/debounce rules stay unit-testable
/// away from Carbon.
struct HotkeyGestureArbiter {
  enum Action: Equatable {
    case startRecording
    case stopAndTranscribe
    case cancelRecording
    case ignore
  }

  /// Presses closer together than this are treated as key-repeat noise.
  /// Carbon hotkeys shouldn't auto-repeat, but guarding costs one timestamp.
  static let pressDebounce: TimeInterval = 0.25

  /// A press-to-release span longer than this reads as an intentional
  /// hold-to-talk; anything shorter is a tap.
  static let holdThreshold: TimeInterval = 0.35

  private(set) var isKeyDown = false
  private var lastPressAt: Date?

  /// Set while a press has started (or is still starting) a recording and its
  /// release hasn't been accounted for. Deliberately separate from the
  /// recording start used for durations — this timestamps the *gesture*.
  private var pressStartedRecordingAt: Date?

  mutating func pressed(isRecording: Bool, now: Date) -> Action {
    isKeyDown = true
    // Stamp even rejected presses: a key-repeat storm then keeps resetting
    // the window and can never break through, however long the key is held.
    if let last = lastPressAt, now.timeIntervalSince(last) < Self.pressDebounce {
      lastPressAt = now
      return .ignore
    }
    lastPressAt = now

    if isRecording {
      // This press stops the recording; its own release must not re-trigger.
      pressStartedRecordingAt = nil
      return .stopAndTranscribe
    }
    pressStartedRecordingAt = now
    return .startRecording
  }

  mutating func released(behavior: HotkeyBehavior, isRecording: Bool, now: Date) -> Action {
    isKeyDown = false
    guard behavior != .toggle else { return .ignore }
    // No live recording yet (the start is async) or none at all: keep the
    // stamp so `recordingDidStart` can settle the gesture later.
    guard isRecording, let pressedAt = pressStartedRecordingAt else { return .ignore }
    pressStartedRecordingAt = nil

    if now.timeIntervalSince(pressedAt) > Self.holdThreshold {
      return .stopAndTranscribe
    }
    // A tap: auto latches (toggle semantics); hold mode never stays running.
    return behavior == .hold ? .cancelRecording : .ignore
  }

  /// The recorder starts asynchronously (permission hop), so a very fast
  /// tap's release can arrive before there is a recording to act on. Called
  /// once recording is live to settle what such an early release meant.
  mutating func recordingDidStart(behavior: HotkeyBehavior, now: Date) -> Action {
    guard !isKeyDown, let pressedAt = pressStartedRecordingAt else { return .ignore }
    pressStartedRecordingAt = nil
    // Auto latches on a tap by design; only hold mode must never keep
    // running once the key is up.
    guard behavior == .hold else { return .ignore }
    return now.timeIntervalSince(pressedAt) > Self.holdThreshold
      ? .stopAndTranscribe
      : .cancelRecording
  }

  /// Any teardown — stop, cancel, a start that failed or was blocked —
  /// invalidates a pending gesture.
  mutating func recordingDidEnd() {
    pressStartedRecordingAt = nil
  }
}
