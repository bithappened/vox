import AppKit
import XCTest
import simd

@testable import vox

final class FirefliesSceneTests: XCTestCase {
  /// Steps the scene at 60 frames a second and calls `check` after every frame.
  private func play(
    _ scene: inout FirefliesScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: IndicatorInput, check: (FirefliesScene) -> Void = { _ in }
  ) {
    for frame in 0..<Int((duration * 60).rounded()) {
      scene.advance(to: start + Double(frame) / 60, input)
      check(scene)
    }
  }

  // MARK: Listening

  func testSitDarkInTheGrassUntilTheMicIsLive() {
    var scene = FirefliesScene(seed: 1)
    play(&scene, for: 1, .init(isLive: false)) { XCTAssertEqual($0.glow, 0) }
    XCTAssertTrue(scene.flies.allSatisfy { $0.wings < 0.01 }, "their wings are folded")
    let asleep = scene.height

    play(&scene, from: 101, for: 0.15, .init(level: 0.1))
    let awake = scene.flies.filter { $0.light > 0.02 }.count
    XCTAssertTrue((1..<FirefliesScene.count).contains(awake), "they wake one after another, not \(awake) at once")
    play(&scene, from: 101.15, for: 1.5, .init(level: 0.1))
    XCTAssertTrue(scene.flies.allSatisfy { $0.light > 0.1 })
    XCTAssertGreaterThan(scene.height, asleep + 0.3)
  }

  func testTheVoiceBrightensThem() {
    var scene = FirefliesScene(seed: 1)
    play(&scene, for: 2, .init(level: 0))
    var quiet: Float = 0
    play(&scene, from: 102, for: 0.5, .init(level: 0)) { quiet = max(quiet, $0.glow) }
    play(&scene, from: 102.5, for: 0.35, .init(level: 0.8))
    XCTAssertGreaterThan(scene.glow, quiet * 1.6)
    play(&scene, from: 102.85, for: 1.5, .init(level: 0))
    XCTAssertLessThan(scene.glow, quiet * 1.5)
  }

  func testEachBlinksInItsOwnRhythm() {
    var scene = FirefliesScene(seed: 1)
    play(&scene, for: 2, .init(level: 0))
    var brightest = [(light: Float, frame: Int)](repeating: (0, 0), count: FirefliesScene.count)
    var frame = 0
    play(&scene, from: 102, for: 5, .init(level: 0)) { now in
      for (index, fly) in now.flies.enumerated() where fly.light > brightest[index].light {
        brightest[index] = (fly.light, frame)
      }
      frame += 1
    }
    XCTAssertTrue(brightest.allSatisfy { $0.light > 0.6 }, "everybody blinks within five seconds")
    XCTAssertGreaterThan(Set(brightest.map { $0.frame / 6 }).count, 7, "but not together")
  }

  // MARK: Transcribing and results

  func testFlyInARingWhileTranscribing() {
    for seed in UInt64(1)...8 {
      var scene = FirefliesScene(seed: seed)
      play(&scene, for: 1.5, .init(level: 0.5))
      play(&scene, from: 101.5, for: 1.2, .init(phase: .transcribing))
      for fly in scene.flies {
        XCTAssertEqual(distance(fly.at, [0, 1.0, 0]), 0.60, accuracy: 0.09, "seed \(seed)")
      }
      XCTAssertGreaterThan(scene.closestPair, 0.2, "seed \(seed): everybody has a place")
      let lights = scene.flies.map(\.light)
      XCTAssertGreaterThan((lights.max() ?? 0) - (lights.min() ?? 0), 0.5, "a wave of light runs around")
    }
  }

  func testDrawAHeartAndPopTheCork() {
    for seed in UInt64(1)...8 {
      var scene = FirefliesScene(seed: seed)
      play(&scene, for: 1.5, .init(phase: .transcribing))
      var highest: Float = 0
      play(&scene, from: 101.5, for: 0.55, .init(phase: .success)) { highest = max(highest, $0.lid) }
      XCTAssertTrue((0.1...0.4).contains(highest), "the cork jumps and stays in the picture: \(highest)")
      XCTAssertEqual(scene.sparks.count, 16)
      for fly in scene.flies {
        let place = SIMD2(fly.at.x, fly.at.y) - SIMD2(FirefliesHeart.middle.x, FirefliesHeart.middle.y)
        let off = (0..<240).map { distance(FirefliesHeart.point(Float($0) / 240), place) }.min() ?? 1
        XCTAssertLessThan(off, 0.14, "seed \(seed): it must be a heart within half a second")
      }
      play(&scene, from: 102.05, for: 0.7, .init(phase: .success))
      XCTAssertEqual(scene.lid, 0, "the cork is back in the neck")
    }
  }

