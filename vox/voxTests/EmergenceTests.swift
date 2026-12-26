import AppKit
import Metal
import XCTest

@testable import vox

final class EmergenceSceneTests: XCTestCase {
  private var scene = EmergenceScene()
  private var now: TimeInterval = 100

  private func play(_ count: Int, _ input: IndicatorInput) {
    for _ in 0..<count {
      scene.advance(to: now, input)
      now += 1.0 / 60
    }
  }

  func testWaitsForTheMicBeforeLightingUp() {
    play(60, .init(isLive: false, level: 1))
    XCTAssertEqual(scene.frame.opacity, 1)
    XCTAssertEqual(scene.frame.light, 0)
    XCTAssertEqual(scene.frame.drift, 0)
    XCTAssertEqual(scene.frame.flow, 0)
    XCTAssertEqual(scene.frame.voice, 0)
    play(24, .init())
    XCTAssertGreaterThan(scene.frame.light, 0.95)
    XCTAssertGreaterThan(scene.frame.drift, 0)
    XCTAssertEqual(scene.frame.order, 0)
  }

  func testTwoFramesToHearAWordAndNearlyASecondToReachTheFarthestLights() {
    play(60, .init())
    play(2, .init(level: 0.6))
    XCTAssertGreaterThan(scene.frame.voice, 0.6)
    XCTAssertGreaterThan(scene.frame.echo[0], 0.25)
    XCTAssertEqual(scene.frame.echo[15], 0)
    play(51, .init())
    XCTAssertGreaterThan(scene.frame.echo[15], scene.frame.echo[0] + 0.23)
    play(48, .init())
    XCTAssertLessThan(scene.frame.echo.max(), 0.01)
  }

  func testThePatternHoldsThroughAPauseBetweenWords() {
    play(90, .init(level: 0.55))
    let before = scene.frame.order
    XCTAssertGreaterThan(before, 0.4)
    play(120, .init())
    XCTAssertEqual(scene.frame.order, before, accuracy: 0.05)
    play(60, .init(level: 0.55))
    XCTAssertGreaterThan(scene.frame.order, before + 0.14)
    let last = scene.frame.order
    play(65, .init(phase: .transcribing))
    XCTAssertEqual(scene.frame.order, last)
  }

  func testSignalsMoveFasterDuringTranscriptionAndSettleAfterOneWave() {
    play(60, .init())
    let start = scene.frame.flow
    play(60, .init(phase: .transcribing))
    XCTAssertGreaterThan(scene.frame.flow - start, 1.5)
    XCTAssertGreaterThan(scene.frame.working, 0.95)
    play(19, .init(phase: .success))
    XCTAssertGreaterThan(scene.frame.release, 0.85)
    play(44, .init(phase: .success))
    XCTAssertLessThan(scene.frame.release, 0.01)
    XCTAssertEqual(scene.frame.wave, 1)
    XCTAssertGreaterThan(scene.frame.done, 0.98)
  }

  func testOnErrorTheNetworkSlowsWithoutTheSuccessWave() {
    play(60, .init(phase: .transcribing))
    play(75, .init(phase: .error))
    let start = scene.frame.flow
    play(60, .init(phase: .error))
    XCTAssertLessThan(scene.frame.flow - start, 0.09)
    XCTAssertEqual(scene.frame.release, 0)
    XCTAssertGreaterThan(scene.frame.fault, 0.99)
  }

  func testReduceMotionStopsTheCameraButLightStillTravels() {
    play(90, .init(level: 0.5, reduceMotion: true, fillsDisplay: true))
    XCTAssertGreaterThan(scene.frame.echo[15], 0.9)
    XCTAssertEqual(scene.frame.breath, 0)
    XCTAssertTrue((0.1...0.3).contains(scene.frame.flow))
    play(60, .init(phase: .transcribing, reduceMotion: true, fillsDisplay: true))
    XCTAssertEqual(scene.frame.motion, 0)
    XCTAssertEqual(scene.frame.drift, 0)
    XCTAssertTrue((0.3...0.6).contains(scene.frame.flow))
  }

  func testBothViewsDisappearByClosingTime() {
    let frames = Int(ceil(EmergenceScene.closingTime * 60))
    for phase in [IndicatorPhase.listening, .transcribing, .success, .error] {
      for wide in [false, true] {
        play(40, .init(phase: phase, fillsDisplay: wide))
        XCTAssertEqual(scene.frame.opacity, 1)
        play(frames, .init(phase: phase, isLeaving: true, fillsDisplay: wide))
        XCTAssertEqual(scene.frame.opacity, 0)
      }
    }
  }

  func testReturningFromSleepAdvancesOneSlowFrame() {
    play(60, .init(level: 0.5))
    var next = scene
    next.advance(to: now + 0.1, .init(level: 0.3))
    scene.advance(to: now + 90, .init(level: 0.3))
    let size = EmergenceScene.designSize
    XCTAssertEqual(scene.uniforms(for: size), next.uniforms(for: size))
  }

