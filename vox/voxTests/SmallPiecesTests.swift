import AppKit
import Carbon.HIToolbox
import XCTest

@testable import vox

final class ShortcutTests: XCTestCase {
  func testCaps_AreInTheOrderMacOSWritesThem() {
    let all = UInt32(cmdKey | shiftKey | optionKey | controlKey)
    XCTAssertEqual(
      Shortcut(keyCode: UInt32(kVK_Space), modifiers: all).keyCaps, ["⌃", "⌥", "⇧", "⌘", "Space"])
    XCTAssertEqual(Shortcut(keyCode: UInt32(kVK_F5), modifiers: 0).displayName, "F5")
  }

  /// A bare letter as a global shortcut could no longer be typed anywhere.
  func testABareLetter_IsNotUsable() {
    let key = UInt32(kVK_ANSI_R)
    XCTAssertFalse(Shortcut(keyCode: key, modifiers: 0).isUsable)
    XCTAssertFalse(Shortcut(keyCode: key, modifiers: UInt32(shiftKey)).isUsable)
    XCTAssertTrue(Shortcut(keyCode: key, modifiers: UInt32(optionKey)).isUsable)
    XCTAssertTrue(Shortcut(keyCode: UInt32(kVK_F13), modifiers: 0).isUsable)
    XCTAssertTrue(Shortcut.standard.isUsable)
  }
}

final class TextInserterTests: XCTestCase {
  private var pasteboard: NSPasteboard!

  override func setUp() {
    super.setUp()
    pasteboard = NSPasteboard(name: .init("vox.tests.\(UUID().uuidString)"))
    pasteboard.clearContents()
    pasteboard.setString("mine", forType: .string)
  }

  override func tearDown() {
    pasteboard.releaseGlobally()
    super.tearDown()
  }

  func testInsert_PutsTheClipboardBack() {
    var pasted: String?
    let inserter = TextInserter(pasteboard: pasteboard, restoreDelay: 0.1) { [pasteboard] in
      pasted = pasteboard?.string(forType: .string)
      return true
    }
    XCTAssertTrue(inserter.insert("dictated"))
    XCTAssertEqual(pasted, "dictated")
    waitUntil("the clipboard to come back") { pasteboard.string(forType: .string) == "mine" }
  }

  /// Two dictations can be answered at almost the same time. The second one used to save
  /// the first one's text as "what the user had copied", and paste over it.
  func testInsert_TwoAtOnce_PastesBothAndPutsTheClipboardBack() {
    var pasted: [String?] = []
    let inserter = TextInserter(pasteboard: pasteboard, restoreDelay: 0.1) { [pasteboard] in
      pasted.append(pasteboard?.string(forType: .string))
      return true
    }
    XCTAssertTrue(inserter.insert("first"))
    XCTAssertTrue(inserter.insert("second"))
    waitUntil("both") { pasted.count == 2 }
    XCTAssertEqual(pasted, ["first", "second"])
    waitUntil("the clipboard to come back") { pasteboard.string(forType: .string) == "mine" }
  }

  func testInsert_LeavesSomethingCopiedInTheMeantime() {
    let inserter = TextInserter(pasteboard: pasteboard, restoreDelay: 0.1) { true }
    _ = inserter.insert("dictated")
    pasteboard.clearContents()
    pasteboard.setString("newer", forType: .string)
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    XCTAssertEqual(pasteboard.string(forType: .string), "newer")
  }

  /// An app that was busy for a second pasted what had been on the clipboard before.
  func testInsert_LeavesASlowAppTimeToRead() {
    let inserter = TextInserter(pasteboard: pasteboard) { true }
    _ = inserter.insert("dictated")
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    XCTAssertEqual(pasteboard.string(forType: .string), "dictated")
  }

  func testInsert_ThatCannotPressKeys_LeavesTheTextOnTheClipboard() {
    let inserter = TextInserter(pasteboard: pasteboard, restoreDelay: 0.1) { false }
    XCTAssertFalse(inserter.insert("dictated"))
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    XCTAssertEqual(pasteboard.string(forType: .string), "dictated")
  }
}

final class SoundFeedbackTests: XCTestCase {
  func testCues_StartAndEndInSilence_AndNeverClip() {
    for cue in SoundFeedback.Cue.allCases {
      let samples = SoundFeedback.samples(for: cue)
      XCTAssertLessThan(Double(samples.count) / SoundFeedback.sampleRate, 2.2, "\(cue)")
      XCTAssertLessThan(samples.map(abs).max() ?? 1, 0.95, "\(cue) clips")
      XCTAssertGreaterThan(samples.map(abs).max() ?? 0, 0.2, "\(cue) is inaudible")
      // A jump at either end is heard as a click.
      XCTAssertLessThan(abs(samples.first ?? 1), 0.001, "\(cue)")
      XCTAssertLessThan(abs(samples.last ?? 1), 0.004, "\(cue)")
    }
  }
}

final class SingleInstanceTests: XCTestCase {
  func testASecondVoxIsTurnedAway_AndTheNextOneIsNot() throws {
    let sandbox = Sandbox()
    defer { sandbox.remove() }
    let file = sandbox.directory.appendingPathComponent("running.lock")
    // The lock belongs to an open file, so a second one in this process counts as another vox.
    let other = open(file.path, O_CREAT | O_RDWR, 0o600)
    XCTAssertEqual(flock(other, LOCK_EX), 0)
    XCTAssertFalse(SingleInstance.claim(file, patience: 0.1))

    // It quits while the next one is starting.
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { close(other) }
    XCTAssertTrue(SingleInstance.claim(file, patience: 2))
    XCTAssertFalse(SingleInstance.claim(file, patience: 0))
  }
}
