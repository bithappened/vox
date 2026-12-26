import AVFoundation
import AudioToolbox

/// Reads recordings on disk and gets them ready for the upload.
enum AudioFile {
  /// Seconds of audio, or nil when the file can't be read.
  static func duration(of url: URL) -> TimeInterval? {
    guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 else {
      return nil
    }
    return Double(file.length) / file.processingFormat.sampleRate
  }

  /// The loudest sample in the file, in dBFS.
  static func peakDecibels(of url: URL) -> Float? {
    guard let file = try? AVAudioFile(forReading: url),
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 65_536)
    else { return nil }

    var peak: Float = 0
    while file.framePosition < file.length {
      guard (try? file.read(into: buffer)) != nil, buffer.frameLength > 0,
        let samples = buffer.floatChannelData?[0]
      else { break }
      for frame in 0..<Int(buffer.frameLength) { peak = max(peak, abs(samples[frame])) }
    }
    return peak > 0 ? 20 * log10(peak) : -160
  }

  /// The recording as an `.m4a` file, which is what OpenAI takes. The sound stays exactly
  /// as it was recorded, only its packaging changes. Recordings that older versions kept
  /// are `.m4a` files already.
  static func forUpload(_ url: URL) throws -> Data {
    guard url.pathExtension == "aac" else { return try Data(contentsOf: url) }
    return Container.withoutPadding(try repackaged(url))
  }

  // MARK: - Repackaging

  /// A file that `AudioToolbox` writes into memory.
  private final class Memory { var bytes = Data() }

  private static func check(_ status: OSStatus) throws {
    guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  }

  private static func repackaged(_ url: URL) throws -> Data {
    var opened: AudioFileID?
    try check(AudioFileOpenURL(url as CFURL, .readPermission, kAudioFileAAC_ADTSType, &opened))
    guard let source = opened else { throw CocoaError(.fileReadUnknown) }
    defer { AudioFileClose(source) }

    var format = AudioStreamBasicDescription()
    var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    try check(AudioFileGetProperty(source, kAudioFilePropertyDataFormat, &formatSize, &format))

    let memory = Memory()
    try withExtendedLifetime(memory) {
      let target = try create(in: memory, format: &format)
      do {
        try copyDecoderSettings(from: source, to: target)
        try copyPackets(from: source, to: target)
      } catch {
        AudioFileClose(target)
        throw error
      }
      // Writes the index.
      try check(AudioFileClose(target))
    }
    return memory.bytes
  }

  private static func create(
    in memory: Memory, format: inout AudioStreamBasicDescription
  ) throws -> AudioFileID {
    var created: AudioFileID?
    try check(AudioFileInitializeWithCallbacks(
      Unmanaged.passUnretained(memory).toOpaque(),
      { reference, position, count, buffer, done in
        let memory = Unmanaged<Memory>.fromOpaque(reference).takeUnretainedValue()
        let start = min(Int(position), memory.bytes.count)
        let end = min(start + Int(count), memory.bytes.count)
        memory.bytes.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), from: start..<end)
        done.pointee = UInt32(end - start)
        return noErr
      },
      { reference, position, count, buffer, done in
        let memory = Unmanaged<Memory>.fromOpaque(reference).takeUnretainedValue()
        let start = Int(position), end = start + Int(count)
        if memory.bytes.count < end { memory.bytes.append(Data(count: end - memory.bytes.count)) }
        memory.bytes.replaceSubrange(start..<end, with: buffer, count: Int(count))
        done.pointee = count
        return noErr
      },
      { Int64(Unmanaged<Memory>.fromOpaque($0).takeUnretainedValue().bytes.count) },
      { reference, size in
        let memory = Unmanaged<Memory>.fromOpaque(reference).takeUnretainedValue()
        let missing = Int(size) - memory.bytes.count
        if missing > 0 { memory.bytes.append(Data(count: missing)) } else { memory.bytes.removeLast(-missing) }
        return noErr
      },
      kAudioFileM4AType, &format, [], &created))
    guard let created else { throw CocoaError(.fileWriteUnknown) }
    return created
  }

  /// What a decoder has to know before the first packet. An `.aac` file repeats it in
  /// every packet, an `.m4a` file has it once.
  private static func copyDecoderSettings(from source: AudioFileID, to target: AudioFileID) throws {
    var size: UInt32 = 0
    try check(AudioFileGetPropertyInfo(source, kAudioFilePropertyMagicCookieData, &size, nil))
    var settings = [UInt8](repeating: 0, count: Int(size))
    try check(AudioFileGetProperty(source, kAudioFilePropertyMagicCookieData, &size, &settings))
    try check(AudioFileSetProperty(target, kAudioFilePropertyMagicCookieData, size, settings))
  }

  private static func copyPackets(from source: AudioFileID, to target: AudioFileID) throws {
    let most = 512, room = 256 * 1024
    var buffer = [UInt8](repeating: 0, count: room)
    var packets = [AudioStreamPacketDescription](repeating: AudioStreamPacketDescription(), count: most)
    var position: Int64 = 0
    while true {
      var size = UInt32(room), count = UInt32(most)
      let status = AudioFileReadPacketData(source, false, &size, &packets, position, &count, &buffer)
      // The last packet of a recording that was cut off can be incomplete. Everything
      // before it is fine.
      guard count > 0 else { break }
      try check(AudioFileWritePackets(target, false, size, packets, position, &count, buffer))
      position += Int64(count)
      guard status == noErr else { break }
    }
    guard position > 0 else { throw CocoaError(.fileReadCorruptFile) }
  }
}

