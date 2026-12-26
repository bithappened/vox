import Foundation

/// Position options for the status window
enum StatusWindowPosition: String, CaseIterable {
  case topRight = "top-right"
  case bottomRight = "bottom-right"
  case topLeft = "top-left"
  case bottomLeft = "bottom-left"
  case centerTop = "center-top"

  var displayName: String {
    switch self {
    case .topRight: return "Top Right"
    case .bottomRight: return "Bottom Right"
    case .topLeft: return "Top Left"
    case .bottomLeft: return "Bottom Left"
    case .centerTop: return "Center Top"
    }
  }
}

/// How the record shortcut interprets presses and releases.
enum HotkeyBehavior: String, CaseIterable {
  case auto
  case toggle
  case hold

  var displayName: String {
    switch self {
    case .auto: return "Tap or Hold"
    case .toggle: return "Tap to Toggle"
    case .hold: return "Hold to Talk"
    }
  }

  var description: String {
    switch self {
    case .auto: return "Tap to start and tap to stop, or hold while you speak and let go."
    case .toggle: return "One tap starts, the next one stops. Letting go does nothing."
    case .hold: return "Records only while you hold it. A quick tap cancels."
    }
  }
}

/// Manages app settings.
///
/// Non-sensitive preferences live in UserDefaults; the API key lives in the Keychain.
/// Both stores are injectable so tests can run against isolated suites.
final class SettingsManager {
  static let shared = SettingsManager()

  private let defaults: UserDefaults
  private let credentialStore: CredentialStore

  private let languageKey = "vox_language_preference"
  private let positionKey = "vox_status_window_position"
  // "vox_transcription_model" held the choice between three OpenAI models that
  // shut down on 26 February 2027. vox no longer reads it. Never reuse the key.
  private let animationStyleKey = "vox_recording_animation_style"
  private let indicatorSizeKey = "vox_recording_indicator_size"
  private let hotkeyBehaviorKey = "vox_hotkey_behavior"
  private let shortcutKey = "vox_shortcut"
  private let soundKey = "vox_sound_feedback"
  private let insertKey = "vox_insert_at_cursor"
  private let vocabularyKey = "vox_vocabulary"
  private let onboardedKey = "vox_onboarding_done"

  /// The key as last read. macOS can take a while to answer, and asks the user
  /// for permission after the app has been re-signed, so once per launch is
  /// plenty.
  private var cachedAPIKey: String?

  // Legacy key used by versions prior to Keychain migration.
  private let legacyAPIKeyKey = "vox_api_key"
  private let legacyAnimationSetKey = "vox_animation_set"

  init(
    defaults: UserDefaults = .standard,
    credentialStore: CredentialStore = KeychainCredentialStore()
  ) {
    self.defaults = defaults
    self.credentialStore = credentialStore
    migrateLegacyAPIKeyIfNeeded()
    migrateLegacyAnimationStyleIfNeeded()
  }

  // MARK: - API key

  @discardableResult
  func saveAPIKey(_ key: String) -> Bool {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    guard credentialStore.save(trimmed) else { return false }
    cachedAPIKey = trimmed
    return true
  }

  func getAPIKey() -> String? {
    if case .found(let key) = lookUpAPIKey() { return key }
    return nil
  }

  func hasAPIKey() -> Bool { getAPIKey() != nil }

