// swiftlint:disable identifier_name
// Compact math notation, same as the other animation files.

import Foundation
import Metal

// MARK: - Uniforms

/// What the shader needs to know about one frame. Mirrors `Uniforms` in
/// BlackHoleShader.swift: same fields, same order.
struct BlackHoleUniforms {
  var resolution = SIMD2<Float>(0, 0)
  var pixelsPerM: Float = 16
  var time: Float = 0

  var diskTime: Float = 0
  var tilt: Float = 1.47
  var roll: Float = 0
  var presence: Float = 1

  var innerEdge: Float = 5.4
  var outerEdge: Float = 14.5
  var ignition: Float = 1
  var heat: Float = 1

  var voice: Float = 0
  var voiceGain: Float = 1
  var churn: Float = 0
  var error: Float = 0

  var flare: Float = 0
  var flarePower: Float = 0
  var shade: Float = 0.88
  var bloom: Float = 0.17

  var shift = SIMD2<Float>(0, 0)
  var space: Float = 1
  var unused: Float = 0

  /// The frame for the shader, with the voice of the last seconds, newest first.
  func bytes(levels: [Float] = [], size: CGSize) -> [UInt8] {
    var frame = self
    frame.resolution = SIMD2(Float(size.width), Float(size.height))
    let heard = levels.prefix(64) + [Float](repeating: 0, count: max(0, 64 - levels.count))
    return withUnsafeBytes(of: &frame) { Array($0) } + Array(heard).withUnsafeBytes { Array($0) }
  }
}

// MARK: - Light paths

/// How light bends around a black hole.
///
/// The path of a ray depends on one number only, the distance `b` by which it
/// would have missed the center on a straight line. So the paths can be worked
/// out once, at launch, and looked up for each pixel. That gives an exact picture
/// for a few texture reads, where following every ray through the bent space
/// would take a hundred steps per pixel.
enum LightPaths {
  static let columns = 1024
  static let rows = 768
  static let criticalB = 3 * 3.0.squareRoot()
  static let maxB = 30.0
  static let maxAngle = 3 * Double.pi

  /// `b` for a column. The left half holds rays that fall in, the right half rays
  /// that escape. Both are finest beside the border, where a hair's breadth
  /// decides how often a ray goes around.
  static func missDistance(column: Int) -> Double {
    let half = columns / 2
    if column < half {
      let t = 1 - Double(column) / Double(half - 1)
      return criticalB * (1 - t * t)
    }
    let t = Double(column - half) / Double(half - 1)
    return criticalB + (maxB - criticalB) * t * t
  }

  /// Row by row: 1/r after the ray has turned by the row's angle. Solves
  /// u'' = 3u² − u, the light-ray equation of the Schwarzschild metric for M = 1.
  /// Below 0 the ray has left for good. The equation would bring it back, so its
  /// last value stays.
  static func table() -> [Float] {
    var table = [Float](repeating: 0, count: columns * rows)
    let substeps = 3
    let h = maxAngle / Double((rows - 1) * substeps)
    func bend(_ u: Double) -> Double { 3 * u * u - u }

    for column in 0..<columns {
      let b = max(missDistance(column: column), 1e-3)
      var u = 0.0
      var v = 1 / b
      for row in 0..<rows {
        table[row * columns + column] = Float(min(u, 0.7))
        for _ in 0..<substeps where u >= 0 && u < 0.7 {
          let k1u = v, k1v = bend(u)
          let k2u = v + h / 2 * k1v, k2v = bend(u + h / 2 * k1u)
          let k3u = v + h / 2 * k2v, k3v = bend(u + h / 2 * k2u)
          let k4u = v + h * k3v, k4v = bend(u + h * k3u)
          u += h / 6 * (k1u + 2 * k2u + 2 * k3u + k4u)
          v += h / 6 * (k1v + 2 * k2v + 2 * k3v + k4v)
        }
      }
    }
    return table
  }

  static func texture(_ device: MTLDevice) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r32Float, width: columns, height: rows, mipmapped: false)
    descriptor.usage = .shaderRead
    guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
    table().withUnsafeBytes { bytes in
      guard let base = bytes.baseAddress else { return }
      texture.replace(
        region: MTLRegionMake2D(0, 0, columns, rows), mipmapLevel: 0,
        withBytes: base, bytesPerRow: columns * MemoryLayout<Float>.stride)
    }
    return texture
  }
}

// MARK: - Gas

/// The pattern of the hot gas in the disk, drawn once by the GPU.
enum BlackHoleGas {
  static func texture(
    _ device: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue
  ) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: 2048, height: 1024, mipmapped: true)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    guard let texture = device.makeTexture(descriptor: descriptor),
      let function = library.makeFunction(name: "makeGas"),
      let pipeline = try? device.makeComputePipelineState(function: function),
      let buffer = queue.makeCommandBuffer(), let compute = buffer.makeComputeCommandEncoder()
    else { return nil }
    compute.setComputePipelineState(pipeline)
    compute.setTexture(texture, index: 0)
    compute.dispatchThreadgroups(
      MTLSize(width: 128, height: 64, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    compute.endEncoding()
    guard let blit = buffer.makeBlitCommandEncoder() else { return nil }
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    buffer.commit()
    return texture
  }
}
