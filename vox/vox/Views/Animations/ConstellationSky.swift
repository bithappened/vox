import CoreText
import Foundation
import Metal
import simd

// MARK: - Sky

/// The pictures that the shader of the glass ball reads: the nebula, the drawings and the
/// names. They are made once.
struct ConstellationSky {
  /// Points along each side of the cube of gas.
  static let gasSize = 192
  /// Points along each side of a drawing.
  static let drawingSize = 512

  let device: MTLDevice
  let library: MTLLibrary
  let buffer: MTLCommandBuffer

  static func textures(
    _ device: MTLDevice, _ library: MTLLibrary, _ queue: MTLCommandQueue
  ) -> [MTLTexture?] {
    guard let buffer = queue.makeCommandBuffer() else { return [nil] }
    let sky = ConstellationSky(device: device, library: library, buffer: buffer)
    let textures = [sky.gas(), sky.drawings(), sky.names()]
    buffer.commit()
    return textures
  }

  // MARK: Nebula

  /// A nebula as a block of space: how much light each point sends out, and how much it
  /// blocks. First the gas is laid out, then the young stars inside light it, because
  /// it is the shadows of the gas on itself that make it look deep.
  private func gas() -> MTLTexture? {
    let descriptor = MTLTextureDescriptor()
    descriptor.textureType = .type3D
    descriptor.pixelFormat = .rgba8Unorm
    (descriptor.width, descriptor.height, descriptor.depth) = (Self.gasSize, Self.gasSize, Self.gasSize)
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    guard let matter = device.makeTexture(descriptor: descriptor),
      let lit = device.makeTexture(descriptor: descriptor),
      run("makeGas", into: matter),
      run("lightGas", into: lit, reading: [matter])
    else { return nil }
    return lit
  }

  // MARK: Drawings

  /// One layer per figure. Each point knows how far away the next stroke is, so the
  /// lines stay sharp at every size, and when the light gets there.
  private func drawings() -> MTLTexture? {
    let charts = ConstellationCatalog.charts
    var pieces: [ConstellationDrawing.Piece] = []
    var ranges: [SIMD2<UInt32>] = []
    for (chart, drawing) in zip(charts, ConstellationDrawing.all) {
      let layout = StarFigure.layout(of: chart, reach: drawing.reach)
      let source = layout.place(StarFigure.spread(chart.stars[chart.igniteOrder[0]]))
      let own = drawing.pieces(from: source) { layout.place($0 / 100) }
      ranges.append(SIMD2(UInt32(pieces.count), UInt32(own.count)))
      pieces += own
    }
    let descriptor = MTLTextureDescriptor()
    descriptor.textureType = .type2DArray
    descriptor.pixelFormat = .rg8Unorm
    (descriptor.width, descriptor.height) = (Self.drawingSize, Self.drawingSize)
    descriptor.arrayLength = charts.count
    descriptor.usage = [.shaderRead, .shaderWrite]
    descriptor.storageMode = .private
    guard let texture = device.makeTexture(descriptor: descriptor),
      let list = device.makeBuffer(
        bytes: pieces, length: pieces.count * MemoryLayout<ConstellationDrawing.Piece>.stride),
      let index = device.makeBuffer(bytes: ranges, length: ranges.count * MemoryLayout<SIMD2<UInt32>>.stride),
      run("drawFigures", into: texture, using: [list, index])
    else { return nil }
    return texture
  }

  // MARK: Names

  /// All names in one picture, one below the other, white on black.
  private func names() -> MTLTexture? {
    let (width, height) = (ConstellationName.rowWidth, ConstellationName.rowHeight * ConstellationName.lines.count)
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    for (index, line) in ConstellationName.lines.enumerated() {
      let bottom = height - (index + 1) * ConstellationName.rowHeight + ConstellationName.margin
      context.textPosition = CGPoint(x: (CGFloat(width) - line.width) / 2, y: CGFloat(bottom))
      CTLineDraw(line.text, context)
    }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: width, height: height, mipmapped: true)
    descriptor.mipmapLevelCount = 4
    descriptor.usage = .shaderRead
    descriptor.storageMode = .private
    guard let pixels = context.data, let texture = device.makeTexture(descriptor: descriptor),
      let copy = device.makeBuffer(bytes: pixels, length: width * height), let blit = buffer.makeBlitCommandEncoder()
    else { return nil }
    blit.copy(
      from: copy, sourceOffset: 0, sourceBytesPerRow: width, sourceBytesPerImage: width * height,
      sourceSize: MTLSize(width: width, height: height, depth: 1), to: texture, destinationSlice: 0,
      destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
    // Smaller copies, or thin letters would flicker at small sizes.
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    return texture
  }

  // MARK: Kernels

  /// Fills a texture with a kernel of the shader.
  private func run(
    _ kernel: String, into target: MTLTexture, reading sources: [MTLTexture] = [], using buffers: [MTLBuffer] = []
  ) -> Bool {
    guard let function = library.makeFunction(name: kernel),
      let pipeline = try? device.makeComputePipelineState(function: function),
      let compute = buffer.makeComputeCommandEncoder()
    else { return false }
    compute.setComputePipelineState(pipeline)
    for (index, texture) in ([target] + sources).enumerated() { compute.setTexture(texture, index: index) }
    for (index, buffer) in buffers.enumerated() { compute.setBuffer(buffer, offset: 0, index: index) }
    let group = MTLSize(width: 8, height: 8, depth: target.depth > 1 ? 4 : 1)
    compute.dispatchThreadgroups(
      MTLSize(
        width: (target.width + group.width - 1) / group.width,
        height: (target.height + group.height - 1) / group.height,
        depth: (max(target.depth, target.arrayLength) + group.depth - 1) / group.depth),
      threadsPerThreadgroup: group)
    compute.endEncoding()
    return true
  }
}

// MARK: - Names

/// The name of a figure in wide capitals, as engraved on old star globes.
enum ConstellationName {
  static let rowWidth = 1280
  static let rowHeight = 64
  /// Space below the letters in their row.
  static let margin = 12
  /// How high the letters are.
  static let letterHeight: CGFloat = 40

  /// In the order of `ConstellationCatalog.charts`.
  static let lines: [(text: CTLine, width: CGFloat)] = ConstellationCatalog.charts.map { chart in
    let probe = CTFontCreateWithName("Optima-Bold" as CFString, 100, nil)
    let size = letterHeight / CTFontGetCapHeight(probe) * 100
    let space = size * 0.26
    let text = NSAttributedString(
      string: chart.name.uppercased(),
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateCopyWithAttributes(probe, size, nil, nil),
        NSAttributedString.Key(kCTKernAttributeName as String): space,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
      ])
    let line = CTLineCreateWithAttributedString(text)
    // The space behind the last letter does not count.
    return (line, CTLineGetTypographicBounds(line, nil, nil, nil) - space)
  }
}
