import SwiftUI

/// Plays the chosen indicator over a piece of night sky, with a made-up voice that
/// speaks, waits for its text and gets it, over and over.
struct StyleStage: View {
  let style: RecordingAnimationStyle
  var size: IndicatorSize = .medium
  @StateObject private var demo = DemoDictation()

  var body: some View {
    ZStack {
      NightSky()
      if style.usesAmbientWindow(at: size) {
        AuroraSurface(phase: demo.phase, level: demo.level)
      } else {
        StatusIndicatorFactory.indicator(
          style: style, phase: demo.phase, level: demo.level,
          size: style.fillsDisplay(at: size) ? .fullScreen : .medium
        )
        .transition(.opacity)
      }
    }
    .frame(height: 236)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Preview of \(style.displayName)")
    .onAppear { demo.start() }
    .onDisappear { demo.stop() }
    .onChange(of: style) { _ in demo.start() }
  }
}

/// Aurora draws along the edges of the screen. Here the stage is the screen.
struct AuroraSurface: NSViewRepresentable {
  let phase: IndicatorPhase
  let level: Float

  func makeNSView(context: Context) -> AuroraView {
    let view = AuroraView(frame: NSRect(x: 0, y: 0, width: 520, height: 236))
    view.start(phase: phase)
    return view
  }

  func updateNSView(_ view: AuroraView, context: Context) {
    view.setPhase(phase)
    if phase == .listening { view.setLevel(level) }
  }

  static func dismantleNSView(_ view: AuroraView, coordinator: ()) { view.stop() }
}

/// A dictation that nobody speaks, for previews.
@MainActor
final class DemoDictation: ObservableObject {
  @Published private(set) var level: Float = 0
  @Published private(set) var phase: IndicatorPhase = .listening
  private var timer: Timer?
  private var began = Date()

  func start() {
    began = Date()
    level = 0
    phase = .listening
    guard timer == nil else { return }
    let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
  }

  private func tick() {
    let time = Date().timeIntervalSince(began).truncatingRemainder(dividingBy: 9.4)
    let now: IndicatorPhase = time < 6 ? .listening : time < 7.8 ? .transcribing : .success
    if now != phase {
      phase = now
      level = 0
    }
    guard now == .listening else { return }
    level = Self.voice(at: time)
  }

  /// Syllables, grouped into phrases with a breath in between.
  nonisolated static func voice(at time: TimeInterval) -> Float {
    let phrase = time.truncatingRemainder(dividingBy: 2.4)
    guard time > 0.6, phrase < 1.9 else { return 0.06 }
    let syllable = 0.5 + 0.5 * sin(time * 21)
    let stress = 0.75 + 0.25 * sin(time * 5.3 + 1)
    return Float(0.26 + 0.46 * syllable * stress)
  }
}
