import AppKit
import XCTest
import simd

@testable import vox

final class VUMeterSceneTests: XCTestCase {
  private let zero = VUScale.deflection(0)

  /// Steps the scene at 60 frames a second and calls `check` after every frame.
  private func play(
    _ scene: inout VUMeterScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: (TimeInterval) -> IndicatorInput, check: (VUMeterScene) -> Void = { _ in }
  ) {
    for frame in 0..<Int((duration * 60).rounded()) {
      let time = Double(frame) / 60
      scene.advance(to: start + time, input(time))
      check(scene)
    }
  }

  /// The level of somebody who speaks: words of 0.8 s with syllables in them, and a pause
  /// after each word. `loudness` is the level of the loudest syllables.
  private func speech(_ loudness: Float) -> (TimeInterval) -> IndicatorInput {
    { time in
      let isWord = time.truncatingRemainder(dividingBy: 1.1) < 0.8
      return .init(level: isWord ? loudness - 0.14 * Float(1 - abs(sin(time * .pi * 4.5))) : 0.08)
    }
  }

  // MARK: Scale

  func testTheMarksStandWhereARealMeterHasThem() {
    let marks: [(vu: Float, deflection: Float)] = [
      (-20, 0.071), (-10, 0.224), (-7, 0.316), (-5, 0.398), (-3, 0.501), (-2, 0.562), (-1, 0.631),
      (0, 0.708), (1, 0.794), (2, 0.891), (3, 1)
    ]
    for mark in marks {
      XCTAssertEqual(VUScale.deflection(mark.vu), mark.deflection, accuracy: 0.001, "\(mark.vu) VU")
    }
    XCTAssertEqual(VUScale.angle(0), -VUScale.angle(1), "the scale is symmetric")
  }

  // MARK: Listening

  func testStaysDarkUntilTheMicIsLiveAndThenWarmsUpAtOnce() {
    var scene = VUMeterScene()
    play(&scene, for: 1, { _ in .init(isLive: false, level: 0.6) }) {
      XCTAssertEqual($0.heat, 0)
      XCTAssertEqual($0.lamp.w, 0)
      XCTAssertEqual($0.needle.value, 0)
    }
    play(&scene, from: 101, for: 0.33, { _ in .init(level: 0.06) })
    XCTAssertGreaterThan(scene.heat, 0.9)
    XCTAssertGreaterThan(scene.lamp.w, 0.95)
    XCTAssertGreaterThan(scene.lamp.x, scene.lamp.y * 10, "the lamp must be red")
  }

  /// The standard for VU meters: a sudden tone shows after 300 ms, and the needle swings
  /// a little too far.
  func testTheNeedleRisesLikeARealOne() {
    var scene = VUMeterScene()
    // Long enough for the gain to settle, then silence.
    play(&scene, for: 6, { _ in .init(level: 0.5) })
    let tone = scene.needle.value
    play(&scene, from: 106, for: 1.5, { _ in .init(level: 0) })
    XCTAssertLessThan(scene.needle.value, 0.05)

    var arrival: TimeInterval?
    var highest: Float = 0
    var time: TimeInterval = 0
    play(&scene, from: 107.5, for: 1.2, { _ in .init(level: 0.5) }) {
      time += 1.0 / 60
      if arrival == nil, $0.needle.value >= tone * 0.99 { arrival = time }
      highest = max(highest, $0.needle.value)
    }
    XCTAssertEqual(arrival ?? 0, 0.3, accuracy: 0.04)
    XCTAssertGreaterThan(highest, tone * 1.01)
    XCTAssertLessThan(highest, tone * 1.10)
  }

  /// Quiet or loud, close to the mic or far from it: everybody gets the same picture.
  func testSpeechPlaysBelowZeroForEveryVoice() {
    for loudness: Float in [0.36, 0.48, 0.62] {
      var scene = VUMeterScene()
      play(&scene, for: 4, speech(loudness))
      var readings: [Float] = []
      play(&scene, from: 104, for: 8, speech(loudness)) {
        readings.append($0.needle.value)
        XCTAssertLessThan($0.peak, 0.01, "PEAK is for loud words, loudness \(loudness)")
      }
      readings.sort()
      let usual = readings[readings.count / 2]
      XCTAssertGreaterThan(usual, VUScale.deflection(-9), "loudness \(loudness)")
      XCTAssertLessThan(usual, VUScale.deflection(-1), "loudness \(loudness)")
      let red = Float(readings.filter { $0 > zero }.count) / Float(readings.count)
      XCTAssertLessThan(red, 0.12, "loudness \(loudness)")
      XCTAssertGreaterThan(readings[readings.count * 95 / 100], VUScale.deflection(-3))
    }
  }

