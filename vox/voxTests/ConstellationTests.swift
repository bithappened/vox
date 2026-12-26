import AppKit
import XCTest
import simd

@testable import vox

final class ConstellationSceneTests: XCTestCase {
  /// Steps the scene at 60 frames a second and calls `check` after every frame.
  private func play(
    _ scene: inout ConstellationScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: IndicatorInput, check: (ConstellationScene) -> Void = { _ in }
  ) {
    for frame in 0..<Int((duration * 60).rounded()) {
      scene.advance(to: start + Double(frame) / 60, input)
      check(scene)
    }
  }

  /// Says some words, one a second, and returns the time after the last one.
  private func say(
    _ words: Int, _ scene: inout ConstellationScene, from start: TimeInterval = 100,
    check: (ConstellationScene) -> Void = { _ in }
  ) -> TimeInterval {
    for word in 0..<words {
      play(&scene, from: start + Double(word), for: 0.5, .init(level: 0.6), check: check)
      play(&scene, from: start + Double(word) + 0.5, for: 0.5, .init(level: 0.03), check: check)
    }
    return start + Double(words)
  }

  private func litStars(_ scene: ConstellationScene) -> Int { scene.figure.stars.filter(\.isLit).count }
  private func drawnLines(_ scene: ConstellationScene) -> Int { scene.figure.lines.filter { $0.drawn == 1 }.count }

  // MARK: Listening

  func testTheSkyStaysDarkUntilTheMicIsLive() {
    var scene = ConstellationScene(seed: 1)
    play(&scene, for: 1, .init(isLive: false, level: 0.8)) {
      XCTAssertEqual($0.frame.mood.x, 0)
      XCTAssertEqual(self.litStars($0), 0)
    }
    play(&scene, from: 101, for: 0.8, .init())
    XCTAssertGreaterThan(scene.frame.mood.x, 0.9)
  }

  func testEachPhraseLightsTheNextStarAndALineRunsToIt() {
    for seed in UInt64(1)...10 {
      var scene = ConstellationScene(seed: seed)
      let order = scene.figure.chart.igniteOrder
      var now = say(1, &scene)
      XCTAssertEqual(litStars(scene), 1)
      XCTAssertTrue(scene.figure.stars[order[0]].isLit)
      XCTAssertEqual(drawnLines(scene), 0, "one star has nothing to be joined to")
      now = say(2, &scene, from: now)
      XCTAssertEqual(scene.figure.stars.indices.filter { scene.figure.stars[$0].isLit }, order.prefix(3).sorted())
      XCTAssertGreaterThanOrEqual(drawnLines(scene), 2)
      _ = say(order.count - 3, &scene, from: now)
      XCTAssertTrue(scene.figure.isComplete)
      XCTAssertEqual(drawnLines(scene), scene.figure.lines.count)
    }
  }

  func testTheVoiceLightsTheSkyAndItsSilenceDimsIt() {
    var scene = ConstellationScene(seed: 1)
    play(&scene, for: 1, .init(level: 0))
    XCTAssertLessThan(scene.frame.mood.y, 0.05)
    play(&scene, from: 101, for: 0.15, .init(level: 0.7))
    XCTAssertGreaterThan(scene.frame.mood.y, 0.4)
    play(&scene, from: 101.15, for: 1, .init(level: 0))
    XCTAssertLessThan(scene.frame.mood.y, 0.05)
  }

  func testPhrasesAfterTheLastStarSendShootingStars() {
    var scene = ConstellationScene(seed: 1)
    let now = say(scene.figure.stars.count, &scene) { XCTAssertTrue($0.meteors.allSatisfy { $0 == nil }) }
    var most = 0
    _ = say(3, &scene, from: now) { most = max(most, $0.meteors.compactMap { $0 }.count) }
    XCTAssertGreaterThan(most, 0)
    XCTAssertGreaterThan(scene.frame.name.y, 0.9, "a complete figure has a name")
  }

  func testTheNextStarBeckonsWhenItHearsNothing() {
    var scene = ConstellationScene(seed: 1)
    let next = scene.figure.chart.igniteOrder[0]
    play(&scene, for: Double(ConstellationScene.patience) - 0.1, .init(level: 0.05))
    XCTAssertEqual(scene.figure.stars[next].glow, 0, accuracy: 0.001)
    var brightest: Float = 0
    play(&scene, from: 102.1, for: 2.5, .init(level: 0.05)) { brightest = max(brightest, $0.figure.stars[next].glow) }
    XCTAssertGreaterThan(brightest, 0.2)
    XCTAssertEqual(litStars(scene), 0, "only words light a star")
  }