  func lookUpAPIKey() -> CredentialLookup {
    if let cachedAPIKey { return .found(cachedAPIKey) }
    let lookup = credentialStore.lookup()
    guard case .found(let stored) = lookup else { return lookup }
    let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .missing }
    cachedAPIKey = trimmed
    return .found(trimmed)
  }

  func deleteAPIKey() {
    cachedAPIKey = nil
    credentialStore.delete()
  }

  /// One-time migration from UserDefaults to Keychain. Safe to call repeatedly.
  private func migrateLegacyAPIKeyIfNeeded() {
    guard let legacy = defaults.string(forKey: legacyAPIKeyKey) else { return }
    let trimmed = legacy.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      defaults.removeObject(forKey: legacyAPIKeyKey)
      return
    }

    if credentialStore.get() != nil || credentialStore.save(trimmed) {
      defaults.removeObject(forKey: legacyAPIKeyKey)
    } else {
      debugLog("Leaving legacy API key in UserDefaults because Keychain migration failed")
    }
  }

  // MARK: - Language

  func saveLanguagePreference(_ language: String) {
    defaults.set(language, forKey: languageKey)
  }

  /// Returns "auto" by default (supports multilingual transcription).
  func getLanguagePreference() -> String {
    defaults.string(forKey: languageKey) ?? "auto"
  }

  // MARK: - Status window position

  func savePosition(_ position: StatusWindowPosition) {
    defaults.set(position.rawValue, forKey: positionKey)
  }

  /// Returns `.topRight` by default (unobtrusive for coding).
  func getPosition() -> StatusWindowPosition {
    guard let raw = defaults.string(forKey: positionKey),
      let position = StatusWindowPosition(rawValue: raw)
    else { return .topRight }
    return position
  }

  // MARK: - Vocabulary

  /// Names and terms OpenAI should expect to hear.
  func getVocabulary() -> [String] {
    defaults.stringArray(forKey: vocabularyKey) ?? []
  }

  func saveVocabulary(_ words: [String]) {
    var seen = Set<String>()
    let cleaned = words
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    defaults.set(cleaned, forKey: vocabularyKey)
  }

  // MARK: - After transcribing

  /// Off by default, because it needs the Accessibility permission.
  func getInsertAtCursor() -> Bool { defaults.bool(forKey: insertKey) }
  func saveInsertAtCursor(_ isOn: Bool) { defaults.set(isOn, forKey: insertKey) }

  func getSoundFeedback() -> Bool { defaults.object(forKey: soundKey) as? Bool ?? true }
  func saveSoundFeedback(_ isOn: Bool) { defaults.set(isOn, forKey: soundKey) }

  // MARK: - First launch

  func hasFinishedOnboarding() -> Bool { defaults.bool(forKey: onboardedKey) }
  func markOnboardingFinished() { defaults.set(true, forKey: onboardedKey) }

  // MARK: - Recording animation style

  func saveAnimationStyle(_ style: RecordingAnimationStyle) {
    defaults.set(style.rawValue, forKey: animationStyleKey)
  }

  /// Returns `.tinyRobot` (Rover Buddy, the signature look) by default.
  func getAnimationStyle() -> RecordingAnimationStyle {
    guard let raw = defaults.string(forKey: animationStyleKey) else { return .tinyRobot }
    // The ambient slot's raw-value lineage: "edge_aura" → "voice_wave"
    // (Voice Wave, later Foxfire) → Aurora. Persisted values load forever;
    // never reuse these strings for a new case.
    if raw == "edge_aura" || raw == "voice_wave" { return .aurora }
    return RecordingAnimationStyle(rawValue: raw) ?? .tinyRobot
  }

  // MARK: - Hotkey behavior

  func saveHotkeyBehavior(_ behavior: HotkeyBehavior) {
    defaults.set(behavior.rawValue, forKey: hotkeyBehaviorKey)
  }

  /// Returns `.auto` by default (tap toggles, hold is push-to-talk).
  func getHotkeyBehavior() -> HotkeyBehavior {
    guard let raw = defaults.string(forKey: hotkeyBehaviorKey),
      let behavior = HotkeyBehavior(rawValue: raw)
    else { return .auto }
    return behavior
  }

  /// Returns ⇧⌘R by default, and whenever the stored one can't be used.
  func getShortcut() -> Shortcut {
    guard let data = defaults.data(forKey: shortcutKey),
      let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data), shortcut.isUsable
    else { return .standard }
    return shortcut
  }

  func saveShortcut(_ shortcut: Shortcut) {
    if let data = try? JSONEncoder().encode(shortcut) { defaults.set(data, forKey: shortcutKey) }
  }

  // MARK: - Recording indicator size

  func saveIndicatorSize(_ size: IndicatorSize) {
    defaults.set(size.rawValue, forKey: indicatorSizeKey)
  }

  /// Returns `.medium` (the original Rover dimensions) by default.
  func getIndicatorSize() -> IndicatorSize {
    guard let raw = defaults.string(forKey: indicatorSizeKey) else { return .medium }
    return IndicatorSize(rawValue: raw) ?? .medium
  }

  private func migrateLegacyAnimationStyleIfNeeded() {
    guard let legacy = defaults.string(forKey: legacyAnimationSetKey) else { return }

    if defaults.string(forKey: animationStyleKey) == nil {
      // The pre-history visualizer styles all consolidated into the ambient
      // slot, which Aurora now occupies.
      let migratedStyle: RecordingAnimationStyle?
      switch legacy {
      case "waveform", "bars", "pulse_rings", "ribbon_wave": migratedStyle = .aurora
      default: migratedStyle = nil
      }
      if let migratedStyle {
        saveAnimationStyle(migratedStyle)
      }
    }

    defaults.removeObject(forKey: legacyAnimationSetKey)
  }
}
