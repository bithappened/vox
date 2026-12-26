import Foundation
import XCTest

@testable import vox

/// What the user would see and hear, with a fake mic, a fake OpenAI and fake windows.
final class DictationPresenterTests: XCTestCase {
  private var stage: Stage!

  override func setUp() {
    super.setUp()
    stage = Stage()
  }

  override func tearDown() {
    stage.close()
    super.tearDown()
  }

  // MARK: - One dictation

  func testADictationFromStartToFinish() {
    stage.flow.start()
    XCTAssertEqual(stage.window.shows, "waking")
    stage.mics[0].goLive()
    XCTAssertEqual(stage.window.shows, "recording")
    XCTAssertEqual(stage.icon.state, .recording)
    stage.flow.stop()
    XCTAssertEqual(stage.window.shows, "transcribing")
    XCTAssertEqual(stage.icon.state, .transcribing)
    stage.answer(0, "Hello there")
    XCTAssertEqual(stage.window.shows, "Copied")
    XCTAssertEqual(stage.icon.state, .success)
    stage.runTimers()
    XCTAssertNil(stage.window.shows)
    XCTAssertEqual(stage.sounds, [.start, .stop, .done])
  }

  func testCancellingATranscriptionSaysWhereItWent() {
    stage.dictate()
    stage.flow.cancelTranscription()
    stage.settle()
    XCTAssertEqual(stage.window.shows, "Cancelled")
    XCTAssertEqual(stage.window.detail, "Retry it from the menu bar")
    XCTAssertEqual(stage.icon.state, .idle)
  }

  // MARK: - Two dictations

  /// The long one is still at OpenAI when the short one is done. The indicator used to
  /// go away, while vox kept the Esc key and would cancel the long one with it.
  func testTheIndicatorGoesBackToAnEarlierDictation() {
    for isAmbient in [false, true] {
      stage.close()
      stage = Stage(isAmbient: isAmbient)
      stage.dictate()
      stage.dictate()
      stage.answer(1, "Short")
      stage.runTimers()
      XCTAssertEqual(isAmbient ? stage.light.shows : stage.window.shows, "transcribing")
      XCTAssertEqual(stage.icon.state, .transcribing)
      stage.answer(0, "Long")
      XCTAssertEqual(isAmbient ? stage.light.shows : stage.window.shows, isAmbient ? "success" : "Saved")
      stage.runTimers()
      XCTAssertNil(stage.window.shows)
      XCTAssertNil(stage.light.shows)
    }
  }

  func testANewDictationOutlivesTheMessageOfThePreviousOne() {
    stage.dictate()
    stage.answer(0, "First")
    stage.flow.start()
    stage.mics[1].goLive()
    stage.runTimers()
    XCTAssertEqual(stage.window.shows, "recording")
  }

  /// With Aurora nothing showed that a slow mic was starting, although vox held Esc.
  func testASlowMicIsAnnouncedInEveryStyle() {
    for isAmbient in [false, true] {
      stage.close()
      stage = Stage(isAmbient: isAmbient)
      stage.flow.start()
      XCTAssertEqual(stage.window.shows, "waking")
      XCTAssertNil(stage.light.shows)
      stage.mics[0].goLive()
      XCTAssertEqual(stage.window.shows == nil, isAmbient)
    }
  }

  func testLettingGoBeforeTheMicIsLiveIsExplained() {
    stage.flow.start()
    stage.flow.cancel()
    stage.presenter.showMicWasLate()
    XCTAssertEqual(stage.window.shows, "The mic wasn’t ready yet")
    stage.runTimers()
    XCTAssertNil(stage.window.shows)
  }

  /// With Aurora the window with the caption is hidden, and a remark in that caption was
  /// never seen.
  func testAnEarlierFailureIsToldInEveryStyle() {
    for isAmbient in [false, true] {
      stage.close()
      stage = Stage(isAmbient: isAmbient)
      stage.dictate()
      stage.flow.start()
      stage.mics[1].goLive()
      stage.fail(0, .offline)
      let told = isAmbient ? stage.window.shows : stage.window.remarks.last
      XCTAssertEqual(told, "Earlier dictation failed. It’s saved")
      XCTAssertEqual(stage.icon.state, .recording)
      stage.runTimers()
      XCTAssertEqual(isAmbient ? stage.light.shows : stage.window.shows, isAmbient ? "listening" : "recording")
      XCTAssertEqual(stage.window.shows == nil, isAmbient)
    }
  }

  func testAnEarlierDictationThatCameBackEmptyIsTold() {
    stage.dictate(heard: 30)
    stage.flow.start()
    stage.mics[1].goLive()
    stage.answer(0, "")
    XCTAssertEqual(stage.window.remarks, ["Earlier dictation came back empty. It’s saved"])
  }

  func testCancellingARecordingGivesTheScreenToARetryStartedMeanwhile() {
    stage.dictate()
    stage.fail(0, .offline)
    stage.flow.start()
    stage.mics[1].goLive()
    stage.retryLast()
    stage.flow.cancel()
    XCTAssertEqual(stage.window.shows, "transcribing")
    XCTAssertEqual(stage.icon.state, .transcribing)
  }

