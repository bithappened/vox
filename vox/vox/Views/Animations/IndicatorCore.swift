import AppKit
import SwiftUI

// MARK: - Audio sample model

struct AudioSample: Equatable {
  let level: Float
  let time: TimeInterval
}

enum IndicatorPhase: Equatable {
  case listening
  case transcribing
  case success
  case error
}

// MARK: - Animation style

/// The recording indicator styles vox offers: six characters (Rover Buddy,
/// Black Hole, VU Deck, Constellation, Fireflies, Mycelium) and one ambient
/// (Aurora — polar light along the screen edges).
///
/// Raw values are persisted forever. Aurora deliberately gets a brand-new raw
/// value; the retired ambient values "voice_wave" (Foxfire/Voice Wave) and
/// "edge_aura" migrate to it in `SettingsManager.getAnimationStyle()`.
enum RecordingAnimationStyle: String, CaseIterable, Identifiable {
  case tinyRobot = "tiny_robot"         // Rover Buddy — the signature mascot
  case blackHole = "black_hole"         // Black Hole — accretion disk + jets
  case vuMeter = "vu_meter"             // VU Deck — analog needle + lamps
  case constellation = "constellation"  // Constellation — a star-map of the utterance
  case fireflies = "fireflies"          // Fireflies — glowing motes gather to listen
  case mycelium = "mycelium"            // Mycelium — the substrate that connects
  case aurora = "aurora"                // Aurora — edge-lit polar light, no veil

  var id: String { rawValue }

  /// Ambient styles take over a full-screen overlay window while recording;
  /// character styles live in the floating status window.
  var isAmbient: Bool { self == .aurora }
  var isCharacter: Bool { !isAmbient }

  var displayName: String {
    switch self {
    case .tinyRobot: return "Rover Buddy"
    case .blackHole: return "Black Hole"
    case .vuMeter: return "VU Deck"
    case .constellation: return "Constellation"
    case .fireflies: return "Fireflies"
    case .mycelium: return "Mycelium"
    case .aurora: return "Aurora"
    }
  }

  var menuDescription: String {
    switch self {
    case .tinyRobot:
      return "A friendly rover that listens, thinks, and cheers — reacts to your voice."
    case .blackHole:
      return "A pocket black hole devours your words — the disk blazes as you speak, the ring flares when they land."
    case .vuMeter:
      return "A warm analog meter from the tape-deck era — the needle rides your voice."
    case .constellation:
      return "Every phrase ignites a star; your words draw tonight's constellation."
    case .fireflies:
      return "A drift of fireflies gathers to listen, glowing brighter as you speak."
    case .mycelium:
      return "A living web of light grows with every phrase — your words travel the substrate that connects all things."
    case .aurora:
      return "Polar light breathes along the edges of your screen as you speak — never covers your work."
    }
  }

  var recordingFrameSize: CGSize {
    switch self {
    case .tinyRobot: return RoverBuddyContent.designSize
    case .blackHole: return BlackHoleContent.designSize
    case .vuMeter: return VUMeterContent.designSize
    case .constellation: return ConstellationIndicator.designSize
    case .fireflies: return FirefliesIndicator.designSize
    case .mycelium: return MyceliumIndicator.designSize
    case .aurora: return CGSize(width: 34, height: 24)
    }
  }

  var transcribingFrameSize: CGSize { recordingFrameSize }

  /// Empty space each floating character reserves below itself so the caption
  /// chip can tuck up close (see `CompactStatusView.floatingLayout`).
  var chipHeadroom: CGFloat {
    switch self {
    case .tinyRobot: return RoverBuddyContent.shadowHeadroom
    case .blackHole: return BlackHoleContent.glowHeadroom
    case .vuMeter: return 12
    // The constellation signs its name along the canvas's bottom band, so
    // the chip may not tuck up into it.
    case .constellation: return 4
    case .fireflies: return 10
    case .mycelium: return 10
    case .aurora: return 0
    }
  }

  var accentColor: Color {
    switch self {
    case .tinyRobot: return Color(red: 0.99, green: 0.68, blue: 0.24)
    case .blackHole: return Color(red: 1.0, green: 0.56, blue: 0.24)
    case .vuMeter: return Color(red: 0.95, green: 0.77, blue: 0.36)
    case .constellation: return Color(red: 0.64, green: 0.78, blue: 1.0)
    case .fireflies: return Color(red: 0.84, green: 0.93, blue: 0.42)
    case .mycelium: return Color(red: 0.42, green: 0.88, blue: 0.86)
    case .aurora: return Color(red: 0.36, green: 0.93, blue: 0.71)
    }
  }
}

// MARK: - Indicator size

/// Discrete sizes for the recording indicator. Only the character styles
/// (Rover Buddy, Black Hole) scale; ambient Aurora ignores this. Raw values
/// are stable so saved preferences keep loading.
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
    // The showpiece setting — a character that owns the corner of the
    // screen. Canvas art is resolution-independent and sprites render at
    // 2×, so nothing pixelates on the way up.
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
  @ViewBuilder
  static func indicator(style: RecordingAnimationStyle, phase: IndicatorPhase,
                        samples: [AudioSample], size: IndicatorSize) -> some View {
    let scale = size.scale(for: style)
    switch style {
    case .tinyRobot:
      RoverBuddyIndicator(samples: samples, phase: phase, scale: scale)
    case .blackHole:
      BlackHoleIndicator(samples: samples, phase: phase, scale: scale)
    case .vuMeter:
      VUMeterIndicator(samples: samples, phase: phase, scale: scale)
    case .constellation:
      ConstellationIndicator(samples: samples, phase: phase, scale: scale)
    case .fireflies:
      FirefliesIndicator(samples: samples, phase: phase, scale: scale)
    case .mycelium:
      MyceliumIndicator(samples: samples, phase: phase, scale: scale)
    case .aurora:
      AuroraMiniIndicator(samples: samples, phase: phase)
    }
  }

  @ViewBuilder
  static func recording(style: RecordingAnimationStyle, samples: [AudioSample], size: IndicatorSize = .medium) -> some View {
    indicator(style: style, phase: .listening, samples: samples, size: size)
  }

  @ViewBuilder
  static func transcribing(style: RecordingAnimationStyle, size: IndicatorSize = .medium) -> some View {
    indicator(style: style, phase: .transcribing, samples: [], size: size)
  }

  @ViewBuilder
  static func feedback(style: RecordingAnimationStyle, isSuccess: Bool, size: IndicatorSize = .medium) -> some View {
    indicator(style: style, phase: isSuccess ? .success : .error, samples: [], size: size)
  }
}

// MARK: - Shared drawing helper

func latestLevel(_ samples: [AudioSample]) -> CGFloat {
  guard let sample = samples.last else { return 0 }
  return CGFloat(max(0, min(1, sample.level)))
}
