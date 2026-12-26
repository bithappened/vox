import AppKit
import Metal
import XCTest

@testable import vox

final class SingularitySceneTests: XCTestCase {
  private var scene = SingularityScene()
  private var now: TimeInterval = 100

  private func play(_ count: Int, _ input: IndicatorInput) {
    for _ in 0..<count {
      scene.advance(to: now, input)
      now += 1.0 / 60
    }
  }

  func testTheNetworkWaitsForTheMicrophone() {
    play(60, .init(isLive: false, level: 1))
    XCTAssertEqual(scene.frame.opacity, 1)
    XCTAssertEqual(scene.frame.light, 0)
    XCTAssertEqual(scene.frame.current, 0)
    XCTAssertEqual(scene.frame.growth, 0)
    play(20, .init())
    XCTAssertGreaterThan(scene.frame.light, 0.9)
    XCTAssertGreaterThan(scene.frame.current, 0)
    XCTAssertEqual(scene.frame.growth, 0)
  }

  func testASyllableTravelsFromTheCoreToTheOuterLoop() {
    play(60, .init())
    play(2, .init(level: 0.6))
    XCTAssertGreaterThan(scene.frame.voice, 0.6)
    XCTAssertGreaterThan(scene.frame.echo[0], 0.3)
    XCTAssertEqual(scene.frame.echo[15], 0)
    play(41, .init())
    XCTAssertGreaterThan(scene.frame.echo[15], scene.frame.echo[0] + 0.25)
    play(48, .init())
    XCTAssertLessThan(scene.frame.echo.max(), 0.01)
  }

  func testTheConnectionsSurviveAPauseBetweenWords() {
    play(90, .init(level: 0.5))
    let before = scene.frame.growth
    XCTAssertGreaterThan(before, 0.4)
    play(120, .init())
    let after = scene.frame.growth
    XCTAssertEqual(after, before, accuracy: 0.05)
    play(60, .init(level: 0.6))
    XCTAssertGreaterThan(scene.frame.growth, after + 0.12)
    let total = scene.frame.growth
    play(90, .init(phase: .transcribing))
    XCTAssertEqual(scene.frame.growth, total)
  }

  func testTheLoopsGatherThenReleaseOneWaveWhenTheTextArrives() {
    play(60, .init(level: 0.5))
    play(60, .init(phase: .transcribing))
    XCTAssertEqual(scene.frame.focus, 0.67, accuracy: 0.01)
    XCTAssertGreaterThan(scene.frame.working, 0.99)
    play(11, .init(phase: .success))
    XCTAssertGreaterThan(scene.frame.focus, 0.93)
    play(6, .init(phase: .success))
    XCTAssertGreaterThan(scene.frame.flare, 0.85)
    play(45, .init(phase: .success))
    XCTAssertEqual(scene.frame.wave, 1)
    XCTAssertLessThan(scene.frame.flare, 0.01)
    XCTAssertLessThan(scene.frame.focus, 0.01)
  }

  func testAnErrorSlowsTheCurrentWithoutAFlash() {
    play(60, .init(phase: .transcribing))
    play(60, .init(phase: .error))
    let start = scene.frame.current
    play(60, .init(phase: .error))
    XCTAssertLessThan(scene.frame.current - start, 0.1)
    XCTAssertLessThan(scene.frame.focus, 0.001)
    XCTAssertGreaterThan(scene.frame.error, 0.99)
    XCTAssertEqual(scene.frame.flare, 0)
  }

  func testReduceMotionKeepsTheLightAndStopsTheSpinAndCollapse() {
    play(60, .init(level: 0.5, reduceMotion: true))
    XCTAssertGreaterThan(scene.frame.echo[15], 0.9)
    XCTAssertTrue((0.1...0.3).contains(scene.frame.current))
    play(60, .init(phase: .transcribing, reduceMotion: true))
    XCTAssertEqual(scene.frame.focus, 0)
    play(11, .init(phase: .success, reduceMotion: true))
    XCTAssertEqual(scene.frame.focus, 0)
    XCTAssertEqual(scene.frame.orbit, 0)
    XCTAssertEqual(scene.frame.scale, 1)
  }

  func testTheNetworkDisappearsByClosingTime() {
    for phase in [IndicatorPhase.listening, .transcribing, .success, .error] {
      for calm in [false, true] {
        play(40, .init(phase: phase, reduceMotion: calm))
        XCTAssertEqual(scene.frame.opacity, 1)
        let count = Int(ceil(SingularityScene.closingTime * 60))
        play(count, .init(phase: phase, isLeaving: true, reduceMotion: calm))
        XCTAssertEqual(scene.frame.opacity, 0)
      }
    }
  }

  func testReturningFromSleepAdvancesAtMostOneSlowFrame() {
    play(60, .init(level: 0.5))
    var next = scene
    next.advance(to: now + 0.1, .init(level: 0.3))
    scene.advance(to: now + 90, .init(level: 0.3))
    let size = SingularityScene.designSize
    XCTAssertEqual(scene.uniforms(for: size), next.uniforms(for: size))
  }

