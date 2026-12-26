import Foundation

/// Represents a single transcription entry
struct TranscriptionEntry: Identifiable, Codable, Equatable {
  let id: UUID
  let text: String
  let timestamp: Date
  let language: String
  let duration: TimeInterval?

  init(text: String, language: String, duration: TimeInterval? = nil, timestamp: Date = Date()) {
    self.id = UUID()
    self.text = text
    self.timestamp = timestamp
    self.language = language
    self.duration = duration
  }

  /// Counts bytes, because History adds up the words of thousands of entries each time it
  /// is shown, and looking at every character took over half a second.
  var wordCount: Int {
    var count = 0, isInWord = false
    for byte in text.utf8 {
      let isSpace = byte == 32 || (9...13).contains(byte)
      if !isSpace, !isInWord { count += 1 }
      isInWord = !isSpace
    }
    return count
  }
}

/// Every transcript vox has made, newest first, in one JSON file.
///
/// Earlier versions kept the last 50 in UserDefaults, which a busy user fills in
/// a day. The first launch moves those over. Main thread only.
final class TranscriptionHistory {
  static let shared = TranscriptionHistory()

  static let didChange = Notification.Name("so.kubo.vox.historyDidChange")

  private let defaults: UserDefaults
  private let fileURL: URL
  private let log: EventLog
  private let legacyKey = "vox_transcription_history"
  /// Years of heavy use, and a bound on the file's size.
  private let maxEntries: Int

  private let writeQueue = DispatchQueue(label: "so.kubo.vox.history", qos: .utility)

  private lazy var entries: [TranscriptionEntry] = loadEntries()

  // Saves are numbered. Each one holds all entries, so the newest speaks for those before it.
  private var lastSave = 0
  /// Who wants to know whether a save worked, by its number. Main thread only.
  private var waiting: [(save: Int, completion: (Bool) -> Void)] = []
  private let lock = NSLock()
  private var finished = (save: 0, isSaved: true)

  init(
    defaults: UserDefaults = .standard, directory: URL? = nil, maxEntries: Int = 20_000,
    log: EventLog = .shared
  ) {
    self.defaults = defaults
    self.maxEntries = maxEntries
    self.log = log
    let folder =
      directory
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("vox", isDirectory: true)
      ?? FileManager.default.temporaryDirectory
    fileURL = folder.appendingPathComponent("entries.json")
  }

  func getEntries() -> [TranscriptionEntry] { entries }

  /// `completion` says whether the entry is safely on disk.
  func addEntry(
    text: String, language: String, duration: TimeInterval? = nil, timestamp: Date = Date(),
    completion: ((Bool) -> Void)? = nil
  ) {
    if let completion { waiting.append((lastSave + 1, completion)) }
    entries.insert(
      TranscriptionEntry(text: text, language: language, duration: duration, timestamp: timestamp), at: 0)
    if entries.count > maxEntries { entries.removeLast(entries.count - maxEntries) }
    entriesChanged()
  }

  func deleteEntry(id: UUID) {
    entries.removeAll { $0.id == id }
    entriesChanged()
  }

  /// Puts a deleted entry back where it was.
  func restore(_ entry: TranscriptionEntry) {
    guard !entries.contains(where: { $0.id == entry.id }) else { return }
    let index = entries.firstIndex { $0.timestamp < entry.timestamp } ?? entries.count
    entries.insert(entry, at: index)
    entriesChanged()
  }

  func clearHistory() {
    entries = []
    entriesChanged()
    // "Delete All" includes what could no longer be read.
    let folder = fileURL.deletingLastPathComponent()
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    for name in names where name.hasPrefix(Self.asidePrefix) {
      try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
  }

  private static let asidePrefix = "entries.unreadable-"

  // MARK: - Storage

  private func loadEntries() -> [TranscriptionEntry] {
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return migrateFromDefaults() }
    do {
      let data = try Data(contentsOf: fileURL)
      if let stored = Self.decode(data) { return stored }
      log.note("history-unreadable", ["bytes": "\(data.count)"])
    } catch {
      // It is there but can't be opened, for example after a restore from a backup.
      log.note("history-unreadable", ["error": "\((error as NSError).code)"])
    }
    // Set the file aside: starting over in place would erase it at the next save.
    let stamp = Int(Date().timeIntervalSince1970)
    let aside = fileURL.deletingLastPathComponent()
      .appendingPathComponent("\(Self.asidePrefix)\(stamp).json")
    try? FileManager.default.moveItem(at: fileURL, to: aside)
    return migrateFromDefaults()
  }

  private func migrateFromDefaults() -> [TranscriptionEntry] {
    guard let data = defaults.data(forKey: legacyKey), let legacy = Self.decode(data) else {
      return []
    }
    // The old copy goes only once the new one has been read back intact.
    if write(legacy), let check = try? Data(contentsOf: fileURL), Self.decode(check) == legacy {
      defaults.removeObject(forKey: legacyKey)
      log.note("history-moved", ["entries": "\(legacy.count)"])
    }
    return legacy
  }

  /// Reads entry by entry, so one damaged entry can't take the rest with it.
  /// Nil when the data isn't a list at all.
  private static func decode(_ data: Data) -> [TranscriptionEntry]? {
    guard let list = try? JSONDecoder().decode([Lenient].self, from: data) else { return nil }
    return list.compactMap(\.entry)
  }

  private struct Lenient: Decodable {
    let entry: TranscriptionEntry?
    init(from decoder: Decoder) { entry = try? TranscriptionEntry(from: decoder) }
  }

  private func entriesChanged() {
    let snapshot = entries
    lastSave += 1
    let save = lastSave
    writeQueue.async {
      let isSaved = self.write(snapshot)
      self.lock.lock()
      self.finished = (save, isSaved)
      self.lock.unlock()
      DispatchQueue.main.async { self.reportSaves() }
    }
    NotificationCenter.default.post(name: Self.didChange, object: self)
  }

  private func reportSaves() {
    lock.lock()
    let (save, isSaved) = finished
    lock.unlock()
    let settled = waiting.filter { $0.save <= save }
    waiting.removeAll { $0.save <= save }
    settled.forEach { $0.completion(isSaved) }
  }

  /// Waits for pending writes. Call before the app quits.
  func flush() {
    writeQueue.sync {}
    reportSaves()
  }

  @discardableResult
  private func write(_ entries: [TranscriptionEntry]) -> Bool {
    do {
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
      return true
    } catch {
      log.note("history-write-failed", ["error": "\((error as NSError).code)"])
      return false
    }
  }
}
