// Visual-QA harness: renders each phase of Aurora to a PNG for eyeball review. The figures
// have a storyboard test each, next to their other tests.
// Skipped unless VOX_RENDER_QA_DIR is set, so normal test runs pay nothing:
//   VOX_RENDER_QA_DIR=/tmp/vox-render-qa swift test --filter RenderQATests
// Review over BOTH backgrounds — additive light that looks great on dark can
// vanish over white (that exact miss shipped once; the harness exists so it
// doesn't again).

import AppKit
import XCTest

@testable import vox

@MainActor
final class RenderQATests: XCTestCase {
  private var outDir: URL!

  override func setUpWithError() throws {
    let dir = ProcessInfo.processInfo.environment["VOX_RENDER_QA_DIR"]
    try XCTSkipIf(dir == nil, "set VOX_RENDER_QA_DIR to render QA snapshots")
    outDir = URL(fileURLWithPath: dir!)
  }

  private func write(_ image: NSImage, _ name: String) throws {
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
      XCTFail("no png for \(name)"); return
    }
    try png.write(to: outDir.appendingPathComponent("\(name).png"))
  }

  func testRenderAurora() throws {
    for (phase, name) in [(IndicatorPhase.listening, "aurora-listening"),
                          (.transcribing, "aurora-transcribing"),
                          (.error, "aurora-error"),
                          (.success, "aurora-success")] {
      let view = AuroraView(frame: NSRect(x: 0, y: 0, width: 1600, height: 1000))
      let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.contentView = view
      view.start(phase: phase)
      for _ in 0..<30 { view.setLevel(0.8) }

      let size = view.bounds.size
      let img = NSImage(size: size)
      img.lockFocus()
      NSColor(calibratedRed: 0.97, green: 0.97, blue: 0.96, alpha: 1).setFill()
      NSRect(origin: .zero, size: size).fill()
      if let ctx = NSGraphicsContext.current?.cgContext, let layer = view.layer {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.render(in: ctx)
        CATransaction.commit()
      }
      img.unlockFocus()
      try write(img, name)
    }
  }
}