  func testFrequentPhaseChangesKeepTheAnimationWithinBounds() {
    var random = SeededRNG(seed: 77)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for index in 0..<1500 {
      let input = IndicatorInput(
        phase: phases[Int.random(in: phases.indices, using: &random)],
        isLive: Bool.random(using: &random), isLeaving: Bool.random(using: &random),
        level: Float.random(in: 0...1, using: &random), reduceMotion: Bool.random(using: &random))
      let before = scene.frame
      if index.isMultiple(of: 91) { now += 10 }
      play(4, input)
      let next = scene.frame
      XCTAssertTrue((0...1).contains(next.opacity))
      XCTAssertTrue((0...1).contains(next.growth))
      XCTAssertTrue((0...1.1).contains(next.focus))
      XCTAssertTrue((0.17...1.13).contains(next.scale))
      XCTAssertTrue((0...0.30).contains(next.current - before.current))
      let bytes = scene.uniforms(for: SingularityScene.designSize)
      XCTAssertTrue(bytes.withUnsafeBytes { $0.bindMemory(to: Float.self).allSatisfy(\.isFinite) })
    }
  }
}

final class SingularityRenderingTests: XCTestCase {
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
    let size = CGSize(width: 492, height: 448)
    var scene = SingularityScene()
    for frame in 0..<110 {
      scene.advance(to: Double(frame) / 60, .init(level: Float(frame % 11) / 20))
    }
    scene.advance(to: 1.84, .init(phase: .transcribing))
    scene.advance(to: 1.88, .init(phase: .success))
    scene.advance(to: 2.0, .init(phase: .success))
    let values = scene.frame
    var fields: [Float] = [
      492, 448, values.opacity, values.scale,
      values.light, values.motion, values.voice, values.growth,
      values.orbit, values.current, values.focus, values.working,
      values.done, values.flare, values.wave, values.error
    ]
    fields += (0..<16).map { values.echo[$0] }
    XCTAssertEqual(scene.uniforms(for: size), fields.withUnsafeBytes { Array($0) })
    let layout = """
      struct Uniforms {
        float2 resolution;
        float opacity, scale;
        float light, motion, voice, growth;
        float orbit, current, focus, working;
        float done, flare, wave, error;
        float echo[16];
      };
      """
    XCTAssertTrue(SingularityShader.source.contains(layout))
  }

  func testTheNetworkClosesAroundALitCoreAndLeavesEveryEdgeTransparent() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(SingularityScene.painter)
    let size = CGSize(width: 492, height: 448)
    var scene = SingularityScene()
    var areas: [Int] = []
    for tick in 0...522 {
      let time = Double(tick) / 60
      scene.advance(to: time, Self.script(at: time))
      guard [24, 155, 270, 311, 378, 522].contains(tick) else { continue }
      let image = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
      let data = try XCTUnwrap(image.dataProvider?.data)
      let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
      func alpha(_ column: Int, _ row: Int) -> UInt8 {
        pixels[row * image.bytesPerRow + column * 4 + 3]
      }
      if (155...378).contains(tick) {
        XCTAssertGreaterThan(alpha(image.width / 2, image.height / 2), 235)
      }
      for row in 0..<image.height {
        XCTAssertEqual(max(alpha(0, row), alpha(image.width - 1, row)), 0)
      }
      for column in 0..<image.width {
        XCTAssertEqual(max(alpha(column, 0), alpha(column, image.height - 1)), 0)
      }
      var visible = 0
      for row in stride(from: 0, to: image.height, by: 4) {
        for column in stride(from: 0, to: image.width, by: 4) where alpha(column, row) > 180 {
          visible += 1
        }
      }
      areas.append(visible)
    }
    XCTAssertGreaterThan(areas[1], 2_000, "The network must be visible during speech.")
    XCTAssertLessThan(areas[2], areas[1], "The loops pull together during transcription.")
    XCTAssertLessThan(areas[3], areas[1] / 4, "The network briefly collapses to a point.")
    XCTAssertGreaterThan(areas[4], areas[3] * 3, "The loops open again in gold.")
  }

  func testRenderStoryboard() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"] else {
      throw XCTSkip("set VOX_RENDER_QA_DIR to render the Singularity storyboard")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let painter = try XCTUnwrap(SingularityScene.painter)
    let cell = CGSize(width: 492, height: 448)
    let moments = [0.4, 1.1, 1.6, 2.3, 3.0, 3.6, 4.5, 5.08, 5.17, 5.25, 5.35, 5.55, 6.3, 7.72, 8.7, 9.1]
    for name in ["light", "dark"] {
      let sheet = try ContactSheet(cell: cell, columns: 4, count: moments.count, isDark: name == "dark")
      var scene = SingularityScene()
      var next = 0
      for frame in 0...560 {
        let time = Double(frame) / 60
        scene.advance(to: time, Self.script(at: time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, String(format: "%.2f", time), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("singularity-\(name).png"))
    }
  }
}
