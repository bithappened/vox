import Foundation

/// Errors that can occur during transcription
enum TranscriptionError: Error, LocalizedError {
  case invalidResponse
  case apiError(String)
  case networkError(Error)
  case cancelled

  var errorDescription: String? {
    switch self {
    case .invalidResponse:
      return "Invalid API response"
    case .apiError(let message):
      return "API error: \(message)"
    case .networkError(let error):
      return "Network error: \(error.localizedDescription)"
    case .cancelled:
      return "Transcription cancelled"
    }
  }
}

/// Service for transcribing audio using OpenAI Whisper API
final class TranscriptionService {
  private let apiURL = "https://api.openai.com/v1/audio/transcriptions"

  /// Bounded timeouts so a dead network fails visibly instead of hanging.
  private let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 30
    config.timeoutIntervalForResource = 180
    return URLSession(configuration: config)
  }()

  // Flow state is main-thread-confined: `transcribe`, `cancelTranscription`,
  // and the retry hop all run on main, so no locking is needed.
  private var currentTask: URLSessionDataTask?
  private var cancelRequested = false

  /// Get current model from settings
  private var model: String {
    SettingsManager.shared.getTranscriptionModel().rawValue
  }

  /// Transcribes audio file using OpenAI Whisper API. Call on the main thread;
  /// the completion may arrive on any queue.
  func transcribe(audioURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
    guard let apiKey = validateAndGetAPIKey() else {
      completion(
        .failure(TranscriptionError.apiError("No API key configured. Please add one in Settings.")))
      return
    }

    do {
      cancelRequested = false
      let request = try createRequest(apiKey: apiKey, audioURL: audioURL)
      executeRequest(request, allowRetry: true, completion: completion)
    } catch {
      completion(.failure(error))
    }
  }

  /// Cancels the in-flight transcription, if any; its completion receives
  /// `TranscriptionError.cancelled`. Main thread only.
  func cancelTranscription() {
    cancelRequested = true
    currentTask?.cancel()
  }

  /// Validates and retrieves API key from storage
  private func validateAndGetAPIKey() -> String? {
    guard let apiKey = SettingsManager.shared.getAPIKey() else {
      return nil
    }

    guard apiKey.hasPrefix("sk-") else {
      return nil
    }

    return apiKey
  }

  /// Creates HTTP request for transcription
  private func createRequest(apiKey: String, audioURL: URL) throws -> URLRequest {
    guard let url = URL(string: apiURL) else {
      throw TranscriptionError.invalidResponse
    }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

    // Create multipart form data
    let boundary = "Boundary-\(UUID().uuidString)"
    request.setValue(
      "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

    request.httpBody = try createMultipartBody(boundary: boundary, audioURL: audioURL)
    return request
  }

  /// Executes the network request, retrying once on transient network failures
  /// (never on API errors or cancellation).
  private func executeRequest(
    _ request: URLRequest,
    allowRetry: Bool,
    completion: @escaping (Result<String, Error>) -> Void
  ) {
    let task = session.dataTask(with: request) { data, _, error in
      if let error = error {
        if (error as? URLError)?.code == .cancelled {
          completion(.failure(TranscriptionError.cancelled))
          return
        }
        guard allowRetry else {
          completion(.failure(TranscriptionError.networkError(error)))
          return
        }
        // One retry after a beat self-heals blips without masking real outages.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
          if self.cancelRequested {
            completion(.failure(TranscriptionError.cancelled))
          } else {
            self.executeRequest(request, allowRetry: false, completion: completion)
          }
        }
        return
      }

      guard let data = data else {
        completion(.failure(TranscriptionError.invalidResponse))
        return
      }

      self.parseResponse(data, completion: completion)
    }

    currentTask = task
    task.resume()
  }

  /// Parses API response JSON
  private func parseResponse(
    _ data: Data,
    completion: @escaping (Result<String, Error>) -> Void
  ) {
    do {
      guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        completion(.failure(TranscriptionError.invalidResponse))
        return
      }

      if let text = json["text"] as? String {
        completion(.success(text))
      } else if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
        completion(.failure(TranscriptionError.apiError(message)))
      } else {
        completion(.failure(TranscriptionError.invalidResponse))
      }
    } catch {
      completion(.failure(error))
    }
  }

  /// Creates multipart/form-data body for file upload
  private func createMultipartBody(boundary: String, audioURL: URL) throws -> Data {
    var body = Data()

    // Add model parameter
    body.append(Data("--\(boundary)\r\n".utf8))
    body.append(Data("Content-Disposition: form-data; name=\"model\"\r\n\r\n".utf8))
    body.append(Data("\(model)\r\n".utf8))

    // Add language parameter if not auto-detect
    let languagePref = SettingsManager.shared.getLanguagePreference()
    if languagePref != "auto" {
      body.append(Data("--\(boundary)\r\n".utf8))
      body.append(Data("Content-Disposition: form-data; name=\"language\"\r\n\r\n".utf8))
      body.append(Data("\(languagePref)\r\n".utf8))
    }

    // Add file parameter
    let audioData = try Data(contentsOf: audioURL)
    body.append(Data("--\(boundary)\r\n".utf8))
    body.append(
      Data(
        "Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n".utf8))
    body.append(Data("Content-Type: audio/m4a\r\n\r\n".utf8))
    body.append(audioData)
    body.append(Data("\r\n".utf8))

    // Close boundary
    body.append(Data("--\(boundary)--\r\n".utf8))

    return body
  }
}
