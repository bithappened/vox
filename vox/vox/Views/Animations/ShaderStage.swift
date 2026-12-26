import MetalKit
import SwiftUI

// MARK: - Scenes

/// What vox is doing, as an animated style sees it.
struct IndicatorInput: Equatable {
  var phase: IndicatorPhase = .listening
  /// False while the mic is still starting.
  var isLive = true
  /// True while the window is about to go.
  var isLeaving = false
  var level: Float = 0
  var reduceMotion = false
  var fillsDisplay = false
}

/// A style whose picture a shader computes. The scene decides what happens in each
/// frame. It reads no clock and knows no views, so a test can step through it.
protocol ShaderScene {
  /// The frame at scale 1, in points. The space around the figure is for its glow and
  /// its larger gestures.
  static var designSize: CGSize { get }
  /// Empty space below the figure that the caption may use.
  static var headroom: CGFloat { get }
  /// How long the figure takes to leave the screen. Its window waits before it fades.
  static var closingTime: TimeInterval { get }
  /// What the style's picture in Settings shows: how much of the frame's height, and
  /// around which point.
  static var portrait: (center: CGPoint, height: CGFloat) { get }
  /// False in the middle of a blink, which is no moment for that picture.
  var eyesAreOpen: Bool { get }

  init()
  /// Moves the scene on to `now`, in seconds.
  mutating func advance(to now: TimeInterval, _ input: IndicatorInput)
  /// This frame for the shader, laid out like the shader's `Uniforms`, for a picture
  /// of `size` pixels.
  func uniforms(for size: CGSize) -> [UInt8]
  /// Nil on a machine without Metal. The first use compiles the shader, so the app
  /// goes through `ShaderPainter.load` instead.
  static var painter: ShaderPainter? { get }
}

extension ShaderScene {
  var eyesAreOpen: Bool { true }
}

/// Paints what one shader over the whole picture can't, for example thousands of hairs.
protocol SceneRenderer: AnyObject {
  /// Adds the commands for one frame. `color` is empty before and holds the scene
  /// afterward, premultiplied.
  func draw(_ uniforms: [UInt8], into color: MTLTexture, _ buffer: MTLCommandBuffer)
}

// MARK: - Painter

/// Runs a style's shader. There is one painter per style for the whole app, because
/// building it takes a moment and drawing holds no state between frames.
///
/// Every picture goes through the same steps: the style's `sceneFragment` paints the
/// scene, its light is blurred into a glow, and the style's `finishFragment` puts
/// both together.
final class ShaderPainter {
  struct Style {
    /// Metal source. `ShaderPainter.common` is put in front of it.
    var source: String
    /// True if the scene writes the light that should glow into a second texture.
    /// Otherwise everything in the scene glows.
    var separatesGlow = false
    /// How many times finer than the picture the scene is painted, along each side.
    /// The finish averages it down, which is what makes edges smooth.
    var detail: (_ size: CGSize) -> CGFloat = { _ in 1 }
    /// Textures the scene reads, made once.
    var textures: (MTLDevice, MTLLibrary, MTLCommandQueue) -> [MTLTexture?] = { _, _, _ in [] }
    /// Paints the scene instead of `sceneFragment`.
    var renderer: ((MTLDevice, MTLLibrary, MTLCommandQueue) -> SceneRenderer?)?
    var framesPerSecond = 120
  }

  /// Builds a scene's painter in the background if need be and hands it over on the
  /// main thread.
  static func load<Scene: ShaderScene>(
    _ scene: Scene.Type, _ completion: @escaping (ShaderPainter) -> Void = { _ in }
  ) {
    loading.async {
      guard let painter = Scene.painter else { return }
      DispatchQueue.main.async { completion(painter) }
    }
  }
  private static let loading = DispatchQueue(label: "vox.shaders", qos: .userInitiated)

  let device: MTLDevice
  let style: Style
  private let queue: MTLCommandQueue
  private let scene: MTLRenderPipelineState?
  private let renderer: SceneRenderer?
  private let shrink: MTLRenderPipelineState
  private let grow: MTLRenderPipelineState
  private let finish: MTLRenderPipelineState
  private let textures: [MTLTexture]

