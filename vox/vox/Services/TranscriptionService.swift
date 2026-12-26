import Foundation

/// Why a transcription failed. `errorDescription` is shown next to the
/// indicator, so each one is short and says what happened in plain words.
enum TranscriptionError: Error, LocalizedError, Equatable {
  case missingKey
  case rejectedKey
  case outOfCredit
  case rateLimited
  case offline
  case noAnswer
  case serverTrouble(status: Int)
  case refused(message: String)
  case unreadableAnswer
  case unreadableRecording
  case cancelled

  var errorDescription: String? {
    switch self {
    case .missingKey: return "Add your OpenAI key in Settings"
    case .rejectedKey: return "OpenAI didn’t accept your API key"
    case .outOfCredit: return "Your OpenAI account is out of credit"
    case .rateLimited: return "OpenAI is limiting your requests"
    case .offline: return "You’re offline"
    case .noAnswer: return "OpenAI didn’t answer"
    case .serverTrouble(let status): return "OpenAI is having trouble (\(status))"
    case .refused(let message): return message
    case .unreadableAnswer: return "Got an answer vox couldn’t read"
    case .unreadableRecording: return "vox couldn’t read the recording"
    case .cancelled: return "Cancelled"
    }
  }
}

/// Turns recordings into text. A protocol so the dictation flow can be tested
/// without a network.
protocol Transcribing {
  func transcribe(_ audio: URL, duration: TimeInterval) async throws -> String
}

/// Sends recordings to OpenAI and keeps trying while trying can help.
final class TranscriptionService: Transcribing {
  /// `gpt-4o-mini-transcribe` and the other models vox used to offer shut down on
  /// 26 February 2027. OpenAI names `gpt-transcribe` as the replacement.
  static let model = "gpt-transcribe"
  /// Used when a key has no access to `model`. Stops working on that same date.
  static let fallbackModel = "gpt-4o-mini-transcribe"

  struct Options {
    var apiKey: String?
    /// A language code, or "auto".
    var language = "auto"
    /// Names and terms the speech is likely to contain.
    var vocabulary: [String] = []
  }

  private let endpoint: URL
  /// Called on main, where the settings live.
  private let options: () -> Options
  private let policy: RetryPolicy
  private let log: EventLog
  private let configuration: URLSessionConfiguration
  private let state = ServiceState()

  init(
    // swiftlint:disable:next force_unwrapping
    endpoint: URL = URL(string: "https://api.openai.com/v1/audio/transcriptions")!,
    configuration: URLSessionConfiguration = .ephemeral,
    policy: RetryPolicy = RetryPolicy(),
    log: EventLog = .shared,
    options: @escaping () -> Options
  ) {
    self.endpoint = endpoint
    self.options = options
    self.policy = policy
    self.log = log
    // `UploadWatchdog` decides when a request is stuck, because it can tell a
    // stalled upload from a server that is busy with a long recording.
    configuration.timeoutIntervalForRequest = 900
    configuration.timeoutIntervalForResource = 1800
    self.configuration = configuration
  }

  func transcribe(_ audio: URL, duration: TimeInterval) async throws -> String {
    let options = await MainActor.run { self.options() }
    guard let apiKey = options.apiKey, !apiKey.isEmpty else { throw TranscriptionError.missingKey }
    guard let audioData = try? AudioFile.forUpload(audio) else {
      throw TranscriptionError.unreadableRecording
    }

    // In the order to try them. The fallback goes first once it has been needed.
    var models = [Self.model, Self.fallbackModel]
    if await state.workingModel == Self.fallbackModel { models.reverse() }
    var refusal: TranscriptionError?
    var attempt = 1
    while let model = models.first {
      do {
        let form = Self.form(model: model, options: options, audio: audioData)
        let text = try await send(
          form, apiKey: apiKey, duration: duration, model: model, attempt: attempt)
        await state.note(workingModel: model)
        return text
      } catch let failure as AttemptFailure {
        if failure.isAboutModel {
          refusal = refusal ?? failure.error
          models.removeFirst()
          continue
        }
        guard let delay = policy.delay(afterAttempt: attempt, failure: failure) else {
          throw failure.error
        }
        // A connection that failed once may be dead for good, as after sleep or
        // a Wi-Fi change. The next attempt opens a new one.
        if failure.isConnectionLevel { await state.dropSession() }
        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        attempt += 1
      }
    }
    // Neither model would do. What OpenAI said about the first one matters more.
    throw refusal ?? TranscriptionError.unreadableAnswer
  }

