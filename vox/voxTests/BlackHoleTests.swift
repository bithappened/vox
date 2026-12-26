import AppKit
import XCTest

@testable import vox

final class LightPathsTests: XCTestCase {
  private let table = LightPaths.table()

  private func depth(column: Int, row: Int) -> Float { table[row * LightPaths.columns + column] }

  func testColumnsRunFromTheCenterToTheFarEdge() {
    let half = LightPaths.columns / 2
    XCTAssertEqual(LightPaths.missDistance(column: 0), 0, accuracy: 1e-9)
    XCTAssertEqual(LightPaths.missDistance(column: half - 1), LightPaths.criticalB, accuracy: 1e-9)
    XCTAssertEqual(LightPaths.missDistance(column: half), LightPaths.criticalB, accuracy: 1e-9)
    XCTAssertEqual(
      LightPaths.missDistance(column: LightPaths.columns - 1), LightPaths.maxB, accuracy: 1e-9)
  }

  func testRaysInsideTheCriticalDistanceFallInAndOthersEscape() {
    let half = LightPaths.columns / 2
    let last = LightPaths.rows - 1
    for column in stride(from: 0, to: half - 40, by: 37) {
      XCTAssertGreaterThan(depth(column: column, row: last), 0.5, "column \(column) must fall in")
    }
    for column in stride(from: half + 40, to: LightPaths.columns, by: 37) {
      let deepest = (0...last).map { depth(column: column, row: $0) }.max() ?? 1
      XCTAssertLessThan(deepest, 1.0 / 3, "column \(column) must stay outside the photon sphere")
      XCTAssertLessThan(depth(column: column, row: last), 0, "column \(column) must escape")
    }
  }

  /// Far from the hole light bends by 4/b radians, Einstein's 1919 eclipse result.
  /// The next term is 15π/4b².
  func testFarRaysBendByTheKnownAngle() throws {
    let column = LightPaths.columns - 1
    let miss = LightPaths.maxB
    let out = try XCTUnwrap((1..<LightPaths.rows).first { depth(column: column, row: $0) < 0 })
    let before = Double(depth(column: column, row: out - 1))
    let after = Double(depth(column: column, row: out))
    let step = LightPaths.maxAngle / Double(LightPaths.rows - 1)
    let swept = (Double(out - 1) + before / (before - after)) * step
    XCTAssertEqual(swept - .pi, 4 / miss + 15 * .pi / 4 / (miss * miss), accuracy: 0.002)
  }
}

final class BlackHoleSceneTests: XCTestCase {
  /// Steps the scene at 60 frames a second.
  private func play(
    _ scene: inout BlackHoleScene, from start: TimeInterval = 100, for duration: TimeInterval,
    _ input: IndicatorInput
  ) {
    for frame in 0...Int(duration * 60) { scene.advance(to: start + Double(frame) / 60, input) }
  }

  func testStaysDarkUntilTheMicIsLive() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init(isLive: false))
    XCTAssertEqual(scene.frame.ignition, 0)
    XCTAssertEqual(scene.frame.presence, 1, accuracy: 0.02)
    play(&scene, from: 101, for: 1, .init(isLive: true))
    XCTAssertEqual(scene.frame.ignition, 1)
  }

  func testVoiceShowsWithinTwoFramesAndFadesInHalfASecond() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init(level: 0))
    XCTAssertEqual(scene.frame.voice, 0, accuracy: 0.001)
    play(&scene, from: 101, for: 2.0 / 60, .init(level: 0.6))
    XCTAssertGreaterThan(scene.frame.voice, 0.4)
    play(&scene, from: 101.1, for: 0.5, .init(level: 0))
    XCTAssertLessThan(scene.frame.voice, 0.05)
  }

  func testAQuietVoiceMovesTheDiskAsMuchAsALoudOne() {
    var quiet = BlackHoleScene()
    var loud = BlackHoleScene()
    play(&quiet, for: 2, .init(level: 0.46))
    play(&loud, for: 2, .init(level: 0.9))
    XCTAssertGreaterThan(quiet.frame.voice, 0.8 * loud.frame.voice)
  }

  func testRoomNoiseLeavesTheDiskCalm() {
    var scene = BlackHoleScene()
    play(&scene, for: 2, .init(level: 0.12))
    XCTAssertEqual(scene.frame.voice, 0, accuracy: 0.001)
  }

  func testASoundTravelsFromTheRimToTheCenter() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init(level: 0))
    play(&scene, from: 101, for: 0.1, .init(level: 0.7))
    play(&scene, from: 101.1, for: 0.4, .init(level: 0))
    let brightest = scene.levels.indices.max { scene.levels[$0] < scene.levels[$1] } ?? 0
    // The sound ended 0.4 s ago, and one slot is 1/48 s.
    XCTAssertEqual(Double(brightest) / 48, 0.4, accuracy: 0.06)
  }

  func testSuccessSendsOneRingOutward() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init(phase: .transcribing))
    XCTAssertEqual(scene.frame.flarePower, 0)
    play(&scene, from: 101, for: 0.1, .init(phase: .success))
    let early = scene.frame
    play(&scene, from: 101.1, for: 0.3, .init(phase: .success))
    XCTAssertGreaterThan(scene.frame.flare, early.flare)
    XCTAssertLessThan(scene.frame.flarePower, early.flarePower)
    play(&scene, from: 101.4, for: 1, .init(phase: .success))
    XCTAssertEqual(scene.frame.flarePower, 0)
  }

  func testLeavingSwallowsTheDiskAndClosesTheHole() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init())
    play(&scene, from: 101, for: BlackHoleScene.closingTime + 0.05, .init(isLeaving: true))
    XCTAssertLessThan(scene.frame.presence, 0.02)
    XCTAssertLessThan(scene.frame.outerEdge, 6)
    // Called back while closing: it opens again.
    play(&scene, from: 102, for: 0.5, .init())
    XCTAssertEqual(scene.frame.presence, 1, accuracy: 0.05)
  }

  func testReduceMotionKeepsTheCameraAndTheHoleStill() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init(phase: .error, reduceMotion: true))
    let first = scene.frame
    play(&scene, from: 105, for: 1, .init(isLeaving: true, level: 0.8, reduceMotion: true))
    XCTAssertEqual(scene.frame.tilt, first.tilt)
    XCTAssertEqual(scene.frame.roll, first.roll)
    XCTAssertEqual(scene.frame.presence, 1)
    XCTAssertEqual(first.shift, .zero)
  }

  func testAPauseDoesNotMakeTheSceneJump() {
    var scene = BlackHoleScene()
    play(&scene, for: 1, .init())
    let before = scene.frame.diskTime
    scene.advance(to: 500, .init())
    XCTAssertLessThan(scene.frame.diskTime - before, 3)
  }
}

