import AppKit
import XCTest

@testable import vox

final class CaptionTests: XCTestCase {
  private func caption(_ state: StatusState, notice: String? = nil, slow: Bool = false) -> Caption? {
    Caption(state, notice: notice, isWakingSlowly: slow)
  }

  func testTheClockCountsWholeSeconds() {
    XCTAssertEqual([0, 0.99, 59.2, 61, 1440].map(Caption.clock), ["0:00", "0:01", "0:59", "1:01", "24:00"])
  }

  func testAPreviewEndsOnAWord() {
    XCTAssertEqual(DictationPresenter.preview(of: "Short\nand sweet"), "Short and sweet")
    XCTAssertEqual(
      DictationPresenter.preview(of: "The quick brown fox jumps over the lazy dog", limit: 20),
      "The quick brown fox…")
    XCTAssertEqual(DictationPresenter.preview(of: String(repeating: "x", count: 30), limit: 10).count, 11)
  }

  func testAQuickMicGetsNoCaptionAndASlowOneDoes() {
    XCTAssertNil(caption(.hidden))
    XCTAssertNil(caption(.waking))
    XCTAssertEqual(caption(.waking, slow: true)?.title, "Starting the mic")
  }

  func testShowsTheClockWhileRecording() {
    let recording = caption(.recording(startTime: Date(timeIntervalSinceNow: -65)))
    XCTAssertEqual(recording?.title, "1:05")
    XCTAssertEqual(recording?.mark, .light)
  }

  func testARemarkTakesTheClocksPlace() {
    let remark = caption(.recording(startTime: Date()), notice: "One minute left")
    XCTAssertEqual(remark?.title, "One minute left")
    XCTAssertNil(remark?.mark)
    XCTAssertNotEqual(remark?.kind, caption(.recording(startTime: Date()))?.kind)
  }

  func testTheGlassFitsItsTextUpToTheLimit() throws {
    let metrics = CaptionMetrics(scale: 1)
    let short = metrics.size(of: try XCTUnwrap(caption(.transcribing)), within: CaptionChip.widest)
    let long = metrics.size(
      of: try XCTUnwrap(caption(.success("Copied", detail: String(repeating: "word ", count: 40)))),
      within: CaptionChip.widest)
    XCTAssertLessThan(short.width, 140)
    XCTAssertEqual(long.width, CaptionChip.widest)
    XCTAssertGreaterThan(long.height, short.height)
    XCTAssertLessThanOrEqual(long.height, CaptionChip.height)
  }

  /// The texts vox really shows. The longest one decides how wide the window is.
  func testNoMessageIsCutOff() throws {
    let metrics = CaptionMetrics(scale: 1)
    let messages: [StatusState] = [
      .error("macOS blocks the microphone for vox", detail: "Turn vox on in System Settings"),
      .error("macOS didn’t let vox read your API key", detail: "Choose Always Allow when it asks"),
      .error("You’re offline", detail: "Recording saved. Retry it from the menu bar"),
      .notice("Cancelled", detail: "Undo from the menu bar"),
      .success("Copied", detail: DictationPresenter.preview(of: "We should wrap up the whole migration, Wm. Wagner"))
    ]
    for message in messages {
      let size = metrics.size(of: try XCTUnwrap(caption(message)), within: 1000)
      XCTAssertLessThanOrEqual(size.width, CaptionChip.widest, "\(message)")
    }
  }

  func testTheClockDoesNotTremble() throws {
    let metrics = CaptionMetrics(scale: 1)
    let widths = [11, 48, 20, 57].map { second -> CGFloat in
      var clock = caption(.recording(startTime: Date()))
      clock?.title = "0:\(second)"
      return clock.map { metrics.size(of: $0, within: 312).width } ?? 0
    }
    XCTAssertEqual(Set(widths).count, 1)
  }
}

final class StageLayoutTests: XCTestCase {
  func testTheFigureKeepsToItsCornerAndTheCaptionFits() {
    for style in RecordingAnimationStyle.allCases {
      for size in IndicatorSize.allCases {
        for position in StatusWindowPosition.allCases {
          let stage = StageLayout(style: style, size: size, position: position)
          let place = "\(style) \(size) \(position)"
          XCTAssertGreaterThanOrEqual(
            stage.size.width, CaptionChip.widest * stage.captionScale + 2 * StageLayout.padding, place)
          if size == .fullScreen && (style == .matrixRain || style == .emergenceNetwork) {
            XCTAssertEqual(stage.figure, CGRect(origin: .zero, size: stage.size))
            XCTAssertEqual(stage.size, NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900))
            XCTAssertLessThan(stage.captionTop + CaptionChip.height * stage.captionScale, stage.size.height)
          } else {
            XCTAssertGreaterThanOrEqual(stage.figure.minX, StageLayout.padding, place)
            XCTAssertLessThanOrEqual(stage.figure.maxX, stage.size.width - StageLayout.padding + 0.01, place)
          }
          XCTAssertGreaterThanOrEqual(stage.captionScale, 1, place)
        }
      }
      guard style.isCharacter else { continue }
      let right = StageLayout(style: style, size: .small, position: .topRight)
      XCTAssertEqual(right.figure.maxX, right.size.width - StageLayout.padding, accuracy: 0.01)
      let left = StageLayout(style: style, size: .small, position: .bottomLeft)
      XCTAssertEqual(left.figure.minX, StageLayout.padding)
    }
  }

  func testFullScreenStandsInTheMiddleWhateverTheCorner() {
    let stage = StageLayout(style: .tinyRobot, size: .fullScreen, position: .topLeft)
    XCTAssertEqual(stage.figure.midX, stage.size.width / 2, accuracy: 0.01)
  }
}
