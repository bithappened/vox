import AppKit

/// Short cues for the moments a dictation changes state. The start cue matters
/// most: it plays when the mic is live, which on an external mic is half a second
/// after the key press.
final class SoundFeedback {
  enum Cue: CaseIterable {
    case start, stop, done, failed
  }

  static let shared = SoundFeedback()

  private let isOn: () -> Bool
  private var sounds: [Cue: NSSound] = [:]
  private let volume: Float = 0.28

  init(isOn: @escaping () -> Bool = { SettingsManager.shared.getSoundFeedback() }) {
    self.isOn = isOn
  }

  func play(_ cue: Cue) {
    guard isOn() else { return }
    preview(cue)
  }

  /// Plays a cue even when sounds are off, for the switch in Settings.
  func preview(_ cue: Cue) {
    let sound = sounds[cue] ?? NSSound(data: Self.wave(for: cue))
    sounds[cue] = sound
    sound?.stop()
    sound?.volume = volume
    sound?.play()
  }

  // MARK: - Synthesis

  /// One struck note. `decay` is the time it takes to fall to about a third.
  private struct Note {
    let frequency: Double
    let start: Double
    let loudness: Double
    let decay: Double
  }

  static let sampleRate = 44_100.0

  /// Drawn from one D major chord, so the cues sound like one instrument: up when
  /// vox starts to listen, down when it stops, open and higher when text is ready.
  private static func notes(for cue: Cue) -> [Note] {
    switch cue {
    case .start:
      return [Note(frequency: 587.33, start: 0, loudness: 0.55, decay: 0.07),
              Note(frequency: 880.00, start: 0.075, loudness: 0.7, decay: 0.12)]
    case .stop:
      return [Note(frequency: 880.00, start: 0, loudness: 0.45, decay: 0.06),
              Note(frequency: 587.33, start: 0.07, loudness: 0.55, decay: 0.11)]
    case .done:
      return [Note(frequency: 880.00, start: 0, loudness: 0.5, decay: 0.16),
              Note(frequency: 1174.66, start: 0.085, loudness: 0.55, decay: 0.24),
              Note(frequency: 1479.98, start: 0.17, loudness: 0.35, decay: 0.32)]
    case .failed:
      return [Note(frequency: 293.66, start: 0, loudness: 0.7, decay: 0.09),
              Note(frequency: 220.00, start: 0.13, loudness: 0.8, decay: 0.16)]
    }
  }

  static func samples(for cue: Cue) -> [Float] {
    let notes = notes(for: cue)
    // Six decays is past hearing, so the sound ends in silence, not in a click.
    let length = notes.map { $0.start + $0.decay * 6 }.max() ?? 0
    return (0..<Int(length * sampleRate)).map { index in
      let time = Double(index) / sampleRate
      return Float(notes.reduce(0) { $0 + value(of: $1, at: time) } * 0.6)
    }
  }

  /// A marimba bar: the note, plus an overtone nearly two octaves up that dies
  /// away four times as fast and gives the strike its wooden edge.
  private static func value(of note: Note, at time: Double) -> Double {
    let age = time - note.start
    guard age > 0 else { return 0 }
    let attack = min(1, age / 0.004)
    let phase = 2 * Double.pi * note.frequency * age
    let body = sin(phase) * exp(-age / note.decay)
    let strike = 0.18 * sin(phase * 3.93) * exp(-age / (note.decay / 4))
    return note.loudness * attack * (body + strike)
  }

  /// The samples as a 16-bit mono WAV file in memory.
  private static func wave(for cue: Cue) -> Data {
    let pcm = samples(for: cue).map { Int16(max(-1, min(1, $0)) * 32_767).littleEndian }
    let byteCount = UInt32(pcm.count * 2)
    var data = Data()
    func append<Value>(_ value: Value) {
      withUnsafeBytes(of: value) { data.append(contentsOf: $0) }
    }
    data.append(Data("RIFF".utf8)); append((36 + byteCount).littleEndian)
    data.append(Data("WAVEfmt ".utf8)); append(UInt32(16).littleEndian)
    append(UInt16(1).littleEndian); append(UInt16(1).littleEndian)
    append(UInt32(sampleRate).littleEndian); append(UInt32(sampleRate * 2).littleEndian)
    append(UInt16(2).littleEndian); append(UInt16(16).littleEndian)
    data.append(Data("data".utf8)); append(byteCount.littleEndian)
    pcm.withUnsafeBytes { data.append(contentsOf: $0) }
    return data
  }
}