  func testALoudWordGoesIntoTheRedAndLightsPeak() {
    var scene = VUMeterScene()
    play(&scene, for: 4, speech(0.46))
    var highest: Float = 0, brightest: Float = 0
    play(&scene, from: 104, for: 0.5, { _ in .init(level: 0.64) }) {
      highest = max(highest, $0.needle.value)
      brightest = max(brightest, $0.peak)
    }
    XCTAssertGreaterThan(highest, VUScale.deflection(1))
    XCTAssertGreaterThan(brightest, 0.95)
    play(&scene, from: 104.5, for: 1.6, speech(0.46))
    XCTAssertLessThan(scene.peak, 0.03, "PEAK must fade")
  }

  // MARK: Transcribing and results

  func testLeansOnAMiddleValueWhileItTranscribes() {
    var scene = VUMeterScene()
    play(&scene, for: 2, speech(0.5))
    play(&scene, from: 102, for: 1, { _ in .init(phase: .transcribing) })
    var needle: [Float] = [], lamp: [Float] = []
    play(&scene, from: 103, for: 3, { _ in .init(phase: .transcribing) }) {
      needle.append($0.needle.value)
      lamp.append($0.lamp.w)
      XCTAssertGreaterThan($0.lamp.x, $0.lamp.y * 2)
      XCTAssertGreaterThan($0.lamp.y, $0.lamp.z * 5, "the lamp must be amber")
    }
    let low = needle.min() ?? 0, high = needle.max() ?? 0
    XCTAssertGreaterThan(low, 0.38)
    XCTAssertLessThan(high, 0.54)
    XCTAssertGreaterThan(high - low, 0.03, "it must not look frozen")
    XCTAssertGreaterThan((lamp.max() ?? 0) - (lamp.min() ?? 0), 0.5, "the lamp must pulse")
  }

  func testSuccessSwingsUpAndSettlesExactlyOnZero() {
    var scene = VUMeterScene()
    play(&scene, for: 2, { _ in .init(phase: .transcribing) })
    let heat = scene.heat
    var highest: Float = 0, hottest: Float = 0
    play(&scene, from: 102, for: 1.2, { _ in .init(phase: .success) }) {
      highest = max(highest, $0.needle.value)
      hottest = max(hottest, $0.heat)
    }
    XCTAssertGreaterThan(highest, zero + 0.05, "it must swing past 0 first")
    XCTAssertGreaterThan(hottest, heat + 0.1, "the light must warm for a moment")
    XCTAssertGreaterThan(scene.lamp.y, scene.lamp.x * 5, "the lamp must be green")
    play(&scene, from: 103.2, for: 0.6, { _ in .init(phase: .success) }) {
      XCTAssertEqual($0.needle.value, self.zero, accuracy: 0.004)
    }
  }

  func testAnErrorCutsTheLightAndTheNeedleBouncesOnce() {
    var scene = VUMeterScene()
    play(&scene, for: 2, { _ in .init(phase: .transcribing) })
    var bounces = 0, height: Float = 0, last = scene.needle.value, isRising = false
    play(&scene, from: 102, for: 1.5, { _ in .init(phase: .error) }) {
      let value = $0.needle.value
      if value > last, !isRising { bounces += 1 }
      if value > last { height = max(height, value) }
      if value != last { isRising = value > last }
      last = value
    }
    XCTAssertEqual(bounces, 1)
    XCTAssertGreaterThan(height, 0.03)
    XCTAssertLessThan(height, 0.2)
    XCTAssertEqual(scene.needle.value, 0)
    XCTAssertLessThan(scene.frame.bulbs.w, 0.15, "the light must be out")
    XCTAssertGreaterThan(scene.frame.bulbs.w, 0.02, "but for a red rest")
    XCTAssertGreaterThan(scene.frame.bulbs.x, scene.frame.bulbs.y * 5)
    XCTAssertGreaterThan(scene.lamp.x, scene.lamp.y * 10, "the lamp must be red")
  }

  // MARK: Coming and going

  func testIsGoneWhenTheWindowGoes() {
    var scene = VUMeterScene()
    play(&scene, for: 1, speech(0.5))
    XCTAssertEqual(scene.presence, 1)
    play(&scene, from: 101, for: 0.1, { _ in .init(isLeaving: true) })
    XCTAssertLessThan(scene.heat, 0.3, "the light goes out first")
    XCTAssertGreaterThan(scene.presence, 0.7)
    play(&scene, from: 101.1, for: VUMeterScene.closingTime - 0.1, { _ in .init(isLeaving: true) })
    XCTAssertEqual(scene.presence, 0, accuracy: 0.001)
    play(&scene, from: 102, for: 0.5, { _ in .init() })
    XCTAssertEqual(scene.presence, 1, "called back while leaving, it returns")
  }

