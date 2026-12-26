import MetalKit
import simd

/// Draws a figure with fur. Its hair is real geometry: thousands of thin strips that grow
/// once, and that the GPU then moves, lights and draws in every frame.
///
/// The shader library has to have the functions named in `init`, and its `Uniforms` have to
/// begin with `Head`.
final class FurRenderer: SceneRenderer {
  /// Hairs that have the same number of points. Mirrors `Batch` in ShihTzuGroom.swift.
  struct Batch {
    var firstPoint: UInt32
    var points: UInt32
    var isLong: UInt32
    var strands: UInt32
  }
  /// The grids of points that make up the skin. Mirrors `Mold`.
  struct Mold {
    var columns: UInt32
    var rows: UInt32
    var parts: UInt32
  }
  /// What the uniforms of every furry figure begin with.
  struct Head {
    var resolution: SIMD2<Float>
    var time: Float
    var presence: Float
    /// Yaw, pitch, distance, half the height of the picture.
    var camera: SIMD4<Float>
    var target: SIMD4<Float>
  }
  /// Mirrors `View` in ShihTzuShader.swift.
  private struct View {
    var eye: SIMD4<Float>
    var right, up, back: SIMD4<Float>
    var lens: SIMD4<Float>
  }

  /// Bytes of one element of the shader's structs `Strand`, `Posed` and `Skin`.
  private enum Stride {
    static let strand = 64, point = 12, posed = 20, skin = 64
  }
  private static let samples = 4
  private static let shadowSize = 1024

  private let device: MTLDevice
  private let batches: [(info: Batch, strands: MTLBuffer)]
  private let points: MTLBuffer
  private let posed: MTLBuffer
  private let skin: MTLBuffer
  private let triangles: MTLBuffer
  private let triangleCount: Int
  private let shadow: MTLTexture
  private let pose, shade: MTLComputePipelineState
  private let hair, body, floor, hairShadow, bodyShadow: MTLRenderPipelineState
  private let nearer, anyDepth: MTLDepthStencilState
  /// What a picture is painted on before its samples are averaged. The settings and a
  /// dictation can be on screen together, each with its own size.
  private var easels: [(color: MTLTexture, depth: MTLTexture)] = []

  init?(
    _ device: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue, short: Int, long: Int, parts: Int
  ) {
    let batches = [
      Batch(firstPoint: 0, points: 6, isLong: 0, strands: UInt32(short)),
      Batch(firstPoint: UInt32(short * 6), points: 12, isLong: 1, strands: UInt32(long))
    ]
    let mold = Mold(columns: 57, rows: 41, parts: UInt32(parts))
    let pointCount = short * 6 + long * 12, skinCount = Int(mold.columns * mold.rows * mold.parts)
    let indices = Self.triangles(mold)

    func compute(_ name: String) -> MTLComputePipelineState? {
      library.makeFunction(name: name).flatMap { try? device.makeComputePipelineState(function: $0) }
    }
    func room(_ bytes: Int) -> MTLBuffer? { device.makeBuffer(length: bytes, options: .storageModePrivate) }
    let hairs = batches.map { room(Int($0.strands) * Stride.strand) }

    guard let grow = compute("growFur"), let cast = compute("moldSkin"),
      let pose = compute("poseFur"), let shade = compute("shadeFur"),
      let hair = Self.pipeline(device, library, "hairVertex", "hairFragment"),
      let body = Self.pipeline(device, library, "skinVertex", "skinFragment"),
      let floor = Self.pipeline(device, library, "floorVertex", "floorFragment", isSheer: true),
      let hairShadow = Self.pipeline(device, library, "hairShadowVertex", nil),
      let bodyShadow = Self.pipeline(device, library, "skinShadowVertex", nil),
      let nearer = Self.depth(device, .less), let anyDepth = Self.depth(device, .always),
      let points = room(pointCount * Stride.point), let posed = room(pointCount * Stride.posed),
      let skin = room(skinCount * Stride.skin), !hairs.contains(where: { $0 == nil }),
      let triangles = device.makeBuffer(bytes: indices, length: indices.count * 4),
      let shadow = Self.texture(device, .depth32Float, Self.shadowSize, Self.shadowSize, isRead: true)
    else { return nil }

    self.device = device
    self.batches = zip(batches, hairs.compactMap { $0 }).map { ($0, $1) }
    (self.points, self.posed, self.skin) = (points, posed, skin)
    (self.triangles, triangleCount) = (triangles, indices.count)
    self.shadow = shadow
    (self.pose, self.shade) = (pose, shade)
    (self.hair, self.body, self.floor) = (hair, body, floor)
    (self.hairShadow, self.bodyShadow) = (hairShadow, bodyShadow)
    (self.nearer, self.anyDepth) = (nearer, anyDepth)

    // In portions, so that the rest of the screen isn't held up while the hair grows.
    for batch in self.batches {
      for first in stride(from: 0, to: Int(batch.info.strands), by: 8192) {
        run(grow, queue, first..<min(first + 8192, Int(batch.info.strands))) { encoder in
          var info = batch.info
          encoder.setBuffer(batch.strands, offset: 0, index: 0)
          encoder.setBuffer(points, offset: 0, index: 1)
          encoder.setBytes(&info, length: MemoryLayout<Batch>.stride, index: 2)
        }
      }
    }
    run(cast, queue, 0..<skinCount) { encoder in
      var mold = mold
      encoder.setBuffer(skin, offset: 0, index: 0)
      encoder.setBytes(&mold, length: MemoryLayout<Mold>.stride, index: 1)
    }
  }

