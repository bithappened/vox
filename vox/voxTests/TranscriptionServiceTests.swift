import Foundation
import XCTest

@testable import vox

/// Stands in for OpenAI. Each request takes the next reply from the list.
private final class StubServer: URLProtocol {
  enum Reply {
    case http(Int, String, [String: String] = [:])
    case network(URLError.Code)
    /// Accepts the request and never answers.
    case silence
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var replies: [Reply] = []
  nonisolated(unsafe) private static var bodies: [String] = []

  static func reset(_ replies: [Reply]) {
    lock.lock()
    self.replies = replies
    bodies = []
    lock.unlock()
  }

  static var received: [String] {
    lock.lock()
    defer { lock.unlock() }
    return bodies
  }

  private static func next(_ body: String) -> Reply {
    lock.lock()
    defer { lock.unlock() }
    bodies.append(body)
    return replies.isEmpty ? .http(500, "no reply left") : replies.removeFirst()
  }

  // swiftlint:disable:next static_over_final_class
  override class func canInit(with request: URLRequest) -> Bool { true }
  // swiftlint:disable:next static_over_final_class
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  override func startLoading() {
    switch Self.next(String(bytes: Self.body(of: request), encoding: .isoLatin1) ?? "") {
    case .http(let status, let text, let headers):
      guard let url = request.url,
        let response = HTTPURLResponse(
          url: url, statusCode: status, httpVersion: nil, headerFields: headers)
      else { return }
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(text.utf8))
      client?.urlProtocolDidFinishLoading(self)
    case .network(let code):
      client?.urlProtocol(self, didFailWithError: URLError(code))
    case .silence:
      break
    }
  }

  private static func body(of request: URLRequest) -> Data {
    guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
      data.append(contentsOf: buffer[0..<count])
    }
    return data
  }
}

final class TranscriptionServiceTests: XCTestCase {
  private var sandbox: Sandbox!
  private var audio: URL!

  override func setUpWithError() throws {
    sandbox = Sandbox()
    try FileManager.default.createDirectory(at: sandbox.directory, withIntermediateDirectories: true)
    audio = sandbox.directory.appendingPathComponent("speech.m4a")
    try Data("AUDIO".utf8).write(to: audio)
  }

  override func tearDown() { sandbox.remove() }

