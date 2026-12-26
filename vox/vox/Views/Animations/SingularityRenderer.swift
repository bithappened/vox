import Metal

/// The strands emit light. Adding their colors lets a crossing shine brighter
/// than either strand, and lets the painter pick up that light for the glow.
final class SingularityRenderer: SceneRenderer {
  private let strands: MTLRenderPipelineState
  private let sparks: MTLRenderPipelineState

  init?(_ device: MTLDevice, _ library: MTLLibrary) {
    func pipeline(_ name: String) -> MTLRenderPipelineState? {
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = library.makeFunction(name: name + "Vertex")
      descriptor.fragmentFunction = library.makeFunction(name: name + "Fragment")
      let color = descriptor.colorAttachments[0]!
      color.pixelFormat = ShaderPainter.workingFormat
      color.isBlendingEnabled = true
      color.sourceRGBBlendFactor = .one
      color.destinationRGBBlendFactor = .one
      return try? device.makeRenderPipelineState(descriptor: descriptor)
    }
    guard let strands = pipeline("strand"), let sparks = pipeline("spark") else { return nil }
    self.strands = strands
    self.sparks = sparks
  }

  func draw(_ uniforms: [UInt8], into color: MTLTexture, _ buffer: MTLCommandBuffer) {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = color
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
    var height = Float(color.height)
    encoder.setVertexBytes(uniforms, length: uniforms.count, index: 0)
    encoder.setVertexBytes(&height, length: MemoryLayout<Float>.size, index: 1)
    encoder.setRenderPipelineState(strands)
    encoder.drawPrimitives(
      type: .triangleStrip, vertexStart: 0, vertexCount: (SingularityShader.steps + 1) * 2,
      instanceCount: SingularityShader.fibers)
    // Walk halfway around the list from each node. The last half row
    // pairs opposite nodes, so each pair appears only once.
    let count = SingularityShader.junctions
    encoder.drawPrimitives(
      type: .triangleStrip, vertexStart: 0, vertexCount: 4,
      instanceCount: count * (count - 1) / 2, baseInstance: SingularityShader.fibers)
    encoder.setRenderPipelineState(sparks)
    encoder.drawPrimitives(
      type: .point, vertexStart: 0,
      vertexCount: count + SingularityShader.fibers * SingularityShader.sparksPerFiber)
    encoder.endEncoding()
  }
}