  // MARK: Transcribing

  func testALightTravelsAlongTheLinesFromStarToStar() {
    for seed in UInt64(1)...10 {
      var scene = ConstellationScene(seed: seed)
      let now = say(3, &scene)
      var last: SIMD3<Float>?
      play(&scene, from: now, for: 6, .init(phase: .transcribing)) { scene in
        let place = scene.comet.place(in: scene.figure)
        let away = scene.figure.lines.map { line in
          Self.gap(between: place, andLineFrom: scene.figure.stars[line.a].place, to: scene.figure.stars[line.b].place)
        }
        XCTAssertLessThan(away.min() ?? 1, 0.001, "it must stay on the lines")
        if let last { XCTAssertLessThan(distance(place, last), 0.06) }
        last = place
      }
      XCTAssertGreaterThan(scene.comet.light, 0.9)
      XCTAssertGreaterThan(litStars(scene), 3, "it lights the dark stars it comes to")
    }
  }

  private static func gap(
    between point: SIMD3<Float>, andLineFrom start: SIMD3<Float>, to end: SIMD3<Float>
  ) -> Float {
    let part = simd_clamp(dot(point - start, end - start) / length_squared(end - start), 0, 1)
    return distance(point, start + (end - start) * part)
  }

  // MARK: Results

  func testAShortDictationEndsWithTheWholeFigureInGold() {
    for seed in UInt64(1)...10 {
      var scene = ConstellationScene(seed: seed)
      play(&scene, for: 0.4, .init(level: 0.6))
      XCTAssertEqual(litStars(scene), 1)
      play(&scene, from: 100.4, for: 0.2, .init(phase: .transcribing))
      play(&scene, from: 100.6, for: 1.3, .init(phase: .success))
      XCTAssertTrue(scene.figure.isComplete)
      XCTAssertEqual(drawnLines(scene), scene.figure.lines.count)
      XCTAssertTrue(scene.figure.stars.allSatisfy { $0.gold > 0.95 && $0.glow > 0.95 })
      XCTAssertGreaterThan(scene.frame.signature.y, 0.95, "the drawing must be there")
      XCTAssertEqual(scene.frame.signature.z, 1, "and finished, well before the window goes")
      XCTAssertEqual(scene.frame.name.z, 1)
    }
  }

  func testAnErrorPutsOutTheLinesOneAfterAnother() {
    var scene = ConstellationScene(seed: 1)
    let now = say(scene.figure.stars.count, &scene)
    let order = scene.figure.lines.compactMap(\.order)
    XCTAssertEqual(order.count, scene.figure.lines.count)
    var wentOut: [Int] = []
    play(&scene, from: now, for: 2.5, .init(phase: .error)) { scene in
      for (index, line) in scene.figure.lines.enumerated() where line.light < 0.3 && !wentOut.contains(index) {
        wentOut.append(index)
      }
    }
    XCTAssertEqual(wentOut.map { order[$0] }, order.sorted(by: >), "the youngest goes first")
    XCTAssertTrue(scene.figure.lines.allSatisfy { $0.light < 0.01 })
    XCTAssertTrue(scene.figure.stars.allSatisfy { (0.3...0.4).contains($0.glow) }, "the stars stay as embers")
    XCTAssertGreaterThan(scene.frame.mood.w, 0.99)
  }

  // MARK: Coming and going

  func testIsGoneWhenTheWindowGoes() {
    var scene = ConstellationScene(seed: 1)
    play(&scene, for: 1, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03)
    play(&scene, from: 101, for: ConstellationScene.closingTime + 0.034, .init(isLeaving: true))
    XCTAssertLessThan(scene.presence, 0.01)
    play(&scene, from: 102, for: 0.5, .init())
    XCTAssertEqual(scene.presence, 1, accuracy: 0.03, "called back while leaving, it returns")
  }

