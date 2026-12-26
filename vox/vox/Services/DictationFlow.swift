import Foundation

/// How a dictation ended.
enum DictationOutcome: Equatable {
  case text(String)
  /// Too short to hold a word, or OpenAI found no speech in it. `isSaved` when the
  /// recording was long enough to make that suspicious. It is kept for a retry then.
  case nothingHeard(isSaved: Bool)
  /// The mic delivered silence, as when it is muted.
  case silentMic
  /// `isSaved` when the recording was kept, so the user can retry it.
  case failed(String, isSaved: Bool)
  /// Cancelled while recording. `canUndo` when the recording was long enough to be worth
  /// setting aside.
  case cancelled(canUndo: Bool)
  /// Cancelled after recording. The recording is kept, so the user can retry it.
  case transcriptionCancelled
}

struct DictationEnd: Equatable {
  let outcome: DictationOutcome
  /// False when a newer dictation is using the indicator. This one may then
  /// leave a note, but must not change what the indicator shows.
  let hasIndicator: Bool
  /// False when a newer dictation's text has been delivered already. This text
  /// then belongs in History only, so the clipboard keeps the newer one.
  let isNewestText: Bool
}

enum DictationEvent: Equatable {
  /// The key was pressed and the mic is starting. Nothing is being heard yet.
  case waking
  /// Sound is arriving.
  case listening(since: Date)
  case transcribing
  case ended(DictationEnd)
  /// Something to say about the running dictation without interrupting it.
  case notice(String)
}

/// One dictation: its file, its mic and, later, its request.
private final class Dictation {
  enum Stage: Equatable { case waking, listening(since: Date), transcribing }

  let number: Int
  let url: URL
  /// Nil when a saved recording is sent again.
  let recorder: AudioCapturing?
  let startedAt = Date()
  var stage: Stage
  /// False while the recorder still writes the end of the file.
  var isClosed = false
  /// The user cancelled it after it had stopped recording.
  var isCancelled = false
  var request: Task<Void, Never>?

  init(number: Int, url: URL, recorder: AudioCapturing?, stage: Stage) {
    self.number = number
    self.url = url
    self.recorder = recorder
    self.stage = stage
  }
}

/// Runs dictations from key press to text.
///
/// Each dictation has its own recorder and its own transcription. A new one can
/// start while an earlier one is still being transcribed, and neither can hide,
/// relabel or delete the other. Main thread only.
final class DictationFlow {
  var onEvent: ((DictationEvent) -> Void)?
  var onLevel: ((Float) -> Void)?

  private let makeRecorder: (URL) -> AudioCapturing
  private let transcriber: Transcribing
  private let recordings: PendingRecordingStore
  private let history: TranscriptionHistory
  private let language: () -> String
  private let log: EventLog

  /// The dictation using the mic.
  private var current: Dictation?
  /// Dictations being closed or transcribed, oldest first.
  private var inFlight: [Dictation] = []
  private var lastNumber = 0
  private var newestDelivered = 0
  private var limitTimers: [DispatchWorkItem] = []

  /// OpenAI's transcription models have refused recordings longer than 25 minutes.
  private let warnAfter: TimeInterval = 20 * 60
  private let stopAfter: TimeInterval = 24 * 60
  /// Cancelling anything longer than this can be undone.
  private let undoWorthy: TimeInterval = 3
  /// How long a recorder may take to close its file.
  private let closeTimeout: TimeInterval

  init(
    makeRecorder: @escaping (URL) -> AudioCapturing = { AudioRecorder(writingTo: $0) },
    transcriber: Transcribing,
    recordings: PendingRecordingStore = .shared,
    history: TranscriptionHistory = .shared,
    language: @escaping () -> String = { SettingsManager.shared.getLanguagePreference() },
    log: EventLog = .shared,
    closeTimeout: TimeInterval = 8
  ) {
    self.makeRecorder = makeRecorder
    self.transcriber = transcriber
    self.recordings = recordings
    self.history = history
    self.language = language
    self.log = log
    self.closeTimeout = closeTimeout
  }

