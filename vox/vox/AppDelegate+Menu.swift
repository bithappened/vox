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
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = statusItem?.button {
      button.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "vox")
    }
    rebuildMenu()
  }

  func rebuildMenu() {
    let menu = NSMenu()
    menu.delegate = self

    addFlowItems(to: menu)

    menu.addItem(.separator())

    let recentEntries = TranscriptionHistory.shared.getEntries().prefix(5)
    if !recentEntries.isEmpty {
      menu.addItem(makeSectionHeader("Recent"))

      for entry in recentEntries {
        let item = NSMenuItem(
          title: truncateText(entry.text, maxLength: 44),
          action: #selector(copyRecentTranscription(_:)),
          keyEquivalent: ""
        )
        item.representedObject = entry.text
        item.toolTip = entry.text
        item.image = NSImage(systemSymbolName: "text.quote", accessibilityDescription: nil)
        menu.addItem(item)
      }
      menu.addItem(.separator())
    }

    let historyItem = NSMenuItem(title: "History…", action: #selector(openHistory), keyEquivalent: "h")
    historyItem.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
    menu.addItem(historyItem)
    menu.addItem(.separator())

    let positionMenu = NSMenu()
    for position in StatusWindowPosition.allCases {
      let item = NSMenuItem(
        title: position.displayName,
        action: #selector(setPosition(_:)),
        keyEquivalent: ""
      )
      item.representedObject = position
      if position == SettingsManager.shared.getPosition() { item.state = .on }
      item.image = NSImage(systemSymbolName: "rectangle.inset.filled", accessibilityDescription: nil)
      positionMenu.addItem(item)
    }
    let positionItem = NSMenuItem(title: "Status Position", action: nil, keyEquivalent: "")
    positionItem.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: nil)
    positionItem.submenu = positionMenu
    menu.addItem(positionItem)

    let modelMenu = NSMenu()
    for model in TranscriptionModel.allCases {
      let item = NSMenuItem(
        title: model.displayName,
        action: #selector(setTranscriptionModel(_:)),
        keyEquivalent: ""
      )
      item.representedObject = model
      item.toolTip = model.description
      if model == SettingsManager.shared.getTranscriptionModel() { item.state = .on }
      item.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
      modelMenu.addItem(item)
    }
    let modelItem = NSMenuItem(title: "Transcription Model", action: nil, keyEquivalent: "")
    modelItem.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
    modelItem.submenu = modelMenu
    menu.addItem(modelItem)

    let animationMenu = NSMenu()
    animationMenu.addItem(makeSectionHeader("Style"))
    for style in RecordingAnimationStyle.allCases {
      let item = NSMenuItem(
        title: style.displayName,
        action: #selector(setAnimationStyle(_:)),
        keyEquivalent: ""
      )
      item.representedObject = style
      item.toolTip = style.menuDescription
      item.image = imageForAnimationStyle(style)
      if style == SettingsManager.shared.getAnimationStyle() { item.state = .on }
      animationMenu.addItem(item)
    }
    // Size only affects character styles (Rover, Black Hole), so it lives
    // here as a nested section that appears only while one of them is active.
    if SettingsManager.shared.getAnimationStyle().isCharacter {
      animationMenu.addItem(makeSectionHeader("Indicator Size"))
      for size in IndicatorSize.allCases {
        let item = NSMenuItem(
          title: size.displayName,
          action: #selector(setIndicatorSize(_:)),
          keyEquivalent: ""
        )
        item.representedObject = size
        if size == SettingsManager.shared.getIndicatorSize() { item.state = .on }
        animationMenu.addItem(item)
      }
    }
    let animationItem = NSMenuItem(title: "Animation Style", action: nil, keyEquivalent: "")
    animationItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
    animationItem.submenu = animationMenu
    menu.addItem(animationItem)

    let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
    settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
    menu.addItem(settingsItem)

    menu.addItem(.separator())

    let aboutItem = NSMenuItem(title: "About vox", action: #selector(showAbout), keyEquivalent: "")
    aboutItem.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
    menu.addItem(aboutItem)

    let quitItem = NSMenuItem(title: "Quit vox", action: #selector(quitApp), keyEquivalent: "q")
    quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
    menu.addItem(quitItem)

    statusItem?.menu = menu
  }

  /// The menu's top section tracks the capture flow: recording, transcribing,
  /// or ready — with a retry offer when a failed recording was kept.
  private func addFlowItems(to menu: NSMenu) {
    if audioRecorder.isRecording {
      let recordingItem = NSMenuItem(title: "● Recording…", action: nil, keyEquivalent: "")
      recordingItem.image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: nil)
      recordingItem.isEnabled = false
      menu.addItem(recordingItem)

      let cancelItem = NSMenuItem(
        title: "Cancel Recording",
        action: #selector(cancelRecording),
        keyEquivalent: "\u{1B}"
      )
      cancelItem.keyEquivalentModifierMask = []
      cancelItem.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
      menu.addItem(cancelItem)
    } else if isTranscribing {
      let transcribingItem = NSMenuItem(title: "● Transcribing…", action: nil, keyEquivalent: "")
      transcribingItem.image = NSImage(systemSymbolName: "waveform.circle.fill", accessibilityDescription: nil)
      transcribingItem.isEnabled = false
      menu.addItem(transcribingItem)

      let cancelItem = NSMenuItem(
        title: "Cancel Transcription",
        action: #selector(cancelTranscriptionAction),
        keyEquivalent: "\u{1B}"
      )
      cancelItem.keyEquivalentModifierMask = []
      cancelItem.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
      menu.addItem(cancelItem)
    } else {
      let recordingItem = NSMenuItem(
        title: "Start Recording",
        action: #selector(toggleRecording),
        keyEquivalent: "r"
      )
      recordingItem.keyEquivalentModifierMask = [.command, .shift]
      recordingItem.image = NSImage(systemSymbolName: "mic.circle.fill", accessibilityDescription: nil)
      menu.addItem(recordingItem)

      addRetryItem(to: menu)
    }
  }

  /// Offers a retry when a recording survived a failed or cancelled transcription.
  private func addRetryItem(to menu: NSMenu) {
    guard let pending = PendingRecordingStore.shared.current() else { return }
    let age = relativeAgeFormatter.localizedString(for: pending.recordedAt, relativeTo: Date())
    let item = NSMenuItem(
      title: "Retry Last Transcription (\(age))",
      action: #selector(retryPendingTranscription),
      keyEquivalent: ""
    )
    item.image = NSImage(systemSymbolName: "arrow.clockwise.circle", accessibilityDescription: nil)
    menu.addItem(item)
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

  private func truncateText(_ text: String, maxLength: Int) -> String {
    guard text.count > maxLength else { return text }
    let endIndex = text.index(text.startIndex, offsetBy: maxLength - 1)
    return String(text[..<endIndex]) + "…"
  }

  private func imageForAnimationStyle(_ style: RecordingAnimationStyle) -> NSImage? {
    let symbolName: String
    switch style {
    case .tinyRobot: symbolName = "face.smiling"
    case .blackHole: symbolName = "smallcircle.filled.circle"
    case .vuMeter: symbolName = "gauge"
    case .constellation: symbolName = "star"
    case .fireflies: symbolName = "aqi.low"
    case .mycelium: symbolName = "point.3.connected.trianglepath.dotted"
    case .aurora: symbolName = "water.waves"
    }
    return NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
  }
}

// MARK: - NSMenuDelegate

extension AppDelegate: NSMenuDelegate {
  func menuWillOpen(_ menu: NSMenu) {
    rebuildMenu()
  }
}