  func testTheNextDictationGetsAnotherFigureOnceTheOldOneIsDark() {
    var scene = ConstellationScene(seed: 3)
    var now = say(2, &scene)
    play(&scene, from: now, for: 1, .init(phase: .transcribing))
    play(&scene, from: now + 1, for: 1.2, .init(phase: .success))
    now += 2.2
    let old = scene.figure.number
    var light = scene.frame.signature.w
    XCTAssertEqual(light, 1)
    play(&scene, from: now, for: 1.5, .init(level: 0.03)) { scene in
      if scene.figure.number == old { light = scene.frame.signature.w }
    }
    XCTAssertNotEqual(scene.figure.number, old)
    XCTAssertLessThan(light, 0.09, "the old figure must be dark before the new one takes its place")
    XCTAssertEqual(litStars(scene), 0)
    XCTAssertEqual(scene.frame.signature.w, 1)
  }

  func testTwoScenesAtOnceKeepTheirOwnFigures() {
    // The preview in Settings may play while a dictation runs.
    var first = ConstellationScene(), second = ConstellationScene()
    play(&first, for: 0.5, .init(level: 0.6))
    XCTAssertEqual(litStars(first), 1)
    play(&second, for: 0.5, .init(level: 0.03))
    XCTAssertEqual(litStars(second), 0)
    XCTAssertNotEqual(first.figure.number, second.figure.number, "they draw from one deck")
  }

  func testReduceMotionOnlyChangesTheLight() {
    var scene = ConstellationScene(seed: 1)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    scene.advance(to: 99.9, .init(reduceMotion: true))
    let sky = scene.frame.toSky.x
    let place = scene.frame.toFigure.x
    for (index, phase) in phases.enumerated() {
      play(
        &scene, from: 100 + Double(index) * 3, for: 3, .init(phase: phase, level: 0.6, reduceMotion: true)
      ) {
        XCTAssertEqual($0.presence, 1)
        XCTAssertEqual($0.frame.toSky.x, sky, "the sky must not turn")
        XCTAssertEqual($0.frame.toFigure.x, place, "the figure must not sway")
        XCTAssertEqual($0.comet.light, 0)
        XCTAssertEqual($0.ring.light, 0)
        XCTAssertTrue($0.meteors.allSatisfy { $0 == nil })
      }
      if phase == .success { XCTAssertTrue(scene.figure.isComplete) }
    }
  }

  // MARK: Smoothness

  /// Plays random dictations with pauses in them. Whatever happens, no value may leave
  /// its limits, and nothing you can see may get from one place to another without the way
  /// between.
  func testNothingBreaksOrPopsWhateverHappens() {
    var random = SeededRNG(seed: 42)
    let phases: [IndicatorPhase] = [.listening, .transcribing, .success, .error]
    for seed in UInt64(1)...30 {
      var scene = ConstellationScene(seed: seed)
      var input = IndicatorInput(isLive: false)
      var now: TimeInterval = 100
      var last: ConstellationScene?
      for frame in 0..<900 {
        if frame % 25 == 0, Bool.random(using: &random) {
          input.phase = phases.randomElement(using: &random) ?? .listening
          input.isLive = Int.random(in: 0..<4, using: &random) > 0
          input.isLeaving = Int.random(in: 0..<8, using: &random) == 0
        }
        // Phrases, so that figures fill up, with noise on top.
        let isTalking = frame % 40 < 20
        input.level = Float.random(in: 0...0.2, using: &random) + (isTalking ? 0.7 : 0)
        let isPause = Int.random(in: 0..<200, using: &random) == 0
        now += isPause ? 3 : 1.0 / 60
        scene.advance(to: now, input)

        let place = "seed \(seed), frame \(frame), \(input.phase)"
        XCTAssertTrue(scene.uniformsAreFinite, place)
        XCTAssertTrue(scene.isWithinLimits, place)
        if let last, !isPause { checkTheWay(from: last, to: scene, place) }
        last = scene
      }
    }
  }

