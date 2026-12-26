import AppKit
import SwiftUI

enum IndicatorPhase: Equatable {
  case listening
  case transcribing
  case success
  case error
}

// MARK: - Animation style

/// The menu lists the figures in this order, followed by Aurora along the screen edges.
///
/// Raw values are persisted forever. Aurora deliberately gets a brand-new raw
/// value; the retired ambient values "voice_wave" (Foxfire/Voice Wave) and
/// "edge_aura" migrate to it in `SettingsManager.getAnimationStyle()`.
enum RecordingAnimationStyle: String, CaseIterable, Identifiable {
  case shihTzu = "shih_tzu"             // Totti — the user's own dog, hair by hair
  case toonTotti = "toon_totti"         // Toon Totti — the same dog as an animated film would draw her
  case tinyRobot = "tiny_robot"         // Rover Buddy — the signature mascot
  case blackHole = "black_hole"         // Black Hole — light bent around a burning disk
  case vuMeter = "vu_meter"             // VU Deck — a wooden meter with a needle
  case constellation = "constellation"  // Constellation — the night sky in a glass ball
  case fireflies = "fireflies"          // Fireflies — a jar full of them
  case mycelium = "mycelium"            // Mycelium — a block of forest floor
  case matrix = "matrix"               // Matrix — green code falling through glass
  case matrixRain = "matrix_rain"
  case singularity = "singularity"     // Singularity — a network of light
  case emergence = "emergence"           // Emergence — a field of connected lights
  case emergenceNetwork = "emergence_network"
  case aurora = "aurora"                // Aurora — edge-lit polar light, no veil

  var id: String { rawValue }

  /// Ambient styles take over a full-screen overlay window while recording;
  /// character styles live in the floating status window.
  var isAmbient: Bool { self == .aurora }
  var isCharacter: Bool { !isAmbient }

  static let families = allCases.filter { $0.family == $0 }

  var family: Self {
    switch self {
    case .matrixRain: return .matrix
    case .emergenceNetwork: return .emergence
    default: return self
    }
  }

  var variants: [Self] {
    switch family {
    case .matrix: return [.matrix, .matrixRain]
    case .emergence: return [.emergence, .emergenceNetwork]
    default: return []
    }
  }

  var variantName: String {
    switch self {
    case .matrix: return "Cube"
    case .matrixRain: return "Rain"
    case .emergence: return "Orb"
    case .emergenceNetwork: return "Network"
    default: return displayName
    }
  }

  var menuTitle: String {
    variants.isEmpty ? displayName : "\(family.displayName) · \(variantName)"
  }

  var showsField: Bool { self == .matrixRain || self == .emergenceNetwork }
  var usesPanel: Bool { showsField || self == .aurora }

  func usesAmbientWindow(at size: IndicatorSize) -> Bool {
    isAmbient && size == .fullScreen
  }

  /// Only the two open views paint to every corner of the display.
  func fillsDisplay(at size: IndicatorSize) -> Bool {
    showsField && size == .fullScreen
  }

  var displayName: String {
    switch self {
    case .shihTzu: return "Totti"
    case .toonTotti: return "Toon Totti"
    case .tinyRobot: return "Rover Buddy"
    case .blackHole: return "Black Hole"
    case .vuMeter: return "VU Deck"
    case .constellation: return "Constellation"
    case .fireflies: return "Fireflies"
    case .mycelium: return "Mycelium"
    case .matrix: return "Matrix"
    case .matrixRain: return "Matrix Rain"
    case .singularity: return "Singularity"
    case .emergence: return "Emergence"
    case .emergenceNetwork: return "Emergence Network"
    case .aurora: return "Aurora"
    }
  }

