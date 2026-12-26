import Foundation

/// Asks OpenAI whether an API key is good. It looks up a model, which costs nothing
/// and sends no audio.
enum KeyCheck {
  enum Verdict: Equatable {
    case accepted
    case rejected
    /// No answer, so nothing is known about the key.
    case unreachable
  }

  static func run(
    _ key: String, configuration: URLSessionConfiguration = .ephemeral
  ) async -> Verdict {
    guard let url = URL(string: "https://api.openai.com/v1/models/\(TranscriptionService.model)") else {
      return .unreachable
    }
    var request = URLRequest(url: url, timeoutInterval: 10)
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }
    guard let (_, response) = try? await session.data(for: request),
      let status = (response as? HTTPURLResponse)?.statusCode
    else { return .unreachable }
    switch status {
    case 401: return .rejected
    case 500...: return .unreachable
    // A key limited to transcription may not look up models, and OpenAI answers 403.
    // It is still a key OpenAI knows.
    default: return .accepted
    }
  }

  /// Catches a wrong paste before it goes anywhere.
  static func looksLikeKey(_ text: String) -> Bool {
    text.hasPrefix("sk-") && text.count >= 20 && !text.contains(where: \.isWhitespace)
  }

  /// Enough of a key to tell it from another one, as OpenAI's own site shows it.
  static func hint(_ key: String) -> String { "sk-…\(key.suffix(4))" }
}