final class BlackHoleRenderingTests: XCTestCase {
  func testShaderCompilesAndDrawsAHoleWithALitDisk() throws {
    try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "no Metal on this machine")
    let painter = try XCTUnwrap(BlackHoleScene.painter, "the shader doesn't compile")
    var uniforms = BlackHoleUniforms()
    uniforms.pixelsPerM = 6
    uniforms.voiceGain = 0
    let size = CGSize(width: 264, height: 220)
    let pixels = try XCTUnwrap(painter.image(uniforms.bytes(size: size), size: size)).image
    let bitmap = NSBitmapImageRep(cgImage: pixels)

    let center = try XCTUnwrap(bitmap.colorAt(x: 132, y: 100))
    XCTAssertLessThan(center.brightnessComponent, 0.12, "the hole must be black")
    XCTAssertEqual(center.alphaComponent, 1, accuracy: 0.02, "and hide what is behind it")
    let overTheTop = try XCTUnwrap(bitmap.colorAt(x: 132, y: 110 - 41))
    XCTAssertGreaterThan(overTheTop.brightnessComponent, 0.5, "the disk behind shows above it")
    let corner = try XCTUnwrap(bitmap.colorAt(x: 1, y: 1))
    XCTAssertEqual(corner.alphaComponent, 0, accuracy: 0.01, "nothing may touch the window's edge")
  }

  /// Plays a whole dictation and saves its key moments on one sheet, over a dark
  /// and a light desktop. For judging by eye. Runs only when VOX_RENDER_QA_DIR is
  /// set.
  func testRenderStoryboard() throws {
    let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"]
    try XCTSkipIf(path == nil, "set VOX_RENDER_QA_DIR to render QA snapshots")
    let folder = URL(fileURLWithPath: path ?? "")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    let moments: [(TimeInterval, String)] = [
      (0.06, "waking 0.06"), (0.24, "waking 0.24"), (0.45, "live +0.20"), (0.75, "live +0.50"),
      (1.55, "speaking"), (2.00, "speaking"), (2.35, "speaking"), (2.95, "pause"),
      (3.15, "transcribing +0.15"), (3.60, "transcribing +0.60"), (4.30, "transcribing +1.30"),
      (4.48, "success +0.08"), (4.60, "success +0.20"), (4.80, "success +0.40"), (5.50, "success +1.10"),
      (5.72, "leaving +0.12"), (5.84, "leaving +0.24"), (5.94, "leaving +0.34"),
      (6.45, "error +0.05"), (6.60, "error +0.20"), (7.20, "error +0.80")
    ]
    let painter = try XCTUnwrap(BlackHoleScene.painter)
    let cell = CGSize(width: 528, height: 440)
    for (isDark, name) in [(true, "dark"), (false, "light")] {
      let sheet = try ContactSheet(cell: cell, columns: 5, count: moments.count, isDark: isDark)
      var scene = BlackHoleScene()
      var next = 0
      for frame in 0..<Int(7.4 * 60) {
        let time = Double(frame) / 60
        if time > 6.0 && time < 6.02 { scene = BlackHoleScene() }
        scene.advance(to: 200 + time, Self.script(time))
        guard next < moments.count, time >= moments[next].0 else { continue }
        let picture = try XCTUnwrap(painter.image(scene.uniforms(for: cell), size: cell)).image
        sheet.add(picture, moments[next].1, at: next)
        next += 1
      }
      try sheet.write(to: folder.appendingPathComponent("black-hole-\(name).png"))
    }
  }

  private static func script(_ time: TimeInterval) -> IndicatorInput {
    switch time {
    case ..<0.25: return .init(isLive: false)
    case ..<2.6: return .init(level: Float(0.42 + 0.26 * sin(time * 24) + 0.12 * sin(time * 7)))
    case ..<3.0: return .init(level: 0.08)
    case ..<4.4: return .init(phase: .transcribing)
    case ..<5.6: return .init(phase: .success)
    case ..<6.02: return .init(phase: .success, isLeaving: true)
    case ..<6.4: return .init(phase: .transcribing)
    default: return .init(phase: .error)
    }
  }
}
