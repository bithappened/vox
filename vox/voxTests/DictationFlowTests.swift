import Foundation
import XCTest

@testable import vox

/// Dictations from key press to text, with a fake mic and a fake OpenAI.
final class DictationFlowTests: XCTestCase {
  private var sandbox: Sandbox!
  private var recordings: PendingRecordingStore!
  private var history: TranscriptionHistory!
  private var transcriber: FakeTranscriber!
  private var flow: DictationFlow!
  private var mics: [FakeMic] = []
  private var events: [DictationEvent] = []

  override func setUp() {
    super.setUp()
    sandbox = Sandbox()
    recordings = PendingRecordingStore(defaults: sandbox.defaults, directory: sandbox.recordings)
    history = TranscriptionHistory(
      defaults: sandbox.defaults, directory: sandbox.directory, log: sandbox.log)
    transcriber = FakeTranscriber()
    mics = []
    events = []
    flow = makeFlow()
  }

  private func makeFlow(closeTimeout: TimeInterval = 8) -> DictationFlow {
    let flow = DictationFlow(
      makeRecorder: { [unowned self] url in
        let mic = FakeMic(url: url)
        mics.append(mic)
        return mic
      },
      transcriber: transcriber, recordings: recordings, history: history,
      language: { "auto" }, log: sandbox.log, closeTimeout: closeTimeout)
    flow.onEvent = { [unowned self] in events.append($0) }
    return flow
  }

  override func tearDown() {
    history.flush()
    recordings.purgeDiscarded()
    sandbox.remove()
    super.tearDown()
  }

  /// Records and stops. The transcription is then waiting for its answer.
  @discardableResult
  private func dictate(heard: TimeInterval = 2) -> FakeMic {
    flow.start()
    let mic = mics[mics.count - 1]
    mic.heard = heard
    mic.goLive()
    flow.stop()
    waitUntil("the request") { transcriber.requests.contains(mic.url) }
    return mic
  }

  private var ends: [DictationEnd] {
    events.compactMap { if case .ended(let end) = $0 { return end } else { return nil } }
  }

  private func waitForEnds(_ count: Int) {
    waitUntil("\(count) finished dictations") { ends.count == count }
  }

  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

  // MARK: - The normal path

  func testTextIsDeliveredAndSaved() {
    let mic = dictate()
    transcriber.answer(mic.url, .success("  Hello there.\n"))
    waitForEnds(1)

    XCTAssertEqual(
      ends[0], DictationEnd(outcome: .text("Hello there."), hasIndicator: true, isNewestText: true))
    XCTAssertEqual(history.getEntries().map(\.text), ["Hello there."])
    waitUntil("the text to be safe") { recordings.last != nil }
    XCTAssertFalse(exists(mic.url), "it was moved, not copied")
    XCTAssertTrue(recordings.all().isEmpty)
    XCTAssertFalse(flow.isRecording || flow.isTranscribing)
  }

  /// OpenAI sometimes returns only the start of a long dictation. That counts as a success,
  /// so the audio was deleted and the user had to say it all again.
  func testTheLastRecordingCanBeTranscribedAgain() throws {
    let mic = dictate(heard: 74)
    transcriber.answer(mic.url, .success("Only the start"))
    waitForEnds(1)
    waitUntil("the text to be safe") { recordings.last != nil }
    XCTAssertEqual(recordings.last?.duration, 74)

    flow.transcribeLastAgain()
    waitUntil("the second request") { transcriber.requests.count == 2 }
    XCTAssertNil(recordings.last, "it is on its way")
    transcriber.answer(mic.url, .success("Only the start, and all the rest."))
    waitForEnds(2)
    XCTAssertEqual(ends[1].outcome, .text("Only the start, and all the rest."))
    XCTAssertEqual(Set(history.getEntries().map(\.text)), ["Only the start", "Only the start, and all the rest."])
    waitUntil("it to be kept again") { recordings.last?.duration == 74 }

    // Without a network it moves to those that wait for a retry, and isn't lost.
    flow.transcribeLastAgain()
    waitUntil("the third request") { transcriber.requests.count == 3 }
    transcriber.answer(mic.url, .failure(TranscriptionError.offline))
    waitForEnds(3)
    XCTAssertEqual(recordings.all().map(\.duration), [74])
    XCTAssertNil(recordings.last)
  }

