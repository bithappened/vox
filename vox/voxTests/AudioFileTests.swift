import AVFoundation
import XCTest

@testable import vox

/// Reading a recording, and getting it ready for OpenAI.
final class AudioFileTests: XCTestCase {
  private var sandbox: Sandbox!

  override func setUp() {
    super.setUp()
    sandbox = Sandbox()
  }

  override func tearDown() {
    sandbox.remove()
    super.tearDown()
  }

  private func samples(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let buffer = try XCTUnwrap(
      AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: try XCTUnwrap(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))
  }

  private func packaged(_ url: URL) throws -> URL {
    let result = sandbox.directory.appendingPathComponent("\(UUID().uuidString).m4a")
    try AudioFile.forUpload(url).write(to: result)
    return result
  }

  func testTheSoundIsUnchanged_AndNothingIsWasted() async throws {
    // The second one is long enough for macOS to put the index behind the sound.
    for seconds in [3.0, 300] {
      let recording = try Sandbox.writeTone(
        to: sandbox.directory.appendingPathComponent("\(seconds).aac"), seconds: seconds)
      let sent = try packaged(recording)
      let before = try samples(recording), after = try samples(sent)
      // An .m4a file says how much silence the encoder put in front, and players skip it.
      let skipped = 2112
      XCTAssertLessThan(abs(before.count - after.count), skipped + 1024)
      for index in stride(from: 0, to: min(before.count - skipped, after.count), by: 97)
      where before[index + skipped] != after[index] {
        return XCTFail("differs at \(index) of \(after.count)")
      }
      let size = try Data(contentsOf: sent).count, sound = try Data(contentsOf: recording).count
      XCTAssertLessThan(size, sound + 4_000, "\(seconds) s")
      let isPlayable = try await AVURLAsset(url: sent).load(.isPlayable)
      XCTAssertTrue(isPlayable)
    }
  }

  func testARecordingThatWasCutOff_IsSentUpToTheCut() throws {
    let url = try Sandbox.writeTone(to: sandbox.directory.appendingPathComponent("cut.aac"), seconds: 4)
    let whole = try Data(contentsOf: url)
    try whole.prefix(whole.count / 2 + 5).write(to: url)
    XCTAssertEqual(try XCTUnwrap(AudioFile.duration(of: packaged(url))), 2, accuracy: 0.8)
  }

  func testAnOldRecording_IsSentAsItIs() throws {
    let url = try Sandbox.writeTone(to: sandbox.directory.appendingPathComponent("old.m4a"), seconds: 1)
    XCTAssertEqual(try AudioFile.forUpload(url), try Data(contentsOf: url))
  }

  func testAnEmptyFile_IsAnError() throws {
    let url = sandbox.directory.appendingPathComponent("empty.aac")
    try Data().write(to: url)
    XCTAssertThrowsError(try AudioFile.forUpload(url))
  }

  func testDurationAndPeak_ComeFromTheSamples() throws {
    let loud = sandbox.directory.appendingPathComponent("loud.aac")
    try Sandbox.writeTone(to: loud, seconds: 1.5, amplitude: 0.5)
    XCTAssertEqual(try XCTUnwrap(AudioFile.duration(of: loud)), 1.5, accuracy: 0.1)
    XCTAssertEqual(try XCTUnwrap(AudioFile.peakDecibels(of: loud)), -6, accuracy: 1)

    let silent = sandbox.directory.appendingPathComponent("silent.aac")
    try Sandbox.writeTone(to: silent, seconds: 1.5, amplitude: 0)
    XCTAssertLessThan(
      try XCTUnwrap(AudioFile.peakDecibels(of: silent)), CapturedAudio.silenceDecibels)
  }

  func testAnUnreadableFile_HasNoDuration() {
    XCTAssertNil(AudioFile.duration(of: sandbox.directory.appendingPathComponent("missing.m4a")))
  }
}