  var menuDescription: String {
    switch self {
    case .shihTzu:
      return "A shih tzu who tilts her head while you speak and waves when the text is ready."
    case .toonTotti:
      return "Totti as a cartoon: bigger eyes, softer fur, and just as glad to hear you."
    case .tinyRobot:
      return "A friendly rover that listens, thinks it over and cheers when the text is ready."
    case .blackHole:
      return "Light bent around a black hole. Every word falls into the burning disk."
    case .vuMeter:
      return "A warm analog meter from the tape-deck era. The needle follows your voice."
    case .constellation:
      return "A night sky in a glass ball. Your words light its stars, one by one."
    case .fireflies:
      return "A jar of fireflies. They gather to listen and glow brighter as you speak."
    case .mycelium:
      return "A piece of forest floor. Glowing threads grow in its earth as you speak."
    case .matrix:
      return "Your voice lights up the code falling through a glass cube."
    case .matrixRain:
      return "Green code falls faster as you speak."
    case .singularity:
      return "Your voice weaves a network of light. The strands meet as the text takes shape."
    case .emergence: return "Thousands of points of light move together as you speak."
    case .emergenceNetwork: return "Your voice travels through a network that stretches beyond the frame."
    case .aurora: return "Polar light rises and falls with your voice."
    }
  }

  /// The SF Symbol that stands for the style in menus.
  var symbolName: String {
    switch self {
    case .shihTzu: return "pawprint"
    case .toonTotti: return "pawprint.fill"
    case .tinyRobot: return "face.smiling"
    case .blackHole: return "smallcircle.filled.circle"
    case .vuMeter: return "gauge"
    case .constellation: return "star"
    case .fireflies: return "aqi.low"
    case .mycelium: return "point.3.connected.trianglepath.dotted"
    case .matrix, .matrixRain: return "textformat.123"
    case .singularity: return "atom"
    case .emergence, .emergenceNetwork: return "sparkles"
    case .aurora: return "water.waves"
    }
  }

  /// What draws the style's figure. Aurora has none.
  var scene: (any ShaderScene.Type)? {
    switch self {
    case .shihTzu: return ShihTzuScene.self
    case .toonTotti: return ToonTottiScene.self
    case .tinyRobot: return RoverScene.self
    case .blackHole: return BlackHoleScene.self
    case .vuMeter: return VUMeterScene.self
    case .constellation: return ConstellationScene.self
    case .fireflies: return FirefliesScene.self
    case .mycelium: return MyceliumScene.self
    case .matrix, .matrixRain: return MatrixScene.self
    case .singularity: return SingularityScene.self
    case .emergence, .emergenceNetwork: return EmergenceScene.self
    case .aurora: return nil
    }
  }

  var recordingFrameSize: CGSize {
    usesPanel ? CGSize(width: 288, height: 162) : scene?.designSize ?? .zero
  }

  /// Empty space each floating character keeps at the bottom of its frame. The
  /// caption moves up into it (see `StageLayout`).
  var chipHeadroom: CGFloat { usesPanel ? -5 : scene?.headroom ?? 0 }

  /// How long the style takes to leave the screen before its window may fade.
  var closingTime: TimeInterval { scene?.closingTime ?? 0 }

  /// Compiles the style's shader in the background, so the first dictation shows
  /// without a wait.
  func prepare() {
    if let scene { ShaderPainter.load(scene) }
  }

  var accentColor: Color {
    switch self {
    case .shihTzu: return Color(red: 0.98, green: 0.80, blue: 0.62)
    case .toonTotti: return Color(red: 0.98, green: 0.74, blue: 0.50)
    case .tinyRobot: return Color(red: 0.99, green: 0.68, blue: 0.24)
    case .blackHole: return Color(red: 1.0, green: 0.56, blue: 0.24)
    case .vuMeter: return Color(red: 0.95, green: 0.77, blue: 0.36)
    case .constellation: return Color(red: 0.64, green: 0.78, blue: 1.0)
    case .fireflies: return Color(red: 0.84, green: 0.93, blue: 0.42)
    case .mycelium: return Color(red: 0.42, green: 0.88, blue: 0.86)
    case .matrix, .matrixRain: return Color(red: 0.22, green: 1.0, blue: 0.51)
    case .singularity: return Color(red: 0.58, green: 0.76, blue: 1.0)
    case .emergence, .emergenceNetwork: return Color(red: 1, green: 0.83, blue: 0.52)
    case .aurora: return Color(red: 0.36, green: 0.93, blue: 0.71)
    }
  }
}