  func testFrequentPhaseChangesKeepTheNetworkWithinBounds() {
    var random = SeededRNG(seed: 33)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for index in 0..<1400 {
      let input = IndicatorInput(
        phase: phases[Int.random(in: phases.indices, using: &random)],
        isLive: Bool.random(using: &random), isLeaving: Bool.random(using: &random),
        level: Float.random(in: 0...1, using: &random), reduceMotion: Bool.random(using: &random),
        fillsDisplay: Bool.random(using: &random))
      if index.isMultiple(of: 91) { now += 10 }
      let before = scene.frame
      play(4, input)
      let next = scene.frame
      XCTAssertTrue((0...1).contains(next.opacity))
      XCTAssertTrue((0...1).contains(next.order))
      XCTAssertTrue((0...0.22).contains(next.flow - before.flow))
      XCTAssertTrue((0...0.13).contains(next.drift - before.drift))
      let bytes = scene.uniforms(for: EmergenceScene.designSize)
      XCTAssertTrue(bytes.withUnsafeBytes { $0.bindMemory(to: Float.self).allSatisfy(\.isFinite) })
    }
  }
}

final class EmergenceRenderingTests: XCTestCase {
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

  func testOnlyFullScreenImmersesTheViewer() {
    for size in IndicatorSize.allCases {
      XCTAssertEqual(RecordingAnimationStyle.emergence.fillsDisplay(at: size), size == .fullScreen)
      XCTAssertFalse(RecordingAnimationStyle.singularity.fillsDisplay(at: size))
    }
  }

  func testTheUniformsMatchTheMetalLayout() {
    var scene = EmergenceScene()
    for tick in 0..<120 {
      scene.advance(to: Double(tick) / 60, .init(level: Float(tick % 13) / 22, fillsDisplay: true))
    }
    let size = CGSize(width: 960, height: 540)
    let values = scene.frame
    var fields: [Float] = [
      960, 540, values.opacity, 1,
      values.light, values.motion, values.voice, values.breath,
      values.drift, values.flow, values.order, values.working,
      values.done, values.release, values.wave, values.fault
    ]
    fields += (0..<16).map { values.echo[$0] }
    XCTAssertEqual(scene.uniforms(for: size), fields.withUnsafeBytes { Array($0) })
    let layout = """
      struct Uniforms {
        float2 resolution;
        float opacity, fillsDisplay;
        float light, motion, voice, breath;
        float drift, flow, order, working;
        float done, release, wave, fault;
        float echo[16];
      };
      """
    XCTAssertTrue(EmergenceShader.source.contains(layout))
  }

  func testTheFloatingNetworkLeavesTheEdgesClearInEveryPhase() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(EmergenceScene.painter)
    let size = CGSize(width: 492, height: 448)
    var scene = EmergenceScene()
    for tick in 0...522 {
      let time = Double(tick) / 60
      scene.advance(to: time, Self.script(at: time))
      guard [25, 147, 270, 322, 522].contains(tick) else { continue }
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
      }
    }
  }

  func testEveryQuadrantHasLightsInLandscapeAndPortrait() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(EmergenceScene.painter)
    var scene = EmergenceScene()
    for tick in 0...120 {
      scene.advance(to: Double(tick) / 60, .init(level: 0.5, fillsDisplay: true))
    }
    for size in [CGSize(width: 960, height: 540), CGSize(width: 540, height: 960)] {
      let image = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
      let data = try XCTUnwrap(image.dataProvider?.data)
      let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
      var lights = [Int](repeating: 0, count: 4)
      for row in stride(from: 0, to: image.height, by: 3) {
        for column in stride(from: 0, to: image.width, by: 3) {
          let offset = row * image.bytesPerRow + column * 4
          guard pixels[offset + 3] >= 250 else {
            return XCTFail("Transparent hole at (\(column), \(row))")
          }
          if max(pixels[offset], pixels[offset + 2]) > 90 {
            lights[(row < image.height / 2 ? 0 : 2) + (column < image.width / 2 ? 0 : 1)] += 1
          }
        }
      }
      XCTAssertTrue(lights.allSatisfy { $0 > 65 }, "Lights per quadrant at \(size) were \(lights)")
    }
  }

  func testRenderStoryboard() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"] else {
      throw XCTSkip("set VOX_RENDER_QA_DIR to render the Emergence storyboard")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let painter = try XCTUnwrap(EmergenceScene.painter)
    let cell = CGSize(width: 492, height: 448)
    let moments = [0.4, 1.1, 1.6, 2.3, 3.0, 3.6, 4.5, 5.08, 5.17, 5.25, 5.35, 5.55, 6.3, 7.72, 8.7, 9.1]
    var full = EmergenceScene()
    let wide = CGSize(width: 1920, height: 1080)
    for tick in 0...382 {
      let time = Double(tick) / 60
      var input = Self.script(at: time)
      input.fillsDisplay = true
      full.advance(to: time, input)
      guard [79, 164, 262, 314, 380].contains(tick) else { continue }
      let image = try XCTUnwrap(painter.image(full.uniforms(for: wide), size: wide)).image
      let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
      try png.write(to: folder.appendingPathComponent("wide-\(tick).png"))
    }
    for name in ["light", "dark"] {
      let sheet = try ContactSheet(cell: cell, columns: 4, count: moments.count, isDark: name == "dark")
      var scene = EmergenceScene()
      var next = 0
      for frame in 0...560 {
        let time = Double(frame) / 60
        scene.advance(to: time, Self.script(at: time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, String(format: "%.2f", time), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("emergence-\(name).png"))
    }
  }
}