  func testChangingTheStyleMovesTheDictationOver() {
    stage.dictate()
    stage.isAmbient = true
    stage.presenter.styleDidChange()
    XCTAssertNil(stage.window.shows)
    XCTAssertEqual(stage.light.shows, "transcribing")
    stage.isAmbient = false
    stage.presenter.styleDidChange()
    XCTAssertEqual(stage.window.shows, "transcribing")
    XCTAssertNil(stage.light.shows)
  }

  // MARK: - Everything at once

  /// Presses, answers, broken mics and slow files in random order. Two promises have to
  /// hold whatever happens: while vox holds the Esc key something is on screen, and
  /// nothing that was said gets lost. VOX_SEEDS=100-900 plays other sequences.
  func testWhateverHappens_SomethingIsOnScreenAndNoSpeechIsLost() {
    let range = ProcessInfo.processInfo.environment["VOX_SEEDS"]?.split(separator: "-").compactMap { Int($0) }
    for seed in (range?.first ?? 1)...(range?.last ?? 25) {
      var chance = SeededRNG(seed: UInt64(seed))
      stage.close()
      stage = Stage(isAmbient: seed.isMultiple(of: 3))
      var story: [String] = []
      for _ in 0..<24 {
        let step = Step.allCases.randomElement(using: &chance) ?? .start
        story.append("\(step)")
        stage.take(step, &chance)
        stage.settle()
        check(story, seed)
      }
      stage.finishEverything()
      let flow = stage.flow!
      XCTAssertFalse(flow.isRecording || flow.isTranscribing, "\(seed) \(story)")
      XCTAssertNil(stage.window.shows, "\(seed) \(story)")
      XCTAssertNil(stage.light.shows, "\(seed) \(story)")
      XCTAssertFalse([.recording, .transcribing].contains(stage.icon.state), "\(seed) \(story)")
      XCTAssertEqual(stage.window.unseen, [], "\(seed) \(story)")
      let missing = stage.missingRecordings()
      XCTAssertEqual(missing, [], "\(seed) \(story)")
      if !missing.isEmpty { return }
    }
  }

  private func check(_ story: [String], _ seed: Int) {
    let flow = stage.flow!
    let shows = stage.isAmbient ? stage.light.shows : stage.window.shows
    if flow.liveSince != nil {
      XCTAssertEqual(shows, stage.isAmbient ? "listening" : "recording", "\(seed) \(story)")
    } else if flow.isRecording {
      // An ambient style has only the caption until the mic is live. An earlier dictation
      // can have something to say in it.
      let caption = stage.window.shows
      if stage.isAmbient, stage.isShowingAMessage {
        XCTAssertNotNil(caption, "\(seed) \(story)")
      } else {
        XCTAssertEqual(caption, "waking", "\(seed) \(story)")
      }
    } else if flow.isTranscribing, !stage.isShowingAMessage {
      XCTAssertEqual(shows, "transcribing", "\(seed) \(story)")
    }
    XCTAssertEqual(stage.icon.state == .recording, flow.liveSince != nil, "\(seed) \(story)")
  }
}

// MARK: - The stage

private enum Step: CaseIterable {
  case start, goLive, stop, cancelRecording, breakMic, finishClosing
  case answer, answerEmpty, fail, cancelTranscription, retry, timers, changeStyle
}

/// The flow and the presenter with nothing real around them.
private final class Stage {
  let window = FakeWindow()
  let light = FakeLight()
  let icon = FakeIcon()
  private(set) var flow: DictationFlow!
  private(set) var presenter: DictationPresenter!
  private(set) var mics: [FakeMic] = []
  private(set) var sounds: [SoundFeedback.Cue] = []
  var isAmbient: Bool

  private let sandbox = Sandbox()
  private let transcriber = FakeTranscriber()
  private let recordings: PendingRecordingStore
  private let history: TranscriptionHistory
  private var timers: [DispatchWorkItem] = []
  private var closesLater = false
  /// Files the test expects to find again, as text or as a saved recording.
  private var spoken: Set<URL> = []
  private var transcribed: Set<URL> = []

  init(isAmbient: Bool = false) {
    self.isAmbient = isAmbient
    recordings = PendingRecordingStore(defaults: sandbox.defaults, directory: sandbox.recordings)
    history = TranscriptionHistory(defaults: sandbox.defaults, directory: sandbox.directory, log: sandbox.log)
    flow = DictationFlow(
      makeRecorder: { [unowned self] url in
        let mic = FakeMic(url: url)
        mic.closesLater = closesLater
        mics.append(mic)
        return mic
      },
      transcriber: transcriber, recordings: recordings, history: history,
      language: { "auto" }, log: sandbox.log)
    presenter = DictationPresenter(
      flow: flow, floating: window, ambient: light, icon: icon,
      isAmbientStyle: { [unowned self] in self.isAmbient },
      play: { [unowned self] in self.sounds.append($0) },
      deliver: { _, isNewest in isNewest ? "Copied" : "Saved" },
      schedule: { [unowned self] _, work in self.timers.append(work) })
    flow.onEvent = { [unowned self] in self.presenter.show($0) }
  }

