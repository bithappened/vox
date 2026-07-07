import Carbon.HIToolbox
import Cocoa

// MARK: - Global hotkeys
//
// Everything Carbon lives here: handler installation, hotkey registration,
// and the ⌘⇧R tap/hold gesture glue. Kept out of AppDelegate.swift so the
// capture flow stays readable (same deal as AppDelegate+Menu.swift).

extension AppDelegate {

  func setupGlobalShortcut() {
    // Both kinds, one handler: release events are what make hold-to-talk
    // possible — Carbon delivers them even when another app is frontmost.
    var eventTypes = [
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard),
        eventKind: OSType(kEventHotKeyPressed)
      ),
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard),
        eventKind: OSType(kEventHotKeyReleased)
      )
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

        guard let userData = userData else { return noErr }
        let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()

        switch (hotKeyID.id, GetEventKind(event)) {
        case (1, UInt32(kEventHotKeyPressed)):
          DispatchQueue.main.async { appDelegate.mainHotKeyPressed() }
        case (1, UInt32(kEventHotKeyReleased)):
          DispatchQueue.main.async { appDelegate.mainHotKeyReleased() }
        case (2, UInt32(kEventHotKeyPressed)):
          if appDelegate.audioRecorder.isRecording {
            DispatchQueue.main.async { appDelegate.cancelRecording() }
          } else if appDelegate.isTranscribing {
            DispatchQueue.main.async { appDelegate.cancelTranscriptionAction() }
          }
        case (3, UInt32(kEventHotKeyPressed)):
          if appDelegate.audioRecorder.isRecording {
            DispatchQueue.main.async { appDelegate.stopRecordingAndTranscribe() }
          }
        default:
          // Esc/Enter releases and unknown ids: nothing to do.
          break
        }
        return noErr
      },
      2,
      &eventTypes,
      Unmanaged.passUnretained(self).toOpaque(),
      nil
    )

    var hotKeyID = EventHotKeyID()
    hotKeyID.signature = OSType(0x766F_7878)  // 'voxx'
    hotKeyID.id = 1

    RegisterEventHotKey(
      UInt32(kVK_ANSI_R),
      UInt32(cmdKey | shiftKey),
      hotKeyID,
      GetApplicationEventTarget(),
      0,
      &hotKeyRef
    )
  }

  // MARK: - ⌘⇧R gesture

  /// Press and release arrive as separate Carbon events; the arbiter turns
  /// them into actions. The behavior is read at event time, so changing it in
  /// Settings takes effect immediately — even mid-recording.
  private func mainHotKeyPressed() {
    let action = hotKeyGesture.pressed(isRecording: audioRecorder.isRecording, now: Date())
    if debugMode { debugLog("⌘⇧R pressed → \(action)") }
    handleGesture(action)
  }

  private func mainHotKeyReleased() {
    let action = hotKeyGesture.released(
      behavior: SettingsManager.shared.getHotkeyBehavior(),
      isRecording: audioRecorder.isRecording,
      now: Date()
    )
    if debugMode { debugLog("⌘⇧R released → \(action)") }
    handleGesture(action)
  }

  /// A fast tap's release can beat the recorder's async start. Called from
  /// the start-success path to settle that gesture now that recording is live.
  func settleHoldToTalkGesture() {
    let action = hotKeyGesture.recordingDidStart(
      behavior: SettingsManager.shared.getHotkeyBehavior(),
      now: Date()
    )
    handleGesture(action)
  }

  private func handleGesture(_ action: HotkeyGestureArbiter.Action) {
    switch action {
    case .startRecording: toggleRecording()
    case .stopAndTranscribe: stopRecordingAndTranscribe()
    case .cancelRecording: cancelRecording()
    case .ignore: break
    }
  }

  // MARK: - Esc/Enter (registered only while recording)

  func registerRecordingHotKeys() {
    registerEscHotKey()
    registerEnterHotKey()
  }

  func registerEscHotKey() {
    guard escHotKeyRef == nil else { return }
    var escKeyID = EventHotKeyID()
    escKeyID.signature = OSType(0x766F_7865)  // 'voxe'
    escKeyID.id = 2
    RegisterEventHotKey(
      UInt32(kVK_Escape),
      0,
      escKeyID,
      GetApplicationEventTarget(),
      0,
      &escHotKeyRef
    )
  }

  func registerEnterHotKey() {
    guard enterHotKeyRef == nil else { return }
    var enterKeyID = EventHotKeyID()
    enterKeyID.signature = OSType(0x766F_7872)  // 'voxr'
    enterKeyID.id = 3
    RegisterEventHotKey(
      UInt32(kVK_Return),
      0,
      enterKeyID,
      GetApplicationEventTarget(),
      0,
      &enterHotKeyRef
    )
  }

  func unregisterRecordingHotKeys() {
    unregisterEscHotKey()
    unregisterEnterHotKey()
  }

  func unregisterEscHotKey() {
    if let ref = escHotKeyRef {
      UnregisterEventHotKey(ref)
      escHotKeyRef = nil
    }
  }

  func unregisterEnterHotKey() {
    if let ref = enterHotKeyRef {
      UnregisterEventHotKey(ref)
      enterHotKeyRef = nil
    }
  }
}
