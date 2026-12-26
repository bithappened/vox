import Carbon.HIToolbox
import Cocoa

/// A global keyboard shortcut, in the units Carbon registers.
struct Shortcut: Codable, Equatable {
  var keyCode: UInt32
  /// `cmdKey`, `shiftKey`, `optionKey` and `controlKey`, combined.
  var modifiers: UInt32

  static let standard = Shortcut(
    keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(cmdKey | shiftKey))

  static let toggleSize = Shortcut(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(shiftKey))

  /// Only this temporary shortcut can use a shifted letter on its own.
  var isUsableForSize: Bool {
    isUsable || (modifiers == UInt32(shiftKey) && keyLabel.count == 1 && keyLabel.first?.isLetter == true)
  }

  /// A shortcut takes its keys away from every other app while vox runs. A bare
  /// letter would make that letter impossible to type, so only function keys may
  /// stand alone.
  var isUsable: Bool {
    let strong = UInt32(cmdKey | optionKey | controlKey)
    return modifiers & strong != 0 || Self.functionKeys[Int(keyCode)] != nil
  }

  /// ⌘ with one other key nearly always means something in the app in front, as ⌘C
  /// and ⌘W do. As a global shortcut it would stop working everywhere else.
  var isUsedByMostApps: Bool {
    modifiers == UInt32(cmdKey) && Self.functionKeys[Int(keyCode)] == nil
  }

  /// Whether macOS itself uses these keys, as it does ⌘Space for Spotlight.
  /// Registering one of them succeeds, but the press never reaches vox.
  var isTakenByMacOS: Bool {
    var list: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&list) == noErr,
      let entries = list?.takeRetainedValue() as? [[String: Any]]
    else { return false }
    return entries.contains { entry in
      entry[kHISymbolicHotKeyEnabled as String] as? Bool == true
        && entry[kHISymbolicHotKeyCode as String] as? Int == Int(keyCode)
        && entry[kHISymbolicHotKeyModifiers as String] as? Int == Int(modifiers)
    }
  }

  /// One label per key, in the order macOS writes them: ⌃⌥⇧⌘ and then the key.
  var keyCaps: [String] {
    var caps: [String] = []
    if modifiers & UInt32(controlKey) != 0 { caps.append("⌃") }
    if modifiers & UInt32(optionKey) != 0 { caps.append("⌥") }
    if modifiers & UInt32(shiftKey) != 0 { caps.append("⇧") }
    if modifiers & UInt32(cmdKey) != 0 { caps.append("⌘") }
    return caps + [keyLabel]
  }

  var displayName: String { keyCaps.joined() }

  private var keyLabel: String {
    Self.namedKeys[Int(keyCode)] ?? Self.functionKeys[Int(keyCode)]
      ?? Self.character(for: keyCode)?.uppercased() ?? "Key \(keyCode)"
  }

  // MARK: - AppKit

  init(keyCode: UInt32, modifiers: UInt32) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  init(event: NSEvent) {
    keyCode = UInt32(event.keyCode)
    modifiers = 0
    let flags = event.modifierFlags
    if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
    if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
    if flags.contains(.option) { modifiers |= UInt32(optionKey) }
    if flags.contains(.control) { modifiers |= UInt32(controlKey) }
  }

  /// What a menu item needs to show the shortcut, or nil for keys that menus
  /// can't draw.
  var menuEquivalent: (key: String, modifiers: NSEvent.ModifierFlags)? {
    guard Self.namedKeys[Int(keyCode)] == nil, Self.functionKeys[Int(keyCode)] == nil,
      let key = Self.character(for: keyCode)
    else { return nil }
    var flags: NSEvent.ModifierFlags = []
    if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
    if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
    if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
    if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
    return (key.lowercased(), flags)
  }

  // MARK: - Key names

  /// The key that pastes when ⌘ is held. It isn't where V is on a US keyboard
  /// for everyone.
  static var pasteKeyCode: Int {
    let match = (0..<128).first { character(for: UInt32($0), holding: UInt32(cmdKey)) == "v" }
    return match ?? kVK_ANSI_V
  }

  /// The character a key types on the current keyboard layout, so the label is
  /// right on AZERTY and Dvorak too.
  private static func character(for keyCode: UInt32, holding modifiers: UInt32 = 0) -> String? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
    var deadKeys: UInt32 = 0
    var length = 0
    var characters = [UniChar](repeating: 0, count: 4)
    let status = data.withUnsafeBytes { raw -> OSStatus in
      guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
      return UCKeyTranslate(
        layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), (modifiers >> 8) & 0xFF,
        UInt32(LMGetKbdType()),
        OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
    }
    guard status == noErr, length > 0 else { return nil }
    let text = String(utf16CodeUnits: characters, count: length)
      .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
    return text.isEmpty ? nil : text
  }

  private static let namedKeys: [Int: String] = [
    kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
    kVK_Escape: "esc", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑",
    kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟"
  ]

  private static let functionKeys: [Int: String] = [
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
    kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
    kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
  ]
}
