import AppKit
import SwiftUI
import XCTest

@testable import vox

/// Draws the app icon from the Black Hole shader. `make icon` runs this and packs
/// the result into resources/AppIcon.icns.
final class IconTests: XCTestCase {
  func testDrawIconSet() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_ICON_DIR"] else {
      throw XCTSkip("set VOX_ICON_DIR to draw the app icon")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let image = try Self.icon(pixels: points * scale)
        let bitmap = NSBitmapImageRep(cgImage: image)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
          .write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
      }
    }
  }

  /// The menu-bar icon in all its states, eight times enlarged and at real size.
  func testDrawMenuBarIcons() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"] else {
      throw XCTSkip("set VOX_RENDER_QA_DIR to render QA snapshots")
    }
    let states: [StatusIconState] = [.idle, .recording, .transcribing, .success, .error]
    let context = try Self.canvas(side: 1000)
    for (row, isDark) in [false, true].enumerated() {
      let gray: CGFloat = isDark ? 0.15 : 0.93
      let base = CGFloat(row) * 500
      context.setFillColor(CGColor(gray: gray, alpha: 1))
      context.fill(CGRect(x: 0, y: base, width: 1000, height: 500))
      for (index, state) in states.enumerated() {
        let icon = StatusItemIcon.image(for: state, levels: (0..<24).map { 0.5 + 0.4 * Float(sin(Double($0))) }, tick: 4)
        for (scale, offset) in [(CGFloat(8), CGFloat(220)), (2, 90)] {
          let rect = CGRect(
            x: 20 + CGFloat(index) * 196, y: base + offset,
            width: icon.size.width * scale, height: icon.size.height * scale)
          NSGraphicsContext.saveGraphicsState()
          NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
          let tinted = NSImage(size: rect.size, flipped: false) { area in
            icon.draw(in: area)
            if icon.isTemplate {
              (isDark ? NSColor.white : .black).set()
              area.fill(using: .sourceAtop)
            }
            return true
          }
          tinted.draw(in: rect)
          NSGraphicsContext.restoreGraphicsState()
        }
      }
    }
    let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
      .write(to: folder.appendingPathComponent("menu-bar.png"))
  }

  /// Each size is drawn on its own. A thin ring that looks right at 1024 pixels is
  /// gone at 32, so the small ones get a larger hole and a heavier disk.
  private static func icon(pixels: Int) throws -> CGImage {
    let painter = try XCTUnwrap(BlackHoleScene.painter)
    // Drawn four times too large and scaled down, for clean edges.
    let oversampling = pixels <= 256 ? 4 : 2
    let side = CGFloat(pixels * oversampling)
    let isSmall = pixels <= 64

    var hole = BlackHoleUniforms()
    hole.time = 3
    hole.diskTime = 240
    hole.tilt = 1.455
    hole.roll = -0.2
    hole.shade = 0
    hole.voice = 0.5
    hole.heat = 1.0
    hole.outerEdge = isSmall ? 12.6 : 13.4
    hole.bloom = isSmall ? 0.10 : 0.17
    hole.pixelsPerM = Float(side * (isSmall ? 0.0300 : 0.0256))
    let levels = (0..<64).map { 0.42 + 0.20 * Float(sin(Double($0) * 0.42)) }
    let size = CGSize(width: side, height: side)
    let light = try XCTUnwrap(painter.image(hole.bytes(levels: levels, size: size), size: size)).image

    let context = try canvas(side: Int(side))
    // Apple's icon grid: a shape of 824 in a canvas of 1024.
    let shape = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * 100 / 1024, dy: side * 100 / 1024)
    let outline = Path(roundedRect: shape, cornerRadius: shape.width * 0.225, style: .continuous).cgPath

    context.saveGState()
    context.setShadow(
      offset: CGSize(width: 0, height: -side * 10 / 1024), blur: side * 22 / 1024,
      color: CGColor(gray: 0, alpha: 0.38))
    context.addPath(outline)
    context.setFillColor(CGColor(gray: 0.03, alpha: 1))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(outline)
    context.clip()
    // Deep space, a little lighter where the fire is.
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let backdrop = try XCTUnwrap(CGGradient(
      colorsSpace: space,
      colors: [
        CGColor(srgbRed: 0.150, green: 0.085, blue: 0.075, alpha: 1),
        CGColor(srgbRed: 0.066, green: 0.043, blue: 0.066, alpha: 1),
        CGColor(srgbRed: 0.020, green: 0.018, blue: 0.034, alpha: 1)
      ] as CFArray,
      locations: [0, 0.45, 1]))
    let middle = CGPoint(x: shape.midX - side * 0.05, y: shape.midY + side * 0.06)
    context.drawRadialGradient(
      backdrop, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: side * 0.60,
      options: .drawsAfterEndLocation)
    context.draw(light, in: CGRect(x: 0, y: 0, width: side, height: side))

    // The edge catches a little light from above, like the system's own icons.
    if !isSmall {
      let rim = try XCTUnwrap(CGGradient(
        colorsSpace: space,
        colors: [CGColor(gray: 1, alpha: 0.30), CGColor(gray: 1, alpha: 0.04)] as CFArray,
        locations: [0, 1]))
      context.addPath(outline)
      context.setLineWidth(side * 5 / 1024)
      context.replacePathWithStrokedPath()
      context.clip()
      context.drawLinearGradient(
        rim, start: CGPoint(x: 0, y: shape.maxY), end: CGPoint(x: 0, y: shape.midY), options: .drawsAfterEndLocation)
    }
    context.restoreGState()

    let small = try canvas(side: pixels)
    small.draw(try XCTUnwrap(context.makeImage()), in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    return try XCTUnwrap(small.makeImage())
  }

  private static func canvas(side: Int) throws -> CGContext {
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try XCTUnwrap(CGContext(
      data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.interpolationQuality = .high
    return context
  }
}
