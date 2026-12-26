import AVFoundation
import Foundation

/// Errors that can occur during audio recording. The descriptions are shown to
/// the user as they are.
enum AudioRecorderError: Error, LocalizedError {
  case microphoneAccessDenied
  case microphoneDidNotStart
  case nothingRecorded
  case microphoneGotStuck

  var errorDescription: String? {
    switch self {
    case .microphoneAccessDenied: return "vox needs permission to use the microphone"
    case .microphoneDidNotStart: return "The microphone didn’t start"
    case .nothingRecorded: return "Nothing was recorded"
    case .microphoneGotStuck: return "The microphone got stuck"
    }
  }
}

/// A closed recording, before anyone has decided whether it is worth sending.
struct CapturedAudio: Equatable {
  let url: URL
  /// Seconds of sound in the file. This is shorter than the time the key was
  /// down whenever the mic took a moment to start.
  let duration: TimeInterval
  /// The loudest sample, in dBFS. A muted mic stays far below -60.
  let peakDecibels: Float

  /// No word fits in less than this, and OpenAI rejects clips this short.
  static let minimumDuration: TimeInterval = 0.2
  static let silenceDecibels: Float = -60

  var isTooShort: Bool { duration < Self.minimumDuration }
  var isSilent: Bool { peakDecibels < Self.silenceDecibels }
}

/// A microphone for one dictation. A protocol so tests can play a slow, silent
/// or unplugged mic without opening a real one. Every callback arrives on main.
protocol AudioCapturing: AnyObject {
  var onLevel: ((Float) -> Void)? { get set }
  /// The system ended the recording: the mic was unplugged or the audio server
  /// restarted. Carries whatever had been recorded by then.
  var onInterruption: ((Result<CapturedAudio, Error>) -> Void)? { get set }

  /// Succeeds once sound is arriving, which can be half a second after the call.
  func start(completion: @escaping (Result<Void, Error>) -> Void)
  func stop(completion: @escaping (Result<CapturedAudio, Error>) -> Void)
  /// Stops and deletes the file.
  func cancel()
  /// Closes the file before returning, for when the app is about to quit.
  func closeNow()
}

/// The part of `AVAudioRecorder` that `AudioRecorder` uses. A protocol so tests can
/// play a mic that breaks in the middle of a sentence.
protocol SoundFileWriting: AnyObject {
  var currentTime: TimeInterval { get }
  var isRecording: Bool { get }
  var isMeteringEnabled: Bool { get set }
  func record() -> Bool
  func stop()
  func updateMeters()
  func averagePower(forChannel channelNumber: Int) -> Float
  func peakPower(forChannel channelNumber: Int) -> Float
}

extension AVAudioRecorder: SoundFileWriting {}

/// Records the default microphone to an `.aac` file and reports its level.
/// Make a new one for each recording.
///
/// An `.aac` file is a plain row of packets, so what has been written can be read at any
/// moment. An `.m4a` file gets its index when it is closed, and until then nothing can
/// open it: when vox crashed in the middle of a sentence, everything was lost.
///
/// Every AVAudioRecorder call runs on `queue`, never on main. An external mic
/// blocks its caller for about half a second while it starts. On the main thread
/// that wait froze the indicator and delayed the hotkey's release event, so a
/// tap was timed as a hold.
final class AudioRecorder: AudioCapturing {
  var onLevel: ((Float) -> Void)?
  var onInterruption: ((Result<CapturedAudio, Error>) -> Void)?

  private let url: URL
  private let askForAccess: (@escaping (Bool) -> Void) -> Void
  private let open: (URL) throws -> SoundFileWriting
  private let queue = DispatchQueue(label: "so.kubo.vox.recorder", qos: .userInteractive)

  // Main thread only.
  /// Set back to nil when it is called, so it runs once.
  private var startCompletion: ((Result<Void, Error>) -> Void)?
  private var lastNews: TimeInterval = 0
  private var isNewsOverdue = false
  private var newsTimer: Timer?

  // Touched only on `queue`.
  private var recorder: SoundFileWriting?
  private var meterTimer: DispatchSourceTimer?
  /// What the closed file holds, once it is closed. A mic that breaks closes the file by
  /// itself, and the user's own stop can follow before anyone has heard of that.
  private var closed: Result<CapturedAudio, Error>?
  private var isLive = false
  private var peakDecibels: Float = -160
  private var lastPosition: TimeInterval = 0
  private var lastAdvance: TimeInterval = 0

