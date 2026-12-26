import AVFoundation
import SwiftUI

/// The settings as the Settings window shows them. Every change is stored and
/// takes effect at once, so there is no Save button.
@MainActor
final class SettingsModel: ObservableObject {
  /// What the running app has to do when a setting changes.
  struct Hooks {
    var styleDidChange: () -> Void = {}
    /// Registers the stored shortcut. False when another app has it.
    var claimShortcut: () -> Bool = { true }
    var releaseShortcut: () -> Void = {}
    var claimSizeShortcut: (Shortcut) -> Bool = { _ in true }
    var releaseSizeShortcut: () -> Void = {}
    var cancelSizeCapture: (Shortcut) -> Void = { _ in }
  }

  enum KeyState: Equatable {
    case missing
    case blocked
    case stored(hint: String, verdict: KeyCheck.Verdict?)
  }

  let settings: SettingsManager
  let hooks: Hooks
  private let checkKey: (String) async -> KeyCheck.Verdict

  @Published private(set) var shortcut: Shortcut
  @Published private(set) var shortcutProblem: String?
  @Published private(set) var sizeShortcut: Shortcut
  @Published var sizeShortcutProblem: String?
  @Published var behavior: HotkeyBehavior { didSet { settings.saveHotkeyBehavior(behavior) } }
  @Published var insertsAtCursor: Bool {
    didSet {
      settings.saveInsertAtCursor(insertsAtCursor)
      if insertsAtCursor && !TextInserter.isAllowed { TextInserter.askForPermission() }
      refreshPermissions()
    }
  }
  @Published private(set) var canInsert = TextInserter.isAllowed
  @Published var playsSounds: Bool {
    didSet {
      settings.saveSoundFeedback(playsSounds)
      if playsSounds { SoundFeedback.shared.preview(.done) }
    }
  }
  @Published private(set) var opensAtLogin = LaunchAtLogin.isOn
  @Published private(set) var loginProblem: String?

  @Published private(set) var key: KeyState = .missing
  @Published private(set) var isCheckingKey = false
  @Published private(set) var keyProblem: String?
  @Published var language: String { didSet { settings.saveLanguagePreference(language) } }
  @Published var vocabulary: [String] { didSet { settings.saveVocabulary(vocabulary) } }

  @Published var style: RecordingAnimationStyle {
    didSet {
      guard style != oldValue else { return }
      settings.saveAnimationStyle(style)
      if size != settings.getIndicatorSize() { size = settings.getIndicatorSize() }
      hooks.styleDidChange()
    }
  }
  @Published var size: IndicatorSize {
    didSet {
      guard size != settings.getIndicatorSize() else { return }
      settings.saveIndicatorSize(size)
      hooks.styleDidChange()
    }
  }
  @Published var position: StatusWindowPosition {
    didSet {
      guard position != settings.getPosition() else { return }
      settings.savePosition(position)
      hooks.styleDidChange()
    }
  }

  init(
    settings: SettingsManager = .shared, hooks: Hooks = Hooks(),
    checkKey: @escaping (String) async -> KeyCheck.Verdict = { await KeyCheck.run($0) }
  ) {
    self.settings = settings
    self.hooks = hooks
    self.checkKey = checkKey
    shortcut = settings.getShortcut()
    sizeShortcut = settings.getSizeShortcut()
    behavior = settings.getHotkeyBehavior()
    insertsAtCursor = settings.getInsertAtCursor()
    playsSounds = settings.getSoundFeedback()
    language = settings.getLanguagePreference()
    vocabulary = settings.getVocabulary()
    style = settings.getAnimationStyle()
    size = settings.getIndicatorSize()
    position = settings.getPosition()
  }

  /// Picks up what changed elsewhere, such as in the menu or in System Settings,
  /// while the window was closed.
  func reload() {
    if style != settings.getAnimationStyle() { style = settings.getAnimationStyle() }
    if size != settings.getIndicatorSize() { size = settings.getIndicatorSize() }
    if position != settings.getPosition() { position = settings.getPosition() }
    opensAtLogin = LaunchAtLogin.isOn
    refreshPermissions()
    loadKey()
  }

  var positions: [StatusWindowPosition] {
    StatusWindowPosition.allCases.filter { $0 != .custom || settings.placement != nil }
  }

  func selectFamily(_ family: RecordingAnimationStyle) {
    style = settings.preferredVariant(of: family)
  }