  // MARK: - State

  /// True from the key press until the recording stops, including while the mic
  /// is starting.
  var isRecording: Bool { current != nil }
  var isTranscribing: Bool { !inFlight.isEmpty }

  /// When sound began to arrive, or nil when it hasn't.
  var liveSince: Date? {
    if case .listening(let since) = current?.stage { return since }
    return nil
  }

  // MARK: - Recording

  func start() {
    guard current == nil else { return }
    let url: URL
    do {
      url = try recordings.newRecordingURL()
    } catch {
      onEvent?(.ended(DictationEnd(
        outcome: .failed("vox couldn’t save a recording", isSaved: false), hasIndicator: true,
        isNewestText: true)))
      return
    }

    lastNumber += 1
    let recorder = makeRecorder(url)
    let dictation = Dictation(number: lastNumber, url: url, recorder: recorder, stage: .waking)
    current = dictation

    recorder.onLevel = { [weak self, weak dictation] level in
      guard let self, let dictation, self.current === dictation else { return }
      self.onLevel?(level)
    }
    recorder.onInterruption = { [weak self, weak dictation] result in
      guard let self, let dictation, self.current === dictation else { return }
      self.log.note("mic-lost", ["dictation": "\(dictation.number)"])
      self.beginClosing(dictation)
      self.onEvent?(.notice("The microphone stopped"))
      self.didClose(dictation, result)
    }
    // The mic starts on its own thread, so the indicator can appear meanwhile.
    recorder.start { [weak self] result in self?.didStart(dictation, result) }
    onEvent?(.waking)
  }

  private func didStart(_ dictation: Dictation, _ result: Result<Void, Error>) {
    // Cancelled while the mic was starting. `cancel` has dealt with the file.
    guard current === dictation else { return }
    let milliseconds = Int(Date().timeIntervalSince(dictation.startedAt) * 1000)
    switch result {
    case .success:
      let now = Date()
      dictation.stage = .listening(since: now)
      log.note("mic-live", ["dictation": "\(dictation.number)", "ms": "\(milliseconds)"])
      scheduleLimits()
      onEvent?(.listening(since: now))
    case .failure(let error):
      let detail = error as NSError
      log.note("mic-failed", [
        "dictation": "\(dictation.number)", "ms": "\(milliseconds)",
        "error": "\(detail.domain) \(detail.code)"
      ])
      current = nil
      dictation.recorder?.cancel()
      // What Core Audio says about its own errors is a number, which helps nobody.
      let known = error as? AudioRecorderError ?? .microphoneDidNotStart
      end(dictation, .failed(known.localizedDescription, isSaved: false))
    }
  }

  /// Stops recording and transcribes what was heard.
  func stop() {
    guard let dictation = current else { return }
    guard case .listening = dictation.stage else {
      // The mic never came on, so there is nothing to transcribe.
      cancel()
      return
    }
    beginClosing(dictation)
    dictation.recorder?.stop { [weak self] result in self?.didClose(dictation, result) }
    DispatchQueue.main.asyncAfter(deadline: .now() + closeTimeout) { [weak self] in
      self?.giveUpClosing(dictation)
    }
  }

  private func beginClosing(_ dictation: Dictation) {
    clearLimits()
    current = nil
    dictation.stage = .transcribing
    inFlight.append(dictation)
    onEvent?(.transcribing)
  }

  /// The audio system can hang, and then the file never closes. Without this the
  /// indicator would say "Transcribing" until vox quits.
  private func giveUpClosing(_ dictation: Dictation) {
    guard !dictation.isClosed, inFlight.contains(where: { $0 === dictation }) else { return }
    log.note("close-timeout", ["dictation": "\(dictation.number)"])
    end(dictation, .failed("The microphone got stuck", isSaved: false))
  }

