import AppKit
import XCTest
import simd

@testable import vox

final class MyceliumNetworkTests: XCTestCase {
  func testEveryThreadIsConnectedToTheHeart() {
    for network in MyceliumNetwork.all {
      // Pieces come in no special order, so look each start up among the ends.
      let ends = Set(network.pieces.map(\.to))
      for piece in network.pieces {
        XCTAssertTrue(piece.from == MyceliumNetwork.heart || ends.contains(piece.from), "\(piece)")
        XCTAssertGreaterThan(piece.run.y, piece.run.x, "the way to the heart grows toward a tip")
        XCTAssertGreaterThanOrEqual(piece.birth.y, piece.birth.x, "nothing grows before what carries it")
      }
    }
  }

  func testStaysInTheEarthAndFillsBothFaces() {
    for network in MyceliumNetwork.all {
      for piece in network.pieces {
        XCTAssertLessThan(abs(piece.to.x), MyceliumNetwork.halfLength)
        XCTAssertTrue((0...MyceliumNetwork.height).contains(piece.to.y), "\(piece.to)")
        XCTAssertLessThan(piece.run.y, MyceliumScene.furthest)
      }
      let xs = network.pieces.map(\.to.x)
      XCTAssertLessThan(xs.min() ?? 0, -1.4)
      XCTAssertGreaterThan(xs.max() ?? 0, 1.4)
    }
  }

  func testEveryShootKnowsItsWayHome() {
    for network in MyceliumNetwork.all {
      XCTAssertTrue((20...MyceliumNetwork.mostShoots).contains(network.shoots.count))
      for (index, shoot) in network.shoots.enumerated() {
        let own = UInt64(1) << UInt64(index)
        XCTAssertLessThan(shoot.parent ?? -1, index, "a shoot grows out of an older one")
        let before = shoot.parent.map { network.shoots[$0].path } ?? 0
        XCTAssertEqual(shoot.path, before | own)
        XCTAssertGreaterThan(shoot.tip, shoot.start)
      }
    }
  }

  func testTheSameSeedGrowsTheSameNetwork() {
    let (one, two) = (MyceliumNetwork(seed: 7), MyceliumNetwork(seed: 7))
    XCTAssertEqual(one.pieces.map(\.to), two.pieces.map(\.to))
  }
}

final class MyceliumSceneTests: XCTestCase {
  /// Steps the scene at 60 frames a second and calls `check` after every frame.
  private func play(
    _ scene: inout MyceliumScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: IndicatorInput, check: (MyceliumScene) -> Void = { _ in }
  ) {
    for frame in 0..<Int((duration * 60).rounded()) {
      scene.advance(to: start + Double(frame) / 60, input)
      check(scene)
    }
  }

  /// Speaks `count` words, two a second.
  private func speak(
    _ scene: inout MyceliumScene, from start: TimeInterval, _ count: Int, level: Float = 0.6,
    reduceMotion: Bool = false, check: (MyceliumScene) -> Void = { _ in }
  ) {
    for word in 0..<count {
      let at = start + Double(word) * 0.5
      play(&scene, from: at, for: 0.25, .init(level: level, reduceMotion: reduceMotion), check: check)
      play(&scene, from: at + 0.25, for: 0.25, .init(level: 0.03, reduceMotion: reduceMotion), check: check)
    }
  }

  private func brightness(_ scene: MyceliumScene) -> Float { scene.mushrooms.map(\.light).reduce(0, +) }

  // MARK: Listening

  func testIsDarkAndClosedUntilTheMicIsLive() {
    var scene = MyceliumScene(seed: 1)
    play(&scene, for: 1, .init(isLive: false)) {
      XCTAssertEqual($0.growth, 0)
      XCTAssertEqual($0.frame.accent.w, 0)
      XCTAssertEqual(self.brightness($0), 0)
    }
    XCTAssertTrue(scene.mushrooms.allSatisfy { abs($0.open.value) < 0.1 }, "the caps are closed like buds")

    play(&scene, from: 101, for: 0.4, .init())
    XCTAssertTrue(scene.mushrooms.allSatisfy { $0.open.value > 0.7 && $0.light > 0.2 })
    XCTAssertGreaterThan(scene.growth, 0.3, "the first thread is there before the first word")
  }