  // MARK: - One attempt

  private func send(
    _ form: MultipartForm, apiKey: String, duration: TimeInterval, model: String, attempt: Int
  ) async throws -> String {
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")

    let started = Date()
    func note(_ result: String, requestID: String? = nil) {
      let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
      log.note("request", [
        "attempt": "\(attempt)", "model": model, "result": result, "ms": "\(milliseconds)",
        "bytes": "\(form.body.count)", "id": requestID ?? "-"
      ])
    }

    do {
      let session = await state.session(configuration)
      let (data, response) = try await UploadWatchdog.run(
        request, body: form.body, on: session,
        uploadStall: policy.uploadStall(attempt: attempt),
        answerWithin: policy.answerTime(forAudio: duration, bytes: form.body.count, attempt: attempt))
      guard let http = response as? HTTPURLResponse else {
        throw AttemptFailure(error: .unreadableAnswer)
      }
      let requestID = http.value(forHTTPHeaderField: "x-request-id")
      do {
        let text = try Self.text(from: data, response: http)
        note("ok", requestID: requestID)
        return text
      } catch let failure as AttemptFailure {
        note("http-\(http.statusCode) \(failure.code ?? "")", requestID: requestID)
        throw failure
      }
    } catch let failure as AttemptFailure {
      if failure.isConnectionLevel { note("\(failure.error)") }
      throw failure
    } catch is CancellationError {
      note("cancelled")
      throw TranscriptionError.cancelled
    } catch let error as URLError {
      if error.code == .cancelled || Task.isCancelled {
        note("cancelled")
        throw TranscriptionError.cancelled
      }
      note("network \(error.code.rawValue)")
      throw AttemptFailure(networkError: error)
    }
  }

  /// The words in a successful answer, or an `AttemptFailure` that says whether
  /// asking again can help.
  static func text(from data: Data, response: HTTPURLResponse) throws -> String {
    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    if (200..<300).contains(response.statusCode) {
      // A Wi-Fi login page also answers 200, with HTML in place of JSON.
      guard let text = json?["text"] as? String else {
        throw AttemptFailure(error: .unreadableAnswer, status: response.statusCode)
      }
      return text
    }
    let detail = json?["error"] as? [String: Any]
    throw AttemptFailure(
      status: response.statusCode,
      code: detail?["code"] as? String ?? detail?["type"] as? String,
      param: detail?["param"] as? String,
      message: detail?["message"] as? String,
      headers: response)
  }

  // MARK: - The form

  static func form(model: String, options: Options, audio: Data) -> MultipartForm {
    var form = MultipartForm()
    form.addField("model", model)
    // OpenAI refuses the whole request when a keyword has an angle bracket in it.
    let vocabulary = options.vocabulary
      .map { $0.filter { $0 != "<" && $0 != ">" }.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    if model == Self.model {
      if options.language != "auto" { form.addField("languages[]", options.language) }
      vocabulary.forEach { form.addField("keywords[]", $0) }
    } else {
      // The older models take one language and a free-form hint.
      if options.language != "auto" { form.addField("language", options.language) }
      if !vocabulary.isEmpty { form.addField("prompt", vocabulary.joined(separator: ", ")) }
    }
    form.addFile("file", filename: "audio.m4a", type: "audio/m4a", audio)
    form.finish()
    return form
  }
}

/// What the service remembers between requests.
actor ServiceState {
  /// The model that gave the last transcript.
  private(set) var workingModel: String?
  private var current: URLSession?

  func note(workingModel model: String) { workingModel = model }

  func session(_ configuration: URLSessionConfiguration) -> URLSession {
    if let current { return current }
    let session = URLSession(configuration: configuration)
    current = session
    return session
  }

  /// The next request opens a new connection.
  func dropSession() {
    guard let dropped = current else { return }
    current = nil
    // Another dictation may have been handed this session a moment ago and be about to
    // start its upload. Starting one on an invalidated session crashes the app.
    Task {
      try? await Task.sleep(nanoseconds: 10_000_000_000)
      dropped.finishTasksAndInvalidate()
    }
  }
}

// MARK: - Failures and retries

/// One failed attempt, with what is needed to decide whether to try again.
struct AttemptFailure: Error, Equatable {
  var error: TranscriptionError
  var status: Int?
  var code: String?
  /// The part of the request OpenAI objects to.
  var param: String?
  /// The request never got an HTTP answer.
  var isConnectionLevel = false
  /// What OpenAI's `x-should-retry` header said, if it was there.
  var serverSaysRetry: Bool?
  var retryAfter: TimeInterval?