  func testOnlyTheLastRecordingStays() throws {
    for text in ["one", "two"] {
      let mic = dictate(heard: text == "one" ? 10 : 20)
      transcriber.answer(mic.url, .success(text))
      waitUntil("\(text) to be safe") { recordings.last?.url.lastPathComponent == mic.url.lastPathComponent }
    }
    XCTAssertEqual(recordings.last?.duration, 20)
    let folder = try XCTUnwrap(recordings.last).url.deletingLastPathComponent()
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)

    // Blips, cancelled recordings and failures leave it alone.
    flow.start()
    mics[mics.count - 1].heard = 0.04
    mics[mics.count - 1].goLive()
    flow.stop()
    transcriber.answer(dictate(heard: 30).url, .failure(TranscriptionError.offline))
    waitForEnds(4)
    XCTAssertEqual(recordings.last?.duration, 20)
  }

  /// On a full disk the text only existed until vox quit, and the recording was deleted.
  func testTheAudioStaysWhenTheTextCannotBeSaved() throws {
    let blocked = sandbox.directory.appendingPathComponent("blocked")
    try Data().write(to: blocked)
    history = TranscriptionHistory(
      defaults: sandbox.defaults, directory: blocked.appendingPathComponent("history"), log: sandbox.log)
    flow = makeFlow()
    let mic = dictate()
    transcriber.answer(mic.url, .success("Hello"))
    waitForEnds(1)
    XCTAssertEqual(ends[0].outcome, .text("Hello"))
    waitUntil("the recording to be kept") { !recordings.all().isEmpty }
    XCTAssertTrue(exists(mic.url))
    guard case .notice = events.last else { return XCTFail("nothing was said about it") }
  }

  func testListeningIsReportedOnlyOnceTheMicIsLive() {
    flow.start()
    XCTAssertEqual(events, [.waking])
    XCTAssertNil(flow.liveSince)
    XCTAssertTrue(flow.isRecording)

    mics[0].goLive()
    XCTAssertNotNil(flow.liveSince)
    guard case .listening = events.last else { return XCTFail("not listening") }
  }

  // MARK: - Recordings with nothing in them

  func testABlipIsNeitherSentNorSaved() {
    flow.start()
    mics[0].heard = 0.04
    mics[0].goLive()
    flow.stop()

    XCTAssertEqual(ends.map(\.outcome), [.nothingHeard(isSaved: false)])
    XCTAssertTrue(transcriber.requests.isEmpty)
    XCTAssertTrue(history.getEntries().isEmpty)
    XCTAssertTrue(recordings.all().isEmpty)
    XCTAssertFalse(exists(mics[0].url))
  }

  func testAMutedMicIsCalledOut() {
    flow.start()
    mics[0].peakDecibels = -120
    mics[0].goLive()
    flow.stop()

    XCTAssertEqual(ends.map(\.outcome), [.silentMic])
    XCTAssertTrue(transcriber.requests.isEmpty)
  }

  func testAnEmptyAnswerIsNotText() {
    let mic = dictate(heard: 1)
    transcriber.answer(mic.url, .success(" "))
    waitForEnds(1)

    XCTAssertEqual(ends[0].outcome, .nothingHeard(isSaved: false))
    XCTAssertTrue(history.getEntries().isEmpty)
    XCTAssertTrue(recordings.all().isEmpty)
  }

  func testAnEmptyAnswerToALongRecordingKeepsTheAudio() {
    let mic = dictate(heard: 40)
    transcriber.answer(mic.url, .success(""))
    waitForEnds(1)

    XCTAssertEqual(ends[0].outcome, .nothingHeard(isSaved: true))
    XCTAssertEqual(recordings.all().map(\.path), [mic.url.path])
  }

  func testStoppingBeforeTheMicIsLiveSendsNothing() {
    flow.start()
    flow.stop()

    XCTAssertEqual(ends.map(\.outcome), [.cancelled(canUndo: false)])
    XCTAssertTrue(mics[0].isCancelled)
    // The mic comes on after all. Nobody is waiting for it any more.
    mics[0].goLive()
    XCTAssertFalse(flow.isRecording)
    XCTAssertEqual(ends.count, 1)
  }

  // MARK: - Failures

  func testAFailureKeepsTheRecordingAndARetryDeliversIt() {
    let mic = dictate(heard: 265)
    transcriber.answer(mic.url, .failure(TranscriptionError.offline))
    waitForEnds(1)
    XCTAssertEqual(ends[0].outcome, .failed("You’re offline", isSaved: true))
    let saved = recordings.all()
    XCTAssertEqual(saved.map(\.duration), [265])
    XCTAssertEqual(saved.first?.reason, "You’re offline")

    // Blips used to push a real recording out of the retry slot.
    for _ in 0..<3 {
      flow.start()
      mics[mics.count - 1].heard = 0.04
      mics[mics.count - 1].goLive()
      flow.stop()
    }
    XCTAssertEqual(recordings.all(), saved)

    flow.retry(saved[0])
    waitUntil("the retry") { transcriber.requests.count == 2 }
    transcriber.answer(mic.url, .success("Four minutes of talking."))
    waitForEnds(5)
    XCTAssertEqual(ends[4].outcome, .text("Four minutes of talking."))
    // Only then does the recording leave the ones to retry.
    waitUntil("the text to be safe") { recordings.last?.duration == 265 }
    XCTAssertTrue(recordings.all().isEmpty)
    XCTAssertFalse(exists(mic.url))
  }

  func testAMicThatFailsToStartSaysSo() {
    flow.start()
    mics[0].fail(AudioRecorderError.microphoneDidNotStart)
    XCTAssertEqual(ends.map(\.outcome), [.failed("The microphone didn’t start", isSaved: false)])
    XCTAssertFalse(flow.isRecording)
  }

  /// Core Audio's own errors read "The operation couldn’t be completed. (… 561145187.)".
  func testASystemErrorIsPutIntoWords() {
    flow.start()
    mics[0].fail(NSError(domain: "com.apple.coreaudio.avfaudio", code: 561_145_187))
    XCTAssertEqual(ends.map(\.outcome), [.failed("The microphone didn’t start", isSaved: false)])
  }

  func testAnUnpluggedMicStillTranscribesWhatWasSaid() {
    flow.start()
    mics[0].goLive()
    mics[0].unplug()
    waitUntil("the request") { transcriber.requests.count == 1 }
    XCTAssertTrue(events.contains(.notice("The microphone stopped")))
    transcriber.answer(mics[0].url, .success("Half a sentence"))
    waitForEnds(1)
    XCTAssertEqual(ends[0].outcome, .text("Half a sentence"))
  }

  // MARK: - Overlapping dictations

  func testAnEarlierResultLeavesTheRunningRecordingAlone() {
    let first = dictate()
    flow.start()
    mics[1].goLive()

    transcriber.answer(first.url, .success("First"))
    waitForEnds(1)
    // It used to hide the indicator of the recording that was still running.
    XCTAssertEqual(
      ends[0], DictationEnd(outcome: .text("First"), hasIndicator: false, isNewestText: true))
    XCTAssertTrue(flow.isRecording)

    flow.stop()
    waitUntil("the second request") { transcriber.requests.count == 2 }
    transcriber.answer(mics[1].url, .success("Second"))
    waitForEnds(2)
    XCTAssertEqual(
      ends[1], DictationEnd(outcome: .text("Second"), hasIndicator: true, isNewestText: true))
  }

  func testALateAnswerDoesNotReplaceNewerText() {
    let first = dictate(heard: 200)
    let second = dictate(heard: 2)
    transcriber.answer(second.url, .success("Second"))
    waitForEnds(1)
    transcriber.answer(first.url, .success("First"))
    waitForEnds(2)

    XCTAssertTrue(ends[0].isNewestText)
    XCTAssertFalse(ends[1].isNewestText)
    XCTAssertEqual(Set(history.getEntries().map(\.text)), ["First", "Second"])
  }

  // MARK: - Cancelling

  func testCancellingAShortRecordingDeletesIt() {
    flow.start()
    mics[0].goLive()
    flow.cancel()
    XCTAssertEqual(ends.map(\.outcome), [.cancelled(canUndo: false)])
    XCTAssertTrue(mics[0].isCancelled)
    XCTAssertNil(recordings.discarded)
  }

  func testCancellingATranscriptionKeepsTheRecording() {
    let mic = dictate()
    flow.cancelTranscription()
    waitForEnds(1)
    XCTAssertEqual(ends[0].outcome, .transcriptionCancelled)
    XCTAssertEqual(recordings.all().map(\.path), [mic.url.path])
  }

  /// Esc pressed while the file was still being closed did nothing, and the text that the
  /// user had cancelled arrived.
  func testCancellingBeforeTheFileIsClosedSendsNothing() {
    flow.start()
    mics[0].closesLater = true
    mics[0].goLive()
    flow.stop()
    flow.cancelTranscription()
    XCTAssertTrue(ends.isEmpty)
    mics[0].finishClosing()

    XCTAssertEqual(ends.map(\.outcome), [.transcriptionCancelled])
    XCTAssertTrue(transcriber.requests.isEmpty)
    XCTAssertEqual(recordings.all().map(\.path), [mics[0].url.path])
    XCTAssertFalse(flow.isTranscribing)
  }

  /// The answer is on its way to main when Esc is pressed.
  func testCancellingAsTheAnswerArrivesStillCancels() {
    let mic = dictate()
    transcriber.answer(mic.url, .success("Hello"))
    // Lets the answer leave the task without running main.
    Thread.sleep(forTimeInterval: 0.05)
    flow.cancelTranscription()
    waitForEnds(1)
    XCTAssertEqual(ends[0].outcome, .transcriptionCancelled)
    XCTAssertTrue(history.getEntries().isEmpty)
    XCTAssertEqual(recordings.all().map(\.path), [mic.url.path])
  }

  func testCancellingTwiceReachesTheEarlierTranscriptionToo() {
    dictate()
    dictate()
    flow.cancelTranscription()
    flow.cancelTranscription()
    waitForEnds(2)
    XCTAssertEqual(ends.map(\.outcome), [.transcriptionCancelled, .transcriptionCancelled])
  }

  func testAMicThatNeverClosesIsGivenUpOnAndItsFileKept() {
    flow = makeFlow(closeTimeout: 0.05)
    flow.start()
    mics[0].closesLater = true
    mics[0].goLive()
    flow.stop()
    waitForEnds(1)
    XCTAssertEqual(ends[0].outcome, .failed("The microphone got stuck", isSaved: false))
    XCTAssertFalse(flow.isTranscribing)

    mics[0].finishClosing()
    XCTAssertEqual(recordings.all().map(\.path), [mics[0].url.path])
    XCTAssertEqual(ends.count, 1)
  }

  func testQuittingWhileTheFileIsStillBeingClosedLeavesItForNextLaunch() {
    flow.start()
    mics[0].closesLater = true
    mics[0].goLive()
    flow.stop()
    flow.closeForQuit()
    XCTAssertTrue(mics[0].isClosedForQuit)
  }

  func testQuittingMidRecordingLeavesTheFileForNextLaunch() {
    flow.start()
    mics[0].goLive()
    flow.closeForQuit()
    XCTAssertTrue(exists(mics[0].url))
  }
}