  private func checkTheWay(from last: ConstellationScene, to next: ConstellationScene, _ place: String) {
    let (old, new) = (last.frame, next.frame)
    XCTAssertLessThan(abs(new.presence - old.presence), 0.27, place)
    XCTAssertLessThan(distance(new.toSky.x, old.toSky.x), 0.03, place)
    // Called back while leaving, the sky comes up again within 0.12 s.
    XCTAssertLessThan(abs(new.mood.x - old.mood.x), 0.24, place)
    XCTAssertLessThan(abs(new.signature.y - old.signature.y), 0.35, "the drawing: " + place)
    XCTAssertLessThan(abs(new.name.y - old.name.y), 0.35, "the name: " + place)
    if old.signature.w > 0.09 {
      XCTAssertEqual(next.figure.number, last.figure.number, "a visible figure must stay: " + place)
    }
    if min(old.comet.w, new.comet.w) > 0.03 {
      let way = new.comet - old.comet
      XCTAssertLessThan(length(SIMD3(way.x, way.y, way.z)), 0.06, "the traveling light: " + place)
    }
    if min(old.signature.x, new.signature.x) > 0 {
      XCTAssertEqual(new.ring.x, old.ring.x, place)
      XCTAssertLessThan(abs(new.ring.w - old.ring.w), 0.25, place)
    }
    guard next.figure.number == last.figure.number else { return }
    for (line, before) in zip(next.figure.lines, last.figure.lines) {
      XCTAssertLessThan(abs(line.drawn - before.drawn), 0.26, "a line: " + place)
    }
    for (meteor, before) in zip(next.meteors, last.meteors) {
      guard let meteor, let before, meteor.age > before.age else { continue }
      XCTAssertLessThan(distance(meteor.ends[0], before.ends[0]), 0.40, "a shooting star: " + place)
    }
  }
}

extension ConstellationScene {
  fileprivate var uniformsAreFinite: Bool {
    uniforms(for: CGSize(width: 420, height: 400)).withUnsafeBytes { bytes in
      bytes.bindMemory(to: Float.self).allSatisfy(\.isFinite)
    }
  }

  fileprivate var isWithinLimits: Bool {
    let light = 0...Float(1.001)
    let frame = self.frame
    let lights = [
      frame.mood.x, frame.mood.y, frame.mood.z, frame.mood.w, frame.signature.x, frame.signature.y,
      frame.signature.z, frame.signature.w, frame.name.y, frame.name.z, frame.comet.w
    ]
    return lights.allSatisfy(light.contains) && (0...1.12).contains(presence)
      && figure.stars.allSatisfy { light.contains($0.glow) && light.contains($0.flash) && light.contains($0.gold) }
      && figure.lines.allSatisfy { light.contains($0.drawn) && light.contains($0.light) }
      && length(SIMD3(frame.comet.x, frame.comet.y, frame.comet.z)) < 0.95
  }
}

final class ConstellationDrawingTests: XCTestCase {
  func testEveryFigureHasADrawingThatFitsIntoTheBall() {
    XCTAssertEqual(ConstellationDrawing.all.count, ConstellationCatalog.charts.count)
    for (chart, drawing) in zip(ConstellationCatalog.charts, ConstellationDrawing.all) {
      let layout = StarFigure.layout(of: chart, reach: drawing.reach)
      let pieces = drawing.pieces(from: .zero) { layout.place($0 / 100) }
      XCTAssertEqual(
        Set(drawing.strokes.split(separator: "\n").map { $0.split(separator: " ")[0] }).subtracting(["~", "o", "/"]), [])
      XCTAssertGreaterThan(pieces.count, 100, chart.name)
      for piece in pieces {
        let end = SIMD2(piece.ends.z, piece.ends.w)
        XCTAssertLessThan(length(end + SIMD2(StarFigure.middle.x, StarFigure.middle.y)), 0.92, chart.name)
        XCTAssertTrue((0...1.001).contains(piece.timesAndWidths.y), chart.name)
      }
    }
  }

  func testEveryNameFitsBetweenTheTwoSidesOfTheStand() {
    XCTAssertEqual(ConstellationName.lines.count, ConstellationCatalog.charts.count)
    XCTAssertEqual(StarFigure(ConstellationCatalog.charts[7]).number, 7)
    for (chart, line) in zip(ConstellationCatalog.charts, ConstellationName.lines) {
      XCTAssertLessThan(line.width, CGFloat(ConstellationName.rowWidth), chart.name)
      XCTAssertGreaterThan(line.width, ConstellationName.letterHeight * 3, chart.name)
    }
  }
}

final class ConstellationRenderingTests: XCTestCase {
  private let size = CGSize(width: 420, height: 400)

  func testShaderCompilesAndDrawsTheBallInTheMiddleOfAClearPicture() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(ConstellationScene.painter, "the shader doesn't compile")
    var scene = ConstellationScene(seed: 1)
    for frame in 0..<90 { scene.advance(to: 100 + Double(frame) / 60, .init(level: 0.5)) }
    let bitmap = NSBitmapImageRep(
      cgImage: try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image)