  func testReduceMotionKeepsEverythingCalm() {
    var scene = VUMeterScene()
    play(&scene, for: 2, { _ in .init(phase: .transcribing, reduceMotion: true) })
    let needle = scene.needle.value, lamp = scene.lamp.w, camera = scene.frame.camera
    play(&scene, from: 102, for: 2, { _ in .init(phase: .transcribing, reduceMotion: true) }) {
      XCTAssertEqual($0.needle.value, needle, accuracy: 0.002)
      XCTAssertEqual($0.lamp.w, lamp, accuracy: 0.002, "no pulsing")
      XCTAssertLessThan(distance($0.frame.camera, camera), 0.001)
      XCTAssertEqual($0.frame.size, 1)
    }
    play(&scene, from: 104, for: 1.5, { _ in .init(phase: .success, reduceMotion: true) }) {
      XCTAssertGreaterThanOrEqual($0.needle.value, needle - 0.002, "no step back")
      XCTAssertLessThanOrEqual($0.needle.value, self.zero + 0.001, "no overshoot")
      XCTAssertEqual($0.frame.needle.w, 0, "no light passes over the glass")
    }
    XCTAssertEqual(scene.needle.value, zero, accuracy: 0.002)
  }

  // MARK: Smoothness

  /// Plays random dictations with pauses in them. Whatever happens, nothing may leave its
  /// limits, and nothing may get from one place to another without the way between.
  func testNothingBreaksOrJumpsWhateverHappens() {
    var random = SeededRNG(seed: 42)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for run in 0..<40 {
      var scene = VUMeterScene()
      var input = IndicatorInput(isLive: false)
      input.reduceMotion = run % 5 == 0
      var now: TimeInterval = 100
      var last: VUMeterScene?
      for frame in 0..<900 {
        if frame % 20 == 0, Bool.random(using: &random) {
          input.phase = phases.randomElement(using: &random) ?? .listening
          input.isLive = Int.random(in: 0..<4, using: &random) > 0
          input.isLeaving = Int.random(in: 0..<8, using: &random) == 0
        }
        if frame % 2 == 0 { input.level = Float.random(in: 0...1, using: &random) }
        let isPause = Int.random(in: 0..<200, using: &random) == 0
        now += isPause ? 3 : 1.0 / 60
        scene.advance(to: now, input)

        let place = "run \(run), frame \(frame), \(input.phase)"
        XCTAssertTrue(scene.uniformsAreFinite, place)
        XCTAssertTrue((0...VUScale.stop).contains(scene.needle.value), place)
        XCTAssertTrue((0...1.35).contains(scene.heat), place)
        XCTAssertTrue((-0.01...2).contains(scene.lamp.w), place)
        XCTAssertTrue((0...1).contains(scene.peak) && (0...1).contains(scene.presence), place)
        XCTAssertTrue((0.8...1.05).contains(scene.frame.size), place)
        if let last, !isPause {
          XCTAssertLessThan(abs(scene.needle.value - last.needle.value), 0.15, place)
          XCTAssertLessThan(abs(scene.heat - last.heat), 0.35, place)
          XCTAssertLessThan(abs(scene.presence - last.presence), 0.15, place)
          XCTAssertLessThan(distance(scene.frame.camera, last.frame.camera), 0.02, place)
        }
        last = scene
      }
    }
  }
}

extension VUMeterScene {
  fileprivate var uniformsAreFinite: Bool {
    uniforms(for: CGSize(width: 380, height: 280)).withUnsafeBytes { bytes in
      bytes.bindMemory(to: Float.self).allSatisfy(\.isFinite)
    }
  }
}

final class VUMeterRenderingTests: XCTestCase {
  private static let size = CGSize(width: 380, height: 280)

  private func picture(_ input: IndicatorInput, after seconds: Double = 1.5) throws -> NSBitmapImageRep {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(VUMeterScene.painter, "the shader doesn't compile")
    var scene = VUMeterScene()
    for frame in 0..<Int(seconds * 60) { scene.advance(to: 100 + Double(frame) / 60, input) }
    let image = try XCTUnwrap(painter.image(scene.uniforms(for: Self.size), size: Self.size)).image
    return NSBitmapImageRep(cgImage: image)
  }

  private func color(_ picture: NSBitmapImageRep, _ column: Int, _ row: Int) throws -> NSColor {
    try XCTUnwrap(picture.colorAt(x: column, y: row)?.usingColorSpace(.sRGB))
  }