  func testEachWordGrowsTheNetworkAndSendsAPulseThroughIt() {
    var scene = MyceliumScene(seed: 1)
    play(&scene, for: 1, .init(level: 0.03))
    let silent = scene.growth
    play(&scene, from: 101, for: 2, .init(level: 0.03))
    XCTAssertEqual(scene.growth, silent, accuracy: 0.6, "nothing grows in silence")

    var last = scene.growth
    for word in 0..<5 {
      var pulses = 0
      speak(&scene, from: 103 + Double(word), 1) { pulses = max(pulses, $0.pulses.compactMap { $0 }.count) }
      play(&scene, from: 103.5 + Double(word), for: 0.5, .init(level: 0.03))
      XCTAssertGreaterThan(scene.growth, last + 0.4, "word \(word)")
      XCTAssertGreaterThan(pulses, 0)
      last = scene.growth
    }
  }

  func testALongDictationFillsTheBlockAndStopsThere() {
    var scene = MyceliumScene(seed: 1)
    speak(&scene, from: 100, 200)
    let most = Float(MyceliumNetwork.all[scene.network].shoots.count)
    XCTAssertEqual(scene.growth, most, accuracy: 0.01)
    speak(&scene, from: 200, 20)
    XCTAssertEqual(scene.growth, most, accuracy: 0.01)
  }

  func testTheVoiceLightsTheCaps() {
    var scene = MyceliumScene(seed: 1)
    play(&scene, for: 2, .init(level: 0))
    let quiet = brightness(scene)
    play(&scene, from: 102, for: 0.5, .init(level: 0.7))
    XCTAssertGreaterThan(brightness(scene), quiet * 1.6)
    play(&scene, from: 102.5, for: 1.5, .init(level: 0))
    XCTAssertEqual(brightness(scene), quiet, accuracy: quiet * 0.35)
  }

  func testALoudWordMakesTheCapsBounceAndLetsSporesRise() {
    var scene = MyceliumScene(seed: 1)
    speak(&scene, from: 100, 4, level: 0.5) { XCTAssertTrue($0.spores.allSatisfy { $0 == nil }) }
    play(&scene, from: 102, for: 0.5, .init(level: 0))
    let before = scene.mushrooms[0].stretch.value
    var lowest = before
    play(&scene, from: 102.5, for: 0.4, .init(level: 1)) { lowest = min(lowest, $0.mushrooms[0].stretch.value) }
    XCTAssertLessThan(lowest, before - 0.03)
    XCTAssertGreaterThan(scene.spores.compactMap { $0 }.count, 1)
    let height = scene.spores.compactMap { $0 }.first?.at.y ?? 0
    play(&scene, from: 102.9, for: 0.4, .init(level: 0))
    XCTAssertGreaterThan(scene.spores.compactMap { $0 }.first?.at.y ?? 0, height, "they float up")
  }

  // MARK: Transcribing and results

  func testLightRunsHomeAndUpIntoTheCaps() {
    var scene = MyceliumScene(seed: 1)
    speak(&scene, from: 100, 10)
    var homeward = 0
    var flashed = Set<Int>()
    play(&scene, from: 105, for: 4, .init(phase: .transcribing)) { now in
      homeward = max(homeward, now.pulses.compactMap { $0 }.filter(\.isHomeward).count)
      for (index, mushroom) in now.mushrooms.enumerated() where mushroom.flash > 0.8 { flashed.insert(index) }
    }
    XCTAssertGreaterThan(homeward, 1)
    XCTAssertGreaterThan(flashed.count, 2, "one cap after another gets the light")
    XCTAssertGreaterThan(scene.frame.accent.z, scene.frame.accent.y, "the color is cooler")
  }

