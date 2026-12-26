import AVFoundation
import Carbon.HIToolbox
import Cocoa

// MARK: - Global hotkeys
//
// Everything Carbon lives here: handler installation, hotkey registration,
// and the tap/hold gesture glue. Kept out of AppDelegate.swift so the
// capture flow stays readable (same deal as AppDelegate+Menu.swift).

enum HotKey: UInt32 {
  case record = 1
  case escape = 2
  case enter = 3
}

extension AppDelegate {

  func setupHotKeys() {
    // Both kinds, one handler: release events are what make hold-to-talk
    // possible — Carbon delivers them even when another app is frontmost.
    var eventTypes = [
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed)),
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyReleased))
    ]

    InstallEventHandler(
      GetApplicationEventTarget(),
      { (_, event, userData) -> OSStatus in
        var hotKeyID = EventHotKeyID()
        GetEventParameter(
          event,
          EventParamName(kEventParamDirectObject),
          EventParamType(typeEventHotKeyID),
          nil,
          MemoryLayout<EventHotKeyID>.size,
          nil,
          &hotKeyID
        )
        guard let userData, let key = HotKey(rawValue: hotKeyID.id) else { return noErr }
        let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
        let isPress = GetEventKind(event) == UInt32(kEventHotKeyPressed)

        // When the key moved, by the event's own clock. This handler can run late
        // if the main thread was busy, and a late "now" makes a tap look held.
        let age = GetCurrentEventTime() - GetEventTime(event)
        let time = Date(timeIntervalSinceNow: -max(0, age))
        DispatchQueue.main.async { appDelegate.hotKey(key, isPress: isPress, at: time) }
        return noErr
      },
      eventTypes.count,
      &eventTypes,
      Unmanaged.passUnretained(self).toOpaque(),
      nil
    )

    if !registerRecordHotKey() {
      presenter.showError(
        "\(SettingsManager.shared.getShortcut().displayName) is taken by another app",
        detail: "Choose another shortcut in Settings", for: 6)
    }
  }

  private func hotKey(_ key: HotKey, isPress: Bool, at time: Date) {
    switch (key, isPress) {
    case (.record, true):
      perform(gesture.pressed(
        behavior: SettingsManager.shared.getHotkeyBehavior(), isRecording: flow.isRecording,
        isLive: flow.liveSince != nil, now: time))
    case (.record, false):
      perform(gesture.released(
        behavior: SettingsManager.shared.getHotkeyBehavior(), liveSince: flow.liveSince, now: time))
    case (.escape, true):
      if flow.isRecording { cancelRecording() } else { cancelTranscription() }
    case (.enter, true):
      if flow.isRecording { flow.stop() }
    default:
      break
    }
  }

  /// A quick tap's release can come before the mic is live. Called once it is,
  /// to settle what that release meant.
  func settleGesture() {
    perform(gesture.recordingDidStart(behavior: SettingsManager.shared.getHotkeyBehavior()))
  }

  private func perform(_ action: HotkeyGestureArbiter.Action) {
    switch action {
    case .startRecording: startRecording()
    case .stopAndTranscribe: flow.stop()
    case .cancelRecording: cancelRecording()
    case .giveUpOnMic:
      cancelRecording()
      presenter.showMicWasLate()
    case .ignore: break
    }
  }

  // MARK: - Registration

  /// Claims the shortcut chosen in Settings. Returns false when macOS refuses it.
  @discardableResult
  func registerRecordHotKey() -> Bool {
    unregister(&recordHotKeyRef)
    let shortcut = SettingsManager.shared.getShortcut()
    recordHotKeyRef = register(.record, keyCode: shortcut.keyCode, modifiers: shortcut.modifiers)
    return recordHotKeyRef != nil
  }

  /// Lets go of the shortcut while Settings waits for the user to press a new one.
  func suspendRecordHotKey() {
    unregister(&recordHotKeyRef)
  }

  /// Esc and Return belong to vox only while they mean something: both during a
  /// recording, Esc alone while a transcription can be cancelled.
  func updateFlowHotKeys() {
    // macOS is asking whether vox may use the mic. Return and Esc answer that dialog.
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
      unregister(&escHotKeyRef)
      unregister(&enterHotKeyRef)
      return
    }
    if flow.isRecording || flow.isTranscribing {
      if escHotKeyRef == nil { escHotKeyRef = register(.escape, keyCode: UInt32(kVK_Escape)) }
    } else {
      unregister(&escHotKeyRef)
    }
    if flow.isRecording {
      if enterHotKeyRef == nil { enterHotKeyRef = register(.enter, keyCode: UInt32(kVK_Return)) }
    } else {
      unregister(&enterHotKeyRef)
    }
  }

  func unregisterAllHotKeys() {
    unregister(&recordHotKeyRef)
    unregister(&escHotKeyRef)
    unregister(&enterHotKeyRef)
  }

  private func register(_ key: HotKey, keyCode: UInt32, modifiers: UInt32 = 0) -> EventHotKeyRef? {
    var reference: EventHotKeyRef?
    let identifier = EventHotKeyID(signature: OSType(0x766F_7878), id: key.rawValue)  // 'voxx'
    let status = RegisterEventHotKey(
      keyCode, modifiers, identifier, GetApplicationEventTarget(), 0, &reference)
    if status != noErr {
      EventLog.shared.note("hotkey-refused", ["key": "\(key)", "status": "\(status)"])
    }
    return status == noErr ? reference : nil
  }

  private func unregister(_ reference: inout EventHotKeyRef?) {
    if let reference { UnregisterEventHotKey(reference) }
    reference = nil
  }
}
