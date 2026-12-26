import Foundation

/// Runs one upload and gives up when it is stuck.
///
/// URLSession has a single idle timeout. That is a poor fit here: an upload that
/// makes no progress for ten seconds is dead, while a server that is silent for
/// ten seconds after a long recording is only working. This tells the two apart.
final class UploadWatchdog: NSObject, URLSessionTaskDelegate {
  private let lock = NSLock()
  private var lastProgress = Date()
  private var isUploaded = false
  private let uploadStall: TimeInterval
  private let answerWithin: TimeInterval

  private init(uploadStall: TimeInterval, answerWithin: TimeInterval) {
    self.uploadStall = uploadStall
    self.answerWithin = answerWithin
  }

  static func run(
    _ request: URLRequest, body: Data, on session: URLSession,
    uploadStall: TimeInterval, answerWithin: TimeInterval
  ) async throws -> (Data, URLResponse) {
    let watchdog = UploadWatchdog(uploadStall: uploadStall, answerWithin: answerWithin)
    return try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
      group.addTask { try await session.upload(for: request, from: body, delegate: watchdog) }
      group.addTask {
        while !watchdog.isStuck {
          try await Task.sleep(nanoseconds: 200_000_000)
        }
        throw AttemptFailure(stalled: ())
      }
      defer { group.cancelAll() }
      guard let first = try await group.next() else { throw CancellationError() }
      return first
    }
  }

  private var isStuck: Bool {
    lock.lock()
    defer { lock.unlock() }
    return Date().timeIntervalSince(lastProgress) > (isUploaded ? answerWithin : uploadStall)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
    totalBytesSent: Int64, totalBytesExpectedToSend: Int64
  ) {
    lock.lock()
    lastProgress = Date()
    isUploaded = totalBytesSent >= totalBytesExpectedToSend
    lock.unlock()
  }
}
