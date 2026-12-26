import AppKit
import os.log

/// A small on-disk record of what each dictation did, so "it failed" can be
/// answered afterwards. The system log drops these details within a day.
///
/// Holds timings, status codes and OpenAI request ids. Never transcript text,
/// audio or the API key.
final class EventLog {
  static let shared = EventLog()

  let fileURL: URL
  private let queue = DispatchQueue(label: "so.kubo.vox.eventlog", qos: .utility)
  private let maxBytes: Int
  private let logger = Logger(subsystem: "so.kubo.vox", category: "dictation")

  private static let timestamp: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = .current
    return formatter
  }()

  init(directory: URL? = nil, maxBytes: Int = 512 * 1024) {
    let folder = directory
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/vox")
    fileURL = folder.appendingPathComponent("vox.log")
    self.maxBytes = maxBytes
  }

  func note(_ event: String, _ fields: KeyValuePairs<String, String> = [:]) {
    let details = fields.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    logger.notice("\(event, privacy: .public) \(details, privacy: .public)")
    let now = Date()
    queue.async { self.append("\(Self.timestamp.string(from: now)) \(event) \(details)\n") }
  }

  func reveal() {
    note("log-revealed")
    queue.sync {}
    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
  }

  /// The newest lines, oldest first.
  func recentLines(_ count: Int = 200) -> String {
    queue.sync {
      guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return "" }
      return text.split(separator: "\n").suffix(count).joined(separator: "\n")
    }
  }

  private func append(_ line: String) {
    let files = FileManager.default
    try? files.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let size = (try? files.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
    if size > maxBytes {
      let previous = fileURL.deletingPathExtension().appendingPathExtension("1.log")
      try? files.removeItem(at: previous)
      try? files.moveItem(at: fileURL, to: previous)
    }
    if let handle = try? FileHandle(forWritingTo: fileURL) {
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: Data(line.utf8))
    } else {
      try? Data(line.utf8).write(to: fileURL)
    }
  }
}
