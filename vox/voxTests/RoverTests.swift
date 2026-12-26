import AppKit
import XCTest
import simd

@testable import vox

final class RoverSceneTests: XCTestCase {
  /// Steps the scene at 60 frames a second and calls `check` after every frame.
  private func play(
    _ scene: inout RoverScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: IndicatorInput, check: (RoverScene) -> Void = { _ in }
  ) {
    for frame in 0..<Int((duration * 60).rounded()) {
      scene.advance(to: start + Double(frame) / 60, input)
      check(scene)
    }
  }

  private func eyesOpen(_ scene: RoverScene) -> Float { max(scene.frame.lids.x, scene.frame.lids.y) }

  // MARK: Listening

  func testKeepsHisEyesShutUntilTheMicIsLive() {
    var scene = RoverScene(seed: 1)
    play(&scene, for: 1, .init(isLive: false)) { XCTAssertLessThan(self.eyesOpen($0), 0.02) }
    play(&scene, from: 101, for: 0.25, .init())
    XCTAssertGreaterThan(eyesOpen(scene), 0.9, "he must look at you as soon as he hears you")
  }

  func testTheVoiceLightsHisEarsAndItsSilenceDarkensThem() {
    var scene = RoverScene(seed: 1)
    play(&scene, for: 1, .init(level: 0))
    let quiet = scene.frame.ears.x
    play(&scene, from: 101, for: 0.1, .init(level: 0.7))
    XCTAssertGreaterThan(scene.frame.ears.x, quiet + 0.4)
    play(&scene, from: 101.1, for: 0.8, .init(level: 0))
    XCTAssertEqual(scene.frame.ears.x, quiet, accuracy: 0.05)
  }

  func testHoldsAHandToHisEarWhenHeHearsNothing() {
    var scene = RoverScene(seed: 1)
    play(&scene, for: Double(RoverScene.patience) - 0.2, .init(level: 0.05))
    XCTAssertFalse(scene.isCuppingEar)
    play(&scene, from: 102.4, for: 0.4, .init(level: 0.05))
    XCTAssertTrue(scene.isCuppingEar)
    play(&scene, from: 102.8, for: 0.8, .init(level: 0.05))
    XCTAssertGreaterThan(scene.pose.right.wrist.y, 1.1, "the hand must be up at the ear")

    play(&scene, from: 103.6, for: 0.1, .init(level: 0.6))
    XCTAssertFalse(scene.isCuppingEar, "a word brings him back")
  }

  // MARK: Results

  func testJumpsForJoyAndLandsOnTheDesk() {
    for seed in UInt64(1)...8 {
      var scene = RoverScene(seed: seed)
      play(&scene, for: 1, .init(phase: .transcribing))
      var highest: Float = 0
      play(&scene, from: 101, for: 0.9, .init(phase: .success)) { highest = max(highest, $0.pose.at.y) }
      XCTAssertGreaterThan(highest, 0.3)
      XCTAssertEqual(scene.pose.at.y, 0, accuracy: 0.001, "seed \(seed)")
      XCTAssertEqual(scene.confetti.count, 18)
      play(&scene, from: 101.9, for: 0.6, .init(phase: .success))
      XCTAssertGreaterThan(scene.pose.right.thumbsUp, 0.9)
    }
  }

  func testComesDownFromAJumpWhenTheNextDictationStarts() {
    var scene = RoverScene(seed: 1)
    play(&scene, for: 1, .init(phase: .transcribing))
    play(&scene, from: 101, for: 0.35, .init(phase: .success))
    let height = scene.pose.at.y
    XCTAssertGreaterThan(height, 0.3)
    play(&scene, from: 101.35, for: 1.0 / 60, .init(phase: .listening, isLive: false))
    XCTAssertEqual(scene.pose.at.y, height, accuracy: 0.05, "he must not drop at once")
    play(&scene, from: 101.37, for: 0.5, .init(phase: .listening))
    XCTAssertEqual(scene.pose.at.y, 0, accuracy: 0.001)
  }