  static let outputFormat = MTLPixelFormat.bgra8Unorm
  /// Holds light far brighter than white, which the glow needs.
  static let workingFormat = MTLPixelFormat.rgba16Float

  init?(_ style: Style) {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
      let library = try? device.makeLibrary(source: Self.common + style.source, options: nil)
    else { return nil }

    func pipeline(_ name: String, _ formats: [MTLPixelFormat], adds: Bool = false) -> MTLRenderPipelineState? {
      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = library.makeFunction(name: "quadVertex")
      descriptor.fragmentFunction = library.makeFunction(name: name)
      for (index, format) in formats.enumerated() {
        descriptor.colorAttachments[index].pixelFormat = format
      }
      if adds {
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .one
      }
      return try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    let working = Self.workingFormat
    let textures = style.textures(device, library, queue)
    let renderer = style.renderer.flatMap { $0(device, library, queue) }
    let scene = pipeline("sceneFragment", style.separatesGlow ? [working, working] : [working])
    guard style.renderer == nil ? scene != nil : renderer != nil,
      let shrink = pipeline("shrinkFragment", [working]),
      let grow = pipeline("growFragment", [working], adds: true),
      let finish = pipeline("finishFragment", [Self.outputFormat]),
      !textures.contains(where: { $0 == nil })
    else { return nil }

    self.device = device
    self.style = style
    self.queue = queue
    self.scene = scene
    self.renderer = renderer
    self.shrink = shrink
    self.grow = grow
    self.finish = finish
    self.textures = textures.compactMap { $0 }
  }

  // MARK: Drawing

  /// Working textures for one picture size. Each view keeps its own.
  final class Canvas {
    let detail: CGFloat
    fileprivate let scene: MTLTexture
    fileprivate let light: MTLTexture?
    fileprivate let halo: [MTLTexture]

    fileprivate init?(_ device: MTLDevice, size: CGSize, detail: CGFloat, separatesGlow: Bool) {
      func texture(_ width: Int, _ height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: ShaderPainter.workingFormat, width: max(width, 1), height: max(height, 1),
          mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
      }
      let width = Int((size.width * detail).rounded()), height = Int((size.height * detail).rounded())
      guard let scene = texture(width, height) else { return nil }
      self.detail = detail
      self.scene = scene
      light = separatesGlow ? texture(width, height) : nil
      // Down to a few pixels, so the glow is as wide for a large figure as for a
      // small one.
      let levels = max(1, Int(log2(Double(max(min(width, height), 16)) / 6.5)))
      halo = (1...levels).compactMap { texture(width >> $0, height >> $0) }
      guard halo.count == levels else { return nil }
    }
  }

  func makeCanvas(for size: CGSize, detail: CGFloat? = nil) -> Canvas? {
    Canvas(
      device, size: size, detail: detail ?? style.detail(size), separatesGlow: style.separatesGlow)
  }

  /// Draws one frame into `target`, which must have the format `outputFormat`.
  func draw(
    _ uniforms: [UInt8], on canvas: Canvas, into target: MTLTexture,
    present drawable: MTLDrawable? = nil, finished: ((MTLCommandBuffer) -> Void)? = nil
  ) {
    guard let buffer = queue.makeCommandBuffer() else { return }
    if let renderer {
      renderer.draw(uniforms, into: canvas.scene, buffer)
    } else if let scene {
      pass(buffer, scene, into: [canvas.scene, canvas.light], from: textures, bytes: uniforms)
    }
    var source = canvas.light ?? canvas.scene
    for level in canvas.halo {
      pass(buffer, shrink, into: [level], from: [source])
      source = level
    }
    // Each size of blur adds its share on the way back up: the small ones make the
    // edge of the light soft, the large ones make it fill the air.
    for index in stride(from: canvas.halo.count - 1, to: 0, by: -1) {
      var weight = min(0.70 + 0.05 * Float(index), 0.95)
      pass(
        buffer, grow, into: [canvas.halo[index - 1]], from: [canvas.halo[index]],
        bytes: withUnsafeBytes(of: &weight) { Array($0) }, keeping: true)
    }
    pass(buffer, finish, into: [target], from: [canvas.scene, canvas.halo[0]], bytes: uniforms)

    if let finished { buffer.addCompletedHandler(finished) }
    if let drawable { buffer.present(drawable) }
    buffer.commit()
  }

  private func pass(
    _ buffer: MTLCommandBuffer, _ pipeline: MTLRenderPipelineState, into targets: [MTLTexture?],
    from sources: [MTLTexture], bytes: [UInt8] = [], keeping: Bool = false
  ) {
    let descriptor = MTLRenderPassDescriptor()
    for (index, target) in targets.enumerated() where target != nil {
      descriptor.colorAttachments[index].texture = target
      descriptor.colorAttachments[index].loadAction = keeping ? .load : .dontCare
      descriptor.colorAttachments[index].storeAction = .store
    }
    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
    encoder.setRenderPipelineState(pipeline)
    for (index, source) in sources.enumerated() { encoder.setFragmentTexture(source, index: index) }
    if !bytes.isEmpty { encoder.setFragmentBytes(bytes, length: bytes.count, index: 0) }
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
  }

  // MARK: Stills

  /// One frame as an image, for previews, the app icon and tests.
  func image(
    _ uniforms: [UInt8], size: CGSize, detail: CGFloat? = nil
  ) -> (image: CGImage, gpuTime: TimeInterval)? {
    let width = Int(size.width), height = Int(size.height)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: Self.outputFormat, width: width, height: height, mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .shared
    guard let target = device.makeTexture(descriptor: descriptor),
      let canvas = makeCanvas(for: size, detail: detail)
    else { return nil }

    let done = DispatchSemaphore(value: 0)
    var gpuTime: TimeInterval = 0
    draw(uniforms, on: canvas, into: target) { buffer in
      gpuTime = buffer.gpuEndTime - buffer.gpuStartTime
      done.signal()
    }
    done.wait()

    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    target.getBytes(
      &pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
      let space = CGColorSpace(name: CGColorSpace.displayP3),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGBitmapInfo(
          rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { return nil }
    return (image, gpuTime)
  }

  // MARK: Shared shader code

  /// Metal source that every style can use. It is a string because `swift build`
  /// doesn't compile .metal files.
  private static let common = """
  #include <metal_stdlib>
  using namespace metal;

  struct Quad { float4 position [[position]]; float2 uv; };

  // One triangle that covers the whole picture.
  vertex Quad quadVertex(uint id [[vertex_id]]) {
    float2 corner = float2((id << 1) & 2, id & 2);
    Quad out;
    out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(corner.x, 1.0 - corner.y);
    return out;
  }

  constexpr sampler smooth(address::clamp_to_edge, filter::linear);

  // The 13-tap downsample used in games: it doesn't shimmer when a thin bright
  // line moves by less than a pixel.
  fragment float4 shrinkFragment(Quad in [[stage_in]], texture2d<float> src [[texture(0)]]) {
    float2 t = 1.0 / float2(src.get_width(), src.get_height());
    float3 sum = src.sample(smooth, in.uv).rgb * 0.125;
    for (int y = -1; y <= 1; y += 2) for (int x = -1; x <= 1; x += 2) {
      sum += src.sample(smooth, in.uv + t * float2(x, y)).rgb * 0.125;
      sum += src.sample(smooth, in.uv + t * float2(x, y) * 2.0).rgb * 0.03125;
    }
    for (int i = -1; i <= 1; i += 2) {
      sum += src.sample(smooth, in.uv + t * float2(i * 2, 0)).rgb * 0.0625;
      sum += src.sample(smooth, in.uv + t * float2(0, i * 2)).rgb * 0.0625;
    }
    return float4(sum, 1.0);
  }

  fragment float4 growFragment(Quad in [[stage_in]], texture2d<float> src [[texture(0)]],
                               constant float &weight [[buffer(0)]]) {
    float2 t = 1.0 / float2(src.get_width(), src.get_height());
    float3 sum = src.sample(smooth, in.uv).rgb * 0.25;
    for (int y = -1; y <= 1; y += 2) for (int x = -1; x <= 1; x += 2)
      sum += src.sample(smooth, in.uv + t * float2(x, y)).rgb * 0.0625;
    for (int i = -1; i <= 1; i += 2) {
      sum += src.sample(smooth, in.uv + t * float2(i, 0)).rgb * 0.125;
      sum += src.sample(smooth, in.uv + t * float2(0, i)).rgb * 0.125;
    }
    return float4(sum * weight, 1.0);
  }

  // Linear light to the values a screen expects.
  static float3 encode(float3 c) {
    return select(1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c * 12.92, c <= 0.0031308);
  }

  // Half a step of noise hides the bands that 8-bit color leaves in soft gradients.
  static float4 dithered(float3 c, float alpha, float2 pixel) {
    float grain = fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715)))) - 0.5;
    float step = alpha > 0.002 ? grain / 255.0 : 0.0;
    return float4(max(c + step, 0.0), saturate(alpha + step));
  }

  """
}

// MARK: - Surface

/// The figure of a style, at any size. One view plays a whole dictation, from waking up
/// to leaving the screen.
struct FigureView<Scene: ShaderScene>: View {
  var phase: IndicatorPhase
  var level: Float = 0
  var scale: CGFloat = 1
  /// False while the mic is still starting: the figure is there, but asleep.
  var isLive = true
  /// True while the window is about to go: the figure acts out how it leaves.
  var isLeaving = false
  var fillsDisplay = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ShaderSurface<Scene>(
      input: IndicatorInput(
        phase: phase, isLive: isLive, isLeaving: isLeaving, level: level, reduceMotion: reduceMotion,
        fillsDisplay: fillsDisplay)
    )
    .frame(
      width: fillsDisplay ? nil : Scene.designSize.width * scale,
      height: fillsDisplay ? nil : Scene.designSize.height * scale)
    .accessibilityElement()
    .accessibilityLabel(accessibilityLabel)
  }

  private var accessibilityLabel: String {
    switch phase {
    case .listening: return isLive ? "Recording" : "Starting the microphone"
    case .transcribing: return "Transcribing"
    case .success: return "Copied"
    case .error: return "Error"
    }
  }
}

/// Plays a scene on screen.
private struct ShaderSurface<Scene: ShaderScene>: NSViewRepresentable {
  let input: IndicatorInput

  func makeNSView(context: Context) -> ShaderView<Scene> { ShaderView() }
  func updateNSView(_ view: ShaderView<Scene>, context: Context) { view.input = input }
  static func dismantleNSView(_ view: ShaderView<Scene>, coordinator: ()) { view.isPaused = true }
}

final class ShaderView<Scene: ShaderScene>: MTKView, MTKViewDelegate {
  var input = IndicatorInput()
  private var scene = Scene()
  private var painter: ShaderPainter?
  private var canvas: ShaderPainter.Canvas?
  /// Frames in a row that took the GPU too long.
  private var slowFrames = 0

  init() {
    super.init(frame: .zero, device: nil)
    colorPixelFormat = ShaderPainter.outputFormat
    colorspace = CGColorSpace(name: CGColorSpace.displayP3)
    layer?.isOpaque = false
    isPaused = true
    delegate = self
    ShaderPainter.load(Scene.self) { [weak self] painter in
      guard let self else { return }
      self.painter = painter
      self.device = painter.device
      self.chooseSpeed()
      self.isPaused = self.window == nil
    }
  }

  @available(*, unavailable)
  required init(coder: NSCoder) { fatalError("not used") }

  override var isOpaque: Bool { false }
  /// Clicks go to what is behind.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    matchScale()
    isPaused = window == nil || painter == nil
    chooseSpeed()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    matchScale()
  }

  /// `MTKView` takes its layer's scale from the screen that the window is on. A window
  /// that is empty or outside every screen is on none, so the scale becomes 0. macOS
  /// then shows nothing at all, although every frame is drawn.
  private func matchScale() {
    if let window { layer?.contentsScale = window.backingScaleFactor }
  }

  /// As smooth as the display allows, up to what the style asks for.
  private func chooseSpeed() {
    preferredFramesPerSecond = min(
      window?.screen?.maximumFramesPerSecond ?? 60, painter?.style.framesPerSecond ?? 60)
  }

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { canvas = nil }

  func draw(in view: MTKView) {
    scene.advance(to: CACurrentMediaTime(), input)
    guard let painter, let drawable = currentDrawable else { return }
    let size = CGSize(width: drawable.texture.width, height: drawable.texture.height)
    if canvas == nil { canvas = painter.makeCanvas(for: size) }
    guard let canvas else { return }
    let finished = { [weak self] (buffer: MTLCommandBuffer) in
      let time = buffer.gpuEndTime - buffer.gpuStartTime
      DispatchQueue.main.async { self?.note(gpuTime: time) }
    }
    painter.draw(
      scene.uniforms(for: size), on: canvas, into: drawable.texture, present: drawable, finished: finished)
  }

  /// Paints less finely on a machine that can't keep up. A softer picture is easier
  /// to forgive than a stutter.
  private func note(gpuTime: TimeInterval) {
    slowFrames = gpuTime > 0.7 / Double(max(preferredFramesPerSecond, 1)) ? slowFrames + 1 : 0
    guard slowFrames >= 12, let painter, let canvas, canvas.detail > 0.5 else { return }
    slowFrames = 0
    self.canvas = painter.makeCanvas(for: drawableSize, detail: max(0.5, canvas.detail * 0.75))
  }
}

// MARK: - Voice

/// The voice as the animations use it: quick to rise and slower to fall.
///
/// People and mics differ in loudness. Measured against the loudest sound of the last
/// seconds, a quiet voice moves the picture as much as a loud one.
struct VoiceMeter {
  /// 0 for silence, 1 for the loudest sound of the last seconds.
  private(set) var value: Float = 0
  private var loudest: Float = 0.5
  private var heard: [(time: TimeInterval, value: Float)] = []

