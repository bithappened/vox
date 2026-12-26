import CoreGraphics
import Foundation

/// Totti as an animated film would draw her. She acts like the real one, only more so.
enum ToonTottiShader {
  static let source = FurShader.source(
    shape: ToonTottiCoat.source, groom: ToonTottiGroom.source, face: ToonTottiFace.source)
}

struct ToonTottiScene: ShaderScene {
  static let designSize = ShihTzuScene.designSize
  static let headroom = ShihTzuScene.headroom
  static let closingTime = ShihTzuScene.closingTime
  static let portrait = (center: CGPoint(x: 93, y: 78), height: CGFloat(118))

  private(set) var acting: ShihTzuScene

  init() { acting = ShihTzuScene(.toon) }
  init(seed: UInt64) { acting = ShihTzuScene(.toon, seed: seed) }

  var eyesAreOpen: Bool { acting.eyesAreOpen }
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput) { acting.advance(to: now, input) }
  func uniforms(for size: CGSize) -> [UInt8] { acting.uniforms(for: size) }

  static let painter = ShaderPainter(
    .init(
      source: ToonTottiShader.source, detail: ShihTzuScene.detail,
      renderer: { FurRenderer($0, $1, $2, short: 90_000, long: 18_000, parts: 22) },
      framesPerSecond: 60))
}