  func testGoldRunsOutwardAndTheCapsPuffOutSpores() {
    for seed in UInt64(1)...8 {
      var scene = MyceliumScene(seed: seed)
      speak(&scene, from: 100, 6)
      play(&scene, from: 103, for: 1, .init(phase: .transcribing))
      play(&scene, from: 104, for: 0.1, .init(phase: .success))
      let front = scene.frame.gold.x
      XCTAssertTrue((0.1...1.2).contains(front), "the gold is on its way, not everywhere at once")

      var widest: Float = 0
      play(&scene, from: 104.1, for: 0.6, .init(phase: .success)) {
        widest = max(widest, $0.mushrooms[0].open.value)
      }
      XCTAssertGreaterThan(widest, 1.2, "the caps spring open")
      XCTAssertEqual(
        scene.spores.dropFirst(MyceliumScene.accentSpores).compactMap { $0 }.count, MyceliumScene.goldSpores)
      XCTAssertGreaterThan(scene.frame.gold.x, MyceliumScene.furthest)
      play(&scene, from: 104.7, for: 2.5, .init(phase: .success))
      XCTAssertTrue(scene.mushrooms.allSatisfy { $0.gold > 0.99 && abs($0.open.value - 1.07) < 0.1 })
      XCTAssertTrue(scene.spores.allSatisfy { $0 == nil }, "the dust has settled")
    }
  }

  func testTheLightDrainsToAnEmberWhenItFails() {
    var scene = MyceliumScene(seed: 1)
    speak(&scene, from: 100, 10)
    play(&scene, from: 105, for: 1, .init(phase: .transcribing))
    let (bright, height, reach) = (brightness(scene), scene.mushrooms[0].top.y, scene.frame.reach.x)
    var last = reach
    play(&scene, from: 106, for: 1.5, .init(phase: .error)) {
      XCTAssertLessThanOrEqual($0.frame.reach.x, last, "the light only goes back, from the tips to the heart")
      last = $0.frame.reach.x
    }
    XCTAssertLessThan(scene.frame.reach.x, 0)
    XCTAssertGreaterThan(scene.frame.reach.y, 0.4, "an ember stays in the heart")
    XCTAssertLessThan(brightness(scene), bright * 0.3)
    XCTAssertLessThan(scene.mushrooms[0].top.y, height - 0.05, "the caps droop")
  }

  // MARK: Coming and going

  func testIsGoneWhenTheWindowGoes() {
    var scene = MyceliumScene(seed: 1)
    play(&scene, for: 1.5, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03)
    play(&scene, from: 101.5, for: MyceliumScene.closingTime + 0.034, .init(isLeaving: true))
    XCTAssertLessThan(scene.presence, 0.01)
    play(&scene, from: 102, for: 0.5, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03, "called back while leaving, it returns")
  }

  func testTheNextDictationStartsWithANewNetwork() {
    var scene = MyceliumScene(seed: 1)
    speak(&scene, from: 100, 10)
    play(&scene, from: 105, for: 1, .init(phase: .success))
    var last = (network: scene.network, side: scene.side, growth: scene.growth)
    play(&scene, from: 106, for: 0.8, .init(isLive: false)) {
      if ($0.network, $0.side) != (last.network, last.side) {
        XCTAssertLessThan(last.growth, 3, "the old threads must draw back before the new ones come")
        XCTAssertEqual($0.growth, 0)
      }
      last = ($0.network, $0.side, $0.growth)
    }
    XCTAssertEqual(scene.growth, 0)
  }

