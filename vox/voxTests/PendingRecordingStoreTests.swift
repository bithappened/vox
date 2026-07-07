import Foundation
import XCTest

@testable import vox

/// Unit tests for PendingRecordingStore — uses an isolated UserDefaults suite
/// and a temp directory so the user's real data is never touched.
final class PendingRecordingStoreTests: XCTestCase {
  private var defaults: UserDefaults!
  private var directory: URL!
  private var store: PendingRecordingStore!
  private let suiteName = "vox.tests.PendingRecordingStoreTests"

  override func setUp() {
    super.setUp()
    UserDefaults().removePersistentDomain(forName: suiteName)
    defaults = UserDefaults(suiteName: suiteName)
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("vox-pending-tests-\(UUID().uuidString)", isDirectory: true)
    store = PendingRecordingStore(defaults: defaults, directory: directory)
  }

  override func tearDown() {
    UserDefaults().removePersistentDomain(forName: suiteName)
    try? FileManager.default.removeItem(at: directory)
    defaults = nil
    directory = nil
    store = nil
    super.tearDown()
  }

  private func makeTempAudioFile(named name: String = "recording_test.m4a") -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    try? Data("fake audio".utf8).write(to: url)
    return url
  }

  func testKeep_MovesFileIntoPendingDirectory() {
    let source = makeTempAudioFile()
    let pending = store.keep(audioURL: source, duration: 12)

    XCTAssertNotNil(pending)
    XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: pending!.path))
    XCTAssertEqual(pending!.duration, 12)
  }

  func testCurrent_ReturnsKeptRecording() {
    let source = makeTempAudioFile()
    let kept = store.keep(audioURL: source, duration: 3)

    XCTAssertEqual(store.current(), kept)
  }

  func testKeep_FileAlreadyInPendingDirectory_DoesNotLoseFile() {
    let source = makeTempAudioFile()
    let first = store.keep(audioURL: source, duration: 5)!

    // A failed retry re-keeps the same file; it must survive.
    let second = store.keep(audioURL: first.url, duration: 5)

    XCTAssertNotNil(second)
    XCTAssertEqual(second!.path, first.path)
    XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
  }

  func testCurrent_FileDeletedOutFromUnder_ReturnsNilAndClears() {
    let source = makeTempAudioFile()
    let kept = store.keep(audioURL: source, duration: nil)!
    try? FileManager.default.removeItem(at: kept.url)

    XCTAssertNil(store.current())
    XCTAssertNil(defaults.data(forKey: "vox_pending_recording"))
  }

  func testClear_RemovesRecordAndFile() {
    let source = makeTempAudioFile()
    let kept = store.keep(audioURL: source, duration: nil)!

    store.clear()

    XCTAssertNil(store.current())
    XCTAssertFalse(FileManager.default.fileExists(atPath: kept.path))
  }

  func testKeep_PrunesToNewestThreeFiles() {
    for index in 0..<5 {
      let source = makeTempAudioFile(named: "recording_\(index).m4a")
      store.keep(audioURL: source, duration: nil)
      // Distinct modification timestamps so pruning order is deterministic.
      Thread.sleep(forTimeInterval: 0.02)
    }

    let remaining = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    XCTAssertEqual(remaining.count, 3)
    XCTAssertFalse(remaining.contains("recording_0.m4a"))
    XCTAssertFalse(remaining.contains("recording_1.m4a"))
    XCTAssertTrue(remaining.contains("recording_4.m4a"))
  }
}
