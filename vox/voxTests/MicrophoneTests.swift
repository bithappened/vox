import AVFoundation
import XCTest

@testable import vox

/// Opens the real microphone, so it runs only when asked:
///   VOX_MIC_TEST=1 swift test --filter MicrophoneTests
/// It records under a second to a temp file, looks at the numbers and deletes it.
final class MicrophoneTests: XCTestCase {
  func testTheMicStartsWithoutBlockingMain() throws {
    try XCTSkipIf(ProcessInfo.processInfo.environment["VOX_MIC_TEST"] == nil, "set VOX_MIC_TEST=1")
    // Never put a permission dialog on somebody's screen from a test.
    try XCTSkipUnless(
      AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, "no microphone permission")

    let sandbox = Sandbox()
    defer { sandbox.remove() }
    try FileManager.default.createDirectory(at: sandbox.directory, withIntermediateDirectories: true)
    let recorder = AudioRecorder(writingTo: sandbox.directory.appendingPathComponent("mic.aac"))
    var levels = 0
    recorder.onLevel = { _ in levels += 1 }

    let pressed = Date()
    var liveAfter: TimeInterval?
    recorder.start { result in
      if case .failure(let error) = result { XCTFail("\(error)") }
      liveAfter = Date().timeIntervalSince(pressed)
    }
    let blockedMain = Date().timeIntervalSince(pressed)
    waitUntil("the mic", timeout: 8) { liveAfter != nil }
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))

    var captured: CapturedAudio?
    recorder.stop { captured = try? $0.get() }
    waitUntil("the file") { captured != nil }
    let audio = try XCTUnwrap(captured)
    print(String(
      format: "MIC %@: main blocked %.1f ms, live after %.0f ms, %.2f s of audio, peak %.0f dB, %d levels",
      AVCaptureDevice.default(for: .audio)?.localizedName ?? "?", blockedMain * 1000,
      (liveAfter ?? 0) * 1000, audio.duration, audio.peakDecibels, levels))
    XCTAssertLessThan(blockedMain, 0.02)
    XCTAssertGreaterThan(audio.duration, 0.5)
    XCTAssertGreaterThan(levels, 10)
  }
}
