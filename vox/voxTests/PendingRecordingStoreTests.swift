import Foundation
import XCTest

@testable import vox

/// Recordings that still need a transcript: kept through failures, restarts and
/// a cancel the user regrets.
final class PendingRecordingStoreTests: XCTestCase {
  private var sandbox: Sandbox!
  private var store: PendingRecordingStore!

  override func setUp() {
    super.setUp()
    sandbox = Sandbox()
    store = makeStore()
  }

  override func tearDown() {
    store.purgeDiscarded()
    sandbox.remove()
    super.tearDown()
  }

  private func makeStore(discardLifetime: TimeInterval = 600) -> PendingRecordingStore {
    PendingRecordingStore(
      defaults: sandbox.defaults, directory: sandbox.recordings, discardLifetime: discardLifetime)
  }

  private func recording(_ contents: String = "audio") throws -> URL {
    let url = try store.newRecordingURL()
    try Data(contents.utf8).write(to: url)
    return url
  }

  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

  // MARK: - Keeping

  func testKept_NewestFirst_AndSurvivesARelaunch() throws {
    let older = try recording(), newer = try recording()
    store.keep(audioURL: older, duration: 3, reason: "a", recordedAt: Date(timeIntervalSinceNow: -60))
    store.keep(audioURL: newer, duration: 5, reason: "b")

    XCTAssertEqual(makeStore().all().map(\.path), [newer.path, older.path])
    XCTAssertEqual(makeStore().all().map(\.reason), ["b", "a"])
  }

  func testKeepingTheSameFileAgain_ReplacesItsRecord() throws {
    let url = try recording()
    let first = store.keep(audioURL: url, duration: 5, reason: "offline")
    store.keep(audioURL: url, duration: 5, reason: "no answer")

    XCTAssertEqual(store.all().map(\.reason), ["no answer"])
    // The age in the menu is that of the recording, not of the last attempt.
    XCTAssertEqual(store.all().first?.recordedAt, first.recordedAt)
    XCTAssertTrue(exists(url))
  }

  func testRemove_DeletesTheFile() throws {
    let url = try recording()
    store.keep(audioURL: url, duration: nil, reason: nil)
    store.remove(url)
    XCTAssertTrue(store.all().isEmpty)
    XCTAssertFalse(exists(url))
  }

  func testAFileDeletedByHand_IsNotOffered() throws {
    let url = try recording()
    store.keep(audioURL: url, duration: nil, reason: nil)
    try FileManager.default.removeItem(at: url)
    XCTAssertTrue(store.all().isEmpty)
  }

  func testPastTheLimit_TheOldestGo() throws {
    var urls: [URL] = []
    for index in 0..<(PendingRecordingStore.maxKept + 2) {
      let url = try recording()
      store.keep(
        audioURL: url, duration: 1, reason: nil,
        recordedAt: Date(timeIntervalSinceReferenceDate: Double(index)))
      urls.append(url)
    }
    XCTAssertEqual(store.all().count, PendingRecordingStore.maxKept)
    XCTAssertFalse(exists(urls[0]) || exists(urls[1]))
    XCTAssertTrue(exists(urls[2]))
  }

  // MARK: - After a restart

  func testARecordingLeftBehind_IsOffered() throws {
    let url = try Sandbox.writeTone(to: store.newRecordingURL(), seconds: 2)
    store.adoptOrphans()
    XCTAssertEqual(store.all().map(\.path), [url.path])
    XCTAssertEqual(try XCTUnwrap(store.all().first?.duration), 2, accuracy: 0.1)
  }

  /// vox crashed or lost its power while the user was talking.
  func testARecordingThatWasCutOff_IsOffered() throws {
    let url = try Sandbox.writeTone(to: store.newRecordingURL(), seconds: 4)
    let whole = try Data(contentsOf: url)
    try whole.prefix(whole.count / 2 + 5).write(to: url)
    store.adoptOrphans()
    XCTAssertEqual(store.all().map(\.path), [url.path])
    XCTAssertEqual(try XCTUnwrap(store.all().first?.duration), 2, accuracy: 0.8)
  }