  private func didClose(_ dictation: Dictation, _ result: Result<CapturedAudio, Error>) {
    dictation.isClosed = true
    guard inFlight.contains(where: { $0 === dictation }) else {
      // The file closed after all, long after vox gave up on it.
      if case .success(let audio) = result, !audio.isTooShort, !audio.isSilent {
        recordings.keep(
          audioURL: audio.url, duration: audio.duration, reason: "The microphone got stuck")
      }
      return
    }
    switch result {
    case .failure(let error):
      recordings.remove(dictation.url)
      end(dictation, .failed(error.localizedDescription, isSaved: false))
    case .success(let audio):
      log.note("recorded", [
        "dictation": "\(dictation.number)", "seconds": String(format: "%.2f", audio.duration),
        "peak_db": "\(Int(audio.peakDecibels))"
      ])
      if audio.isTooShort || audio.isSilent {
        recordings.remove(dictation.url)
        if dictation.isCancelled {
          end(dictation, .cancelled(canUndo: false))
        } else {
          end(dictation, audio.isTooShort ? .nothingHeard(isSaved: false) : .silentMic)
        }
      } else if dictation.isCancelled {
        keepCancelled(dictation, duration: audio.duration)
      } else {
        transcribe(dictation, duration: audio.duration)
      }
    }
  }

  /// Throws the recording away. A long one can be brought back for a while.
  func cancel() {
    guard let dictation = current else { return }
    clearLimits()
    current = nil
    var canUndo = false
    if case .listening(let since) = dictation.stage {
      canUndo = Date().timeIntervalSince(since) >= undoWorthy
    }
    if canUndo {
      dictation.recorder?.stop { [recordings] result in
        guard case .success(let audio) = result else { return }
        recordings.discard(audioURL: audio.url, duration: audio.duration)
      }
    } else {
      dictation.recorder?.cancel()
    }
    end(dictation, .cancelled(canUndo: canUndo))
  }

  /// Closes the recording in progress, and any whose file is still being closed, and
  /// leaves the files, because the app is about to quit. The next launch finds them and
  /// offers to transcribe them.
  func closeForQuit() {
    clearLimits()
    current?.recorder?.closeNow()
    current = nil
    inFlight.filter { !$0.isClosed }.forEach { $0.recorder?.closeNow() }
  }

  // MARK: - Transcribing

  /// Cancels the newest transcription. Its recording is kept for a retry.
  func cancelTranscription() {
    guard let dictation = inFlight.last(where: { !$0.isCancelled }) else { return }
    // Its request may not have been made yet. `didClose` looks at this then.
    dictation.isCancelled = true
    dictation.request?.cancel()
  }

  private func keepCancelled(_ dictation: Dictation, duration: TimeInterval) {
    recordings.keep(audioURL: dictation.url, duration: duration, reason: "Cancelled")
    end(dictation, .transcriptionCancelled)
  }

  /// Sends a saved recording again.
  func retry(_ recording: PendingRecording) {
    guard !inFlight.contains(where: { $0.url.path == recording.path }) else { return }
    lastNumber += 1
    let dictation = Dictation(
      number: lastNumber, url: recording.url, recorder: nil, stage: .transcribing)
    dictation.isClosed = true
    inFlight.append(dictation)
    if current == nil { onEvent?(.transcribing) }
    transcribe(dictation, duration: recording.duration ?? 0)
  }

  /// Transcribes the last recording once more, because its text was wrong or cut short.
  func transcribeLastAgain() {
    guard let recording = recordings.reclaimLast() else { return }
    log.note("again", ["seconds": String(format: "%.2f", recording.duration ?? 0)])
    retry(recording)
  }

  /// Transcribes the recording that was cancelled last.
  func undoCancel() {
    guard let recording = recordings.restoreDiscarded() else { return }
    retry(recording)
  }

