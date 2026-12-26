import AVFoundation
import Foundation

/// The window with the figure and its caption. A protocol, like the two below, so that
/// tests can check what would be on screen.
protocol FloatingIndicator: AnyObject {
  func showWaking()
  func showRecording(startTime: Date)
  func showTranscribing()
  func showSuccess(_ message: String, detail: String?)
  func showNotice(_ message: String, detail: String?)
  func showError(_ message: String, detail: String?)
  /// Takes the caption's place for a moment and leaves the figure alone.
  func flashNotice(_ text: String, for duration: TimeInterval)
  func hide()
}

/// Light on the edges of the screen, for the styles without a figure.
protocol AmbientIndicator: AnyObject {
  func show(phase: IndicatorPhase)
  func hide()
}

/// The symbol in the menu bar.
protocol StatusIcon: AnyObject {
  var state: StatusIconState { get set }
}

/// Shows and sounds what the dictation flow reports.
///
/// While vox records or transcribes, Esc belongs to vox in every app. So something has
/// to be on screen for exactly that long. Main thread only.
final class DictationPresenter {
  private let flow: DictationFlow
  private let floating: FloatingIndicator
  private let ambient: AmbientIndicator
  private let icon: StatusIcon
  private let isAmbientStyle: () -> Bool
  private let play: (SoundFeedback.Cue) -> Void
  /// Puts a text where the user wants it and returns what to say about that. The flag is
  /// false for a text that is older than the last one delivered.
  private let deliver: (_ text: String, _ isNewest: Bool) -> String
  private let schedule: (TimeInterval, DispatchWorkItem) -> Void
  /// Ends the message on screen when it has had its time.
  private var messageEnd: DispatchWorkItem?

  init(
    flow: DictationFlow, floating: FloatingIndicator, ambient: AmbientIndicator, icon: StatusIcon,
    isAmbientStyle: @escaping () -> Bool, play: @escaping (SoundFeedback.Cue) -> Void,
    deliver: @escaping (_ text: String, _ isNewest: Bool) -> String,
    schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = {
      DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }
  ) {
    self.flow = flow
    self.floating = floating
    self.ambient = ambient
    self.icon = icon
    self.isAmbientStyle = isAmbientStyle
    self.play = play
    self.deliver = deliver
    self.schedule = schedule
  }

  // MARK: - Events

  func show(_ event: DictationEvent) {
    switch event {
    case .waking:
      messageEnd?.cancel()
      // Without a figure this is only a caption, and only when the mic takes a while. The
      // light of an ambient style would promise that vox hears something.
      floating.showWaking()
    case .listening(let since):
      icon.state = .recording
      play(.start)
      showListening(since: since)
    case .transcribing:
      if icon.state == .recording { play(.stop) }
      showTranscribing()
    case .notice(let text):
      remark(text)
    case .ended(let end):
      if end.hasIndicator { showEnd(end) } else { noteEnd(end) }
    }
  }

  /// The dictation on screen is over.
  private func showEnd(_ end: DictationEnd) {
    switch end.outcome {
    case .text(let text):
      showSuccess(deliver(text, end.isNewestText), detail: Self.preview(of: text))
    case .nothingHeard(let isSaved):
      showText(
        "Didn’t catch that", detail: isSaved ? Self.savedHint : nil, for: isSaved ? 3 : 1.6)
    case .silentMic:
      let mic = AVCaptureDevice.default(for: .audio)?.localizedName ?? "the microphone"
      showError("No sound from \(mic)", detail: "Check that it isn’t muted", for: 4)
    case .failed(let message, let isSaved):
      showError(message, detail: isSaved ? Self.savedHint : nil, for: 5)
    case .cancelled(canUndo: true):
      showText("Cancelled", detail: "Undo from the menu bar", for: 2.4)
    case .cancelled(canUndo: false):
      endMessage()
    case .transcriptionCancelled:
      showText("Cancelled", detail: "Retry it from the menu bar", for: 2.4)
    }
  }

  private static let savedHint = "Recording saved. Retry it from the menu bar"