  init(error: TranscriptionError, status: Int? = nil) {
    self.error = error
    self.status = status
  }

  init(stalled: Void) {
    error = .noAnswer
    isConnectionLevel = true
  }

  init(networkError: URLError) {
    switch networkError.code {
    case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: error = .offline
    default: error = .noAnswer
    }
    isConnectionLevel = true
  }

  init(status: Int, code: String?, param: String?, message: String?, headers: HTTPURLResponse) {
    self.status = status
    self.code = code
    self.param = param
    switch status {
    case 401: error = .rejectedKey
    case 429 where Self.isAccountProblem(code): error = .outOfCredit
    case 429: error = .rateLimited
    case 408, 409, 500...: error = .serverTrouble(status: status)
    default: error = .refused(message: Self.short(message) ?? "OpenAI refused the request (\(status))")
    }
    serverSaysRetry = headers.value(forHTTPHeaderField: "x-should-retry").map { $0 == "true" }
    if let milliseconds = headers.value(forHTTPHeaderField: "retry-after-ms").flatMap(Double.init) {
      retryAfter = milliseconds / 1000
    } else {
      retryAfter = headers.value(forHTTPHeaderField: "retry-after").flatMap(Double.init)
    }
  }

  /// The model doesn't exist or this key may not use it. OpenAI has several ways to
  /// say so, and trying the other model costs nothing when it was something else.
  var isAboutModel: Bool {
    code == "model_not_found" || param == "model" || status == 403 || status == 404
  }

  /// Whether the same request might work a moment later.
  var isTemporary: Bool {
    if isConnectionLevel { return true }
    if error == .outOfCredit { return false }
    if let serverSaysRetry { return serverSaysRetry }
    guard let status else { return false }
    return status == 408 || status == 409 || status == 429 || status >= 500
  }

  private static func isAccountProblem(_ code: String?) -> Bool {
    guard let code else { return false }
    return code.contains("quota") || code.contains("billing")
  }

  /// OpenAI's own explanation, cut to its first sentence so it fits the chip.
  private static func short(_ message: String?) -> String? {
    guard let sentence = message?.components(separatedBy: ". ").first, !sentence.isEmpty else {
      return nil
    }
    return sentence.count > 90 ? String(sentence.prefix(89)) + "…" : sentence
  }
}

struct RetryPolicy {
  var maxAttempts = 4
  /// Waits before attempts two, three and four.
  var delays: [TimeInterval] = [0.4, 1.2, 3]
  /// Longest server-requested wait worth sitting through. Past this the user is
  /// better served by an error and a saved recording.
  var longestWait: TimeInterval = 15
  /// How long the first attempt's upload may make no progress.
  var uploadStall: TimeInterval = 15
  /// Random share added to each wait, so a burst of clients spreads out.
  var jitter: () -> Double = { Double.random(in: 0...0.25) }

  // macOS counts bytes as sent when it has taken them over, not when they have left the
  // Mac. On a weak connection an upload that is still moving can therefore look stuck, or
  // look finished. The first attempt gives up early, because a connection that is dead
  // after sleep is more common. Each later one is more patient.

  func uploadStall(attempt: Int) -> TimeInterval { uploadStall * Double(attempt) }

  /// Longer recordings take the server longer, so they get more time.
  func answerTime(forAudio duration: TimeInterval, bytes: Int, attempt: Int) -> TimeInterval {
    let stillLeaving = min(60, Double(bytes) / 20_000)
    return 10 + duration * 0.35 + stillLeaving * Double(attempt)
  }

  /// Seconds to wait before the next attempt, or nil to give up.
  func delay(afterAttempt attempt: Int, failure: AttemptFailure) -> TimeInterval? {
    guard failure.isTemporary, attempt < maxAttempts else { return nil }
    if let requested = failure.retryAfter {
      // A server can ask for a time in the past.
      return requested <= longestWait ? max(0, requested) : nil
    }
    let base = delays[min(attempt - 1, delays.count - 1)]
    return base * (1 + jitter())
  }
}