  func testReduceMotionTellsTheStoryWithLightAlone() {
    var scene = MyceliumScene(seed: 1)
    let check: (MyceliumScene) -> Void = {
      XCTAssertEqual($0.presence, 1)
      XCTAssertEqual($0.frame.target.w, 1, accuracy: 0.001, "the block doesn't move")
      XCTAssertEqual($0.frame.camera.x, MyceliumUniforms.yaw)
      XCTAssertTrue($0.spores.allSatisfy { $0 == nil })
      XCTAssertTrue($0.pulses.allSatisfy { $0 == nil })
      XCTAssertTrue($0.mushrooms.allSatisfy { $0.open.value < 1.02 && $0.stretch.value < 1.02 })
    }
    speak(&scene, from: 100, 8, level: 0.9, reduceMotion: true, check: check)
    XCTAssertGreaterThan(scene.growth, 5, "the network still grows")
    let phases: [IndicatorPhase] = [.transcribing, .success, .error]
    for (index, phase) in phases.enumerated() {
      play(
        &scene, from: 104 + Double(index) * 2, for: 2, .init(phase: phase, reduceMotion: true), check: check)
    }
  }

  // MARK: Smoothness

  /// Plays random dictations with pauses in them. Whatever happens, no part may leave its
  /// limits or get from one place to another without the way between.
  func testNothingBreaksOrPopsWhateverHappens() {
    var random = SeededRNG(seed: 42)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for seed in UInt64(1)...30 {
      var scene = MyceliumScene(seed: seed)
      var input = IndicatorInput(isLive: false)
      var now: TimeInterval = 100
      var last: MyceliumScene?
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
        XCTAssertTrue((0...1.2).contains(scene.presence), place)
        XCTAssertTrue((0.5...1.3).contains(scene.frame.target.w), place)
        XCTAssertTrue(scene.mushrooms.allSatisfy { (0...2.5).contains($0.uniforms.light.x) }, place)
        // The figure has to stay in its picture: 1.76 above and below the middle.
        XCTAssertTrue(scene.mushrooms.allSatisfy { $0.top.y < 2.55 }, place)
        if let last, !isPause { checkTheStep(from: last, to: scene, place) }
        last = scene
      }
    }
  }

  private func checkTheStep(from last: MyceliumScene, to scene: MyceliumScene, _ place: String) {
    XCTAssertLessThan(abs(scene.presence - last.presence), 0.22, place)
    XCTAssertLessThan(abs(scene.frame.target.w - last.frame.target.w), 0.08, place)
    XCTAssertLessThan(length(scene.frame.accent - last.frame.accent), 0.30, place)
    for (now, before) in zip(scene.mushrooms, last.mushrooms) {
      XCTAssertLessThan(distance(now.top, before.top), 0.14, place)
      // The smallest cap opens in five frames, and a loud word may push it on top of that.
      XCTAssertLessThan(abs(now.open.value - before.open.value), 0.30, place)
      XCTAssertLessThan(abs(now.gold - before.gold), 0.30, place)
    }
    for (now, before) in zip(scene.spores, last.spores) {
      guard let now, let before, now.age > before.age else { continue }
      XCTAssertLessThan(distance(now.at, before.at), 0.08, place)
    }
    if (scene.network, scene.side) != (last.network, last.side) {
      XCTAssertLessThan(last.growth, 3, place)
    }
  }
}

extension MyceliumScene {
  fileprivate var uniformsAreFinite: Bool {
    // The ways of the pulses are bits, not numbers. As a Float they may be anything.
    let ways = MemoryLayout<MyceliumUniforms>.stride + 6 * 16
    let bytes = uniforms(for: CGSize(width: 420, height: 400))
    return (Array(bytes[..<ways]) + Array(bytes[(ways + 48)...])).withUnsafeBytes { bytes in
      bytes.bindMemory(to: Float.self).allSatisfy(\.isFinite)
    }
  }
}

final class MyceliumRenderingTests: XCTestCase {
  func testShaderCompilesAndDrawsTheBlockInTheMiddleOfAClearPicture() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(MyceliumScene.painter, "the shader doesn't compile")
    var scene = MyceliumScene(seed: 1)
    for frame in 0..<90 { scene.advance(to: 100 + Double(frame) / 60, .init(level: 0.5)) }
    let size = CGSize(width: 420, height: 400)
    let bitmap = NSBitmapImageRep(
      cgImage: try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image)