  func testSinkIntoTheGrassWhenItFailsAndOneFlickers() {
    var scene = FirefliesScene(seed: 1)
    play(&scene, for: 2, .init(phase: .transcribing))
    let before = scene.height
    play(&scene, from: 102, for: 0.3, .init(phase: .error))
    XCTAssertGreaterThan(scene.height, before - 0.35, "they sink, they don't fall")
    play(&scene, from: 102.3, for: 3, .init(phase: .error))
    XCTAssertTrue(scene.flies.allSatisfy { $0.wings < 0.05 }, "all have landed")
    var most: Float = 0
    play(&scene, from: 105.3, for: 2, .init(phase: .error)) { now in
      most = max(most, now.flies.map(\.light).max() ?? 0)
      XCTAssertEqual(now.flies.filter { $0.light < 0.17 }.count, FirefliesScene.count - 1)
    }
    XCTAssertGreaterThan(most, 0.5)
  }

  // MARK: Coming and going

  func testIsGoneWhenTheWindowGoes() {
    var scene = FirefliesScene(seed: 1)
    play(&scene, for: 1.5, .init(level: 0.6))
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03)
    play(&scene, from: 101.5, for: FirefliesScene.closingTime / 2, .init(isLeaving: true, level: 0.6))
    XCTAssertLessThan(scene.glow, 0.1, "the light goes out first")
    play(&scene, from: 101.62, for: FirefliesScene.closingTime / 2 + 0.034, .init(isLeaving: true))
    XCTAssertLessThan(scene.presence, 0.01)
    play(&scene, from: 102, for: 0.6, .init(level: 0.6))
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03, "called back while leaving, it returns")
    XCTAssertGreaterThan(scene.glow, 0.3)
  }

  func testReduceMotionKeepsEverythingSlow() {
    var scene = FirefliesScene(seed: 1)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for (index, phase) in phases.enumerated() {
      play(&scene, from: 100 + Double(index) * 2, for: 2, .init(phase: phase, level: 0.8, reduceMotion: true)) {
        XCTAssertEqual($0.presence, 1)
        XCTAssertEqual($0.lid, 0, "no pop")
        XCTAssertTrue($0.sparks.isEmpty, "no burst")
        for fly in $0.flies { XCTAssertLessThan(length(fly.body.velocity), 0.8, "\(phase)") }
      }
    }
  }

  // MARK: Smoothness

  /// Plays random dictations with pauses in them. Whatever happens, nobody may touch the
  /// glass or get from one place to another without the way between.
  func testNothingBreaksOrJumpsWhateverHappens() {
    var random = SeededRNG(seed: 42)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for seed in UInt64(1)...30 {
      var scene = FirefliesScene(seed: seed)
      var input = IndicatorInput(isLive: false)
      var now: TimeInterval = 100
      var last: FirefliesScene?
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

        let place = "seed \(seed), frame \(frame), \(input.phase)"
        XCTAssertTrue(scene.uniformsAreFinite, place)
        XCTAssertTrue((0...0.4).contains(scene.lid), place)
        for fly in scene.flies {
          XCTAssertTrue(FirefliesJar.hasRoom(at: fly.at), "\(place): \(fly.at)")
          XCTAssertTrue((0...1.81).contains(fly.light), place)
          XCTAssertEqual(length(fly.ahead), 1, accuracy: 0.001)
          XCTAssertEqual(dot(fly.ahead, fly.up), 0, accuracy: 0.001)
        }
        if let last, !isPause { checkTheWay(from: last, to: scene, place) }
        last = scene
      }
    }
  }

  private func checkTheWay(from last: FirefliesScene, to scene: FirefliesScene, _ place: String) {
    XCTAssertLessThan(abs(scene.lid - last.lid), 0.06, place)
    for (fly, before) in zip(scene.flies, last.flies) {
      XCTAssertLessThan(distance(fly.at, before.at), 0.10, place)
      XCTAssertLessThan(distance(fly.ahead, before.ahead), 0.35, place)
    }
    for (blade, before) in zip(scene.blades, last.blades) {
      XCTAssertLessThan(distance(blade.tip, before.tip), 0.05, place)
    }
    // Sparks may start only when the last ones are dark.
    for (spark, before) in zip(scene.sparks, last.sparks) where before.w > 0.02 {
      XCTAssertLessThan(distance(SIMD2(spark.x, spark.y), SIMD2(before.x, before.y)), 0.09, place)
    }
  }
}

extension FirefliesScene {
  /// Mean light and mean height of all.
  fileprivate var glow: Float { flies.reduce(0) { $0 + $1.light } / Float(flies.count) }
  fileprivate var height: Float { flies.reduce(0) { $0 + $1.at.y } / Float(flies.count) }
  fileprivate var closestPair: Float {
    flies.indices.flatMap { one in
      flies.indices.filter { $0 > one }.map { distance(flies[one].at, flies[$0].at) }
    }.min() ?? 0
  }
  fileprivate var uniformsAreFinite: Bool {
    uniforms(for: CGSize(width: 400, height: 380)).withUnsafeBytes { bytes in
      bytes.bindMemory(to: Float.self).allSatisfy(\.isFinite)
    }
  }
}