  func testHangsHisHeadWhenItFails() {
    var scene = RoverScene(seed: 1)
    play(&scene, for: 1, .init(phase: .transcribing))
    let before = scene.pose.head.y
    play(&scene, from: 101, for: 1.4, .init(phase: .error))
    XCTAssertGreaterThan(scene.pose.head.y, before + 0.2)
    XCTAssertGreaterThan(scene.pose.sad, 0.95)
    XCTAssertLessThan(scene.pose.smile, 0)
  }

  // MARK: Coming and going

  func testIsGoneWhenTheWindowGoes() {
    var scene = RoverScene(seed: 1)
    play(&scene, for: 1, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03)
    play(&scene, from: 101, for: RoverScene.closingTime + 0.034, .init(isLeaving: true))
    XCTAssertLessThan(scene.presence, 0.01)
    play(&scene, from: 102, for: 0.5, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03, "called back while leaving, he returns")
  }

  func testReduceMotionKeepsHimOnTheDesk() {
    var scene = RoverScene(seed: 1)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for (index, phase) in phases.enumerated() {
      play(
        &scene, from: 100 + Double(index) * 2, for: 2, .init(phase: phase, level: 0.6, reduceMotion: true)
      ) {
        XCTAssertEqual($0.pose.at.y, 0)
        XCTAssertEqual($0.presence, 1)
        XCTAssertTrue($0.confetti.isEmpty)
        XCTAssertLessThan(abs($0.pose.lean.x), 0.5, "no spinning")
      }
    }
  }

  // MARK: Smoothness

  /// Plays random dictations with pauses in them. Whatever happens, no part of him may
  /// leave its limits or get from one place to another without the way between.
  func testNothingBreaksOrPopsWhateverHappens() {
    var random = SeededRNG(seed: 42)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for seed in UInt64(1)...30 {
      var scene = RoverScene(seed: seed)
      var input = IndicatorInput(isLive: false)
      var now: TimeInterval = 100
      var last: RoverPose?
      for frame in 0..<900 {
        if frame % 25 == 0, Bool.random(using: &random) {
          input.phase = phases.randomElement(using: &random) ?? .listening
          input.isLive = Int.random(in: 0..<4, using: &random) > 0
          input.isLeaving = Int.random(in: 0..<8, using: &random) == 0
        }
        input.level = Float.random(in: 0...1, using: &random)
        let isPause = Int.random(in: 0..<200, using: &random) == 0
        now += isPause ? 3 : 1.0 / 60
        scene.advance(to: now, input)

        let pose = scene.pose
        XCTAssertTrue(scene.uniformsAreFinite, "seed \(seed), frame \(frame)")
        XCTAssertTrue((0.49...1.31).contains(pose.stretch))
        XCTAssertTrue((0...0.40).contains(pose.at.y))
        if let last, !isPause {
          let place = "seed \(seed), frame \(frame), \(input.phase)"
          XCTAssertLessThan(distance(pose.right.wrist, last.right.wrist), 0.26, place)
          XCTAssertLessThan(distance(pose.left.wrist, last.left.wrist), 0.26, place)
          XCTAssertLessThan(distance(pose.head, last.head), 0.22, place)
          XCTAssertLessThan(abs(pose.stretch - last.stretch), 0.20, place)
          XCTAssertLessThan(abs(pose.at.y - last.at.y), 0.08, place)
        }
        last = pose
      }
    }
  }
}

extension RoverScene {
  fileprivate var uniformsAreFinite: Bool {
    uniforms(for: CGSize(width: 328, height: 400)).withUnsafeBytes { bytes in
      bytes.bindMemory(to: Float.self).allSatisfy(\.isFinite)
    }
  }
}

final class RoverRenderingTests: XCTestCase {
  func testShaderCompilesAndDrawsHimInTheMiddleOfAClearPicture() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(RoverScene.painter, "the shader doesn't compile")
    var scene = RoverScene(seed: 1)
    for frame in 0..<90 { scene.advance(to: 100 + Double(frame) / 60, .init(level: 0.5)) }
    let size = CGSize(width: 328, height: 400)
    let bitmap = NSBitmapImageRep(
      cgImage: try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image)

