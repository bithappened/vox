import AVFoundation
import Cocoa

// MARK: - Menu construction
//
// Everything the status-item menu is made of lives here, keeping AppDelegate
// itself focused on the capture flow.

private let relativeAgeFormatter: RelativeDateTimeFormatter = {
  let formatter = RelativeDateTimeFormatter()
  formatter.unitsStyle = .abbreviated
  return formatter
}()

extension AppDelegate {

  func setupMenuBar() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = StatusItemIcon.image(for: .idle, levels: [], tick: 0)
    item.button?.toolTip = "vox"
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    statusItem = item
  }

  /// Fills the menu again. It is always the same NSMenu: swapping in a new one as
  /// it opens shows the old one, with the state of the time before.
  private func fill(_ menu: NSMenu) {
    menu.removeAllItems()
    addFlowItems(to: menu)
    menu.addItem(.separator())
    addRecentItems(to: menu)
    menu.addItem(makeItem("History…", #selector(openHistory), key: "h", symbol: "clock.arrow.circlepath"))
    menu.addItem(.separator())
    menu.addItem(makeIndicatorItem())
    menu.addItem(makeItem("Settings…", #selector(openSettings), key: ",", symbol: "gearshape"))
    menu.addItem(.separator())
    menu.addItem(makeItem("About vox", #selector(showAbout), symbol: "info.circle"))
    menu.addItem(makeItem("Quit vox", #selector(quitApp), key: "q", symbol: "power"))
  }

  // MARK: - Dictation

  /// The top section follows the dictation: ready, recording or transcribing.
  /// Recordings that still need a transcript are offered in every state but the
  /// recording one.
  private func addFlowItems(to menu: NSMenu) {
    if flow.isRecording {
      menu.addItem(makeItem("Stop and Transcribe", #selector(stopRecording), key: "\r", symbol: "stop.circle.fill"))
      menu.addItem(makeItem("Cancel Recording", #selector(cancelRecording), key: "\u{1B}", symbol: "xmark.circle"))
      return
    }

    let start = makeItem("Start Recording", #selector(startRecording), symbol: "mic.circle.fill")
    if let equivalent = SettingsManager.shared.getShortcut().menuEquivalent {
      start.keyEquivalent = equivalent.key
      start.keyEquivalentModifierMask = equivalent.modifiers
    }
    if let mic = AVCaptureDevice.default(for: .audio)?.localizedName {
      start.toolTip = "Records from \(mic)"
    }
    menu.addItem(start)

    if flow.isTranscribing {
      menu.addItem(makeItem(
        "Cancel Transcription", #selector(cancelTranscription), key: "\u{1B}", symbol: "xmark.circle"))
    }
    if let cancelled = recordings.discarded {
      menu.addItem(makeItem(
        "Undo Cancel (\(length(of: cancelled)))", #selector(undoCancel), symbol: "arrow.uturn.backward.circle"))
    }
    addSavedRecordings(to: menu)
    if let last = recordings.last {
      let item = makeItem(
        "Transcribe Again (\(describe(last)))", #selector(transcribeLastAgain), symbol: "arrow.2.circlepath")
      item.toolTip = "Sends your last recording once more, in case its text is wrong or incomplete. "
        + "vox keeps it until your next one."
      menu.addItem(item)
    }
  }

  /// Recordings without a transcript. One gets its own item, more get a submenu.
  private func addSavedRecordings(to menu: NSMenu) {
    let saved = recordings.all()
    guard let newest = saved.first else { return }
    guard saved.count > 1 else {
      let item = makeItem(
        "Retry Recording (\(describe(newest)))", #selector(retryRecording(_:)), symbol: "arrow.clockwise.circle")
      item.representedObject = newest
      item.toolTip = newest.reason
      menu.addItem(item)
      return
    }
    let list = NSMenu()
    for recording in saved.prefix(20) {
      let item = makeItem(describe(recording), #selector(retryRecording(_:)), symbol: "arrow.clockwise")
      item.representedObject = recording
      item.toolTip = recording.reason
      list.addItem(item)
    }
    list.addItem(.separator())
    list.addItem(makeItem("Show in Finder", #selector(showSavedRecordings), symbol: "folder"))
    let item = NSMenuItem(title: "Retry a Recording (\(saved.count))", action: nil, keyEquivalent: "")
    item.image = NSImage(systemSymbolName: "arrow.clockwise.circle", accessibilityDescription: nil)
    item.submenu = list
    menu.addItem(item)
  }

  private func describe(_ recording: PendingRecording) -> String {
    let age = relativeAgeFormatter.localizedString(for: recording.recordedAt, relativeTo: Date())
    return "\(length(of: recording)), \(age)"
  }

  private func length(of recording: PendingRecording) -> String {
    let seconds = Int((recording.duration ?? 0).rounded())
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
  }

  private func addRecentItems(to menu: NSMenu) {
    let recent = TranscriptionHistory.shared.getEntries().prefix(5)
    guard !recent.isEmpty else { return }
    menu.addItem(makeSectionHeader("Recent"))
    for entry in recent {
      let item = makeItem(
        DictationPresenter.preview(of: entry.text, limit: 44), #selector(copyRecentTranscription(_:)), symbol: "text.quote")
      item.representedObject = entry.text
      item.toolTip = entry.text
      menu.addItem(item)
    }
    menu.addItem(.separator())
  }

  // MARK: - Indicator

  private func makeIndicatorItem() -> NSMenuItem {
    let settings = SettingsManager.shared
    let menu = NSMenu()
    menu.addItem(makeSectionHeader("Style"))
    for style in RecordingAnimationStyle.allCases {
      let item = makeItem(style.displayName, #selector(setAnimationStyle(_:)), symbol: style.symbolName)
      item.representedObject = style
      item.toolTip = style.menuDescription
      item.state = style == settings.getAnimationStyle() ? .on : .off
      menu.addItem(item)
    }
    // Size and place only matter to the floating characters.
    if settings.getAnimationStyle().isCharacter {
      menu.addItem(makeSectionHeader("Size"))
      for size in IndicatorSize.allCases {
        let item = makeItem(size.displayName, #selector(setIndicatorSize(_:)))
        item.representedObject = size
        item.state = size == settings.getIndicatorSize() ? .on : .off
        menu.addItem(item)
      }
      if settings.getIndicatorSize() != .fullScreen {
        menu.addItem(makeSectionHeader("Position"))
        for position in StatusWindowPosition.allCases {
          let item = makeItem(position.displayName, #selector(setPosition(_:)))
          item.representedObject = position
          item.state = position == settings.getPosition() ? .on : .off
          menu.addItem(item)
        }
      }
    }
    let item = NSMenuItem(title: "Indicator", action: nil, keyEquivalent: "")
    item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
    item.submenu = menu
    return item
  }

  // MARK: - Building blocks

  private func makeItem(
    _ title: String, _ action: Selector, key: String = "", symbol: String? = nil
  ) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.target = self
    // Return and Esc are pressed on their own.
    if key == "\r" || key == "\u{1B}" { item.keyEquivalentModifierMask = [] }
    if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    return item
  }

  /// A styled section header — the native inset header on macOS 14+, a small
  /// secondary-label item as a fallback on older systems.
  private func makeSectionHeader(_ title: String) -> NSMenuItem {
    if #available(macOS 14.0, *) {
      return NSMenuItem.sectionHeader(title: title)
    }
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.isEnabled = false
    item.attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
        .foregroundColor: NSColor.secondaryLabelColor
      ])
    return item
  }
}

// MARK: - NSMenuDelegate

extension AppDelegate: NSMenuDelegate {
  func menuNeedsUpdate(_ menu: NSMenu) {
    guard menu === statusItem?.menu else { return }
    fill(menu)
  }
}
