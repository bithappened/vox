import Foundation

/// Builds a `multipart/form-data` body.
struct MultipartForm {
  let boundary: String
  private(set) var body = Data()

  var contentType: String { "multipart/form-data; boundary=\(boundary)" }

  init(boundary: String = "vox-\(UUID().uuidString)") {
    self.boundary = boundary
  }

  mutating func addField(_ name: String, _ value: String) {
    // A line break in a value would end the part early.
    let line = value.components(separatedBy: .newlines).joined(separator: " ")
    append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(line)\r\n")
  }

  mutating func addFile(_ name: String, filename: String, type: String, _ data: Data) {
    append("--\(boundary)\r\n")
    append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
    append("Content-Type: \(type)\r\n\r\n")
    body.append(data)
    append("\r\n")
  }

  mutating func finish() {
    append("--\(boundary)--\r\n")
  }

  private mutating func append(_ text: String) {
    body.append(Data(text.utf8))
  }
}