    for corner in [(1, 1), (326, 1), (1, 398), (326, 398)] {
      let color = try XCTUnwrap(bitmap.colorAt(x: corner.0, y: corner.1))
      XCTAssertEqual(color.alphaComponent, 0, accuracy: 0.01, "nothing may touch the window's edge")
    }
    let shell = try XCTUnwrap(bitmap.colorAt(x: 125, y: 130)?.usingColorSpace(.sRGB))
    XCTAssertEqual(shell.alphaComponent, 1, accuracy: 0.01)
    XCTAssertGreaterThan(shell.redComponent, 0.7)
    XCTAssertLessThan(shell.blueComponent, 0.45, "his shell is orange")
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    // 18 confetti pieces of 16 bytes follow the fixed part. A field that is added on one
    // side only would shift everything after it.
    let bytes = RoverScene(seed: 1).uniforms(for: CGSize(width: 10, height: 10))
    XCTAssertEqual(bytes.count, MemoryLayout<RoverUniforms>.stride + 18 * 16)
    XCTAssertEqual(bytes.count % 16, 0)
    let declared = RoverShader.source.components(separatedBy: "struct Uniforms {")[1]
      .components(separatedBy: "};")[0]
    XCTAssertEqual(Self.size(ofFields: declared), bytes.count)
  }

  /// Adds up the fields of a Metal struct that holds floats and vectors only.
  private static func size(ofFields source: String) -> Int {
    var total = 0
    for line in source.split(separator: "\n") {
      let code = line.components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces)
      let size = code.hasPrefix("float4") ? 16 : code.hasPrefix("float2") ? 8 : code.hasPrefix("float") ? 4 : 0
      for name in code.split(separator: ",") where size > 0 {
        let count = name.split(separator: "[").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } ?? 1
        total += size * count
      }
    }
    return total
  }

  /// Plays two whole dictations and saves their key moments, over a dark and a light
  /// page. For judging by eye. Runs only when VOX_RENDER_QA_DIR is set.
  func testRenderStoryboard() throws {
    let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"]
    try XCTSkipIf(path == nil, "set VOX_RENDER_QA_DIR to render QA snapshots")
    let folder = URL(fileURLWithPath: path ?? "")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let painter = try XCTUnwrap(RoverScene.painter)

    let moments: [TimeInterval] = [
      0.05, 0.12, 0.30, 0.60, 1.40, 2.35, 5.60, 6.20, 6.60, 7.20, 7.60,
      8.10, 8.17, 8.30, 8.50, 8.64, 8.90, 9.40, 9.70, 9.80, 10.60, 11.20, 12.40
    ]
    let cell = CGSize(width: 328, height: 400)
    for (isDark, name) in [(true, "dark"), (false, "light")] {
      let sheet = try ContactSheet(cell: cell, columns: 6, count: moments.count, isDark: isDark)
      var scene = RoverScene(seed: 7)
      var next = 0
      for frame in 0..<Int(12.5 * 60) {
        let time = Double(frame) / 60
        if frame == 600 { scene = RoverScene(seed: 7) }
        scene.advance(to: 200 + time, Self.script(time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, String(format: "%.2f", moments[next]), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("rover-\(name).png"))
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    switch time {
    case ..<0.2: return .init(isLive: false)
    case ..<2.4: return .init(level: Float(0.42 + 0.26 * sin(time * 24) + 0.12 * sin(time * 7)))
    case ..<6.4: return .init(level: 0.06)
    case ..<8.0: return .init(phase: .transcribing)
    case ..<9.6: return .init(phase: .success)
    case ..<10.0: return .init(phase: .success, isLeaving: true)
    case ..<10.2: return .init(phase: .transcribing)
    default: return .init(phase: .error)
    }
  }
}