  func testABlipLeftBehind_IsDeleted() throws {
    let url = try Sandbox.writeTone(to: store.newRecordingURL(), seconds: 0.04)
    store.adoptOrphans()
    XCTAssertTrue(store.all().isEmpty)
    XCTAssertFalse(exists(url))
  }

  func testAnUnreadableFile_IsLeftAloneForADay() throws {
    let url = try recording("not closed yet")
    store.adoptOrphans()
    XCTAssertTrue(store.all().isEmpty)
    XCTAssertTrue(exists(url))

    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSinceNow: -100_000)], ofItemAtPath: url.path)
    store.adoptOrphans()
    XCTAssertFalse(exists(url))
  }

  func testTheSingleRecordOfOlderVersions_IsBroughtOver() throws {
    let url = try Sandbox.writeTone(to: store.newRecordingURL(), seconds: 1)
    let legacy = "{\"path\":\"\(url.path)\",\"recordedAt\":0,\"duration\":1}"
    sandbox.defaults.set(Data(legacy.utf8), forKey: "vox_pending_recording")
    store.adoptOrphans()
    XCTAssertEqual(store.all().map(\.path), [url.path])
    XCTAssertNil(sandbox.defaults.data(forKey: "vox_pending_recording"))
  }

  // MARK: - Undoing a cancel

  func testTheLastRecording_SurvivesARelaunch_AndIsNotTakenForAnOrphan() throws {
    store.keepAsLast(try recording("words"), duration: 42)
    let relaunched = makeStore()
    relaunched.adoptOrphans()
    XCTAssertTrue(relaunched.all().isEmpty)
    XCTAssertEqual(relaunched.last?.duration, 42)

    let again = try XCTUnwrap(relaunched.reclaimLast())
    XCTAssertEqual(try String(contentsOf: again.url, encoding: .utf8), "words")
    XCTAssertEqual(again.url.deletingLastPathComponent().path, sandbox.recordings.path)
    XCTAssertNil(relaunched.last)
  }

  func testTheLastRecording_CanBeDeleted() throws {
    store.keepAsLast(try recording(), duration: 42)
    let url = try XCTUnwrap(store.last?.url)
    store.removeLast()
    XCTAssertNil(store.last)
    XCTAssertFalse(exists(url))
  }

  func testACancelledRecording_CanBeBroughtBack() throws {
    let url = try recording("words")
    store.discard(audioURL: url, duration: 42)
    XCTAssertEqual(store.discarded?.duration, 42)
    XCTAssertFalse(exists(url))
    XCTAssertTrue(store.all().isEmpty)

    let restored = try XCTUnwrap(store.restoreDiscarded())
    XCTAssertEqual(try String(contentsOf: restored.url, encoding: .utf8), "words")
    XCTAssertEqual(restored.duration, 42)
    XCTAssertNil(store.discarded)
  }

  func testACancelledRecording_IsGoneAfterACrash() throws {
    store.discard(audioURL: try recording(), duration: 42)
    let url = try XCTUnwrap(store.discarded?.url)
    XCTAssertTrue(exists(url))
    makeStore().adoptOrphans()
    XCTAssertFalse(exists(url))
  }

  func testACancelledRecording_KeepsItsKindOfFile() throws {
    let old = sandbox.recordings.appendingPathComponent("old.m4a")
    _ = try store.newRecordingURL()
    try Data("words".utf8).write(to: old)
    store.discard(audioURL: old, duration: 42)
    XCTAssertEqual(store.restoreDiscarded()?.url.pathExtension, "m4a")
  }

  func testACancelledRecording_IsGoneAfterAWhile() throws {
    store = makeStore(discardLifetime: 0.02)
    store.discard(audioURL: try recording(), duration: 42)
    let url = try XCTUnwrap(store.discarded?.url)
    waitUntil("it to expire") { store.discarded == nil }
    XCTAssertFalse(exists(url))
  }
}
