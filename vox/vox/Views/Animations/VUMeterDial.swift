import AppKit
import CoreText
import Metal

// MARK: - Scale

/// The scale of a VU meter. Lengths are in the shader's units, 50 points at scale 1,
/// measured from the middle of the window with y up.
enum VUScale {
  /// The needle turns around this point, which is below the window.
  static let pivotY: Float = -1.165
  /// How far the scale's line is from the pivot.
  static let radius: Float = 1.43
  /// The needle turns by this much to both sides, in radians.
  static let sweep: Float = 0.873
  /// The deflection at which a pin stops the needle, a little above +3 VU.
  static let stop: Float = 1.06

  /// How far a level moves the needle: 0 is rest and 1 is +3 VU. The current through a
  /// meter follows the voltage and not its logarithm, so the marks lie closer together
  /// on the left.
  static func deflection(_ vu: Float) -> Float { 0.708 * pow(10, vu / 20) }

  /// The needle's angle to the vertical, positive to the right.
  static func angle(_ deflection: Float) -> Float { (2 * deflection - 1) * sweep }
}

// MARK: - Dial

/// What is printed on the paper, drawn once with Core Graphics. Red holds the black
/// ink, green the red ink. The shader adds the color of the paper.
enum VUDial {
  /// How large the printed picture is, in the shader's units.
  static let size = CGSize(width: 3.0, height: 1.5)
  static let pixels = 2048

  static func texture(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
    Print.texture(device, queue, size: size, pixels: pixels, draw: draw)
  }

  private static func draw(_ print: Print) {
    let pivot = CGPoint(x: 0, y: CGFloat(VUScale.pivotY))
    let radius = CGFloat(VUScale.radius)
    func at(_ vu: Float) -> CGFloat { CGFloat(VUScale.angle(VUScale.deflection(vu))) }
    let rest = CGFloat(VUScale.angle(0)), end = CGFloat(VUScale.angle(1))

    print.arc(pivot, radius, from: rest, to: at(0), width: 0.018, .black)
    print.arc(pivot, radius + 0.026, from: at(0) - 0.004, to: end + 0.004, width: 0.070, .red)

    let tick: CGFloat = 0.090
    let marks: [(vu: Float, text: String?)] = [
      (-20, "20"), (-10, "10"), (-7, "7"), (-6, nil), (-5, "5"), (-4, nil), (-3, "3"), (-2, "2"), (-1, "1"),
      (0, "0"), (1, "1"), (2, "2"), (3, "3")
    ]
    for mark in marks {
      let ink: Print.Ink = mark.vu > 0 ? .red : .black
      let length = mark.text == nil ? tick * 0.55 : tick
      let width: CGFloat = mark.text == nil ? 0.014 : 0.022
      print.line(pivot, at(mark.vu), from: radius - 0.009, to: radius + length, width: width, ink)
      guard let text = mark.text else { continue }
      print.text(
        text, font: "Futura-Medium", size: 0.185, center: pivot, radius: radius + 0.205, angle: at(mark.vu), ink)
    }
    print.text("−", font: "Futura-Medium", size: 0.19, at: CGPoint(x: -1.295, y: 0.045), .black)
    print.text("+", font: "Futura-Medium", size: 0.19, at: CGPoint(x: 1.300, y: 0.045), .red)

    // Percent of full modulation, as on every meter of the time.
    for percent in stride(from: 0, through: 100, by: 10) {
      let angle = CGFloat(VUScale.angle(0.708 * Float(percent) / 100))
      let isMajor = percent.isMultiple(of: 20)
      print.line(pivot, angle, from: radius - (isMajor ? 0.052 : 0.032), to: radius, width: 0.010, .black)
      if isMajor && percent > 0 {
        print.text(
          percent == 100 ? "100%" : "\(percent)", font: "Futura-Medium", size: 0.078, center: pivot,
          radius: radius - 0.098, angle: angle, .black)
      }
    }
    print.text("VU", font: "Futura-Medium", size: 0.225, at: CGPoint(x: -1.195, y: -0.480), .black)
    print.text("0 VU = +4 dBm", font: "Futura-Medium", size: 0.070, at: CGPoint(x: 1.105, y: -0.505), .black)
  }
}

// MARK: - Lettering

/// The words that are cut into the metal below the window. Red holds the letters.
enum VULettering {
  static let size = CGSize(width: 3.2, height: 0.4)

