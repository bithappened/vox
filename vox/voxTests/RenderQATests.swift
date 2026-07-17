// swiftlint:disable identifier_name
// Visual-QA harness: renders every style/phase to PNGs for eyeball review.
// Skipped unless VOX_RENDER_QA_DIR is set, so normal test runs pay nothing:
//   VOX_RENDER_QA_DIR=/tmp/vox-render-qa swift test --filter RenderQATests
// Review over BOTH backgrounds — additive light that looks great on dark can
// vanish over white (that exact miss shipped once; the harness exists so it
// doesn't again).

import AppKit
import SwiftUI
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

  /// Snapshot a SwiftUI view over a desktop stand-in. The light one is
  /// near-white on purpose — like a document window, the hostile case.
  private func snapshot<V: View>(_ view: V, size: CGSize, dark: Bool) -> NSImage {
    let bg = dark ? Color(red: 0.09, green: 0.10, blue: 0.13) : Color(red: 0.97, green: 0.97, blue: 0.96)
    let hosting = NSHostingView(rootView: ZStack { bg; view }.frame(width: size.width, height: size.height))
    hosting.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = hosting
    hosting.layoutSubtreeIfNeeded()
    let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)!
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    let image = NSImage(size: size)
    image.addRepresentation(rep)
    return image
  }

  private struct RenderCase {
    let phase: IndicatorPhase
    let level: CGFloat
    let time: TimeInterval
    let name: String
    var age: TimeInterval = 0.8
  }

  func testRenderBlackHolePhases() throws {
    // Success is a timeline (bloom → glint lap → settled ember), so it gets
    // sampled at three ages instead of one pose.
    let cases = [
      RenderCase(phase: .listening, level: 0.85, time: 3.7, name: "bh-listening-loud"),
      RenderCase(phase: .listening, level: 0.10, time: 1.2, name: "bh-listening-quiet"),
      RenderCase(phase: .transcribing, level: 0, time: 2.3, name: "bh-transcribing"),
      RenderCase(phase: .transcribing, level: 0, time: 3.05, name: "bh-transcribing-b"),
      RenderCase(phase: .success, level: 0, time: 5.0, name: "bh-success-bloom", age: 0.16),
      RenderCase(phase: .success, level: 0, time: 5.3, name: "bh-success-lap", age: 0.45),
      RenderCase(phase: .success, level: 0, time: 6.5, name: "bh-success-settled", age: 1.6),
      RenderCase(phase: .error, level: 0, time: 1.8, name: "bh-error")
    ]
    for item in cases {
      let (phase, level, t, name) = (item.phase, item.level, item.time, item.name)
      let content = BlackHoleContent(
        time: t, level: level, phase: phase, age: item.age, reduceMotion: false, scale: 2)
      let size = CGSize(width: BlackHoleContent.designSize.width * 2,
                        height: BlackHoleContent.designSize.height * 2)
      try write(snapshot(content, size: size, dark: true), name + "-dark")
      try write(snapshot(content, size: size, dark: false), name + "-light")
    }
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

  /// Composites a layer-hosting NSView over a desktop stand-in.
  private func layerSnapshot(_ view: NSView, dark: Bool) -> NSImage {
    let size = view.bounds.size
    let img = NSImage(size: size)
    img.lockFocus()
    (dark ? NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1)
          : NSColor(calibratedRed: 0.97, green: 0.97, blue: 0.96, alpha: 1)).setFill()
    NSRect(origin: .zero, size: size).fill()
    if let ctx = NSGraphicsContext.current?.cgContext, let layer = view.layer {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      layer.render(in: ctx)
      CATransaction.commit()
    }
    img.unlockFocus()
    return img
  }

  func testRenderVUMeterPhases() throws {
    let now = Date().timeIntervalSinceReferenceDate
    // A speech-like envelope so the needle sits mid-ring.
    let speech = stride(from: 0.0, through: 2.0, by: 0.05).map {
      AudioSample(level: Float(max(0, sin($0 * 6) * 0.5 + 0.4)), time: now - 2.0 + $0)
    }
    struct VUCase { let phase: IndicatorPhase; let samples: [AudioSample]; let name: String }
    let cases = [
      VUCase(phase: .listening, samples: speech, name: "vu-listening"),
      VUCase(phase: .transcribing, samples: [], name: "vu-transcribing"),
      VUCase(phase: .success, samples: [], name: "vu-success"),
      VUCase(phase: .error, samples: [], name: "vu-error")
    ]
    for item in cases {
      let (phase, samples, name) = (item.phase, item.samples, item.name)
      let content = VUMeterContent(time: now, samples: samples, phase: phase,
                                   age: 0.9, reduceMotion: false, scale: 2)
      let size = CGSize(width: VUMeterContent.designSize.width * 2,
                        height: VUMeterContent.designSize.height * 2)
      try write(snapshot(content, size: size, dark: true), name + "-dark")
      try write(snapshot(content, size: size, dark: false), name + "-light")
    }
  }

  func testRenderConstellationPhases() throws {
    let view = ConstellationView(frame: NSRect(x: 0, y: 0,
                                               width: ConstellationIndicator.designSize.width * 2,
                                               height: ConstellationIndicator.designSize.height * 2))
    view.layout()
    let base = Date().timeIntervalSinceReferenceDate
    // Seven spoken words at the recorder's 20 Hz cadence — six voiced
    // samples, then eight of gap so the onset gate re-arms.
    var samples: [AudioSample] = []
    for burst in 0..<7 {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02,
                                   time: base + Double(burst) * 0.7 + Double(i) * 0.05))
      }
    }
    view.apply(samples: samples, phase: .listening)
    try write(layerSnapshot(view, dark: true), "constellation-listening-dark")
    try write(layerSnapshot(view, dark: false), "constellation-listening-light")
    view.apply(samples: [], phase: .transcribing)
    try write(layerSnapshot(view, dark: true), "constellation-transcribing-dark")
    view.apply(samples: [], phase: .success)
    // Success completes the figure over ~a second of staggered cascade —
    // let it land so the snapshot shows the finished, signed sky.
    RunLoop.current.run(until: Date().addingTimeInterval(1.4))
    try write(layerSnapshot(view, dark: true), "constellation-success-dark")
    try write(layerSnapshot(view, dark: false), "constellation-success-light")
    view.apply(samples: [], phase: .error)
    try write(layerSnapshot(view, dark: false), "constellation-error-light")
  }

  func testRenderFirefliesPhases() throws {
    let view = FirefliesView(frame: NSRect(x: 0, y: 0,
                                           width: FirefliesIndicator.designSize.width * 2,
                                           height: FirefliesIndicator.designSize.height * 2))
    view.layout()
    let now = Date().timeIntervalSinceReferenceDate
    let loud = [AudioSample(level: 0.85, time: now)]
    for _ in 0..<10 { view.apply(samples: loud, phase: .listening) }
    try write(layerSnapshot(view, dark: true), "fireflies-listening-dark")
    try write(layerSnapshot(view, dark: false), "fireflies-listening-light")
    view.apply(samples: [], phase: .transcribing)
    try write(layerSnapshot(view, dark: true), "fireflies-transcribing-dark")
    view.apply(samples: [], phase: .success)
    try write(layerSnapshot(view, dark: true), "fireflies-success-dark")
    try write(layerSnapshot(view, dark: false), "fireflies-success-light")
    view.apply(samples: [], phase: .error)
    try write(layerSnapshot(view, dark: true), "fireflies-error-dark")
  }

  func testRenderMyceliumPhases() throws {
    let view = MyceliumView(frame: NSRect(x: 0, y: 0,
                                          width: MyceliumIndicator.designSize.width * 2,
                                          height: MyceliumIndicator.designSize.height * 2))
    view.scale = 2  // stroke widths and sprites track the doubled frame
    view.layout()
    let base = Date().timeIntervalSinceReferenceDate
    // Ten spoken words at the recorder's 20 Hz cadence — six voiced samples,
    // then eight of gap so the onset gate re-arms — grow a real web.
    var samples: [AudioSample] = []
    for burst in 0..<10 {
      for i in 0..<14 {
        samples.append(AudioSample(level: i < 6 ? 0.9 : 0.02,
                                   time: base + Double(burst) * 0.7 + Double(i) * 0.05))
      }
    }
    view.apply(samples: samples, phase: .listening)
    try write(layerSnapshot(view, dark: true), "mycelium-listening-dark")
    try write(layerSnapshot(view, dark: false), "mycelium-listening-light")
    view.apply(samples: [], phase: .transcribing)
    try write(layerSnapshot(view, dark: true), "mycelium-transcribing-dark")
    try write(layerSnapshot(view, dark: false), "mycelium-transcribing-light")
    view.apply(samples: [], phase: .success)
    try write(layerSnapshot(view, dark: true), "mycelium-success-dark")
    try write(layerSnapshot(view, dark: false), "mycelium-success-light")
    view.apply(samples: [], phase: .error)
    try write(layerSnapshot(view, dark: true), "mycelium-error-dark")
    try write(layerSnapshot(view, dark: false), "mycelium-error-light")
  }

  func testRenderMiniIndicators() throws {
    for (phase, name) in [(IndicatorPhase.listening, "mini-listening"),
                          (.error, "mini-error")] {
      let samples = [AudioSample(level: 0.8, time: Date().timeIntervalSinceReferenceDate)]
      let mini = AuroraMiniIndicator(samples: samples, phase: phase)
      try write(snapshot(mini.frame(width: 34, height: 24), size: CGSize(width: 68, height: 48), dark: true),
                name + "-aurora")
    }
  }
}