  /// How long the mic may take to deliver its first sound. Bluetooth mics can
  /// need two or three seconds.
  private static let startTimeout: TimeInterval = 8
  /// A live recording whose position stands still this long has lost its mic.
  private static let stallTimeout: TimeInterval = 2
  /// The audio system can hang in the middle of a call. Then `queue` is stuck, and only
  /// the main thread can notice that nothing comes from it anymore.
  private let silenceTimeout: TimeInterval
  /// How long closing the file may take before vox takes it as it is.
  private let closeTimeout: TimeInterval
  /// Seconds since the Mac started, without the time it slept. After a sleep, a clock
  /// would say that the mic had been still for hours.
  private static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

  /// Speech sounds the same at this bit rate as at twice as much, and the upload,
  /// which is what a weak connection breaks, takes half as long.
  private static let settings: [String: Any] = [
    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
    AVSampleRateKey: 48000.0,
    AVNumberOfChannelsKey: 1,
    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
    AVEncoderBitRateKey: 64_000,
    AVLinearPCMBitDepthKey: 16
  ]

  init(
    writingTo url: URL,
    askForAccess: @escaping (@escaping (Bool) -> Void) -> Void = AudioRecorder.askForAccess,
    open: @escaping (URL) throws -> SoundFileWriting = {
      try AVAudioRecorder(url: $0, settings: AudioRecorder.settings)
    },
    silenceTimeout: TimeInterval = 3,
    closeTimeout: TimeInterval = 3
  ) {
    self.silenceTimeout = silenceTimeout
    self.closeTimeout = closeTimeout
    self.url = url
    self.askForAccess = askForAccess
    self.open = open
  }

  /// Answers on main, at once when macOS already knows the answer: every millisecond
  /// before the mic starts is a millisecond of speech lost.
  static func askForAccess(_ completion: @escaping (Bool) -> Void) {
    guard AVCaptureDevice.authorizationStatus(for: .audio) != .authorized else {
      completion(true)
      return
    }
    AVCaptureDevice.requestAccess(for: .audio) { granted in
      DispatchQueue.main.async { completion(granted) }
    }
  }

  // MARK: - AudioCapturing

  func start(completion: @escaping (Result<Void, Error>) -> Void) {
    startCompletion = completion
    askForAccess { granted in
      if granted {
        self.beginOnQueue()
      } else {
        self.finishStart(.failure(AudioRecorderError.microphoneAccessDenied))
      }
    }
  }

  func stop(completion: @escaping (Result<CapturedAudio, Error>) -> Void) {
    stopWaitingForNews()
    var isAnswered = false
    func answer(_ result: Result<CapturedAudio, Error>) {
      guard !isAnswered else { return }
      isAnswered = true
      completion(result)
    }
    queue.async {
      let result = self.finish()
      DispatchQueue.main.async { answer(result) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + closeTimeout) {
      if !isAnswered { self.takeFileAsItIs(answer) }
    }
  }

  func cancel() {
    stopWaitingForNews()
    queue.async {
      _ = self.finish()
      try? FileManager.default.removeItem(at: self.url)
    }
  }

  func closeNow() {
    stopWaitingForNews()
    let closed = DispatchSemaphore(value: 0)
    queue.async {
      _ = self.finish()
      closed.signal()
    }
    // A mic that hangs must not keep the app from quitting. The next launch finds the file
    // and can read it, closed or not.
    _ = closed.wait(timeout: .now() + 1)
  }

  // MARK: - Starting

  private func beginOnQueue() {
    // `record()` itself can hang when the audio server is stuck, so this timeout
    // can't live on `queue`.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.startTimeout) { [weak self] in
      self?.finishStart(.failure(AudioRecorderError.microphoneDidNotStart))
    }
    queue.async {
      // Cancelled before it began, for example while the permission dialog was up.
      guard self.closed == nil else { return }
      do {
        try self.begin()
      } catch {
        DispatchQueue.main.async { self.finishStart(.failure(error)) }
      }
    }
  }

  private func finishStart(_ result: Result<Void, Error>) {
    guard let completion = startCompletion else { return }
    startCompletion = nil
    if case .success = result { waitForNews() }
    completion(result)
  }