  static func texture(_ device: MTLDevice, _ queue: MTLCommandQueue) -> MTLTexture? {
    Print.texture(device, queue, size: size, pixels: 2048) { print in
      print.text(
        "REC", font: "Futura-Medium", size: 0.122, spacing: 0.022, stroke: 5, at: CGPoint(x: -0.925, y: 0), .black)
      print.text(
        "PEAK", font: "Futura-Medium", size: 0.122, spacing: 0.022, stroke: 5, at: CGPoint(x: 0.885, y: 0), .black)
      print.text(
        "VOX", font: "Futura-Medium", size: 0.140, spacing: 0.080, stroke: 5, at: CGPoint(x: 0, y: 0), .black)
    }
  }
}

// MARK: - Print

/// Draws lines and letters into a texture. Each ink has a color channel, which says how
/// much of a spot it covers.
struct Print {
  enum Ink { case black, red }

  private let context: CGContext
  private static let space = CGColorSpaceCreateDeviceRGB()

  static func texture(
    _ device: MTLDevice, _ queue: MTLCommandQueue, size: CGSize, pixels: Int, draw: (Print) -> Void
  ) -> MTLTexture? {
    let width = pixels, height = Int((CGFloat(pixels) * size.height / size.width).rounded())
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true)
    descriptor.usage = .shaderRead
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
      let texture = device.makeTexture(descriptor: descriptor)
    else { return nil }
    let scale = CGFloat(width) / size.width
    context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
    context.scaleBy(x: scale, y: scale)
    context.setShouldSmoothFonts(false)
    context.setAllowsFontSubpixelPositioning(true)
    context.setShouldSubpixelPositionFonts(true)
    draw(Print(context: context))

    guard let data = context.data, let buffer = queue.makeCommandBuffer(),
      let blit = buffer.makeBlitCommandEncoder()
    else { return nil }
    texture.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: width * 4)
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    buffer.commit()
    return texture
  }

  private func color(_ ink: Ink) -> CGColor {
    let parts: [CGFloat] = ink == .black ? [1, 0, 0, 1] : [0, 1, 0, 1]
    return CGColor(colorSpace: Self.space, components: parts) ?? .white
  }

  /// Angles are measured from straight up, positive to the right.
  func arc(_ center: CGPoint, _ radius: CGFloat, from start: CGFloat, to end: CGFloat, width: CGFloat, _ ink: Ink) {
    context.setStrokeColor(color(ink))
    context.setLineWidth(width)
    context.addArc(
      center: center, radius: radius, startAngle: .pi / 2 - start, endAngle: .pi / 2 - end, clockwise: true)
    context.strokePath()
  }

  /// A line that points away from `center`.
  func line(
    _ center: CGPoint, _ angle: CGFloat, from inner: CGFloat, to outer: CGFloat, width: CGFloat, _ ink: Ink
  ) {
    let way = CGVector(dx: sin(angle), dy: cos(angle))
    context.setStrokeColor(color(ink))
    context.setLineWidth(width)
    context.move(to: CGPoint(x: center.x + way.dx * inner, y: center.y + way.dy * inner))
    context.addLine(to: CGPoint(x: center.x + way.dx * outer, y: center.y + way.dy * outer))
    context.strokePath()
  }

  /// Text on a circle around `center`, upright toward the outside.
  func text(
    _ string: String, font: String, size: CGFloat, center: CGPoint, radius: CGFloat, angle: CGFloat, _ ink: Ink
  ) {
    context.saveGState()
    context.translateBy(x: center.x, y: center.y)
    context.rotate(by: -angle)
    text(string, font: font, size: size, at: CGPoint(x: 0, y: radius), ink)
    context.restoreGState()
  }

  /// Text with its middle at `point`. `stroke` makes the letters bolder, in percent of
  /// their size.
  func text(
    _ string: String, font: String, size: CGFloat, spacing: CGFloat = 0, stroke: CGFloat = 0, at point: CGPoint,
    _ ink: Ink
  ) {
    let face = NSFont(name: font, size: size) ?? NSFont.systemFont(ofSize: size, weight: .medium)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: string,
        attributes: [
          .font: face, .kern: spacing, .strokeWidth: -stroke,
          NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(ink),
          NSAttributedString.Key(kCTStrokeColorAttributeName as String): color(ink)
        ]))
    let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(x: point.x - box.midX, y: point.y - box.midY)
    CTLineDraw(line, context)
  }
}