  private func run(
    _ pipeline: MTLComputePipelineState, _ queue: MTLCommandQueue, _ range: Range<Int>,
    _ setUp: (MTLComputeCommandEncoder) -> Void
  ) {
    guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { return }
    encoder.setComputePipelineState(pipeline)
    setUp(encoder)
    var first = UInt32(range.lowerBound)
    encoder.setBytes(&first, length: 4, index: 6)
    encoder.dispatchThreads(
      MTLSize(width: range.count, height: 1, depth: 1),
      threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
    encoder.endEncoding()
    buffer.commit()
  }

  // MARK: Drawing

  func draw(_ uniforms: [UInt8], into color: MTLTexture, _ buffer: MTLCommandBuffer) {
    guard uniforms.count >= MemoryLayout<Head>.size, let easel = easel(for: color) else { return }
    let head = uniforms.withUnsafeBytes { $0.loadUnaligned(as: Head.self) }

    // Seen from afar, fewer and thicker hairs look the same.
    let dotsPerUnit = Float(color.height) / (2 * head.camera.w)
    let share = max(0.30, min(1, dotsPerUnit / 430))
    var view = Self.view(head, size: SIMD2(Float(color.width), Float(color.height)))
    view.eye.w = pow(share, -0.75)

    compute(buffer, pose, share, uniforms) { _ in }
    castShadow(buffer, share, uniforms)
    compute(buffer, shade, share, uniforms) { encoder in
      encoder.setBytes(&view.eye, length: 16, index: 5)
      encoder.setTexture(self.shadow, index: 0)
    }

    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = easel.color
    pass.colorAttachments[0].resolveTexture = color
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.colorAttachments[0].storeAction = .multisampleResolve
    pass.depthAttachment.texture = easel.depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    pass.depthAttachment.storeAction = .dontCare
    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
    encoder.setVertexBytes(&view, length: MemoryLayout<View>.stride, index: 4)
    encoder.setFragmentBytes(&view, length: MemoryLayout<View>.stride, index: 4)
    encoder.setFragmentBytes(uniforms, length: uniforms.count, index: 1)
    encoder.setFragmentTexture(shadow, index: 0)

    encoder.setRenderPipelineState(floor)
    encoder.setDepthStencilState(anyDepth)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

    encoder.setDepthStencilState(nearer)
    drawSkin(encoder, body, uniforms)
    drawHair(encoder, hair, share)
    encoder.endEncoding()
  }

  private func compute(
    _ buffer: MTLCommandBuffer, _ pipeline: MTLComputePipelineState, _ share: Float, _ uniforms: [UInt8],
    _ setUp: (MTLComputeCommandEncoder) -> Void
  ) {
    guard let encoder = buffer.makeComputeCommandEncoder() else { return }
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(points, offset: 0, index: 1)
    encoder.setBuffer(posed, offset: 0, index: 2)
    encoder.setBytes(uniforms, length: uniforms.count, index: 4)
    setUp(encoder)
    for batch in batches {
      var info = batch.info
      encoder.setBuffer(batch.strands, offset: 0, index: 0)
      encoder.setBytes(&info, length: MemoryLayout<Batch>.stride, index: 3)
      encoder.dispatchThreads(
        MTLSize(width: Int(Float(info.strands) * share), height: 1, depth: 1),
        threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
    }
    encoder.endEncoding()
  }

  private func castShadow(_ buffer: MTLCommandBuffer, _ share: Float, _ uniforms: [UInt8]) {
    let pass = MTLRenderPassDescriptor()
    pass.depthAttachment.texture = shadow
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    pass.depthAttachment.storeAction = .store
    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
    encoder.setDepthStencilState(nearer)
    drawSkin(encoder, bodyShadow, uniforms)
    drawHair(encoder, hairShadow, share / 2)
    encoder.endEncoding()
  }

  private func drawSkin(_ encoder: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState, _ uniforms: [UInt8]) {
    encoder.setRenderPipelineState(pipeline)
    encoder.setVertexBuffer(skin, offset: 0, index: 0)
    encoder.setVertexBytes(uniforms, length: uniforms.count, index: 1)
    encoder.drawIndexedPrimitives(
      type: .triangle, indexCount: triangleCount, indexType: .uint32, indexBuffer: triangles, indexBufferOffset: 0)
  }

  private func drawHair(_ encoder: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState, _ share: Float) {
    encoder.setRenderPipelineState(pipeline)
    encoder.setVertexBuffer(posed, offset: 0, index: 2)
    for batch in batches {
      var info = batch.info
      encoder.setVertexBuffer(batch.strands, offset: 0, index: 0)
      encoder.setVertexBytes(&info, length: MemoryLayout<Batch>.stride, index: 3)
      encoder.drawPrimitives(
        type: .triangleStrip, vertexStart: 0, vertexCount: Int(info.points) * 2,
        instanceCount: Int(Float(info.strands) * share))
    }
  }

  // MARK: Pieces

  private static func view(_ head: Head, size: SIMD2<Float>) -> View {
    let (yaw, pitch, distance) = (head.camera.x, head.camera.y, head.camera.z)
    let back = SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    let right = SIMD3(cos(yaw), 0, -sin(yaw))
    let up = cross(back, right)
    let target = SIMD3(head.target.x, head.target.y, head.target.z)
    let zoom = distance / head.camera.w
    return View(
      eye: SIMD4(target + back * distance, 1), right: SIMD4(right, 0), up: SIMD4(up, 0), back: SIMD4(back, 0),
      lens: [zoom * size.y / size.x, zoom, 2 / (size.y * zoom), 0])
  }

  private static func triangles(_ mold: Mold) -> [UInt32] {
    var list: [UInt32] = []
    for part in 0..<mold.parts {
      for row in 0..<mold.rows - 1 {
        for column in 0..<mold.columns - 1 {
          let corner = (part * mold.rows + row) * mold.columns + column, below = corner + mold.columns
          list += [corner, corner + 1, below, below, corner + 1, below + 1]
        }
      }
    }
    return list
  }

  private static func depth(_ device: MTLDevice, _ function: MTLCompareFunction) -> MTLDepthStencilState? {
    let descriptor = MTLDepthStencilDescriptor()
    descriptor.depthCompareFunction = function
    descriptor.isDepthWriteEnabled = function != .always
    return device.makeDepthStencilState(descriptor: descriptor)
  }

  /// Without a fragment function it draws a shadow, which is only depth.
  private static func pipeline(
    _ device: MTLDevice, _ library: MTLLibrary, _ vertex: String, _ fragment: String?, isSheer: Bool = false
  ) -> MTLRenderPipelineState? {
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: vertex)
    descriptor.depthAttachmentPixelFormat = .depth32Float
    if let fragment {
      descriptor.fragmentFunction = library.makeFunction(name: fragment)
      descriptor.colorAttachments[0].pixelFormat = ShaderPainter.workingFormat
      descriptor.rasterSampleCount = samples
    }
    if isSheer {
      descriptor.colorAttachments[0].isBlendingEnabled = true
      descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
      descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
      descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
      descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
    }
    return try? device.makeRenderPipelineState(descriptor: descriptor)
  }

  private static func texture(
    _ device: MTLDevice, _ format: MTLPixelFormat, _ width: Int, _ height: Int, isRead: Bool
  ) -> MTLTexture? {
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: format, width: width, height: height, mipmapped: false)
    descriptor.usage = isRead ? [.renderTarget, .shaderRead] : .renderTarget
    descriptor.storageMode = .private
    if !isRead {
      descriptor.textureType = .type2DMultisample
      descriptor.sampleCount = samples
      // On Apple's chips it lives only while the picture is painted.
      if device.supportsFamily(.apple1) { descriptor.storageMode = .memoryless }
    }
    return device.makeTexture(descriptor: descriptor)
  }

  private func easel(for target: MTLTexture) -> (color: MTLTexture, depth: MTLTexture)? {
    if let known = easels.first(where: { $0.color.width == target.width && $0.color.height == target.height }) {
      return known
    }
    guard let color = Self.texture(device, target.pixelFormat, target.width, target.height, isRead: false),
      let depth = Self.texture(device, .depth32Float, target.width, target.height, isRead: false)
    else { return nil }
    easels = easels.suffix(2) + [(color, depth)]
    return (color, depth)
  }
}
