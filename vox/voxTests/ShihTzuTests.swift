import AppKit
import XCTest
import simd

@testable import vox

final class ShihTzuSceneTests: XCTestCase {
  /// Steps the scene at 60 frames a second and calls `check` after every frame.
  private func play(
    _ scene: inout ShihTzuScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: IndicatorInput, check: (ShihTzuScene) -> Void = { _ in }
  ) {
    for frame in 0..<Int((duration * 60).rounded()) {
      scene.advance(to: start + Double(frame) / 60, input)
      check(scene)
    }
  }

  private func highestPaw(_ scene: ShihTzuScene) -> Float {
    max(scene.pose.left.offset.y, scene.pose.right.offset.y)
  }

  // MARK: Listening

  func testSleepsUntilTheMicIsLive() {
    var scene = ShihTzuScene(seed: 1)
    play(&scene, for: 1, .init(isLive: false)) { XCTAssertLessThan($0.pose.lids.max(), 0.02) }
    play(&scene, from: 101, for: 0.30, .init())
    XCTAssertGreaterThan(scene.pose.lids.min(), 0.9, "she must look at you as soon as she hears you")
  }

  func testTiltsHerHeadToBothSidesWhileSheListens() {
    var scene = ShihTzuScene(seed: 1)
    var most: Float = 0, least: Float = 0
    play(&scene, for: 25, .init(level: 0.6)) {
      most = max(most, $0.pose.head.z)
      least = min(least, $0.pose.head.z)
    }
    XCTAssertGreaterThan(most, 0.25)
    XCTAssertLessThan(least, -0.25)
  }

  func testWagsMoreWhenYouSpeak() {
    func reach(_ level: Float) -> Float {
      var scene = ShihTzuScene(seed: 1), most: Float = 0
      play(&scene, for: 1, .init(level: level))
      play(&scene, from: 101, for: 2, .init(level: level)) { most = max(most, abs($0.pose.tail.x)) }
      return most
    }
    XCTAssertGreaterThan(reach(0.7), reach(0) * 2)
    XCTAssertGreaterThan(reach(0), 0.03, "a little, always")
  }

  func testHoldsOutAPawWhenSheHearsNothing() {
    var scene = ShihTzuScene(seed: 1)
    play(&scene, for: Double(ShihTzuScene.patience) - 0.2, .init(level: 0.05))
    XCTAssertFalse(scene.isAsking)
    play(&scene, from: 102.4, for: 1.2, .init(level: 0.05))
    XCTAssertTrue(scene.isAsking)
    XCTAssertGreaterThan(highestPaw(scene), 0.25)

    play(&scene, from: 103.6, for: 0.1, .init(level: 0.6))
    XCTAssertFalse(scene.isAsking, "a word brings her back")
    play(&scene, from: 103.7, for: 0.8, .init(level: 0.6))
    XCTAssertEqual(highestPaw(scene), 0, accuracy: 0.02)
  }

  // MARK: Results

  func testLicksHerNoseWhileTheTextIsOnItsWay() {
    var scene = ShihTzuScene(seed: 1), furthest: Float = 0
    play(&scene, for: 1, .init())
    play(&scene, from: 101, for: 2, .init(phase: .transcribing)) {
      if $0.pose.tongueBend > 1.5 { furthest = max(furthest, $0.pose.tongue) }
    }
    XCTAssertGreaterThan(furthest, 0.7)
  }

  func testJumpsLandsAndWaves() {
    for seed in UInt64(1)...8 {
      var scene = ShihTzuScene(seed: seed)
      play(&scene, for: 1, .init(phase: .transcribing))
      var highest: Float = 0
      play(&scene, from: 101, for: 0.7, .init(phase: .success)) { highest = max(highest, $0.pose.at.y) }
      XCTAssertGreaterThan(highest, 0.14)
      XCTAssertEqual(scene.pose.at.y, 0, accuracy: 0.001, "seed \(seed)")
      play(&scene, from: 101.7, for: 0.6, .init(phase: .success))
      XCTAssertGreaterThan(highestPaw(scene), 0.6)
      XCTAssertGreaterThan(scene.pose.tongue, 0.4)
      play(&scene, from: 102.3, for: 2, .init(phase: .success))
      XCTAssertEqual(highestPaw(scene), 0, accuracy: 0.02, "one wave, then she is calm")
    }
  }

  func testComesDownFromAJumpWhenTheNextDictationStarts() {
    var scene = ShihTzuScene(seed: 1)
    play(&scene, for: 1, .init(phase: .transcribing))
    play(&scene, from: 101, for: 0.34, .init(phase: .success))
    let height = scene.pose.at.y
    XCTAssertGreaterThan(height, 0.14)
    play(&scene, from: 101.34, for: 1.0 / 60, .init(isLive: false))
    XCTAssertEqual(scene.pose.at.y, height, accuracy: 0.03, "she must not drop at once")
    play(&scene, from: 101.36, for: 0.5, .init())
    XCTAssertEqual(scene.pose.at.y, 0, accuracy: 0.001)
  }

