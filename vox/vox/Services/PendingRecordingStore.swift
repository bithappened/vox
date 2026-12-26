import Foundation

/// A recording that has no transcript yet, kept so the user can try again
/// instead of losing their words.
struct PendingRecording: Codable, Equatable {
  let path: String
  let recordedAt: Date
  let duration: TimeInterval?
  /// What went wrong, in words the menu can show. Records written before this
  /// field existed don't have it.
  var reason: String?

  var url: URL { URL(fileURLWithPath: path) }
}

/// Owns the folder recordings are written to, and the list of those that still
/// need a transcript.
///
/// vox records straight into this folder, so a recording is already safe if the
/// app quits before it is transcribed: `adoptOrphans` finds it at the next
/// launch. Main thread only.
///
/// Both stores are injectable so tests run against a temp directory and an
/// isolated UserDefaults suite (mirrors `SettingsManager`).
final class PendingRecordingStore {
  static let shared = PendingRecordingStore()

  /// Far more than anyone collects before they notice, because past this the oldest are
  /// deleted. Most recordings are smaller than 1 MB.
  static let maxKept = 300

  private let defaults: UserDefaults
  /// Where recordings are, unless they were cancelled.
  let directory: URL
  private let cancelledDirectory: URL
  private let lastDirectory: URL
  private let listKey = "vox_pending_recordings"
  /// Versions that kept only one recording stored it here.
  private let legacyKey = "vox_pending_recording"
  private let lastKey = "vox_last_recording"

  /// The last cancelled recording. It is deleted rather than kept for good,
  /// because cancelling means the user didn't want it.
  private(set) var discarded: PendingRecording?
  private var discardExpiry: DispatchWorkItem?
  private let discardLifetime: TimeInterval

  init(
    defaults: UserDefaults = .standard, directory: URL? = nil, discardLifetime: TimeInterval = 600
  ) {
    self.defaults = defaults
    let folder = directory ?? Self.defaultDirectory()
    self.directory = folder
    cancelledDirectory = folder.deletingLastPathComponent().appendingPathComponent("cancelled", isDirectory: true)
    lastDirectory = folder.deletingLastPathComponent().appendingPathComponent("last", isDirectory: true)
    self.discardLifetime = discardLifetime
  }

