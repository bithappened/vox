import AppKit
import Metal
import XCTest

@testable import vox

final class MatrixSceneTests: XCTestCase {
  private var scene = MatrixScene()
  private var now: TimeInterval = 100

  private func play(_ count: Int, _ input: IndicatorInput) {
    for _ in 0..<count {
      scene.advance(to: now, input)
      now += 1.0 / 60
    }
  }

  func testTheCubeIsDarkAndStillUntilTheMicIsLive() {
    play(60, .init(isLive: false, level: 1))
    XCTAssertEqual(scene.frame.opacity, 1)
    XCTAssertEqual(scene.frame.light, 0)
    XCTAssertEqual(scene.frame.voice, 0)
    XCTAssertEqual(scene.frame.rain, 0)
    play(10, .init())
    XCTAssertGreaterThan(scene.frame.light, 0.9)
    XCTAssertGreaterThan(scene.frame.rain, 0)
  }

  func testASyllableLightsTheMiddleWithinTwoFramesThenTravelsOut() {
    play(60, .init())
    play(2, .init(level: 0.55))
    XCTAssertGreaterThan(scene.frame.levels[0], 0.45)
    XCTAssertEqual(scene.frame.levels[7], 0)
    play(23, .init())
    XCTAssertGreaterThan(scene.frame.levels[7], scene.frame.levels[0] + 0.12)
    play(48, .init())
    XCTAssertLessThan(scene.frame.levels.max(), 0.01)
  }

  func testTheRainPicksUpSpeedDuringSpeechAndTranscription() {
    play(60, .init())
    let start = scene.frame.rain
    play(60, .init())
    let quiet = scene.frame.rain - start
    play(60, .init(level: 0.65))
    let spoken = scene.frame.rain
    XCTAssertGreaterThan(spoken - start, 2.6 * quiet)
    play(60, .init(phase: .transcribing))
    XCTAssertGreaterThan(scene.frame.rain - spoken, 1.6 * quiet)
    XCTAssertGreaterThan(scene.frame.working, 0.99)
    XCTAssertGreaterThan(scene.frame.turn, 3)
    XCTAssertLessThan(scene.frame.listening, 0.01)
  }

  func testSuccessBobsOnceAndAnErrorTipsTheCubeDown() {
    play(60, .init(phase: .transcribing))
    play(16, .init(phase: .success))
    XCTAssertGreaterThan(scene.frame.flash, 0.82)
    XCTAssertGreaterThan(scene.frame.lift, 0.06)
    play(44, .init(phase: .success))
    XCTAssertLessThan(scene.frame.flash, 0.001)
    XCTAssertGreaterThan(scene.frame.done, 0.99)
    play(60, .init(phase: .error))
    XCTAssertLessThan(scene.frame.done, 0.001)
    XCTAssertGreaterThan(scene.frame.fault, 0.99)
    XCTAssertGreaterThan(scene.frame.angle.y, 0.40)
    XCTAssertLessThan(scene.frame.lift, -0.05)
  }

  func testReduceMotionKeepsTheCubeLevelAndTheRainMovingSlowly() {
    play(90, .init(level: 0.7, reduceMotion: true))
    XCTAssertGreaterThan(scene.frame.levels[0], 0.9)
    XCTAssertTrue((0.05...0.4).contains(scene.frame.rain))
    let before = scene.frame.angle
    play(60, .init(phase: .transcribing, reduceMotion: true))
    XCTAssertTrue((0.35...0.7).contains(scene.frame.turn))
    play(16, .init(phase: .success, reduceMotion: true))
    XCTAssertEqual(scene.frame.lift, 0)
    XCTAssertEqual(scene.frame.angle, before)
  }

  func testTheCubeIsGoneByClosingTimeInEveryPhase() {
    for phase in [IndicatorPhase.listening, .transcribing, .success, .error] {
      for calm in [false, true] {
        play(30, .init(phase: phase, reduceMotion: calm))
        XCTAssertEqual(scene.frame.opacity, 1)
        play(Int(ceil(MatrixScene.closingTime * 60)), .init(phase: phase, isLeaving: true, reduceMotion: calm))
        XCTAssertEqual(scene.frame.opacity, 0)
      }
    }
  }

  func testAfterAPauseTheRainAdvancesByAtMostOneSlowFrame() {
    play(120, .init(level: 0.5))
    var next = scene
    next.advance(to: now + 0.1, .init(level: 0.3))
    scene.advance(to: now + 90, .init(level: 0.3))
    XCTAssertEqual(scene.uniforms(for: MatrixScene.designSize), next.uniforms(for: MatrixScene.designSize))
  }

  func testRapidPhaseChangesKeepTheFrameFinite() {
    var random = SeededRNG(seed: 43)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for index in 0..<1800 {
      let phase = phases[Int.random(in: phases.indices, using: &random)]
      let input = IndicatorInput(
        phase: phase, isLive: Bool.random(using: &random), isLeaving: Bool.random(using: &random),
        level: Float.random(in: 0...1, using: &random), reduceMotion: Bool.random(using: &random))
      let before = scene.frame
      if index.isMultiple(of: 101) { now += 10 }
      play(3, input)
      let after = scene.frame
      XCTAssertTrue((0...1).contains(after.opacity))
      XCTAssertTrue((0...1).contains(after.light))
      XCTAssertTrue((0...1).contains(after.levels.max()))
      XCTAssertTrue((0...0.17).contains(after.rain - before.rain))
      XCTAssertLessThan(abs(after.lift - before.lift), 0.12)
      let bytes = scene.uniforms(for: MatrixScene.designSize)
      XCTAssertTrue(bytes.withUnsafeBytes { $0.bindMemory(to: Float.self).allSatisfy(\.isFinite) })
    }
  }
}