/// The boxes that an `.m4a` file consists of. Each begins with its size and its name.
private enum Container {
  private struct Box {
    let name: String
    let range: Range<Int>
    var contents: Range<Int> { range.lowerBound + 8..<range.upperBound }
  }

  /// macOS leaves 59 KB of empty room in front of the sound, as much as seven seconds of
  /// speech. This takes it out. Returns the file unchanged if it isn't built as expected.
  static func withoutPadding(_ file: Data) -> Data {
    var bytes = [UInt8](file)
    guard let top = boxes(in: 0..<bytes.count, of: bytes),
      let sound = top.first(where: { $0.name == "mdat" }), let index = top.first(where: { $0.name == "moov" }),
      let padding = top.first(where: { $0.name == "free" && $0.range.upperBound <= sound.range.lowerBound }),
      let table = positions(in: index, of: bytes)
    else { return file }

    // The index says where in the file the sound is. It moves up by what is taken out.
    let count = number(at: table.lowerBound + 4, in: bytes)
    guard table.count == 8 + 4 * count else { return file }
    for entry in 0..<count {
      let place = table.lowerBound + 8 + 4 * entry
      let moved = number(at: place, in: bytes) - padding.range.count
      guard moved > 0 else { return file }
      for byte in 0..<4 { bytes[place + byte] = UInt8(truncatingIfNeeded: moved >> (24 - 8 * byte)) }
    }
    bytes.removeSubrange(padding.range)
    return Data(bytes)
  }

  /// The table with the positions of the sound, deep inside the index.
  private static func positions(in index: Box, of bytes: [UInt8]) -> Range<Int>? {
    var box = index
    for name in ["trak", "mdia", "minf", "stbl", "stco"] {
      guard let inner = boxes(in: box.contents, of: bytes)?.first(where: { $0.name == name }) else { return nil }
      box = inner
    }
    return box.contents
  }

  private static func boxes(in range: Range<Int>, of bytes: [UInt8]) -> [Box]? {
    var found: [Box] = [], start = range.lowerBound
    while start + 8 <= range.upperBound {
      let size = number(at: start, in: bytes)
      guard size >= 8, start + size <= range.upperBound else { return nil }
      let name = String(bytes: bytes[start + 4..<start + 8], encoding: .isoLatin1) ?? ""
      found.append(Box(name: name, range: start..<start + size))
      start += size
    }
    return found
  }

  private static func number(at place: Int, in bytes: [UInt8]) -> Int {
    bytes[place..<place + 4].reduce(0) { $0 << 8 | Int($1) }
  }
}