extension FirefliesJar {
  fileprivate static func hasRoom(at place: SIMD3<Float>) -> Bool {
    place.y > 0.4 && place.y <= ceiling + 0.001
      && length(SIMD2(place.x, place.z)) <= width(at: place.y) - clearance + 0.001
  }
}

final class FirefliesRenderingTests: XCTestCase {
  private let size = CGSize(width: 400, height: 380)

  private func picture(_ input: IndicatorInput, after seconds: Double = 1.5) throws -> NSBitmapImageRep {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(FirefliesScene.painter, "the shader doesn't compile")
    var scene = FirefliesScene(seed: 1)
    for frame in 0..<Int(seconds * 60) { scene.advance(to: 100 + Double(frame) / 60, input) }
    return NSBitmapImageRep(cgImage: try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image)
  }

  func testShaderCompilesAndDrawsTheJarInTheMiddleOfAClearPicture() throws {
    let bitmap = try picture(.init(level: 0.5))
    for corner in [(1, 1), (398, 1), (1, 378), (398, 378)] {
      let color = try XCTUnwrap(bitmap.colorAt(x: corner.0, y: corner.1))
      XCTAssertEqual(color.alphaComponent, 0, accuracy: 0.02, "nothing may touch the window's edge")
    }
    let cork = try XCTUnwrap(bitmap.colorAt(x: 200, y: 85)?.usingColorSpace(.sRGB))
    XCTAssertEqual(cork.alphaComponent, 1, accuracy: 0.01)
    XCTAssertGreaterThan(cork.redComponent, cork.blueComponent + 0.2)
    let moss = try XCTUnwrap(bitmap.colorAt(x: 200, y: 320)?.usingColorSpace(.sRGB))
    XCTAssertGreaterThan(moss.greenComponent, moss.blueComponent + 0.05)
  }

  func testNothingIsCutOffAtTheEdgeOfTheWindow() throws {
    let bitmap = try picture(.init(phase: .success), after: 0.6)
    let width = Int(size.width), height = Int(size.height)
    let edge = (0..<width).flatMap { [($0, 0), ($0, height - 1)] } + (0..<height).flatMap { [(0, $0), (width - 1, $0)] }
    let most = edge.compactMap { bitmap.colorAt(x: $0.0, y: $0.1)?.alphaComponent }.max() ?? 1
    XCTAssertLessThan(most, 0.02)
  }

  func testTheirLightFallsOnTheDesk() throws {
    let dark = try XCTUnwrap(picture(.init(isLive: false)).colorAt(x: 60, y: 345))
    let lit = try XCTUnwrap(picture(.init(level: 0.8)).colorAt(x: 60, y: 345))
    XCTAssertGreaterThan(lit.alphaComponent, dark.alphaComponent + 0.03)
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    // Lists of flies, trails, blades and sparks follow the fixed part. A field that is
    // added on one side only would shift everything after it.
    let bytes = FirefliesScene(seed: 1).uniforms(for: CGSize(width: 10, height: 10))
    XCTAssertEqual(bytes.count, MemoryLayout<FirefliesUniforms>.stride + (36 + 72 + 36 + 16) * 16)
    XCTAssertLessThanOrEqual(bytes.count, 4096, "Metal takes no more in one go")
    let declared = FirefliesShader.source.components(separatedBy: "struct Uniforms {")[1]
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
    let painter = try XCTUnwrap(FirefliesScene.painter)

    let moments: [TimeInterval] = [
      0.05, 0.15, 0.40, 0.70, 1.40, 2.35, 4.60, 6.10, 6.50, 7.00, 7.60,
      8.12, 8.22, 8.34, 8.50, 8.70, 9.10, 9.50, 9.68, 9.75, 10.60, 11.20, 13.20
    ]
    for (isDark, name) in [(true, "dark"), (false, "light")] {
      let sheet = try ContactSheet(cell: size, columns: 6, count: moments.count, isDark: isDark)
      var scene = FirefliesScene(seed: 7)
      var next = 0
      for frame in 0..<Int(13.5 * 60) {
        let time = Double(frame) / 60
        if frame == 600 { scene = FirefliesScene(seed: 7) }
        scene.advance(to: 200 + time, Self.script(time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
        sheet.add(picture, String(format: "%.2f", moments[next]), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("fireflies-\(name).png"))
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    switch time {
    case ..<0.2: return .init(isLive: false)
    case ..<2.4: return .init(level: Float(0.42 + 0.26 * sin(time * 24) + 0.12 * sin(time * 7)))
    case ..<6.0: return .init(level: 0.06)
    case ..<8.0: return .init(phase: .transcribing)
    case ..<9.6: return .init(phase: .success)
    case ..<10.0: return .init(phase: .success, isLeaving: true)
    case ..<10.8: return .init(phase: .transcribing)
    default: return .init(phase: .error)
    }
  }
}