  /// An earlier dictation is over while a newer one has the indicator.
  private func noteEnd(_ end: DictationEnd) {
    switch end.outcome {
    case .text(let text):
      remark("Earlier dictation: \(deliver(text, end.isNewestText))")
    case .failed(_, isSaved: true):
      remark("Earlier dictation failed. It’s saved")
    case .failed(_, isSaved: false):
      remark("Earlier dictation failed")
    case .nothingHeard(isSaved: true):
      remark("Earlier dictation came back empty. It’s saved")
    case .silentMic:
      remark("Earlier dictation had no sound")
    case .nothingHeard(isSaved: false), .cancelled, .transcriptionCancelled:
      break
    }
  }

  /// The opening words, so a glance shows whether vox heard right.
  static func preview(of text: String, limit: Int = 46) -> String {
    let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard line.count > limit else { return line }
    let cut = line.prefix(limit)
    let words = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
    return words + "…"
  }

  // MARK: - What a dictation is doing

  private func showListening(since: Date) {
    messageEnd?.cancel()
    if isAmbientStyle() {
      floating.hide()
      ambient.show(phase: .listening)
    } else {
      floating.showRecording(startTime: since)
    }
  }

  private func showTranscribing() {
    messageEnd?.cancel()
    icon.state = .transcribing
    if isAmbientStyle() {
      floating.hide()
      ambient.show(phase: .transcribing)
    } else {
      floating.showTranscribing()
    }
  }

  /// Moves a dictation in progress over to the newly chosen style.
  func styleDidChange() {
    if isAmbientStyle() { floating.hide() } else { ambient.hide() }
    if let since = flow.liveSince {
      showListening(since: since)
    } else if flow.isRecording {
      show(.waking)
    } else if flow.isTranscribing {
      showTranscribing()
    }
  }

  // MARK: - Messages

  func showSuccess(_ message: String, detail: String?) {
    icon.state = .success
    play(.done)
    if isAmbientStyle() {
      ambient.show(phase: .success)
    } else {
      floating.showSuccess(message, detail: detail)
    }
    endMessage(after: 1.8)
  }

  /// Something to say that is neither a success nor a problem. It always gets the
  /// floating window, because light alone can't say it.
  private func showText(_ message: String, detail: String? = nil, for duration: TimeInterval) {
    if !flow.isRecording { icon.state = flow.isTranscribing ? .transcribing : .idle }
    floating.showNotice(message, detail: detail)
    if !flow.isRecording && !flow.isTranscribing { ambient.hide() }
    endMessage(after: duration)
  }

  /// Errors always get the floating window too: a red light can't say what went wrong.
  /// The light goes first, so that the text is in front of it.
  func showError(_ message: String, detail: String? = nil, for duration: TimeInterval) {
    icon.state = .error
    play(.failed)
    if isAmbientStyle() { ambient.show(phase: .error) }
    floating.showError(message, detail: detail)
    endMessage(after: duration)
  }

  /// The user held the shortcut and let go before the mic had started, so whatever they said
  /// is lost.
  func showMicWasLate() {
    showText("The mic wasn’t ready yet", detail: "Nothing was recorded. Try again", for: 3)
  }

  /// Says something without taking the indicator away from the dictation it shows.
  private func remark(_ text: String) {
    let isIdle = !flow.isRecording && !flow.isTranscribing
    if isAmbientStyle() || isIdle { showText(text, for: 3) } else { floating.flashNotice(text, for: 3) }
  }

  private func endMessage(after delay: TimeInterval) {
    messageEnd?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.endMessage() }
    messageEnd = work
    schedule(delay, work)
  }

  /// Clears the screen, or gives it back to the dictation that is still running.
  private func endMessage() {
    messageEnd?.cancel()
    messageEnd = nil
    if flow.isRecording {
      // With a figure, a new recording takes over the window. Next to an ambient light
      // the message has been standing in a window of its own.
      guard isAmbientStyle() else { return }
      if flow.liveSince == nil { floating.showWaking() } else { floating.hide() }
    } else if flow.isTranscribing {
      showTranscribing()
    } else {
      // A tick or a warning goes by itself.
      if icon.state == .recording || icon.state == .transcribing { icon.state = .idle }
      floating.hide()
      ambient.hide()
    }
  }
}