    for corner in [(1, 1), (418, 1), (1, 398), (418, 398)] {
      let color = try XCTUnwrap(bitmap.colorAt(x: corner.0, y: corner.1))
      XCTAssertEqual(color.alphaComponent, 0, accuracy: 0.01, "nothing may touch the window's edge")
    }
    let earth = try XCTUnwrap(bitmap.colorAt(x: 90, y: 270)?.usingColorSpace(.sRGB))
    XCTAssertEqual(earth.alphaComponent, 1, accuracy: 0.01)
    XCTAssertGreaterThan(earth.redComponent, earth.blueComponent + 0.05, "the earth is brown")
    let moss = try XCTUnwrap(bitmap.colorAt(x: 210, y: 245)?.usingColorSpace(.sRGB))
    XCTAssertEqual(moss.alphaComponent, 1, accuracy: 0.01)
    XCTAssertGreaterThan(moss.greenComponent, moss.redComponent)
    XCTAssertGreaterThan(moss.greenComponent, moss.blueComponent)
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    // A field that is added on one side only would shift everything after it.
    let bytes = MyceliumScene(seed: 1).uniforms(for: CGSize(width: 10, height: 10))
    XCTAssertEqual(bytes.count % 16, 0)
    XCTAssertLessThanOrEqual(bytes.count, 4096, "more than this can't be sent with a frame")
    XCTAssertEqual(Self.size(ofFields: Self.fields(of: "Mushroom")), MemoryLayout<MyceliumUniforms.Mushroom>.stride)
    XCTAssertEqual(Self.size(ofFields: Self.fields(of: "Uniforms")), bytes.count)
  }

  private static func fields(of name: String) -> String {
    MyceliumShader.source.components(separatedBy: "struct \(name) {")[1].components(separatedBy: "};")[0]
  }

  /// Adds up the fields of a Metal struct that holds vectors, floats and mushrooms only.
  private static func size(ofFields source: String) -> Int {
    let sizes = [
      ("float4", 16), ("uint4", 16), ("float2", 8), ("float", 4),
      ("Mushroom", MemoryLayout<MyceliumUniforms.Mushroom>.stride)
    ]
    var total = 0
    for line in source.split(separator: "\n") {
      let code = line.components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces)
      guard let size = sizes.first(where: { code.hasPrefix($0.0) })?.1 else { continue }
      for name in code.split(separator: ",") {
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
    let painter = try XCTUnwrap(MyceliumScene.painter)

    let moments: [TimeInterval] = [
      0.06, 0.12, 0.24, 0.45, 1.40, 3.00, 5.40, 6.10, 6.60, 7.20, 7.80, 8.06, 8.14,
      8.24, 8.32, 8.42, 8.60, 8.90, 9.50, 9.70, 9.78, 11.20, 11.45, 12.40
    ]
    let cell = CGSize(width: 420, height: 400)
    for (isDark, name) in [(true, "dark"), (false, "light")] {
      let sheet = try ContactSheet(cell: cell, columns: 6, count: moments.count, isDark: isDark)
      var scene = MyceliumScene(seed: 7)
      var next = 0
      for frame in 0..<Int(12.5 * 60) {
        let time = Double(frame) / 60
        if frame == 600 { scene = MyceliumScene(seed: 7) }
        scene.advance(to: 200 + time, Self.script(time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, String(format: "%.2f", moments[next]), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("mycelium-\(name).png"))
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    switch time {
    case ..<0.25: return .init(isLive: false)
    case ..<6.2: return .init(level: voice(time))
    case ..<8.0: return .init(phase: .transcribing)
    case ..<9.6: return .init(phase: .success)
    case ..<10.0: return .init(phase: .success, isLeaving: true)
    case ..<11.0: return .init(level: voice(time))
    default: return .init(phase: .error)
    }
  }

  /// Three words a second, with a pause after some of them.
  private static func voice(_ time: TimeInterval) -> Float {
    guard time.truncatingRemainder(dividingBy: 2.4) < 1.8 else { return 0.05 }
    return Float(0.26 + 0.46 * (0.5 + 0.5 * sin(time * 21)) * (0.75 + 0.25 * sin(time * 5.3)))
  }
}