// MARK: - Indicator size

/// Raw values are stable so saved preferences keep loading.
enum IndicatorSize: String, CaseIterable, Identifiable {
  case small
  case medium
  case large
  case extraLarge = "extra_large"
  case fullScreen = "full_screen"

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .small: return "Small"
    case .medium: return "Medium"
    case .large: return "Large"
    case .extraLarge: return "Extra Large"
    case .fullScreen: return "Full Screen"
    }
  }

  /// Multiplier applied to the indicator's base frame and drawing. The fixed
  /// tiers ignore the style; Full Screen sizes itself to the display, so it
  /// needs the style's design frame to know what it is scaling up.
  func scale(for style: RecordingAnimationStyle) -> CGFloat {
    switch self {
    case .small: return 0.75
    case .medium: return 1.0
    case .large: return 1.35
    // The showpiece setting — a character that owns the corner of the screen.
    case .extraLarge: return 1.7
    // The spectacle setting: the character claims most of the visible frame,
    // centered, and the window goes click-through so the Mac stays usable
    // underneath (see StatusWindowController). The margins leave air at the
    // edges and room for the caption chip below.
    case .fullScreen:
      guard let screen = NSScreen.main else { return 4.0 }
      let visible = screen.visibleFrame.size
      let design = style.recordingFrameSize
      guard design.width > 0, design.height > 0 else { return 4.0 }
      return max(min(visible.width * 0.92 / design.width,
                     visible.height * 0.84 / design.height), 1.7)
    }
  }
}

// MARK: - Indicator factory

enum StatusIndicatorFactory {
  /// The figure of a character style, or nothing for an ambient one. `isLive` is false while
  /// the mic is still starting, `isLeaving` true while the window is about to go. The figures
  /// act them out.
  @ViewBuilder
  static func indicator(
    style: RecordingAnimationStyle, phase: IndicatorPhase, level: Float, size: IndicatorSize,
    isLive: Bool = true, isLeaving: Bool = false
  ) -> some View {
    let scale = size.scale(for: style)
    let panel = style.usesPanel && size != .fullScreen
    let frame = style.recordingFrameSize
    Group {
      if style == .aurora {
        ZStack {
          NightSky()
          AuroraSurface(phase: phase, level: level)
            .opacity(isLive && !isLeaving ? 1 : 0)
        }
        .accessibilityLabel("Aurora")
      } else if let scene = style.scene {
        figure(
          scene, phase: phase, level: max(0, min(1, level)), scale: scale,
          showsField: style.showsField, isLive: isLive, isLeaving: isLeaving)
          .id(style)
      }
    }
    .frame(width: panel ? frame.width * scale : nil, height: panel ? frame.height * scale : nil)
    .modifier(PanelFinish(enabled: style.usesPanel, radius: panel ? 16 * scale : 0))
  }

  private static func figure<Scene: ShaderScene>(
    _ scene: Scene.Type, phase: IndicatorPhase, level: Float, scale: CGFloat,
    showsField: Bool, isLive: Bool, isLeaving: Bool
  ) -> AnyView {
    AnyView(
      FigureView<Scene>(
        phase: phase, level: level, scale: scale, isLive: isLive, isLeaving: isLeaving,
        showsField: showsField))
  }
}

/// Keep the same Metal view through a resize, so rain and network motion
/// continue from the current frame. Full Screen only loses the glass edge.
private struct PanelFinish: ViewModifier {
  let enabled: Bool
  let radius: CGFloat

  func body(content: Content) -> some View {
    if enabled {
      let outline = RoundedRectangle(cornerRadius: radius, style: .continuous)
      content.clipShape(outline)
        .overlay(outline.strokeBorder(.white.opacity(radius > 0 ? 0.16 : 0), lineWidth: 0.8))
        .shadow(color: .black.opacity(radius > 0 ? 0.22 : 0), radius: radius > 0 ? 5 : 0, y: 2)
    } else {
      content
    }
  }
}