  // MARK: - When the audio system hangs

  /// Checks that `queue` still reports levels, which it does 30 times a second.
  private func waitForNews() {
    lastNews = Self.uptime
    let timer = Timer(timeInterval: silenceTimeout / 6, repeats: true) { [weak self] _ in
      self?.checkForNews()
    }
    newsTimer = timer
    // Also while a menu is open.
    RunLoop.main.add(timer, forMode: .common)
  }

  private func stopWaitingForNews() {
    newsTimer?.invalidate()
    newsTimer = nil
  }

  private func checkForNews() {
    guard newsTimer != nil else { return }
    let wasOverdue = isNewsOverdue
    isNewsOverdue = Self.uptime - lastNews > silenceTimeout
    // When it was the main thread that was busy, the news is waiting right behind this.
    guard isNewsOverdue, wasOverdue else { return }
    stopWaitingForNews()
    // Turns the mic off as soon as the audio system lets go of `queue`.
    queue.async { _ = self.finish() }
    takeFileAsItIs { self.onInterruption?($0) }
  }

  /// Reports what has been written so far, without the recorder.
  private func takeFileAsItIs(_ completion: @escaping (Result<CapturedAudio, Error>) -> Void) {
    let url = url
    DispatchQueue.global(qos: .userInitiated).async {
      let result: Result<CapturedAudio, Error>
      if let duration = AudioFile.duration(of: url) {
        let peak = AudioFile.peakDecibels(of: url) ?? 0
        result = .success(CapturedAudio(url: url, duration: duration, peakDecibels: peak))
      } else {
        result = .failure(AudioRecorderError.microphoneGotStuck)
      }
      DispatchQueue.main.async { completion(result) }
    }
  }

  // MARK: - On `queue`

  private func begin() throws {
    let recorder = try open(url)
    recorder.isMeteringEnabled = true
    guard recorder.record() else { throw AudioRecorderError.microphoneDidNotStart }
    self.recorder = recorder

    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: 1.0 / 30.0, leeway: .milliseconds(4))
    timer.setEventHandler { [weak self] in self?.poll() }
    meterTimer = timer
    timer.resume()
  }

  private func poll() {
    guard let recorder else { return }
    let position = recorder.currentTime
    if position > lastPosition {
      lastPosition = position
      lastAdvance = Self.uptime
      if !isLive {
        isLive = true
        DispatchQueue.main.async { self.finishStart(.success(())) }
      }
    }
    guard isLive else { return }

    // Nobody asked it to stop, so the system did.
    if !recorder.isRecording || Self.uptime - lastAdvance > Self.stallTimeout {
      let result = finish()
      DispatchQueue.main.async {
        self.stopWaitingForNews()
        self.onInterruption?(result)
      }
      return
    }

    recorder.updateMeters()
    peakDecibels = max(peakDecibels, recorder.peakPower(forChannel: 0))
    let level = Self.normalized(decibels: recorder.averagePower(forChannel: 0))
    DispatchQueue.main.async {
      self.lastNews = Self.uptime
      self.onLevel?(level)
    }
  }

  /// Closes the file and reports what is in it. Asked again, it gives the same answer.
  private func finish() -> Result<CapturedAudio, Error> {
    if let closed { return closed }
    let result = close()
    closed = result
    return result
  }

  private func close() -> Result<CapturedAudio, Error> {
    meterTimer?.cancel()
    meterTimer = nil
    guard let recorder else { return .failure(AudioRecorderError.nothingRecorded) }
    self.recorder = nil
    recorder.stop()

    // The meter samples 30 times a second and can miss a short sound. Before a
    // recording is called silent, its samples have the last word.
    var peak = peakDecibels
    if peak < CapturedAudio.silenceDecibels {
      peak = AudioFile.peakDecibels(of: url) ?? 0
    }
    // A file that can't be read back is still not an empty one. Counted as empty, it
    // would be deleted.
    let duration = AudioFile.duration(of: url) ?? lastPosition
    return .success(CapturedAudio(url: url, duration: duration, peakDecibels: peak))
  }

  /// Maps -50...0 dB to 0...1. Anything below -50 reads as silence.
  static func normalized(decibels: Float) -> Float {
    let floor: Float = -50
    return (max(floor, min(0, decibels)) - floor) / -floor
  }
}