  func testLooksUpWithHerEarsDownWhenItFails() {
    var scene = ShihTzuScene(seed: 1)
    play(&scene, for: 1, .init(phase: .transcribing))
    let before = scene.pose.head.y
    play(&scene, from: 101, for: 1.6, .init(phase: .error))
    XCTAssertGreaterThan(scene.pose.head.y, before + 0.2)
    XCTAssertGreaterThan(scene.pose.browsSad, 0.9)
    XCTAssertGreaterThan(scene.pose.earsBack, 0.9)
    XCTAssertGreaterThan(scene.pose.gaze.y, 0.4)
  }

  // MARK: Coming and going

  func testIsGoneWhenTheWindowGoes() {
    var scene = ShihTzuScene(seed: 1)
    play(&scene, for: 1, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03)
    play(&scene, from: 101, for: ShihTzuScene.closingTime + 0.034, .init(isLeaving: true))
    XCTAssertLessThan(scene.presence, 0.01)
    play(&scene, from: 102, for: 0.5, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03, "called back while leaving, she returns")
  }

  func testReduceMotionKeepsHerSitting() {
    var scene = ShihTzuScene(seed: 1)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for (index, phase) in phases.enumerated() {
      play(
        &scene, from: 100 + Double(index) * 2, for: 2, .init(phase: phase, level: 0.6, reduceMotion: true)
      ) {
        XCTAssertEqual($0.pose.at.y, 0)
        XCTAssertEqual($0.presence, 1)
        XCTAssertEqual($0.pose.tail.x, 0, accuracy: 0.001)
        XCTAssertLessThan(self.highestPaw($0), 0.05)
      }
    }
  }

  /// Settings takes her picture 3.4 seconds in, or up to a second later if she blinks.
  func testOpensHerEyesInTimeForHerPicture() {
    for seed in UInt64(1)...200 {
      var scene = ShihTzuScene(seed: seed)
      play(&scene, for: 3.4, .init(level: 0.5))
      var frames = 0
      while !scene.eyesAreOpen, frames < 60 {
        scene.advance(to: 103.4 + Double(frames) / 60, .init(level: 0.5))
        frames += 1
      }
      XCTAssertLessThan(frames, 60, "seed \(seed)")
    }
  }

  // MARK: Smoothness

  /// The cartoon has shoulders. Whatever the paw does, the leg has to reach it.
  func testTheCartoonsLegsReachHerPaws() throws {
    let joints = ShihTzuAnatomy.toon
    let wrist = joints.wrist
    var scene = ToonTottiScene(seed: 1)
    for frame in 0..<240 {
      scene.advance(to: 100 + Double(frame) / 60, .init(phase: .success, level: 0))
      let pose = scene.acting.pose, bones = pose.bones(joints)
      func moved(_ bone: ShihTzuBone) -> SIMD3<Float> { bone.turn * wrist + bone.offset }
      XCTAssertLessThan(distance(moved(bones[6]), moved(bones[14])), 0.16, "frame \(frame)")
    }
  }

  /// The tips of her hairs follow late, but they do arrive.
  func testHerHairComesToRest() {
    var scene = ShihTzuScene(seed: 1)
    play(&scene, for: 0.5, .init(phase: .success))
    let still = IndicatorInput(phase: .success, reduceMotion: true)
    play(&scene, from: 100.5, for: 3, still)
    for (bone, late) in zip(scene.bones, scene.trailing) {
      XCTAssertLessThan(distance(bone.x, late.x) + distance(bone.y, late.y) + distance(bone.z, late.z), 0.02)
    }
  }

  /// Plays random dictations with pauses in them. Whatever happens, no part of her may
  /// leave its limits or get from one place to another without the way between.
  func testNothingBreaksOrPopsWhateverHappens() {
    var random = SeededRNG(seed: 42)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for seed in UInt64(1)...20 {
      var scene = ShihTzuScene(seed: seed)
      var input = IndicatorInput(isLive: false)
      var now: TimeInterval = 100
      var last: ShihTzuPose?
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
        XCTAssertTrue((0.6...1.2).contains(pose.stretch))
        XCTAssertTrue((0...0.20).contains(pose.at.y))
        XCTAssertTrue((0...1).contains(pose.tongue))
        XCTAssertGreaterThanOrEqual(min(pose.left.offset.y, pose.right.offset.y), 0, "a paw below the desk")
        XCTAssertLessThan(abs(pose.head.z), 0.75)
        if let last, !isPause {
          let place = "seed \(seed), frame \(frame), \(input.phase)"
          XCTAssertLessThan(distance(pose.right.offset, last.right.offset), 0.20, place)
          XCTAssertLessThan(distance(pose.left.offset, last.left.offset), 0.20, place)
          XCTAssertLessThan(distance(pose.head, last.head), 0.22, place)
          XCTAssertLessThan(distance(pose.ears, last.ears), 0.20, place)
          XCTAssertLessThan(distance(pose.tail, last.tail), 0.25, place)
          XCTAssertLessThan(abs(pose.stretch - last.stretch), 0.08, place)
          XCTAssertLessThan(abs(pose.at.y - last.at.y), 0.05, place)
        }
        last = pose
      }
    }
  }
}

