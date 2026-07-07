import Foundation

/// A recording whose transcription failed (or was cancelled) and is being kept
/// so the user can retry instead of losing their words.
struct PendingRecording: Codable, Equatable {
  let path: String
  let recordedAt: Date
  let duration: TimeInterval?

  var url: URL { URL(fileURLWithPath: path) }
}

/// Preserves the most recent failed recording in Application Support so it
/// survives relaunches. Only the newest few audio files are kept, so failures
/// can't accumulate unbounded data.
///
/// Both stores are injectable so tests run against a temp directory and an
/// isolated UserDefaults suite (mirrors `SettingsManager`).
final class PendingRecordingStore {
  static let shared = PendingRecordingStore()

  private let defaults: UserDefaults
  private let directory: URL
  private let pendingKey = "vox_pending_recording"
  private let maxKeptFiles = 3

  init(defaults: UserDefaults = .standard, directory: URL? = nil) {
    self.defaults = defaults
    self.directory = directory ?? Self.defaultDirectory()
  }

  private static func defaultDirectory() -> URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("vox/pending", isDirectory: true)
  }

  /// Moves a failed recording into the pending directory and remembers it as
  /// the retry candidate. If the file already lives there (a retry that failed
  /// again), the record is refreshed without touching the file.
  @discardableResult
  func keep(audioURL: URL, duration: TimeInterval?) -> PendingRecording? {
    let alreadyPending = audioURL.deletingLastPathComponent().standardizedFileURL.path
      == directory.standardizedFileURL.path
    if alreadyPending {
      let pending = PendingRecording(path: audioURL.path, recordedAt: Date(), duration: duration)
      save(pending)
      return pending
    }

    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = directory.appendingPathComponent(audioURL.lastPathComponent)
      try? FileManager.default.removeItem(at: destination)
      try FileManager.default.moveItem(at: audioURL, to: destination)
      let pending = PendingRecording(
        path: destination.path, recordedAt: Date(), duration: duration)
      save(pending)
      pruneOldFiles()
      return pending
    } catch {
      debugLog("Failed to keep pending recording: \(error)")
      return nil
    }
  }

  /// The current retry candidate, or nil if none exists or its file vanished.
  func current() -> PendingRecording? {
    guard let data = defaults.data(forKey: pendingKey),
      let pending = try? JSONDecoder().decode(PendingRecording.self, from: data)
    else { return nil }
    guard FileManager.default.fileExists(atPath: pending.path) else {
      defaults.removeObject(forKey: pendingKey)
      return nil
    }
    return pending
  }

  /// Forgets the retry candidate and deletes its audio file. Called after a
  /// successful retry (where the transcribe flow may already have removed the
  /// file — that's fine).
  func clear() {
    if let data = defaults.data(forKey: pendingKey),
      let pending = try? JSONDecoder().decode(PendingRecording.self, from: data) {
      try? FileManager.default.removeItem(at: pending.url)
    }
    defaults.removeObject(forKey: pendingKey)
  }

  private func save(_ pending: PendingRecording) {
    if let data = try? JSONEncoder().encode(pending) {
      defaults.set(data, forKey: pendingKey)
    }
  }

  private func pruneOldFiles() {
    let fileManager = FileManager.default
    guard
      let files = try? fileManager.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return }
    let newestFirst = files.sorted { lhs, rhs in
      let lhsDate =
        (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        ?? .distantPast
      let rhsDate =
        (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        ?? .distantPast
      return lhsDate > rhsDate
    }
    for stale in newestFirst.dropFirst(maxKeptFiles) {
      try? fileManager.removeItem(at: stale)
    }
  }
}
