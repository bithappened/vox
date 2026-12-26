import AppKit

/// Sees to it that only one vox runs.
///
/// Two would both answer the shortcut, record the same words, pay for them twice, and
/// overwrite each other's History. macOS prevents a second copy only of the same file, and
/// not of an older vox in another folder or of one started from a terminal.
enum SingleInstance {
  /// Holds the lock until the process ends, however it ends.
  private static var lock: Int32 = -1

  /// False when another vox is running. A vox that is quitting gets a moment to finish.
  static func claim(
    _ file: URL = PendingRecordingStore.shared.directory.deletingLastPathComponent()
      .appendingPathComponent("running.lock"),
    patience: TimeInterval = 3
  ) -> Bool {
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let descriptor = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    // Better two than none, if the folder can't be written to.
    guard descriptor >= 0 else { return true }

    let deadline = Date().addingTimeInterval(patience)
    while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
      guard errno == EWOULDBLOCK || errno == EINTR else {
        close(descriptor)
        return true
      }
      guard Date() < deadline else {
        close(descriptor)
        return false
      }
      usleep(50_000)
    }
    lock = descriptor
    return true
  }

  /// Lets the running vox show itself, as if the user had opened that one.
  static func showOther() {
    let others = NSRunningApplication.runningApplications(
      withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    let other = others.first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    guard let place = other?.bundleURL else { return }
    let isDone = DispatchSemaphore(value: 0)
    NSWorkspace.shared.openApplication(at: place, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
      isDone.signal()
    }
    _ = isDone.wait(timeout: .now() + 3)
  }
}