  private func transcribe(_ dictation: Dictation, duration: TimeInterval) {
    let transcriber = transcriber
    dictation.request = Task { [weak self] in
      let result: Result<String, Error>
      do {
        result = .success(try await transcriber.transcribe(dictation.url, duration: duration))
      } catch {
        result = .failure(error)
      }
      await MainActor.run { [weak self] in
        self?.didTranscribe(dictation, duration: duration, result)
      }
    }
  }

  private func didTranscribe(
    _ dictation: Dictation, duration: TimeInterval, _ result: Result<String, Error>
  ) {
    switch result {
    case .success where dictation.isCancelled:
      // The answer and the Esc key crossed.
      keepCancelled(dictation, duration: duration)
    case .success(let answer):
      let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else {
        // An empty answer to a long recording is suspicious, so its audio stays.
        let isSaved = duration >= undoWorthy
        if isSaved {
          recordings.keep(audioURL: dictation.url, duration: duration, reason: "No speech found")
        } else {
          recordings.remove(dictation.url)
        }
        end(dictation, .nothingHeard(isSaved: isSaved))
        return
      }
      // The sound of the dictation before this one goes only when this text is safe. That
      // takes a moment, and the user doesn't have to wait for it.
      history.addEntry(text: text, language: language(), duration: duration) { [weak self, recordings] isSaved in
        if isSaved {
          recordings.keepAsLast(dictation.url, duration: duration)
        } else {
          recordings.keep(audioURL: dictation.url, duration: duration, reason: "History couldn’t be saved")
          self?.onEvent?(.notice("History couldn’t be saved. Is the disk full?"))
        }
      }
      end(dictation, .text(text))
    case .failure(let error):
      if error is CancellationError || (error as? TranscriptionError) == .cancelled {
        keepCancelled(dictation, duration: duration)
        return
      }
      recordings.keep(
        audioURL: dictation.url, duration: duration, reason: error.localizedDescription)
      end(dictation, .failed(error.localizedDescription, isSaved: true))
    }
  }

  private func end(_ dictation: Dictation, _ outcome: DictationOutcome) {
    inFlight.removeAll { $0 === dictation }
    // Whatever uses the mic is on screen. A retry that was started in the meantime has a
    // higher number, but it isn't shown until the mic is free.
    let wasUsingTheMic = dictation.stage != .transcribing
    let newerIsActive =
      current != nil || !wasUsingTheMic && inFlight.contains { $0.number > dictation.number }
    let isNewestText = dictation.number > newestDelivered
    if case .text = outcome { newestDelivered = max(newestDelivered, dictation.number) }
    log.note("ended", ["dictation": "\(dictation.number)", "as": outcome.logName])
    onEvent?(.ended(DictationEnd(
      outcome: outcome, hasIndicator: !newerIsActive, isNewestText: isNewestText)))
  }

  // MARK: - Length limits

  private func scheduleLimits() {
    let warn = DispatchWorkItem { [weak self] in
      self?.onEvent?(.notice("Long recording. It stops at 24:00"))
    }
    let stop = DispatchWorkItem { [weak self] in self?.stop() }
    limitTimers = [warn, stop]
    DispatchQueue.main.asyncAfter(deadline: .now() + warnAfter, execute: warn)
    DispatchQueue.main.asyncAfter(deadline: .now() + stopAfter, execute: stop)
  }

  private func clearLimits() {
    limitTimers.forEach { $0.cancel() }
    limitTimers = []
  }
}

extension DictationOutcome {
  /// What the log may say about it. Never the text.
  fileprivate var logName: String {
    switch self {
    case .text: return "text"
    case .nothingHeard: return "nothing-heard"
    case .silentMic: return "silent-mic"
    case .failed: return "failed"
    case .cancelled: return "cancelled"
    case .transcriptionCancelled: return "transcription-cancelled"
    }
  }
}
