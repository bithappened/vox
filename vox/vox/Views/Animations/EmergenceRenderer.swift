import Metal

/// Both views draw the same number of points regardless of screen size.
/// Each node connects to three neighbors and carries a small cloud of lights.
final class EmergenceRenderer: SceneRenderer {
  private let threads: MTLRenderPipelineState
  private let lights: MTLRenderPipelineState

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
    guard let threads = pipeline("threadOfLight"), let lights = pipeline("grain") else { return nil }
    self.threads = threads
    self.lights = lights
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
    encoder.setRenderPipelineState(threads)
    encoder.drawPrimitives(
      type: .triangleStrip, vertexStart: 0, vertexCount: 4,
      instanceCount: EmergenceShader.nodes * 3)
    encoder.setRenderPipelineState(lights)
    encoder.drawPrimitives(
      type: .point, vertexStart: 0, vertexCount: EmergenceShader.nodes * EmergenceShader.grains)
    encoder.endEncoding()
  }
}
