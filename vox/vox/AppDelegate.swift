import Carbon.HIToolbox
import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
  // Menu construction lives in AppDelegate+Menu.swift; the members it reads
  // and the @objc actions it targets are intentionally not `private`.
  var statusItem: NSStatusItem?
  private var statusWindow: StatusWindowController?
  private var foxfireWindow: FoxfireWindowController?
  private var settingsWindow: SettingsWindowController?
  private var historyWindow: HistoryWindowController?
  let audioRecorder = AudioRecorder()
  private let transcriptionService = TranscriptionService()
  private var hotKeyRef: EventHotKeyRef?
  private var escHotKeyRef: EventHotKeyRef?
  private var enterHotKeyRef: EventHotKeyRef?
  private var recordingStartTime: Date?
  var isTranscribing = false
  private var recordingWarnItem: DispatchWorkItem?
  private var recordingStopItem: DispatchWorkItem?
  private var iconState: StatusIconState = .idle
  private var iconTimer: Timer?
  private var iconLevels: [Float] = []
  private var iconTick = 0
  private var iconRevertItem: DispatchWorkItem?

  /// The API rejects audio over 25 MB (~25 min of 128 kbps AAC), so warn as a
  /// recording approaches the ceiling and stop it before words get lost.
  private let recordingWarnAfter: TimeInterval = 20 * 60
  private let recordingHardStopAfter: TimeInterval = 24 * 60

  // Flip to true to dump every recording to ~/vox_debug_audio/ and emit verbose logs.
  private let debugMode = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)

    setupMenuBar()
    setupGlobalShortcut()

    statusWindow = StatusWindowController()
    foxfireWindow = FoxfireWindowController()
    settingsWindow = SettingsWindowController()
    historyWindow = HistoryWindowController()

    audioRecorder.debugMode = debugMode
    audioRecorder.onAudioLevelChange = { [weak self] level in
      self?.statusWindow?.appendSample(level)
      self?.foxfireWindow?.update(level: level)
      self?.noteIconLevel(level)
    }

    if !SettingsManager.shared.hasAPIKey() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        self?.showWelcome()
      }
    }
  }

  // MARK: - Global hotkeys

  private func setupGlobalShortcut() {
    var eventType = EventTypeSpec()
    eventType.eventClass = OSType(kEventClassKeyboard)
    eventType.eventKind = OSType(kEventHotKeyPressed)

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

        switch hotKeyID.id {
        case 1:
          DispatchQueue.main.async { appDelegate.toggleRecording() }
        case 2:
          if appDelegate.audioRecorder.isRecording {
            DispatchQueue.main.async { appDelegate.cancelRecording() }
          } else if appDelegate.isTranscribing {
            DispatchQueue.main.async { appDelegate.cancelTranscriptionAction() }
          }
        case 3:
          if appDelegate.audioRecorder.isRecording {
            DispatchQueue.main.async { appDelegate.stopRecordingAndTranscribe() }
          }
        default:
          break
        }
        return noErr
      },
      1,
      &eventType,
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

  // MARK: - Recording control

  @objc func toggleRecording() {
    guard SettingsManager.shared.hasAPIKey() else {
      statusWindow?.showError("Please configure API key in Settings")
      statusWindow?.hide(after: 2.5)
      return
    }

    if audioRecorder.isRecording {
      stopRecording()
    } else {
      startRecording()
    }
    rebuildMenu()
  }

  private func startRecording() {
    let startTime = Date()
    recordingStartTime = startTime

    showRecordingStatus(startTime: startTime)
    setIconState(.recording)

    registerRecordingHotKeys()
    scheduleDurationGuards()

    audioRecorder.startRecording { [weak self] result in
      switch result {
      case .success:
        self?.showFoxfire(.listening)
      case .failure(let error):
        self?.cleanupRecording()
        self?.recordingStartTime = nil
        self?.setIconState(.error)
        // Foxfire first, so the pill's error text orders in front of the veil.
        self?.showFoxfire(.error, hideAfter: 2)
        self?.showErrorStatus(error.localizedDescription, hideAfter: 2)
      }
    }
  }

  @objc func stopRecordingAndTranscribe() {
    guard audioRecorder.isRecording else { return }
    stopRecording()
    rebuildMenu()
  }

  private func stopRecording() {
    let recordingDuration = recordingStartTime.map { Date().timeIntervalSince($0) }
    recordingStartTime = nil
    // Enter is done, but Esc stays live so the user can cancel the transcription.
    unregisterEnterHotKey()
    clearDurationGuards()

    audioRecorder.stopRecording { [weak self] result in
      guard let self = self else { return }
      switch result {
      case .success(let audioURL):
        self.isTranscribing = true
        self.setIconState(.transcribing)
        self.showFoxfire(.transcribing)
        self.showTranscribingStatus()
        self.transcribe(audioURL: audioURL, recordingDuration: recordingDuration)
      case .failure(let error):
        self.unregisterEscHotKey()
        self.setIconState(.error)
        self.showFoxfire(.error, hideAfter: 2)
        self.showErrorStatus(error.localizedDescription, hideAfter: 2)
      }
    }
  }

  @objc func cancelRecording() {
    recordingStartTime = nil
    cleanupRecording()
    audioRecorder.cancelRecording()
    setIconState(.idle)
    rebuildMenu()
    statusWindow?.hide()
  }

  /// Cancels an in-flight transcription (Esc or the menu item). The recording
  /// is kept for retry by the transcribe completion's cancelled path.
  @objc func cancelTranscriptionAction() {
    guard isTranscribing else { return }
    transcriptionService.cancelTranscription()
  }

  /// Re-submits a recording that survived a failed or cancelled transcription.
  @objc func retryPendingTranscription() {
    guard !audioRecorder.isRecording, !isTranscribing else { return }
    guard let pending = PendingRecordingStore.shared.current() else {
      rebuildMenu()
      return
    }
    isTranscribing = true
    setIconState(.transcribing)
    registerEscHotKey()
    showFoxfire(.transcribing)
    showTranscribingStatus()
    transcribe(audioURL: pending.url, recordingDuration: pending.duration)
    rebuildMenu()
  }

  private func cleanupRecording() {
    unregisterRecordingHotKeys()
    clearDurationGuards()
    foxfireWindow?.hide()
  }

  // MARK: - Status-item icon state

  /// Drives the menu-bar icon: static states swap the image once; recording
  /// and transcribing run a ~12 fps timer; success/error flash then revert.
  private func setIconState(_ state: StatusIconState) {
    iconRevertItem?.cancel()
    iconRevertItem = nil
    iconState = state

    switch state {
    case .recording, .transcribing:
      startIconTimer()
    case .idle:
      stopIconTimer()
    case .success, .error:
      stopIconTimer()
      let revert = DispatchWorkItem { [weak self] in self?.setIconState(.idle) }
      iconRevertItem = revert
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: revert)
    }

    refreshIcon()
    statusItem?.button?.toolTip = iconToolTip(for: state)
  }

  private func noteIconLevel(_ level: Float) {
    guard iconState == .recording else { return }
    iconLevels.append(level)
    if iconLevels.count > 24 {
      iconLevels.removeFirst(iconLevels.count - 24)
    }
  }

  private func startIconTimer() {
    guard iconTimer == nil else { return }
    let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
      self?.iconTick += 1
      self?.refreshIcon()
    }
    timer.tolerance = 0.02
    iconTimer = timer
  }

  private func stopIconTimer() {
    iconTimer?.invalidate()
    iconTimer = nil
    iconLevels.removeAll(keepingCapacity: true)
  }

  private func refreshIcon() {
    statusItem?.button?.image = StatusItemIcon.image(for: iconState, levels: iconLevels, tick: iconTick)
  }

  private func iconToolTip(for state: StatusIconState) -> String {
    switch state {
    case .idle: return "vox"
    case .recording: return "vox — recording"
    case .transcribing: return "vox — transcribing…"
    case .success: return "vox — copied"
    case .error: return "vox — error"
    }
  }

  private func scheduleDurationGuards() {
    let warn = DispatchWorkItem { [weak self] in
      self?.statusWindow?.flashNotice("Long recording — stopping at 24:00")
    }
    let stop = DispatchWorkItem { [weak self] in
      guard let self, self.audioRecorder.isRecording else { return }
      self.stopRecordingAndTranscribe()
    }
    recordingWarnItem = warn
    recordingStopItem = stop
    DispatchQueue.main.asyncAfter(deadline: .now() + recordingWarnAfter, execute: warn)
    DispatchQueue.main.asyncAfter(deadline: .now() + recordingHardStopAfter, execute: stop)
  }

  private func clearDurationGuards() {
    recordingWarnItem?.cancel()
    recordingStopItem?.cancel()
    recordingWarnItem = nil
    recordingStopItem = nil
  }

  private func registerRecordingHotKeys() {
    registerEscHotKey()
    registerEnterHotKey()
  }

  private func registerEscHotKey() {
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

  private func registerEnterHotKey() {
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

  private func unregisterRecordingHotKeys() {
    unregisterEscHotKey()
    unregisterEnterHotKey()
  }

  private func unregisterEscHotKey() {
    if let ref = escHotKeyRef {
      UnregisterEventHotKey(ref)
      escHotKeyRef = nil
    }
  }

  private func unregisterEnterHotKey() {
    if let ref = enterHotKeyRef {
      UnregisterEventHotKey(ref)
      enterHotKeyRef = nil
    }
  }

  // MARK: - Transcription

  private func transcribe(audioURL: URL, recordingDuration: TimeInterval?) {
    let debugURL = debugMode ? saveDebugAudio(from: audioURL) : nil

    transcriptionService.transcribe(audioURL: audioURL) { [weak self] result in
      guard let self = self else { return }

      DispatchQueue.main.async {
        self.isTranscribing = false
        // A new recording may have started mid-transcription; its Esc must survive.
        if !self.audioRecorder.isRecording {
          self.unregisterEscHotKey()
        }

        switch result {
        case .success(let text):
          let language = SettingsManager.shared.getLanguagePreference()
          TranscriptionHistory.shared.addEntry(
            text: text,
            language: language,
            duration: recordingDuration
          )

          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(text, forType: .string)

          self.setIconState(.success)
          self.showSuccessStatus("Copied", hideAfter: 1.4)
          self.showFoxfire(.success, hideAfter: 1.4)

          // A successful retry consumed the kept recording; a normal success
          // has no further use for the temp file.
          if PendingRecordingStore.shared.current()?.path == audioURL.path {
            PendingRecordingStore.shared.clear()
          } else {
            try? FileManager.default.removeItem(at: audioURL)
          }

          if self.debugMode {
            debugLog("Transcription: \"\(text)\"")
            if let debugURL = debugURL {
              debugLog("Debug audio saved: \(debugURL.path)")
            }
          }

        case .failure(let error):
          // The words survive every failure: park the audio and offer a retry.
          PendingRecordingStore.shared.keep(audioURL: audioURL, duration: recordingDuration)

          if case TranscriptionError.cancelled = error {
            self.setIconState(.idle)
            self.statusWindow?.hide()
            self.foxfireWindow?.hide()
          } else {
            self.setIconState(.error)
            // Foxfire first, so the pill's error text orders in front of the veil.
            self.showFoxfire(.error, hideAfter: 2.4)
            self.showErrorStatus(error.localizedDescription, hideAfter: 2.4)
          }

          if self.debugMode {
            debugLog("Transcription error: \(error.localizedDescription)")
            if let debugURL = debugURL {
              debugLog("Debug audio saved: \(debugURL.path)")
            }
          }
        }

        self.rebuildMenu()
      }
    }
  }

  /// Saves a copy of the audio file for offline debugging.
  private func saveDebugAudio(from sourceURL: URL) -> URL? {
    let homeDir = FileManager.default.homeDirectoryForCurrentUser
    let debugDir = homeDir.appendingPathComponent("vox_debug_audio")
    try? FileManager.default.createDirectory(at: debugDir, withIntermediateDirectories: true)

    let filename = "recording_\(Int(Date().timeIntervalSince1970)).m4a"
    let destURL = debugDir.appendingPathComponent(filename)

    do {
      try FileManager.default.copyItem(at: sourceURL, to: destURL)
      return destURL
    } catch {
      debugLog("Failed to save debug audio: \(error)")
      return nil
    }
  }

  // MARK: - Menu actions

  @objc func copyRecentTranscription(_ sender: NSMenuItem) {
    guard let text = sender.representedObject as? String else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)

    showSuccessStatus("Copied", hideAfter: 1)
    showFoxfire(.success, hideAfter: 1)
  }

  @objc func setPosition(_ sender: NSMenuItem) {
    guard let position = sender.representedObject as? StatusWindowPosition else { return }
    SettingsManager.shared.savePosition(position)
    rebuildMenu()
  }

  @objc func setTranscriptionModel(_ sender: NSMenuItem) {
    guard let model = sender.representedObject as? TranscriptionModel else { return }
    SettingsManager.shared.saveTranscriptionModel(model)
    rebuildMenu()
  }

  @objc func setAnimationStyle(_ sender: NSMenuItem) {
    guard let style = sender.representedObject as? RecordingAnimationStyle else { return }
    SettingsManager.shared.saveAnimationStyle(style)
    statusWindow?.viewModel.animationStyle = style
    if let recordingStartTime {
      if style == .foxfire {
        statusWindow?.hide()
        showFoxfire(.listening)
      } else {
        foxfireWindow?.hide()
        showRecordingStatus(startTime: recordingStartTime)
      }
    } else if style != .foxfire {
      foxfireWindow?.hide()
    } else {
      statusWindow?.hide()
    }
    rebuildMenu()
  }

  @objc func setIndicatorSize(_ sender: NSMenuItem) {
    guard let size = sender.representedObject as? IndicatorSize else { return }
    SettingsManager.shared.saveIndicatorSize(size)
    statusWindow?.viewModel.indicatorSize = size
    rebuildMenu()
  }

  private var isFoxfireStyle: Bool {
    SettingsManager.shared.getAnimationStyle() == .foxfire
  }

  private func showRecordingStatus(startTime: Date) {
    guard !isFoxfireStyle else {
      statusWindow?.hide()
      return
    }
    statusWindow?.setCancelHandler { [weak self] in
      self?.cancelRecording()
    }
    statusWindow?.showRecording(startTime: startTime)
  }

  private func showTranscribingStatus() {
    guard !isFoxfireStyle else {
      statusWindow?.hide()
      return
    }
    statusWindow?.showTranscribing()
  }

  private func showSuccessStatus(_ message: String, hideAfter delay: TimeInterval) {
    guard !isFoxfireStyle else {
      statusWindow?.hide()
      return
    }
    statusWindow?.showSuccess(message)
    statusWindow?.hide(after: delay)
  }

  /// Errors always show the pill — even over Foxfire, whose red tint alone
  /// can't tell the user what went wrong. Show Foxfire first; the pill's
  /// order-front then puts the text above the veil.
  private func showErrorStatus(_ message: String, hideAfter delay: TimeInterval) {
    statusWindow?.showError(message)
    statusWindow?.hide(after: delay)
  }

  private func showFoxfire(_ phase: IndicatorPhase, hideAfter delay: TimeInterval? = nil) {
    guard SettingsManager.shared.getAnimationStyle() == .foxfire else {
      foxfireWindow?.hide()
      return
    }
    foxfireWindow?.show(phase: phase)
    if let delay {
      foxfireWindow?.hide(after: delay)
    }
  }

  @objc func openSettings() {
    settingsWindow?.show()
  }

  @objc func openHistory() {
    historyWindow?.show()
  }

  @objc func showAbout() {
    let alert = NSAlert()
    alert.messageText = "vox"
    alert.informativeText = """
      A simple audio transcription app.

      Version 1.0
      Powered by OpenAI Whisper API

      Shortcuts:
      Start recording: ⌘⇧R
      Accept (transcribe): Enter
      Cancel: Esc
      """
    alert.alertStyle = .informational
    alert.addButton(withTitle: "OK")
    alert.runModal()
  }

  @objc func quitApp() {
    NSApp.terminate(nil)
  }

  private func showWelcome() {
    let alert = NSAlert()
    alert.messageText = "Welcome to vox!"
    alert.informativeText = """
      To get started, add your OpenAI API key in Settings.

      You can get one from platform.openai.com
      """
    alert.alertStyle = .informational
    alert.addButton(withTitle: "Open Settings")
    alert.addButton(withTitle: "Later")

    if alert.runModal() == .alertFirstButtonReturn {
      openSettings()
    }
  }

  // MARK: - Cleanup

  func applicationWillTerminate(_ notification: Notification) {
    if let hotKeyRef = hotKeyRef {
      UnregisterEventHotKey(hotKeyRef)
    }
    unregisterRecordingHotKeys()
    cleanupRecording()
  }
}