  private static func defaultDirectory() -> URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("vox/pending", isDirectory: true)
  }

  // MARK: - Recordings waiting for a transcript

  /// Where the next recording should be written.
  func newRecordingURL() throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory.appendingPathComponent("recording_\(UUID().uuidString).aac")
  }

  /// Newest first. Leaves out any whose file has been deleted.
  func all() -> [PendingRecording] {
    load().filter { FileManager.default.fileExists(atPath: $0.path) }
  }

  /// Remembers a recording that didn't get a transcript. Keeping the same file
  /// again, after a retry that failed too, replaces its record.
  @discardableResult
  func keep(audioURL: URL, duration: TimeInterval?, reason: String?, recordedAt: Date = Date())
    -> PendingRecording {
    let earlier = all()
    let recording = PendingRecording(
      path: audioURL.path,
      recordedAt: earlier.first { $0.path == audioURL.path }?.recordedAt ?? recordedAt,
      duration: duration,
      reason: reason)
    let list = (earlier.filter { $0.path != audioURL.path } + [recording])
      .sorted { $0.recordedAt > $1.recordedAt }
    list.dropFirst(Self.maxKept).forEach { deleteFile($0.url) }
    save(Array(list.prefix(Self.maxKept)))
    return recording
  }

  /// Forgets a recording and deletes its file, because it holds nothing.
  func remove(_ url: URL) {
    save(load().filter { $0.path != url.path })
    deleteFile(url)
  }

  func removeAll() {
    load().forEach { deleteFile($0.url) }
    save([])
  }

  /// Finds recordings that were never transcribed because vox quit or crashed first, also
  /// in the middle of a sentence, and brings over the single record that older versions
  /// kept. Call once at launch, before anything is recording.
  func adoptOrphans() {
    // Cancelled recordings are deleted after a few minutes. Those that vox didn't live to
    // delete go now.
    try? FileManager.default.removeItem(at: cancelledDirectory)

    let legacy = defaults.data(forKey: legacyKey)
      .flatMap { try? JSONDecoder().decode(PendingRecording.self, from: $0) }
    defaults.removeObject(forKey: legacyKey)

    let known = Set(load().map(\.path))
    // Names, not URLs: listing a folder resolves symlinks, and the same file would
    // then have a path that `known` doesn't recognize.
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    for file in names.map(directory.appendingPathComponent)
    where ["aac", "m4a"].contains(file.pathExtension) && !known.contains(file.path) {
      let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate) ?? Date()
      guard let duration = AudioFile.duration(of: file) else {
        // Cut off before its first sound, or by an older version, whose files can't be
        // opened unless they were closed.
        if Date().timeIntervalSince(modified) > 86_400 { deleteFile(file) }
        continue
      }
      guard duration >= CapturedAudio.minimumDuration else {
        deleteFile(file)
        continue
      }
      keep(
        audioURL: file, duration: duration,
        reason: legacy?.path == file.path ? nil : "vox quit before this was transcribed",
        recordedAt: modified)
    }
  }

  // MARK: - The last recording

  /// The recording whose text came last. OpenAI sometimes answers with only a part of what
  /// was said, and nothing but the user's eye can tell. There is only ever this one.
  var last: PendingRecording? {
    defaults.data(forKey: lastKey)
      .flatMap { try? JSONDecoder().decode(PendingRecording.self, from: $0) }
      .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
  }

  /// Sets a transcribed recording aside in place of the one before it.
  func keepAsLast(_ url: URL, duration: TimeInterval) {
    save(load().filter { $0.path != url.path })
    let files = FileManager.default
    let destination = lastDirectory.appendingPathComponent(url.lastPathComponent)
    let recordedAt = (try? files.attributesOfItem(atPath: url.path))?[.creationDate] as? Date
    removeLast()
    do {
      try files.createDirectory(at: lastDirectory, withIntermediateDirectories: true)
      try files.moveItem(at: url, to: destination)
    } catch {
      // Its text is safe, so it may go.
      deleteFile(url)
      return
    }
    let recording = PendingRecording(path: destination.path, recordedAt: recordedAt ?? Date(), duration: duration)
    defaults.set(try? JSONEncoder().encode(recording), forKey: lastKey)
  }

  /// Hands the last recording back, in the folder where recordings live. There it is as
  /// safe as a new one while it is transcribed again.
  func reclaimLast() -> PendingRecording? {
    guard let recording = last, let destination = try? newRecordingURL().deletingLastPathComponent()
      .appendingPathComponent(recording.url.lastPathComponent),
      (try? FileManager.default.moveItem(at: recording.url, to: destination)) != nil
    else { return nil }
    defaults.removeObject(forKey: lastKey)
    return PendingRecording(
      path: destination.path, recordedAt: recording.recordedAt, duration: recording.duration)
  }

  /// Deletes the whole folder, so that nothing stays behind that isn't on record.
  func removeLast() {
    try? FileManager.default.removeItem(at: lastDirectory)
    defaults.removeObject(forKey: lastKey)
  }

  // MARK: - Undoing a cancel

  /// Sets a cancelled recording aside for a few minutes, so an Esc meant for
  /// another app doesn't destroy a long dictation.
  func discard(audioURL: URL, duration: TimeInterval) {
    purgeDiscarded()
    let destination = cancelledDirectory.appendingPathComponent(audioURL.lastPathComponent)
    do {
      try FileManager.default.createDirectory(at: cancelledDirectory, withIntermediateDirectories: true)
      try FileManager.default.moveItem(at: audioURL, to: destination)
    } catch {
      deleteFile(audioURL)
      return
    }
    discarded = PendingRecording(path: destination.path, recordedAt: Date(), duration: duration)
    let expiry = DispatchWorkItem { [weak self] in self?.purgeDiscarded() }
    discardExpiry = expiry
    DispatchQueue.main.asyncAfter(deadline: .now() + discardLifetime, execute: expiry)
  }

  /// Hands the cancelled recording back, in the folder where recordings live.
  func restoreDiscarded() -> PendingRecording? {
    guard let recording = discarded, let folder = try? newRecordingURL().deletingLastPathComponent() else {
      return nil
    }
    let destination = folder.appendingPathComponent(recording.url.lastPathComponent)
    discardExpiry?.cancel()
    discarded = nil
    guard (try? FileManager.default.moveItem(at: recording.url, to: destination)) != nil else {
      return nil
    }
    return PendingRecording(
      path: destination.path, recordedAt: recording.recordedAt, duration: recording.duration)
  }

  func purgeDiscarded() {
    discardExpiry?.cancel()
    discardExpiry = nil
    if let discarded { deleteFile(discarded.url) }
    discarded = nil
  }

  // MARK: - Storage

  private func load() -> [PendingRecording] {
    guard let data = defaults.data(forKey: listKey) else { return [] }
    return (try? JSONDecoder().decode([PendingRecording].self, from: data)) ?? []
  }

  private func save(_ recordings: [PendingRecording]) {
    if let data = try? JSONEncoder().encode(recordings) {
      defaults.set(data, forKey: listKey)
    }
  }

  private func deleteFile(_ url: URL) {
    try? FileManager.default.removeItem(at: url)
  }
}
