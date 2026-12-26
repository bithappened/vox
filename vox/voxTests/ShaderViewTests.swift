import AppKit
import Metal
import XCTest

@testable import vox

@MainActor
final class ShaderViewTests: XCTestCase {
  /// The Black Hole was missing from every dictation once: the window has no size yet
  /// when the view is added, and the view then kept a scale of 0. The window in this test
  /// never appears on screen.
  func testMatchesTheScaleOfAWindowThatIsOnNoScreenYet() {
    for frame in [NSRect(x: 0, y: 0, width: 24, height: 0), NSRect(x: -9000, y: -9000, width: 200, height: 200)] {
      let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      let views: [NSView] = [
        ShaderView<BlackHoleScene>(), ShaderView<RoverScene>(), ShaderView<VUMeterScene>()
      ]
      for view in views {
        window.contentView?.addSubview(view)
        XCTAssertEqual(view.layer?.contentsScale, window.backingScaleFactor, "\(frame)")
      }
      window.close()
    }
  }

  /// Prints how long the GPU works on a frame of each style, at the two largest sizes on
  /// a Retina display. A display with 60 Hz leaves 16.7 ms, one with 120 Hz 8.3 ms.
  ///
  ///   VOX_SPEED=1 VOX_STYLES=tiny_robot swift test --filter testHowLongAFrameTakes
  func testHowLongAFrameTakes() throws {
    guard ProcessInfo.processInfo.environment["VOX_SPEED"] != nil else {
      throw XCTSkip("set VOX_SPEED to measure the shaders")
    }
    let wanted = ProcessInfo.processInfo.environment["VOX_STYLES"]?.split(separator: ",").map(String.init)
    for style in RecordingAnimationStyle.allCases where wanted?.contains(style.rawValue) ?? true {
      if let scene = style.scene { try measure(scene, style) }
    }
  }

  private func measure<Scene: ShaderScene>(_ type: Scene.Type, _ style: RecordingAnimationStyle) throws {
    let painter = try XCTUnwrap(Scene.painter)
    for size in [IndicatorSize.extraLarge, .fullScreen] {
      let scale = 2 * size.scale(for: style)
      let design = style.recordingFrameSize
      let fillsDisplay = style.fillsDisplay(at: size)
      let pixels = fillsDisplay
        ? (NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900)).applying(.init(scaleX: 2, y: 2))
        : CGSize(width: (design.width * scale).rounded(), height: (design.height * scale).rounded())
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: ShaderPainter.outputFormat, width: Int(pixels.width), height: Int(pixels.height),
        mipmapped: false)
      descriptor.usage = [.renderTarget, .shaderRead]
      descriptor.storageMode = .private
      let target = try XCTUnwrap(painter.device.makeTexture(descriptor: descriptor))
      let canvas = try XCTUnwrap(painter.makeCanvas(for: pixels))

      var scene = Scene()
      var times: [TimeInterval] = []
      for frame in 0..<120 {
        scene.advance(to: 100 + Double(frame) / 60, .init(level: 0.5, showsField: style.showsField))
        let done = expectation(description: "frame")
        painter.draw(scene.uniforms(for: pixels), on: canvas, into: target) { buffer in
          times.append(buffer.gpuEndTime - buffer.gpuStartTime)
          done.fulfill()
        }
        wait(for: [done], timeout: 5)
      }
      times = times.dropFirst(30).sorted()
      print(String(
        format: "SPEED %@ %@ %.0f × %.0f, detail %.1f: best %.1f ms, middle %.1f ms", style.rawValue,
        size.rawValue, pixels.width, pixels.height, canvas.detail, times[0] * 1000,
        times[times.count / 2] * 1000))
    }
  }
}