  func toggleSize() { size = settings.nextIndicatorSize }

  func refreshPermissions() { canInsert = TextInserter.isAllowed }

  var microphoneName: String {
    AVCaptureDevice.default(for: .audio)?.localizedName ?? "No microphone"
  }

  // MARK: - Shortcut

  /// While a new shortcut is being pressed, the old one must not start a recording.
  func beginShortcutCapture() {
    shortcutProblem = nil
    hooks.releaseShortcut()
  }

  func cancelShortcutCapture() { _ = hooks.claimShortcut() }

  /// Returns false, with the reason in `shortcutProblem`, when it can't be used.
  func finishShortcutCapture(_ new: Shortcut) -> Bool {
    guard new.isUsable else {
      shortcutProblem = "Add ⌘, ⌥ or ⌃, so the key still works for typing."
      return false
    }
    guard !new.isTakenByMacOS else {
      shortcutProblem = "macOS already uses \(new.displayName)."
      return false
    }
    guard !new.isUsedByMostApps else {
      shortcutProblem = "Other apps need \(new.displayName). Add ⇧, ⌥ or ⌃."
      return false
    }
    guard new != sizeShortcut else {
      shortcutProblem = "This shortcut changes the indicator size."
      return false
    }
    let old = shortcut
    settings.saveShortcut(new)
    guard hooks.claimShortcut() else {
      settings.saveShortcut(old)
      shortcutProblem = "Another app already uses \(new.displayName)."
      return false
    }
    shortcut = new
    shortcutProblem = nil
    return true
  }

  func beginSizeShortcutCapture() {
    sizeShortcutProblem = nil
    hooks.releaseSizeShortcut()
  }

  func cancelSizeShortcutCapture() { hooks.cancelSizeCapture(sizeShortcut) }

  func finishSizeShortcutCapture(_ new: Shortcut) -> Bool {
    guard new.isUsableForSize, !new.isUsedByMostApps else {
      sizeShortcutProblem = "Use a shifted letter, a function key or a combination with ⌥ or ⌃."
      return false
    }
    guard new != shortcut else {
      sizeShortcutProblem = "This shortcut starts recording."
      return false
    }
    guard !new.isTakenByMacOS, hooks.claimSizeShortcut(new) else {
      sizeShortcutProblem = "\(new.displayName) is already in use. Choose another shortcut."
      return false
    }
    settings.saveSizeShortcut(new)
    sizeShortcut = new
    sizeShortcutProblem = nil
    return true
  }

  // MARK: - Login

  func setOpensAtLogin(_ isOn: Bool) {
    do {
      try LaunchAtLogin.set(isOn)
      loginProblem = LaunchAtLogin.needsApproval ? "Allow vox under Login Items first." : nil
    } catch {
      loginProblem = "macOS refused: \(error.localizedDescription)"
    }
    opensAtLogin = LaunchAtLogin.isOn
  }

  // MARK: - API key

  /// Shows the stored key and asks OpenAI whether it still works.
  func loadKey() {
    keyProblem = nil
    switch settings.lookUpAPIKey() {
    case .missing: key = .missing
    case .blocked: key = .blocked
    case .found(let stored):
      key = .stored(hint: KeyCheck.hint(stored), verdict: nil)
      Task {
        let verdict = await checkKey(stored)
        if settings.getAPIKey() == stored { key = .stored(hint: KeyCheck.hint(stored), verdict: verdict) }
      }
    }
  }

  /// Stores a new key, unless OpenAI says it is no good. The old one stays until
  /// then. Returns whether it was stored.
  func saveKey(_ text: String) async -> Bool {
    let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard KeyCheck.looksLikeKey(new) else {
      keyProblem = "That isn’t an OpenAI key. They start with “sk-”."
      return false
    }
    isCheckingKey = true
    let verdict = await checkKey(new)
    isCheckingKey = false
    guard verdict != .rejected else {
      keyProblem = "OpenAI doesn’t accept this key. Copy it again, or make a new one."
      return false
    }
    guard settings.saveAPIKey(new) else {
      keyProblem = "macOS didn’t let vox store the key in the Keychain."
      return false
    }
    keyProblem = nil
    key = .stored(hint: KeyCheck.hint(new), verdict: verdict)
    return true
  }

  func removeKey() {
    settings.deleteAPIKey()
    keyProblem = nil
    key = .missing
  }
}