final class MatrixRenderingTests: XCTestCase {
  private static func script(at time: Double) -> IndicatorInput {
    switch time {
    case ..<0.6: return .init(isLive: false)
    case ..<3.3: return .init(level: DemoDictation.voice(at: time - 0.6))
    case ..<5.0: return .init(phase: .transcribing)
    case ..<6.6: return .init(phase: .success)
    case ..<7.5: return .init(phase: .transcribing)
    default: return .init(phase: .error, isLeaving: time > 8.9)
    }
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    let size = CGSize(width: 472, height: 440)
    var scene = MatrixScene()
    for frame in 0..<100 {
      scene.advance(to: Double(frame) / 60, .init(level: Float(frame % 11) / 20))
    }
    let bytes = scene.uniforms(for: size)
    let values = scene.frame
    var fields: [Float] = [
      472, 440, values.opacity, values.scale,
      values.angle.x, values.angle.y, values.lift, values.rain,
      values.light, values.voice, values.turn, values.flash,
      values.listening, values.working, values.done, values.fault,
      values.fillsDisplay, values.motion, values.entrance, values.crest
    ]
    fields += (0..<8).map { values.levels[$0] }
    XCTAssertEqual(bytes, fields.withUnsafeBytes { Array($0) })
    let layout = """
      struct Uniforms {
        float2 resolution;
        float opacity, scale;
        float2 angle;
        float lift, rain;
        float light, voice, turn, flash;
        float listening, working, done, fault;
        float fillsDisplay, motion, entrance, crest;
        float levels[8];
      };
      """
    XCTAssertTrue(MatrixShader.source.contains(layout))
  }

  func testTheGlassHasNoCracksAndTheGlowStopsBeforeTheWindowEdge() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(MatrixScene.painter)
    let size = CGSize(width: 472, height: 440)
    var scene = MatrixScene()
    for tick in 0...520 {
      let time = Double(tick) / 60
      scene.advance(to: time, Self.script(at: time))
      guard [24, 96, 270, 316, 518].contains(tick) else { continue }
      let image = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
      let data = try XCTUnwrap(image.dataProvider?.data)
      let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
      func alpha(_ column: Int, _ row: Int) -> UInt8 {
        pixels[row * image.bytesPerRow + column * 4 + 3]
      }
      XCTAssertEqual(alpha(image.width / 2, image.height / 2), 255)
      for row in 0..<image.height {
        XCTAssertEqual(max(alpha(0, row), alpha(image.width - 1, row)), 0)
      }
      for column in 0..<image.width {
        XCTAssertEqual(max(alpha(column, 0), alpha(column, image.height - 1)), 0)
        // The cube is convex. A vertical line must not leave the glass and
        // enter it again, even at the thinnest part of the top bevel.
        let rows = 0..<image.height
        guard let top = rows.first(where: { alpha(column, $0) > 247 }),
              let bottom = rows.last(where: { alpha(column, $0) > 247 }) else { continue }
        if let hole = (top...bottom).first(where: { alpha(column, $0) < 190 }) {
          return XCTFail("Gap at (\(column), \(hole)) after \(time) seconds")
        }
      }
    }
  }

  func testFullScreenPaintsToEveryEdgeInLandscapeAndPortrait() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(MatrixScene.painter)
    for size in [CGSize(width: 960, height: 540), CGSize(width: 540, height: 960)] {
      var scene = MatrixScene()
      for tick in 0...120 {
        scene.advance(to: Double(tick) / 60, .init(level: 0.55, fillsDisplay: true))
      }
      let image = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
      let data = try XCTUnwrap(image.dataProvider?.data)
      let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
      var green = [Int](repeating: 0, count: 4)
      for row in stride(from: 0, to: image.height, by: 4) {
        for column in stride(from: 0, to: image.width, by: 4) {
          let offset = row * image.bytesPerRow + column * 4
          if pixels[offset + 3] < 250 {
            return XCTFail("Unexpected transparency at (\(column), \(row))")
          }
          if pixels[offset + 1] > 90 && pixels[offset + 2] < 60 {
            green[(row < image.height / 2 ? 0 : 2) + (column < image.width / 2 ? 0 : 1)] += 1
          }
        }
      }
      XCTAssertTrue(green.allSatisfy { $0 > 80 }, "Each quadrant needs green symbols, got \(green)")
    }
  }

  func testRenderStoryboard() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"] else {
      throw XCTSkip("set VOX_RENDER_QA_DIR to render the Matrix storyboard")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let painter = try XCTUnwrap(MatrixScene.painter)
    let cell = CGSize(width: 472, height: 440)
    let moments = [0.4, 1.1, 1.6, 2.3, 3.0, 3.6, 4.5, 5.23, 6.3, 7.72, 8.7, 9.1]
    for name in ["light", "dark"] {
      let sheet = try ContactSheet(cell: cell, columns: 4, count: moments.count, isDark: name == "dark")
      var scene = MatrixScene()
      var next = 0
      for frame in 0...560 {
        let time = Double(frame) / 60
        scene.advance(to: time, Self.script(at: time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, String(format: "%.2f", time), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("matrix-\(name).png"))
    }
  }
}
