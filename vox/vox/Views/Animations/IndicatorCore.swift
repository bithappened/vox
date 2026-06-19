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

/// The two recording indicator styles vox offers: a signature character
/// (Rover Buddy) and a full-screen living mycelium of propagating light
/// (Foxfire). The Foxfire raw value stays "voice_wave" so preferences saved
/// under the previous ambient style keep loading.
enum RecordingAnimationStyle: String, CaseIterable, Identifiable {
  case tinyRobot = "tiny_robot"     // Rover Buddy — the signature mascot
  case foxfire = "voice_wave"       // Foxfire — full-screen mycelium network

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .tinyRobot: return "Rover Buddy"
    case .foxfire: return "Foxfire"
    }
  }

  var menuDescription: String {
    switch self {
    case .tinyRobot:
      return "A friendly rover that listens, thinks, and cheers — reacts to your voice."
    case .foxfire:
      return "A living mycelium network across your screen — light propagates as you speak."
    }
  }

  var recordingFrameSize: CGSize {
    switch self {
    case .tinyRobot: return RoverBuddyContent.designSize
    case .foxfire: return CGSize(width: 34, height: 24)
    }
  }

  var transcribingFrameSize: CGSize {
    switch self {
    case .tinyRobot: return RoverBuddyContent.designSize
    case .foxfire: return CGSize(width: 34, height: 24)
    }
  }

  var accentColor: Color {
    switch self {
    case .tinyRobot: return Color(red: 0.99, green: 0.68, blue: 0.24)
    case .foxfire: return Color(red: 0.40, green: 0.95, blue: 0.58)
    }
  }
}

// MARK: - Indicator size

/// Discrete sizes for the recording indicator. Only the character styles
/// (Rover Buddy) scale; the ambient Voice Wave ignores this. Raw values are
/// stable so saved preferences keep loading.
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
    case .foxfire:
      FoxfireMiniIndicator(samples: samples, phase: .listening)
    }
  }

  @ViewBuilder
  static func transcribing(style: RecordingAnimationStyle, size: IndicatorSize = .medium) -> some View {
    switch style {
    case .tinyRobot:
      RoverBuddyIndicator(samples: [], phase: .transcribing, scale: size.scale)
    case .foxfire:
      FoxfireMiniIndicator(samples: [], phase: .transcribing)
    }
  }

  @ViewBuilder
  static func feedback(style: RecordingAnimationStyle, isSuccess: Bool, size: IndicatorSize = .medium) -> some View {
    switch style {
    case .tinyRobot:
      RoverBuddyIndicator(samples: [], phase: isSuccess ? .success : .error, scale: size.scale)
    case .foxfire:
      FoxfireMiniIndicator(samples: [], phase: isSuccess ? .success : .error)
    }
  }
}

// MARK: - Shared drawing helper

func latestLevel(_ samples: [AudioSample]) -> CGFloat {
  guard let sample = samples.last else { return 0 }
  return CGFloat(max(0, min(1, sample.level)))
}