  func testShaderCompilesAndDrawsTheMeterOnAClearPicture() throws {
    let lit = try picture(.init(phase: .success), after: 1.8)
    for corner in [(1, 1), (378, 1), (1, 278), (378, 278)] {
      let color = try XCTUnwrap(lit.colorAt(x: corner.0, y: corner.1))
      XCTAssertEqual(color.alphaComponent, 0, accuracy: 0.01, "nothing may touch the window's edge")
    }
    let paper = try color(lit, 130, 130)
    XCTAssertEqual(paper.alphaComponent, 1, accuracy: 0.01)
    XCTAssertGreaterThan(paper.redComponent, 0.75, "the dial must be lit")
    XCTAssertGreaterThan(paper.redComponent, paper.blueComponent + 0.15, "with a warm light")
    let wood = try color(lit, 26, 130)
    XCTAssertGreaterThan(wood.redComponent, wood.blueComponent + 0.15, "the case is walnut")

    let dark = try color(try picture(.init(isLive: false)), 130, 130)
    XCTAssertLessThan(dark.brightnessComponent, paper.brightnessComponent - 0.2, "off is darker than on")
    XCTAssertLessThan(dark.saturationComponent, 0.25)
  }

  /// The dial is printed into a texture first. If that fails, the paper stays empty.
  func testTheScaleIsPrintedOnThePaper() throws {
    let picture = try picture(.init(phase: .error), after: 2)
    var red = 0
    for row in 80..<140 {
      for column in 240..<330 {
        let color = try color(picture, column, row)
        if color.redComponent > color.greenComponent + 0.25 { red += 1 }
      }
    }
    XCTAssertGreaterThan(red, 250, "the red zone is missing")
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    // A field that is added on one side only would shift everything after it.
    let bytes = VUMeterScene().uniforms(for: CGSize(width: 10, height: 10))
    XCTAssertEqual(bytes.count, MemoryLayout<VUMeterUniforms>.stride)
    XCTAssertEqual(bytes.count % 16, 0)
    let declared = VUMeterShader.source.components(separatedBy: "struct Uniforms {")[1]
      .components(separatedBy: "};")[0]
    XCTAssertEqual(Self.size(ofFields: declared), bytes.count)
  }

  /// Adds up the fields of a Metal struct that holds floats and vectors only, one on each
  /// line.
  private static func size(ofFields source: String) -> Int {
    source.split(separator: "\n").reduce(0) { total, line in
      let code = line.trimmingCharacters(in: .whitespaces)
      return total + (code.hasPrefix("float4") ? 16 : code.hasPrefix("float2") ? 8 : code.hasPrefix("float") ? 4 : 0)
    }
  }

  /// Plays a whole dictation and an error and saves their key moments, over a dark and a
  /// light page. For judging by eye. Runs only when VOX_RENDER_QA_DIR is set.
  func testRenderStoryboard() throws {
    let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"]
    try XCTSkipIf(path == nil, "set VOX_RENDER_QA_DIR to render QA snapshots")
    let folder = URL(fileURLWithPath: path ?? "")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let painter = try XCTUnwrap(VUMeterScene.painter)

    let moments: [(TimeInterval, String)] = [
      (0.05, "waking 0.05"), (0.20, "waking 0.20"), (0.32, "live +0.07"), (0.45, "live +0.20"),
      (1.00, "speaking"), (1.40, "loud word"), (1.72, "PEAK fades"), (2.35, "pause"),
      (4.15, "transcribing +0.15"), (4.60, "transcribing +0.60"), (5.10, "transcribing +1.10"),
      (5.70, "success +0.10"), (5.88, "success +0.28"), (6.08, "success +0.48"), (6.22, "success +0.62"),
      (7.00, "success +1.40"), (7.68, "leaving +0.08"), (7.76, "leaving +0.16"),
      (8.88, "error +0.08"), (8.96, "error +0.16"), (9.12, "error +0.32"), (10.4, "error +1.60")
    ]
    let cell = CGSize(width: 570, height: 420)
    for (isDark, name) in [(true, "dark"), (false, "light")] {
      let sheet = try ContactSheet(cell: cell, columns: 4, count: moments.count, isDark: isDark)
      var scene = VUMeterScene()
      var next = 0
      for frame in 0...Int(10.5 * 60) {
        let time = Double(frame) / 60
        scene.advance(to: 200 + time, Self.script(time))
        guard next < moments.count, time >= moments[next].0 else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, moments[next].1, at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("vu-deck-\(name).png"))
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    switch time {
    case ..<0.25: return .init(isLive: false)
    case ..<4.0:
      guard time.truncatingRemainder(dividingBy: 2.4) < 1.8 else { return .init(level: 0.06) }
      return .init(level: Float(0.49 + 0.23 * sin(time * 21) * (0.75 + 0.25 * sin(time * 5.3 + 1))))
    case ..<5.6: return .init(phase: .transcribing)
    case ..<7.6: return .init(phase: .success)
    case ..<7.9: return .init(phase: .success, isLeaving: true)
    case ..<8.8: return .init(phase: .transcribing)
    default: return .init(phase: .error)
    }
  }
}
