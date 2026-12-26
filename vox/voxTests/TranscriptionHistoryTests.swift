import Foundation
import XCTest

@testable import vox

final class TranscriptionHistoryTests: XCTestCase {
  private var sandbox: Sandbox!
  private let legacyKey = "vox_transcription_history"

  override func setUp() {
    super.setUp()
    sandbox = Sandbox()
  }

  override func tearDown() {
    sandbox.remove()
    super.tearDown()
  }

  private func makeHistory(maxEntries: Int = 100) -> TranscriptionHistory {
    TranscriptionHistory(
      defaults: sandbox.defaults, directory: sandbox.directory, maxEntries: maxEntries,
      log: sandbox.log)
  }

  private var file: URL { sandbox.directory.appendingPathComponent("entries.json") }

  func testEntries_SurviveARelaunch() {
    let history = makeHistory()
    history.addEntry(text: "one", language: "auto", duration: 1.5)
    history.addEntry(text: "two", language: "en")
    history.flush()

    let reopened = makeHistory()
    XCTAssertEqual(reopened.getEntries(), history.getEntries())
    XCTAssertEqual(reopened.getEntries().map(\.text), ["two", "one"])

    reopened.deleteEntry(id: reopened.getEntries()[0].id)
    reopened.flush()
    XCTAssertEqual(makeHistory().getEntries().map(\.text), ["one"])
  }

  func testTheOldList_MovesOverUnchanged() throws {
    let old = (0..<50).map {
      TranscriptionEntry(
        text: "entry \($0)", language: "auto", duration: Double($0) + 0.123456789,
        timestamp: Date(timeIntervalSinceReferenceDate: 788_000_000.123456 - Double($0)))
    }
    sandbox.defaults.set(try JSONEncoder().encode(old), forKey: legacyKey)

    XCTAssertEqual(makeHistory().getEntries(), old)
    XCTAssertNil(sandbox.defaults.data(forKey: legacyKey))
    XCTAssertEqual(makeHistory().getEntries(), old, "read back from the file")
  }

  /// One damaged entry used to empty the whole list, and the next dictation then
  /// saved that empty list over the old one.
  func testADamagedEntry_CostsOnlyItself() throws {
    let good = TranscriptionEntry(text: "still here", language: "auto")
    let json = String(bytes: try JSONEncoder().encode(good), encoding: .utf8) ?? ""
    sandbox.defaults.set(Data("[{\"text\":5},\(json)]".utf8), forKey: legacyKey)
    XCTAssertEqual(makeHistory().getEntries(), [good])
  }

  func testAnUnreadableFile_IsSetAsideNotOverwritten() throws {
    try FileManager.default.createDirectory(at: sandbox.directory, withIntermediateDirectories: true)
    try Data("garbage".utf8).write(to: file)
    let history = makeHistory()
    history.addEntry(text: "new", language: "auto")
    history.flush()

    XCTAssertEqual(makeHistory().getEntries().map(\.text), ["new"])
    let aside = try XCTUnwrap(unreadableFiles().first)
    XCTAssertEqual(try String(contentsOf: aside, encoding: .utf8), "garbage")
  }

  /// As after a restore from a backup that brought the wrong permissions with it.
  func testAFileThatCannotBeOpened_IsSetAsideNotOverwritten() throws {
    try FileManager.default.createDirectory(at: sandbox.directory, withIntermediateDirectories: true)
    try Data("the user's words".utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)

    let history = makeHistory()
    history.addEntry(text: "New", language: "en")
    history.flush()
    let aside = try XCTUnwrap(unreadableFiles().first)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: aside.path)
    XCTAssertEqual(try String(contentsOf: aside, encoding: .utf8), "the user's words")
    XCTAssertEqual(makeHistory().getEntries().map(\.text), ["New"])
  }

  func testDeletingAll_IncludesWhatWasSetAside() throws {
    try FileManager.default.createDirectory(at: sandbox.directory, withIntermediateDirectories: true)
    try Data("garbage".utf8).write(to: file)
    let history = makeHistory()
    history.addEntry(text: "new", language: "auto")
    XCTAssertEqual(try unreadableFiles().count, 1)
    history.clearHistory()
    history.flush()
    XCTAssertEqual(try unreadableFiles(), [])
    XCTAssertEqual(makeHistory().getEntries(), [])
  }

  func testAnEntry_ReportsWhetherItIsSafe() throws {
    let history = makeHistory()
    var answers: [Bool] = []
    history.addEntry(text: "one", language: "auto") { answers.append($0) }
    XCTAssertEqual(answers, [])
    waitUntil("the save") { answers == [true] }

    // Quitting doesn't leave anyone without an answer.
    history.addEntry(text: "two", language: "auto") { answers.append($0) }
    history.flush()
    XCTAssertEqual(answers, [true, true])

    // The folder can't be written to, as on a full disk.
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: sandbox.directory.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sandbox.directory.path)
    }
    history.addEntry(text: "three", language: "auto") { answers.append($0) }
    history.flush()
    XCTAssertEqual(answers, [true, true, false])
  }

  func testWords_AreCountedFast() {
    let entry = TranscriptionEntry(text: "  Où est\tla gare,\n\nMr. Müller?  ", language: "fr")
    XCTAssertEqual(entry.wordCount, 6)
    XCTAssertEqual(TranscriptionEntry(text: "", language: "fr").wordCount, 0)

    let long = TranscriptionEntry(text: String(repeating: "word ", count: 150), language: "en")
    let started = Date()
    let words = (0..<20_000).reduce(0) { sum, _ in sum + long.wordCount }
    XCTAssertEqual(words, 3_000_000)
    print(String(format: "20,000 entries of 150 words: %.0f ms", Date().timeIntervalSince(started) * 1000))
  }

  private func unreadableFiles() throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: sandbox.directory, includingPropertiesForKeys: nil)
      .filter { $0.lastPathComponent.hasPrefix("entries.unreadable-") }
  }

  func testPastTheLimit_TheOldestGo() {
    let history = makeHistory(maxEntries: 2)
    ["one", "two", "three"].forEach { history.addEntry(text: $0, language: "auto") }
    XCTAssertEqual(history.getEntries().map(\.text), ["three", "two"])
  }

  func testAChange_IsAnnounced() {
    let history = makeHistory()
    expectation(forNotification: TranscriptionHistory.didChange, object: history)
    history.addEntry(text: "one", language: "auto")
    waitForExpectations(timeout: 1)
    history.flush()
  }
}