  func close() {
    history.flush()
    recordings.purgeDiscarded()
    sandbox.remove()
  }

  // MARK: Steps

  func dictate(heard: TimeInterval = 2) {
    flow.start()
    let mic = mics[mics.count - 1]
    mic.heard = heard
    mic.goLive()
    flow.stop()
    settle { self.transcriber.requests.contains(mic.url) }
  }

  func answer(_ index: Int, _ text: String) { answer(mics[index].url, .success(text)) }
  func fail(_ index: Int, _ error: TranscriptionError) { answer(mics[index].url, .failure(error)) }

  private func answer(_ url: URL, _ result: Result<String, Error>) {
    settle { self.transcriber.unanswered.contains(url) }
    transcriber.answer(url, result)
    settle()
  }

  func runTimers() {
    let due = timers
    timers = []
    due.filter { !$0.isCancelled }.forEach { $0.perform() }
  }

  /// Lets the answers arrive on main.
  func settle(until condition: () -> Bool = { true }) {
    let deadline = Date().addingTimeInterval(1)
    repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) } while !condition() && Date() < deadline
  }

  var isShowingAMessage: Bool { timers.contains { !$0.isCancelled } }

  func retryLast() {
    if let recording = recordings.all().first { flow.retry(recording) }
    settle()
  }

  func take(_ step: Step, _ chance: inout SeededRNG) {
    switch step {
    case .start, .goLive, .stop, .cancelRecording, .breakMic:
      useMic(step, &chance)
    case .finishClosing:
      mics.randomElement(using: &chance)?.finishClosing()
    case .answer, .answerEmpty, .fail:
      if let url = transcriber.unanswered.randomElement(using: &chance) { answer(url, with: step) }
    case .cancelTranscription:
      flow.cancelTranscription()
    case .retry:
      if let recording = recordings.all().randomElement(using: &chance) { flow.retry(recording) }
    case .timers:
      runTimers()
    case .changeStyle:
      isAmbient.toggle()
      presenter.styleDidChange()
    }
  }

  private func useMic(_ step: Step, _ chance: inout SeededRNG) {
    let newest = mics.last
    switch step {
    case .start:
      closesLater = Bool.random(using: &chance)
      flow.start()
    case .goLive:
      if flow.isRecording, flow.liveSince == nil, let newest {
        newest.goLive()
        spoken.insert(newest.url)
      }
    case .stop:
      flow.stop()
    case .cancelRecording:
      // Nothing under three seconds is kept, and no take here lasts longer.
      if flow.isRecording, let newest { spoken.remove(newest.url) }
      flow.cancel()
    default:
      if flow.liveSince != nil { newest?.unplug() }
    }
  }

  private func answer(_ url: URL, with step: Step) {
    switch step {
    case .answer:
      transcribed.insert(url)
      transcriber.answer(url, .success("Words"))
    case .answerEmpty:
      spoken.remove(url)
      transcriber.answer(url, .success(""))
    default:
      transcriber.answer(url, .failure(TranscriptionError.offline))
    }
  }

  func finishEverything() {
    flow.stop()
    mics.forEach { $0.finishClosing() }
    settle()
    for _ in 0..<20 where flow.isTranscribing {
      for url in transcriber.unanswered {
        transcribed.insert(url)
        transcriber.answer(url, .success("Words"))
      }
      settle()
    }
    runTimers()
    runTimers()
  }

  func missingRecordings() -> [String] {
    let saved = Set(recordings.all().map(\.path))
    return spoken.filter { !transcribed.contains($0) && !saved.contains($0.path) }.map(\.lastPathComponent)
  }
}

private final class FakeWindow: FloatingIndicator {
  private(set) var shows: String?
  private(set) var detail: String?
  private(set) var remarks: [String] = []
  /// Remarks made while the window was away.
  private(set) var unseen: [String] = []

  private func show(_ what: String, _ detail: String? = nil) { (shows, self.detail) = (what, detail) }

  func showWaking() { show("waking") }
  func showRecording(startTime: Date) { show("recording") }
  func showTranscribing() { show("transcribing") }
  func showSuccess(_ message: String, detail: String?) { show(message, detail) }
  func showNotice(_ message: String, detail: String?) { show(message, detail) }
  func showError(_ message: String, detail: String?) { show(message, detail) }
  func flashNotice(_ text: String, for duration: TimeInterval) {
    if shows == nil { unseen.append(text) } else { remarks.append(text) }
  }
  func hide() { shows = nil }
}

private final class FakeLight: AmbientIndicator {
  private(set) var shows: String?
  func show(phase: IndicatorPhase) { shows = "\(phase)" }
  func hide() { shows = nil }
}

private final class FakeIcon: StatusIcon {
  var state = StatusIconState.idle
}