    for corner in [(1, 1), (418, 1), (1, 398), (418, 398), (210, 1), (1, 180), (418, 180)] {
      let color = try XCTUnwrap(bitmap.colorAt(x: corner.0, y: corner.1))
      XCTAssertEqual(color.alphaComponent, 0, accuracy: 0.01, "nothing may touch the window's edge")
    }
    let sky = try XCTUnwrap(bitmap.colorAt(x: 210, y: 260)?.usingColorSpace(.sRGB))
    XCTAssertEqual(sky.alphaComponent, 1, accuracy: 0.01)
    XCTAssertGreaterThan(sky.blueComponent, sky.greenComponent, "the sky is blue to violet")
    let stand = try XCTUnwrap(bitmap.colorAt(x: 170, y: 364)?.usingColorSpace(.sRGB))
    XCTAssertGreaterThan(stand.redComponent, stand.blueComponent, "the stand is brass")
  }

  func testLeavesAnEmptyPictureBehind() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(ConstellationScene.painter)
    var scene = ConstellationScene(seed: 1)
    for frame in 0..<60 { scene.advance(to: 100 + Double(frame) / 60, .init(level: 0.5)) }
    for frame in 0..<18 { scene.advance(to: 101 + Double(frame) / 60, .init(isLeaving: true)) }
    let bitmap = NSBitmapImageRep(
      cgImage: try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image)
    for row in stride(from: 0, to: 400, by: 20) {
      for column in stride(from: 0, to: 420, by: 20) {
        let color = try XCTUnwrap(bitmap.colorAt(x: column, y: row))
        XCTAssertLessThan(color.alphaComponent, 0.02, "\(column), \(row)")
      }
    }
  }

  func testTheUniformsMatchTheShaderByteForByte() {
    // Fifty vectors follow the fixed part. A field that is added on one side only would
    // shift everything after it.
    let bytes = ConstellationScene(seed: 1).uniforms(for: CGSize(width: 10, height: 10))
    XCTAssertEqual(bytes.count, MemoryLayout<ConstellationUniforms>.stride + 50 * 16)
    XCTAssertEqual(bytes.count % 16, 0)
    XCTAssertLessThanOrEqual(bytes.count, 4096, "Metal takes no more than this without a buffer")
    let declared = ConstellationShader.source.components(separatedBy: "struct Uniforms {")[1]
      .components(separatedBy: "};")[0]
    XCTAssertEqual(Self.size(ofFields: declared), bytes.count)
    XCTAssertEqual(MemoryLayout<ConstellationDrawing.Piece>.stride, 32)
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
    let painter = try XCTUnwrap(ConstellationScene.painter)

    let moments: [TimeInterval] = [
      0.05, 0.12, 0.22, 0.45, 1.40, 3.40, 5.30, 8.30, 8.55, 9.20, 9.90, 10.45, 10.60, 10.80, 11.10, 11.80,
      12.12, 12.20, 14.75, 15.30, 15.55, 16.80
    ]
    for (isDark, name, seed) in [(true, "dark", UInt64(1)), (false, "light", 9)] {
      let sheet = try ContactSheet(cell: size, columns: 5, count: moments.count, isDark: isDark)
      var scene = ConstellationScene(seed: seed)
      var next = 0
      for frame in 0..<Int(17 * 60) {
        let time = Double(frame) / 60
        scene.advance(to: 200 + time, Self.script(time))
        guard next < moments.count, time >= moments[next] else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: size), size: size)).image
        sheet.add(picture, String(format: "%.2f", moments[next]), at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("constellation-\(name).png"))
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    /// Phrases of about a second with a breath in between.
    func voice() -> Float {
      time.truncatingRemainder(dividingBy: 1) < 0.62 ? Float(0.45 + 0.20 * sin(time * 23)) : 0.05
    }
    switch time {
    case ..<0.25: return .init(isLive: false)
    case ..<8.6: return .init(level: voice())
    case ..<10.3: return .init(phase: .transcribing)
    case ..<12.0: return .init(phase: .success)
    case ..<12.3: return .init(phase: .success, isLeaving: true)
    case ..<12.5: return .init(isLive: false)
    case ..<14.8: return .init(level: voice())
    case ..<15.0: return .init(phase: .transcribing)
    default: return .init(phase: .error)
    }
  }
}
