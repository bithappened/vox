import Carbon.HIToolbox
import Cocoa

/// Types a transcript where the user's cursor is, by pasting it, and then puts
/// back what was on the clipboard.
///
/// macOS lets an app press keys for the user only with the Accessibility
/// permission, so this is opt-in and vox falls back to copying.
final class TextInserter {
  /// How long the other app gets to read the clipboard before it is restored. A busy
  /// app, or one on a remote computer, reads it late. It would then paste the old contents,
  /// which can be anything, even a password.
  private let restoreDelay: TimeInterval
  private let pasteboard: NSPasteboard
  private let pressPaste: () -> Bool
  /// True from a paste until the clipboard has its old contents back.
  private var isPasting = false
  /// Texts that arrived in the meantime, oldest first.
  private var waiting: [String] = []

  init(
    pasteboard: NSPasteboard = .general, restoreDelay: TimeInterval = 2,
    pressPaste: @escaping () -> Bool = TextInserter.pressCommandV
  ) {
    self.pasteboard = pasteboard
    self.restoreDelay = restoreDelay
    self.pressPaste = pressPaste
  }

  static var isAllowed: Bool { AXIsProcessTrusted() }

  /// Shows the macOS dialog that leads to the Accessibility settings.
  static func askForPermission() {
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
  }

  /// The list in System Settings, for when the dialog has been dismissed before.
  /// macOS shows that dialog only once.
  static func openSettings() {
    askForPermission()
    SystemSettings.open(.accessibility)
  }

  func copy(_ text: String) {
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
  }

  /// Returns false when the keystroke couldn't be sent. The text is then left on
  /// the clipboard.
  func insert(_ text: String) -> Bool {
    // The other app may not have read the previous text yet, and the clipboard doesn't
    // hold what the user copied. Both are settled when that paste is over.
    guard !isPasting else {
      waiting.append(text)
      return true
    }
    let earlier = snapshot()
    copy(text)
    let ours = pasteboard.changeCount
    guard pressPaste() else { return false }
    isPasting = true
    DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) {
      // If something else was copied in the meantime, that is now the clipboard.
      if self.pasteboard.changeCount == ours {
        self.pasteboard.clearContents()
        if !earlier.isEmpty { self.pasteboard.writeObjects(earlier) }
      }
      self.isPasting = false
      if !self.waiting.isEmpty { _ = self.insert(self.waiting.removeFirst()) }
    }
    return true
  }

  /// Copies the clipboard's contents. An item that is on a pasteboard can't be
  /// written again, so each one is rebuilt.
  private func snapshot() -> [NSPasteboardItem] {
    (pasteboard.pasteboardItems ?? []).map { item in
      let copy = NSPasteboardItem()
      for type in item.types {
        if let data = item.data(forType: type) { copy.setData(data, forType: type) }
      }
      return copy
    }
  }

  private static func pressCommandV() -> Bool {
    // Password fields, and terminals set to secure entry, ignore synthetic keys.
    guard isAllowed, !IsSecureEventInputEnabled() else { return false }
    let source = CGEventSource(stateID: .combinedSessionState)
    let key = CGKeyCode(Shortcut.pasteKeyCode)
    guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
    else { return false }
    down.flags = .maskCommand
    up.flags = .maskCommand
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
    return true
  }
}
