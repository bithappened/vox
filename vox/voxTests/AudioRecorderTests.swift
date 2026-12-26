import Foundation
import XCTest

@testable import vox

/// The recorder with a sound file that breaks when the test says so. Opens no mic.
final class AudioRecorderTests: XCTestCase {
  private var sandbox: Sandbox!
  private var url: URL!
  private var file: BreakableFile!

  override func setUp() {
    super.setUp()
    sandbox = Sandbox()
    url = sandbox.recordings.appendingPathComponent("take.aac")
    file = BreakableFile(url: url)
  }

  override func tearDown() {
    sandbox.remove()
    super.tearDown()
  }

  private func makeRecorder(isAllowed: Bool = true) -> AudioRecorder {
    let file = file!
    return AudioRecorder(
      writingTo: url, askForAccess: { $0(isAllowed) }, open: { _ in file }, silenceTimeout: 0.3,
      closeTimeout: 0.3)
  }

  private func start(_ recorder: AudioRecorder) {
    var isLive = false
    recorder.start { result in isLive = (try? result.get()) != nil }
    waitUntil("the mic") { isLive }
  }

  func testIsLiveOnlyOnceSoundArrives() {
    file.isSilentlyStarting = true
    let recorder = makeRecorder()
    var isLive = false
    recorder.start { _ in isLive = true }
    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    XCTAssertFalse(isLive)
    file.isSilentlyStarting = false
    waitUntil("the mic") { isLive }
    recorder.cancel()
  }

  func testWithoutPermissionNothingIsOpened() {
    let recorder = makeRecorder(isAllowed: false)
    var failure: Error?
    recorder.start { if case .failure(let error) = $0 { failure = error } }
    waitUntil("the answer") { failure != nil }
    XCTAssertEqual(failure as? AudioRecorderError, .microphoneAccessDenied)
    XCTAssertFalse(file.isRecording)
  }

  func testAMicThatBreaksHandsOverWhatItHeard() throws {
    let recorder = makeRecorder()
    var result: Result<CapturedAudio, Error>?
    recorder.onInterruption = { result = $0 }
    start(recorder)
    file.breakDown()
    waitUntil("the news") { result != nil }
    XCTAssertGreaterThan(try XCTUnwrap(result).get().duration, 0.5)
  }

  /// The mic breaks, and while the recorder closes the file the user presses Return. That
  /// second stop found no recorder, said "Nothing was recorded", and the file was deleted.
  func testStoppingWhileABrokenMicClosesItsFileStillGetsTheRecording() throws {
    let recorder = makeRecorder()
    recorder.onInterruption = { _ in }
    start(recorder)
    file.closingTime = 0.15
    file.breakDown()
    waitUntil("the file to be closing") { file.isClosing }
    var result: Result<CapturedAudio, Error>?
    recorder.stop { result = $0 }
    waitUntil("the recording") { result != nil }
    XCTAssertGreaterThan(try XCTUnwrap(result).get().duration, 0.5)
    XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
  }

  /// The audio system hangs in the middle of a sentence. vox went on showing "recording".
  func testAnAudioSystemThatHangsHandsOverWhatIsOnDisk() throws {
    let recorder = makeRecorder()
    var results: [Result<CapturedAudio, Error>] = []
    recorder.onInterruption = { results.append($0) }
    start(recorder)
    try Sandbox.writeTone(to: url, seconds: 1.5)
    file.hangs = true
    waitUntil("the news", timeout: 3) { !results.isEmpty }
    XCTAssertEqual(try results[0].get().duration, 1.5, accuracy: 0.1)

    // It recovers, and the mic goes off.
    file.hangs = false
    waitUntil("the mic to go off") { file.isClosed }
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    XCTAssertEqual(results.count, 1)
  }

  func testAFileThatNeverClosesIsTakenAsItIs() throws {
    let recorder = makeRecorder()
    start(recorder)
    try Sandbox.writeTone(to: url, seconds: 1.5)
    file.closingTime = 1
    var results: [Result<CapturedAudio, Error>] = []
    recorder.stop { results.append($0) }
    waitUntil("the recording", timeout: 0.9) { !results.isEmpty }
    XCTAssertEqual(try results[0].get().duration, 1.5, accuracy: 0.1)
    waitUntil("the file to close") { file.isClosed }
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    XCTAssertEqual(results.count, 1)
  }

  /// Something else kept vox busy, for example a dialog. The mic is fine.
  func testABusyMainThreadIsNotAHang() {
    let recorder = makeRecorder()
    var isInterrupted = false
    recorder.onInterruption = { _ in isInterrupted = true }
    start(recorder)
    Thread.sleep(forTimeInterval: 0.6)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    XCTAssertFalse(isInterrupted)
    recorder.cancel()
  }

  /// On a full disk the file can't be read back. It counted as empty and was deleted.
  func testAFileThatCannotBeReadIsNotCalledEmpty() throws {
    file.leavesGarbage = true
    let recorder = makeRecorder()
    start(recorder)
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    var result: Result<CapturedAudio, Error>?
    recorder.stop { result = $0 }
    waitUntil("the recording") { result != nil }
    let audio = try XCTUnwrap(result).get()
    XCTAssertFalse(audio.isTooShort || audio.isSilent)
  }

  func testStoppingBeforeAnythingWasOpened() {
    var result: Result<CapturedAudio, Error>?
    makeRecorder().stop { result = $0 }
    waitUntil("the answer") { result != nil }
    XCTAssertThrowsError(try result?.get())
  }

  func testCancellingDeletesTheFile() {
    let recorder = makeRecorder()
    start(recorder)
    recorder.cancel()
    waitUntil("the file to go") { file.isClosed && !FileManager.default.fileExists(atPath: url.path) }
  }
}

/// Writes 0.8 s of sound when it is closed.
private final class BreakableFile: SoundFileWriting {
  private let url: URL
  private let lock = NSLock()
  private var began: Date?
  private var isBroken = false
  private var closing = false
  private var closed = false
  private var hanging = false
  /// Read by the recorder's queue only.
  var isSilentlyStarting = false
  var closingTime: TimeInterval = 0
  var leavesGarbage = false
  var isMeteringEnabled = false

  init(url: URL) { self.url = url }

  private func locked<Value>(_ body: () -> Value) -> Value {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }

  var isClosing: Bool { locked { closing } }
  var isClosed: Bool { locked { closed } }
  var isRecording: Bool { locked { began != nil && !isBroken } }
  var currentTime: TimeInterval {
    isSilentlyStarting ? 0 : locked { began.map { Date().timeIntervalSince($0) } ?? 0 }
  }

  /// Makes every call wait until it is false again.
  var hangs: Bool {
    get { locked { hanging } }
    set { locked { hanging = newValue } }
  }

  func breakDown() { locked { isBroken = true } }

  func record() -> Bool {
    locked { began = Date() }
    return true
  }

  func stop() {
    locked { closing = true }
    Thread.sleep(forTimeInterval: closingTime)
    if leavesGarbage {
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? Data("garbage".utf8).write(to: url)
    } else {
      _ = try? Sandbox.writeTone(to: url, seconds: 0.8)
    }
    locked { closed = true }
  }

  func updateMeters() { while hangs { Thread.sleep(forTimeInterval: 0.01) } }
  func averagePower(forChannel channelNumber: Int) -> Float { -20 }
  func peakPower(forChannel channelNumber: Int) -> Float { -10 }
}