  mutating func listen(to level: Float, at now: TimeInterval, _ step: Float) {
    loudest = max(level, loudest)
    loudest.approach(0.5, in: 6, step)
    let floor: Float = 0.14
    let shaped = max(0, min(1, (level - floor) / (loudest - floor)))
    value.approach(shaped, in: shaped > value ? 0.028 : 0.13, step)
    heard.append((now, value))
    heard.removeAll { now - $0.time > 1.6 }
  }

  /// The value at `count` moments, newest first, `spacing` seconds apart.
  func past(_ count: Int, every spacing: TimeInterval) -> [Float] {
    guard let now = heard.last?.time else { return [Float](repeating: 0, count: count) }
    var index = heard.count - 1
    return (0..<count).map { slot in
      let age = Double(slot) * spacing
      while index > 0 && now - heard[index].time < age { index -= 1 }
      return now - heard[index].time >= age - 0.05 ? heard[index].value : 0
    }
  }
}

// MARK: - Motion

/// A quantity a spring can move.
protocol Springy {
  static func + (left: Self, right: Self) -> Self
  static func - (left: Self, right: Self) -> Self
  static func * (left: Self, right: Float) -> Self
  static func += (left: inout Self, right: Self)
}
extension Float: Springy {}
extension SIMD2: Springy where Scalar == Float {}
extension SIMD3: Springy where Scalar == Float {}
extension SIMD4: Springy where Scalar == Float {}

/// Moves a value to its goal like a weight on a spring.
struct Spring<Value: Springy> {
  var value: Value
  var velocity: Value

  init(_ value: Value) {
    self.value = value
    velocity = value * 0
  }

  /// `frequency` is in swings per second. A `damping` of 1 arrives without
  /// overshoot, a small one swings for long.
  mutating func move(to goal: Value, frequency: Float, damping: Float, _ step: Float) {
    let speed = 2 * Float.pi * frequency
    // In small steps, so a slow frame can't make it swing out.
    let parts = max(1, Int((step * 240).rounded(.up)))
    let part = step / Float(parts)
    for _ in 0..<parts {
      let pull = (goal - value) * (speed * speed) - velocity * (2 * damping * speed)
      velocity += pull * part
      value += velocity * part
    }
  }
}

extension Float {
  /// Closes two thirds of the distance to `goal` every `seconds`.
  mutating func approach(_ goal: Float, in seconds: Float, _ step: Float) {
    self += (goal - self) * (1 - exp(-step / seconds))
  }
}

/// 0 before `start`, 1 after `end`, eased in between.
func ramp(_ value: Float, _ start: Float, _ end: Float) -> Float {
  let part = max(0, min(1, (value - start) / (end - start)))
  return part * part * (3 - 2 * part)
}
