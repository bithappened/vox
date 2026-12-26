import AVFoundation
import AppKit
import XCTest

@testable import vox

/// A folder and a UserDefaults suite of the test's own, removed afterwards, so
/// no test can touch the user's recordings, history or settings.
final class Sandbox {
  let directory: URL
  let defaults: UserDefaults
  let log: EventLog

  init(_ name: String = #function) {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("vox-tests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // A path as the name keeps the file in here. By another name it would stay behind in
    // ~/Library/Preferences, one for every test.
    // swiftlint:disable:next force_unwrapping
    defaults = UserDefaults(suiteName: directory.appendingPathComponent("defaults").path)!
    log = EventLog(directory: directory.appendingPathComponent("log"))
  }

  func remove() {
    try? FileManager.default.removeItem(at: directory)
  }

  var recordings: URL { directory.appendingPathComponent("pending") }

  /// Writes a real, readable .m4a or .aac file with a tone in it.
  @discardableResult
  static func writeTone(to url: URL, seconds: Double, amplitude: Float = 0.3) throws -> URL {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let settings: [String: Any] = [
      AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 48_000.0, AVNumberOfChannelsKey: 1
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    let frames = AVAudioFrameCount(seconds * 48_000)
    let buffer = try XCTUnwrap(
      AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: max(1, frames)))
    buffer.frameLength = frames
    let samples = try XCTUnwrap(buffer.floatChannelData)[0]
    for index in 0..<Int(frames) {
      samples[index] = amplitude * sin(2 * .pi * 440 * Float(index) / 48_000)
    }
    try file.write(from: buffer)
    return url
  }
}

/// A microphone that does what the test says.
final class FakeMic: AudioCapturing {
  var onLevel: ((Float) -> Void)?
  var onInterruption: ((Result<CapturedAudio, Error>) -> Void)?

  let url: URL
  var heard: TimeInterval = 2
  var peakDecibels: Float = -12
  /// Makes `stop` wait for `finishClosing`. A real file takes a moment to close, and a lot
  /// can happen in that moment.
  var closesLater = false
  private(set) var isCancelled = false
  private(set) var isClosedForQuit = false
  private var closing: ((Result<CapturedAudio, Error>) -> Void)?
  private var startCompletion: ((Result<Void, Error>) -> Void)?

  init(url: URL) { self.url = url }

  func start(completion: @escaping (Result<Void, Error>) -> Void) { startCompletion = completion }

  func goLive() { startCompletion?(.success(())) }
  func fail(_ error: Error) { startCompletion?(.failure(error)) }

  var captured: CapturedAudio {
    CapturedAudio(url: url, duration: heard, peakDecibels: peakDecibels)
  }

  private func writeFile() {
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? Data("audio".utf8).write(to: url)
  }

  func stop(completion: @escaping (Result<CapturedAudio, Error>) -> Void) {
    writeFile()
    if closesLater { closing = completion } else { completion(.success(captured)) }
  }

  func finishClosing() {
    closing?(.success(captured))
    closing = nil
  }

  func unplug() {
    writeFile()
    onInterruption?(.success(captured))
  }

  func cancel() { isCancelled = true }

  func closeNow() {
    writeFile()
    isClosedForQuit = true
  }
}

/// Answers each transcription when the test says so.
final class FakeTranscriber: Transcribing, @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: [URL: CheckedContinuation<String, Error>] = [:]
  private var order: [URL] = []

  var requests: [URL] {
    lock.lock()
    defer { lock.unlock() }
    return order
  }

  /// Requests that still wait for their answer, in a fixed order.
  var unanswered: [URL] {
    lock.lock()
    defer { lock.unlock() }
    return waiting.keys.sorted { $0.path < $1.path }
  }

  func transcribe(_ audio: URL, duration: TimeInterval) async throws -> String {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        lock.lock()
        waiting[audio] = continuation
        order.append(audio)
        lock.unlock()
      }
    } onCancel: {
      answer(audio, .failure(TranscriptionError.cancelled))
    }
  }

  func answer(_ audio: URL, _ result: Result<String, Error>) {
    lock.lock()
    let continuation = waiting.removeValue(forKey: audio)
    lock.unlock()
    continuation?.resume(with: result)
  }
}

extension XCTestCase {
  /// Runs the main loop until the condition holds, or fails after two seconds.
  func waitUntil(
    _ what: String, timeout: TimeInterval = 2, file: StaticString = #filePath, line: UInt = #line,
    _ condition: () -> Bool
  ) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
      guard Date() < deadline else {
        XCTFail("Timed out waiting for \(what)", file: file, line: line)
        return
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
  }
}

/// A grid of labeled pictures over a dark or a light page, for judging by eye.
final class ContactSheet {
  private let context: CGContext
  private let cell: CGSize
  private let columns: Int
  private let rows: Int
  private let isDark: Bool

  init(cell: CGSize, columns: Int, count: Int, isDark: Bool) throws {
    self.cell = cell
    self.columns = columns
    self.isDark = isDark
    rows = (count + columns - 1) / columns
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    context = try XCTUnwrap(CGContext(
      data: nil, width: Int(cell.width) * columns, height: Int(cell.height) * rows,
      bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: isDark ? 0.10 : 0.965, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
  }

  func add(_ picture: CGImage, _ label: String, at index: Int) {
    let origin = CGPoint(
      x: CGFloat(index % columns) * cell.width, y: CGFloat(rows - 1 - index / columns) * cell.height)
    context.draw(picture, in: CGRect(origin: origin, size: cell))
    let text = NSAttributedString(
      string: label,
      attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: isDark ? NSColor.white : .black])
    context.textPosition = CGPoint(x: origin.x + 10, y: origin.y + 10)
    CTLineDraw(CTLineCreateWithAttributedString(text), context)
  }

  func write(to url: URL) throws {
    let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
  }
}
