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

/// The recording indicator styles vox offers: two characters (Rover Buddy,
/// Black Hole) and one ambient (Aurora — polar light along the screen edges).
///
/// Raw values are persisted forever. Aurora deliberately gets a brand-new raw
/// value; the retired ambient values "voice_wave" (Foxfire/Voice Wave) and
/// "edge_aura" migrate to it in `SettingsManager.getAnimationStyle()`.
enum RecordingAnimationStyle: String, CaseIterable, Identifiable {
  case tinyRobot = "tiny_robot"     // Rover Buddy — the signature mascot
  case aurora = "aurora"            // Aurora — edge-lit polar light, no veil
  case blackHole = "black_hole"     // Black Hole — accretion disk + jets

  var id: String { rawValue }

  /// Ambient styles take over a full-screen overlay window while recording;
  /// character styles live in the floating status window.
  var isAmbient: Bool { self == .aurora }
  var isCharacter: Bool { !isAmbient }

  var displayName: String {
    switch self {
    case .tinyRobot: return "Rover Buddy"
    case .aurora: return "Aurora"
    case .blackHole: return "Black Hole"
    }
  }

  var menuDescription: String {
    switch self {
    case .tinyRobot:
      return "A friendly rover that listens, thinks, and cheers — reacts to your voice."
    case .aurora:
      return "Polar light breathes along the edges of your screen as you speak — never covers your work."
    case .blackHole:
      return "A pocket black hole devours your words — blazing accretion disk, jets when it lands."
    }
  }

  var recordingFrameSize: CGSize {
    switch self {
    case .tinyRobot: return RoverBuddyContent.designSize
    case .aurora: return CGSize(width: 34, height: 24)
    case .blackHole: return BlackHoleContent.designSize
    }
  }

  var transcribingFrameSize: CGSize {
    switch self {
    case .tinyRobot: return RoverBuddyContent.designSize
    case .aurora: return CGSize(width: 34, height: 24)
    case .blackHole: return BlackHoleContent.designSize
    }
  }

  var accentColor: Color {
    switch self {
    case .tinyRobot: return Color(red: 0.99, green: 0.68, blue: 0.24)
    case .aurora: return Color(red: 0.36, green: 0.93, blue: 0.71)
    case .blackHole: return Color(red: 1.0, green: 0.56, blue: 0.24)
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

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .small: return "Small"
    case .medium: return "Medium"
    case .large: return "Large"
    }
  }

  /// Multiplier applied to the indicator's base frame and drawing.
  var scale: CGFloat {
    switch self {
    case .small: return 0.75
    case .medium: return 1.0
    case .large: return 1.35
    }
  }
}

// MARK: - Indicator factory

enum StatusIndicatorFactory {
  @ViewBuilder
  static func recording(style: RecordingAnimationStyle, samples: [AudioSample], size: IndicatorSize = .medium) -> some View {
    switch style {
    case .tinyRobot:
      RoverBuddyIndicator(samples: samples, phase: .listening, scale: size.scale)
    case .aurora:
      AuroraMiniIndicator(samples: samples, phase: .listening)
    case .blackHole:
      BlackHoleIndicator(samples: samples, phase: .listening, scale: size.scale)
    }
  }

  @ViewBuilder
  static func transcribing(style: RecordingAnimationStyle, size: IndicatorSize = .medium) -> some View {
    switch style {
    case .tinyRobot:
      RoverBuddyIndicator(samples: [], phase: .transcribing, scale: size.scale)
    case .aurora:
      AuroraMiniIndicator(samples: [], phase: .transcribing)
    case .blackHole:
      BlackHoleIndicator(samples: [], phase: .transcribing, scale: size.scale)
    }
  }

  @ViewBuilder
  static func feedback(style: RecordingAnimationStyle, isSuccess: Bool, size: IndicatorSize = .medium) -> some View {
    switch style {
    case .tinyRobot:
      RoverBuddyIndicator(samples: [], phase: isSuccess ? .success : .error, scale: size.scale)
    case .aurora:
      AuroraMiniIndicator(samples: [], phase: isSuccess ? .success : .error)
    case .blackHole:
      BlackHoleIndicator(samples: [], phase: isSuccess ? .success : .error, scale: size.scale)
    }
  }
}

// MARK: - Shared drawing helper

func latestLevel(_ samples: [AudioSample]) -> CGFloat {
  guard let sample = samples.last else { return 0 }
  return CGFloat(max(0, min(1, sample.level)))
}