extension ShihTzuScene {
  fileprivate var uniformsAreFinite: Bool {
    uniforms(for: CGSize(width: 352, height: 400)).withUnsafeBytes { bytes in
      bytes.bindMemory(to: Float.self).allSatisfy(\.isFinite)
    }
  }
}

final class ShihTzuRenderingTests: XCTestCase {
  private static let moments: [TimeInterval] = [
    0.05, 0.30, 0.60, 1.40, 2.35, 5.60, 6.20, 7.45, 7.60, 8.10,
    8.30, 8.40, 8.64, 8.90, 9.40, 9.75, 10.40, 10.60, 11.20, 12.40
  ]

  /// Plays two dictations at 60 frames a second and hands over the key moments.
  private func play<Scene: ShaderScene>(
    _ make: () -> Scene, _ size: CGSize, _ show: (Int, NSBitmapImageRep) throws -> Void
  ) throws {
    let painter = try XCTUnwrap(Scene.painter, "the shader doesn't compile")
    var scene = make(), next = 0
    for frame in 0..<Int(12.5 * 60) {
      let time = Double(frame) / 60
      if frame == 600 { scene = make() }
      scene.advance(to: 200 + time, Self.script(time))
      guard next < Self.moments.count, time >= Self.moments[next] else { continue }
      let picture = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
      try show(next, NSBitmapImageRep(cgImage: picture))
      next += 1
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    switch time {
    case ..<0.4: return .init(isLive: false)
    case ..<2.4: return .init(level: Float(0.42 + 0.26 * sin(time * 24) + 0.12 * sin(time * 7)))
    case ..<6.4: return .init(level: 0.06)
    case ..<8.0: return .init(phase: .transcribing)
    case ..<9.6: return .init(phase: .success)
    case ..<10.0: return .init(phase: .success, isLeaving: true)
    case ..<10.2: return .init(phase: .transcribing)
    default: return .init(phase: .error)
    }
  }

  func testDrawsHerCoatAndCutsNothingOff() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    try check { ShihTzuScene(seed: 7) }
    try check { ToonTottiScene(seed: 7) }
  }

  private func check<Scene: ShaderScene>(_ make: () -> Scene) throws {
    let width = 352, height = 400
    try play(make, CGSize(width: width, height: height)) { index, picture in
      let moment = "\(Scene.self) at \(Self.moments[index]) s"
      func opacity(_ column: Int, _ row: Int) -> CGFloat { picture.colorAt(x: column, y: row)?.alphaComponent ?? 1 }
      let sides = (0..<height).map { max(opacity(0, $0), opacity(width - 1, $0)) }
      let ends = (0..<width).map { max(opacity($0, 0), opacity($0, height - 1)) }
      XCTAssertLessThan(sides.max() ?? 1, 0.05, "cut off at the side: \(moment)")
      XCTAssertLessThan(ends.max() ?? 1, 0.05, "cut off at the top or bottom: \(moment)")

      guard Self.moments[index] == 1.40 else { return }
      let chest = try XCTUnwrap(picture.colorAt(x: 188, y: 270)?.usingColorSpace(.sRGB))
      XCTAssertEqual(chest.alphaComponent, 1, accuracy: 0.01, "no holes in her coat")
      XCTAssertGreaterThan(chest.blueComponent, 0.6, "her chest is white")
    }
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    let bytes = ShihTzuScene(seed: 1).uniforms(for: CGSize(width: 10, height: 10))
    let declared = ShihTzuShader.source.components(separatedBy: "struct Uniforms {")[1]
      .components(separatedBy: "};")[0]
    XCTAssertEqual(Self.size(ofFields: declared), bytes.count)
    XCTAssertEqual(ToonTottiScene(seed: 1).uniforms(for: CGSize(width: 10, height: 10)).count, bytes.count)
    XCTAssertLessThanOrEqual(bytes.count, 4096, "Metal takes no more without a buffer")
    XCTAssertEqual(ShihTzuPose().bones(.real).count, ShihTzuPose.boneCount)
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

  /// Saves the key moments over a dark and a light page, for judging by eye. Runs only
  /// when VOX_RENDER_QA_DIR is set.
  func testRenderStoryboard() throws {
    let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"]
    try XCTSkipIf(path == nil, "set VOX_RENDER_QA_DIR to render QA snapshots")
    let folder = URL(fileURLWithPath: path ?? "")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try draw("totti", in: folder) { ShihTzuScene(seed: 7) }
    try draw("toon-totti", in: folder) { ToonTottiScene(seed: 7) }
  }

  private func draw<Scene: ShaderScene>(_ title: String, in folder: URL, _ make: () -> Scene) throws {
    let cell = CGSize(width: 352, height: 400)
    for (isDark, name) in [(true, "dark"), (false, "light")] {
      let sheet = try ContactSheet(cell: cell, columns: 5, count: Self.moments.count, isDark: isDark)
      try play(make, cell) { index, picture in
        sheet.add(try XCTUnwrap(picture.cgImage), String(format: "%.2f", Self.moments[index]), at: index)
      }
      try sheet.write(to: folder.appendingPathComponent("\(title)-\(name).png"))
    }
  }
}