  private func makeService(
    policy: RetryPolicy? = nil, options: TranscriptionService.Options = .init(apiKey: "sk-test")
  ) -> TranscriptionService {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubServer.self]
    let quick = RetryPolicy(delays: [0.01, 0.01, 0.01], uploadStall: 5, jitter: { 0 })
    return TranscriptionService(
      configuration: configuration, policy: policy ?? quick, log: sandbox.log, options: { options })
  }

  private func transcribe(
    _ replies: [StubServer.Reply], policy: RetryPolicy? = nil,
    options: TranscriptionService.Options = .init(apiKey: "sk-test")
  ) async throws -> String {
    StubServer.reset(replies)
    return try await makeService(policy: policy, options: options).transcribe(audio, duration: 2)
  }

  private func assertFails(
    _ replies: [StubServer.Reply], _ expected: TranscriptionError, attempts: Int,
    policy: RetryPolicy? = nil, file: StaticString = #filePath, line: UInt = #line
  ) async {
    do {
      let text = try await transcribe(replies, policy: policy)
      XCTFail("got \(text)", file: file, line: line)
    } catch {
      XCTAssertEqual(error as? TranscriptionError, expected, file: file, line: line)
      XCTAssertEqual(StubServer.received.count, attempts, "attempts", file: file, line: line)
    }
  }

  private static let ok = StubServer.Reply.http(200, #"{"text":"Hello"}"#)

  private static func error(_ status: Int, code: String, message: String = "Nope.") -> StubServer.Reply {
    .http(status, #"{"error":{"message":"\#(message)","code":"\#(code)"}}"#)
  }

  // MARK: - What is sent

  func testRequest_CarriesModelLanguageVocabularyAndAudio() async throws {
    let options = TranscriptionService.Options(
      apiKey: "sk-test", language: "fr", vocabulary: ["Kubo", "vox"])
    let text = try await transcribe([Self.ok], options: options)
    XCTAssertEqual(text, "Hello")

    let body = try XCTUnwrap(StubServer.received.first)
    XCTAssertTrue(body.contains("name=\"model\"\r\n\r\ngpt-transcribe\r\n"))
    XCTAssertTrue(body.contains("name=\"languages[]\"\r\n\r\nfr\r\n"))
    XCTAssertTrue(body.contains("name=\"keywords[]\"\r\n\r\nKubo\r\n"))
    XCTAssertTrue(body.contains("name=\"keywords[]\"\r\n\r\nvox\r\n"))
    XCTAssertTrue(body.contains("filename=\"audio.m4a\"\r\nContent-Type: audio/m4a\r\n\r\nAUDIO\r\n"))
    XCTAssertFalse(body.contains("name=\"language\""), "OpenAI takes one or the other")
    XCTAssertTrue(body.hasSuffix("--\r\n"))
  }

  func testRequest_LeavesOutWhatIsNotSet() async throws {
    _ = try await transcribe([Self.ok])
    let body = try XCTUnwrap(StubServer.received.first)
    XCTAssertFalse(body.contains("languages"))
    XCTAssertFalse(body.contains("keywords"))
  }

  func testAKeyWithoutTheNewModel_FallsBackToTheOldOne() async throws {
    StubServer.reset([Self.error(404, code: "model_not_found"), Self.ok, Self.ok])
    let service = makeService(options: .init(apiKey: "sk-test", language: "fr", vocabulary: ["vox"]))
    let first = try await service.transcribe(audio, duration: 2)
    XCTAssertEqual(first, "Hello")
    XCTAssertTrue(StubServer.received[1].contains("gpt-4o-mini-transcribe"))
    XCTAssertTrue(StubServer.received[1].contains("name=\"language\"\r\n\r\nfr\r\n"))
    XCTAssertTrue(StubServer.received[1].contains("name=\"prompt\"\r\n\r\nvox\r\n"))

    // It remembers, so the next dictation doesn't pay for the failed request.
    _ = try await service.transcribe(audio, duration: 2)
    XCTAssertEqual(StubServer.received.count, 3)
    XCTAssertTrue(StubServer.received[2].contains("gpt-4o-mini-transcribe"))
  }

  /// After 26 February 2027 the old model is gone. One stray refusal must not leave
  /// vox asking for it until the next launch.
  func testWhenNeitherModelWillDo_TheNewOneIsAskedAgainNextTime() async throws {
    StubServer.reset([
      Self.error(403, code: "unsupported_country", message: "Not here."),
      Self.error(404, code: "model_not_found", message: "No such model."), Self.ok
    ])
    let service = makeService()
    do {
      _ = try await service.transcribe(audio, duration: 2)
      XCTFail("no error")
    } catch {
      XCTAssertEqual(error as? TranscriptionError, .refused(message: "Not here."))
    }
    let text = try await service.transcribe(audio, duration: 2)
    XCTAssertEqual(text, "Hello")
    XCTAssertTrue(StubServer.received[2].contains("\r\n\r\ngpt-transcribe\r\n"))
  }

  /// OpenAI turns down a request whose keywords have angle brackets in them.
  func testKeywords_LoseAngleBrackets() async throws {
    let options = TranscriptionService.Options(apiKey: "sk-test", vocabulary: ["Array<Int>", "<>"])
    _ = try await transcribe([Self.ok], options: options)
    let body = try XCTUnwrap(StubServer.received.first)
    XCTAssertTrue(body.contains("name=\"keywords[]\"\r\n\r\nArrayInt\r\n"))
    XCTAssertEqual(body.components(separatedBy: "keywords[]").count, 2)
  }

  // MARK: - Trying again

  func testTemporaryTrouble_IsRetried() async throws {
    let text = try await transcribe([
      .network(.networkConnectionLost), .http(503, "<html>busy</html>"),
      Self.error(429, code: "rate_limit_exceeded"), Self.ok
    ])
    XCTAssertEqual(text, "Hello")
    XCTAssertEqual(StubServer.received.count, 4)
  }

  func testItGivesUpInTheEnd() async {
    await assertFails(
      Array(repeating: .http(500, "{}"), count: 9), .serverTrouble(status: 500), attempts: 4)
    await assertFails(
      Array(repeating: .network(.notConnectedToInternet), count: 9), .offline, attempts: 4)
  }

  func testWhatCannotGetBetter_IsNotRetried() async {
    await assertFails([Self.error(401, code: "invalid_api_key")], .rejectedKey, attempts: 1)
    await assertFails([Self.error(429, code: "insufficient_quota")], .outOfCredit, attempts: 1)
    await assertFails(
      [Self.error(400, code: "audio_too_short", message: "Audio file is too short. Minimum is 0.1 s.")],
      .refused(message: "Audio file is too short"), attempts: 1)
  }

  func testAWiFiLoginPage_IsNotText() async {
    await assertFails([.http(200, "<html>Sign in</html>")], .unreadableAnswer, attempts: 1)
  }

  func testTheServerDecidesWhenItSaysSo() async throws {
    await assertFails(
      [.http(500, "{}", ["x-should-retry": "false"])], .serverTrouble(status: 500), attempts: 1)
    // Waiting ten minutes helps nobody. The recording is saved, so say what's wrong.
    await assertFails(
      [.http(429, "{}", ["Retry-After": "600"])], .rateLimited, attempts: 1)
    let text = try await transcribe([.http(429, "{}", ["Retry-After-Ms": "5"]), Self.ok])
    XCTAssertEqual(text, "Hello")
  }

  func testAServerThatNeverAnswers_IsGivenUpOn() async {
    var policy = RetryPolicy(delays: [0.01], uploadStall: 0.2, jitter: { 0 })
    policy.maxAttempts = 2
    let started = Date()
    await assertFails([.silence, .silence], .noAnswer, attempts: 2, policy: policy)
    XCTAssertLessThan(Date().timeIntervalSince(started), 3)
  }

  func testCancelling_StopsAtOnce() async {
    StubServer.reset([.silence])
    let service = makeService()
    let file = audio as URL
    let task = Task { try await service.transcribe(file, duration: 2) }
    while StubServer.received.isEmpty { try? await Task.sleep(nanoseconds: 5_000_000) }
    task.cancel()
    do {
      _ = try await task.value
      XCTFail("finished")
    } catch {
      XCTAssertEqual(error as? TranscriptionError, .cancelled)
    }
  }

  /// Two dictations share a session. When the connection breaks, one of them drops the
  /// session while the other is about to use it. Foundation ends the process when a task
  /// is started on an invalidated session, so with the old code this test crashes.
  func testASessionThatWasJustDropped_StillTakesATask() async throws {
    let state = ServiceState()
    let session = await state.session(.ephemeral)
    await state.dropSession()
    try await Task.sleep(nanoseconds: 50_000_000)
    let task = session.dataTask(with: URL(fileURLWithPath: "/dev/null"))
    task.cancel()
    let next = await state.session(.ephemeral)
    XCTAssertFalse(next === session)
  }

  /// Recordings are `.aac` files, which OpenAI doesn't take.
  func testARecording_IsSentAsM4A() async throws {
    let recording = try Sandbox.writeTone(
      to: sandbox.directory.appendingPathComponent("speech.aac"), seconds: 1)
    StubServer.reset([Self.ok])
    _ = try await makeService().transcribe(recording, duration: 1)
    XCTAssertTrue(try XCTUnwrap(StubServer.received.first).contains("ftypM4A"))
  }

  func testARecordingThatCannotBeRead_SaysSo() async throws {
    let damaged = sandbox.directory.appendingPathComponent("speech.aac")
    try Data("not sound".utf8).write(to: damaged)
    StubServer.reset([])
    do {
      _ = try await makeService().transcribe(damaged, duration: 1)
      XCTFail("sent")
    } catch {
      XCTAssertEqual(error as? TranscriptionError, .unreadableRecording)
    }
  }

  /// For trying real uploads against a slow server on this Mac:
  ///   VOX_SLOW_PORT=8123 VOX_SLOW_SECONDS=10
  func testAgainstASlowServer() async throws {
    let environment = ProcessInfo.processInfo.environment
    guard let port = environment["VOX_SLOW_PORT"], let endpoint = URL(string: "http://127.0.0.1:\(port)/") else {
      throw XCTSkip("set VOX_SLOW_PORT")
    }
    let duration = environment["VOX_SLOW_SECONDS"].flatMap(Double.init) ?? 10
    try Data(count: Int(duration * 8_000)).write(to: audio)
    let service = TranscriptionService(
      endpoint: endpoint, policy: RetryPolicy(maxAttempts: 1), log: sandbox.log,
      options: { .init(apiKey: "sk-test") })
    let started = Date()
    let text = try await service.transcribe(audio, duration: duration)
    print(String(format: "SLOW %.0f s of speech: %@ after %.1f s", duration, text, Date().timeIntervalSince(started)))
  }

  func testNoKey_AsksForOne() async {
    StubServer.reset([])
    do {
      _ = try await makeService(options: .init()).transcribe(audio, duration: 1)
      XCTFail("sent without a key")
    } catch {
      XCTAssertEqual(error as? TranscriptionError, .missingKey)
    }
  }

  // MARK: - The log

  func testTheLog_HasStatusAndRequestID_ButNoWordsAndNoKey() async throws {
    let options = TranscriptionService.Options(apiKey: "sk-secret", vocabulary: ["Kubo"])
    _ = try await transcribe(
      [.http(503, "{}"), .http(200, #"{"text":"Hello"}"#, ["x-request-id": "req_1"])], options: options)
    let log = sandbox.log.recentLines()
    XCTAssertTrue(log.contains("result=http-503"))
    XCTAssertTrue(log.contains("result=ok") && log.contains("id=req_1"))
    for secret in ["sk-secret", "Hello", "Kubo"] { XCTAssertFalse(log.contains(secret)) }
  }
}

final class RetryPolicyTests: XCTestCase {
  func testLongerRecordings_GetMoreTime() {
    let policy = RetryPolicy()
    XCTAssertLessThan(policy.answerTime(forAudio: 5, bytes: 40_000, attempt: 1), 15)
    XCTAssertGreaterThan(policy.answerTime(forAudio: 24 * 60, bytes: 11_500_000, attempt: 1), 300)
  }

  /// Ten seconds of speech on a line that takes 5 KB a second. Every attempt used to be
  /// dropped shortly before it was through.
  func testAWeakConnection_GetsMoreTimeWithEachAttempt() {
    let policy = RetryPolicy()
    let bytes = 80_000, needed = Double(bytes) / 5_000
    XCTAssertGreaterThan(policy.answerTime(forAudio: 10, bytes: bytes, attempt: 1), needed)
    XCTAssertGreaterThan(policy.answerTime(forAudio: 10, bytes: bytes, attempt: 4), 1.5 * needed)
    XCTAssertGreaterThan(policy.uploadStall(attempt: 2), policy.uploadStall(attempt: 1))
  }

  /// `Retry-After: -1` used to crash vox.
  func testATimeInThePast_MeansNow() {
    var failure = AttemptFailure(error: .rateLimited, status: 429)
    failure.retryAfter = -1
    XCTAssertEqual(RetryPolicy().delay(afterAttempt: 1, failure: failure), 0)
    failure.retryAfter = .infinity
    XCTAssertNil(RetryPolicy().delay(afterAttempt: 1, failure: failure))
  }

  func testWaits_GrowAndEnd() {
    let policy = RetryPolicy(jitter: { 0 })
    let failure = AttemptFailure(networkError: URLError(.timedOut))
    XCTAssertEqual((1...4).map { policy.delay(afterAttempt: $0, failure: failure) }, [0.4, 1.2, 3, nil])
  }
}

final class MultipartFormTests: XCTestCase {
  func testALineBreakInAValue_CannotEndThePart() {
    var form = MultipartForm(boundary: "b")
    form.addField("keywords[]", "one\r\n--b\r\ntwo")
    form.finish()
    XCTAssertEqual(
      String(data: form.body, encoding: .utf8)?.components(separatedBy: "\r\n--b").count, 2)
  }
}
