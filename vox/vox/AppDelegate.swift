import AVFoundation
import Carbon.HIToolbox
import Cocoa

/// Puts vox together: the dictation flow, its windows, the menu and the shortcut. What a
/// dictation looks and sounds like is up to `DictationPresenter`.
///
/// Menu construction lives in AppDelegate+Menu.swift and Carbon hotkey plumbing
/// in AppDelegate+Hotkeys.swift; the members they use are intentionally not
/// `private`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  var statusItem: NSStatusItem?
  lazy var controls = MenuPanel()
  lazy var statusWindow = StatusWindowController()
  private lazy var ambientWindow = AuroraWindowController()
  lazy var settingsModel = SettingsModel(
    hooks: SettingsModel.Hooks(
      styleDidChange: { [weak self] in self?.styleDidChange() },
      claimShortcut: { [weak self] in self?.registerRecordHotKey() ?? false },
      releaseShortcut: { [weak self] in self?.suspendRecordHotKey() },
      claimSizeShortcut: { [weak self] in self?.sizeHotKey.claim($0) ?? false },
      releaseSizeShortcut: { [weak self] in self?.sizeHotKey.beginCapture() },
      cancelSizeCapture: { [weak self] in self?.sizeHotKey.cancelCapture($0) }))
  private lazy var settingsWindow = SettingsWindowController(model: self.settingsModel)
  private lazy var welcomeWindow = WelcomeWindowController(settings: self.settingsModel)
  private lazy var historyWindow = HistoryWindowController()
  private lazy var icon = StatusIconController(button: statusItem?.button) { [weak self] in
    self?.flow.isTranscribing == true ? .transcribing : .idle
  }
  lazy var presenter = DictationPresenter(
    flow: flow, floating: statusWindow, ambient: ambientWindow, icon: icon,
    isAmbientStyle: {
      let settings = SettingsManager.shared
      return settings.getAnimationStyle().usesAmbientWindow(at: settings.getIndicatorSize())
    },
    play: { SoundFeedback.shared.play($0) },
    deliver: { [weak self] in self?.deliver($0, isNewest: $1) ?? "" })

  let recordings = PendingRecordingStore.shared
  lazy var flow = DictationFlow(
    transcriber: TranscriptionService {
      let settings = SettingsManager.shared
      return TranscriptionService.Options(
        apiKey: settings.getAPIKey(), language: settings.getLanguagePreference(),
        vocabulary: settings.getVocabulary())
    })
  private let inserter = TextInserter()
  private var terminationSignal: DispatchSourceSignal?
  private var activity: NSObjectProtocol?

  /// Turns presses and releases of the shortcut into tap-vs-hold decisions.
  var gesture = HotkeyGestureArbiter()
  var recordHotKeyRef: EventHotKeyRef?
  var escHotKeyRef: EventHotKeyRef?
  var enterHotKeyRef: EventHotKeyRef?
  lazy var sizeHotKey = SizeHotKey { [weak self] in self?.registerSizeShortcut($0) }

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    EventLog.shared.note("launch", ["version": AppInfo.version])
    quitProperlyWhenKilled()

    recordings.adoptOrphans()
    flow.onEvent = { [weak self] in self?.handle($0) }
    flow.onLevel = { [weak self] level in
      self?.statusWindow.appendSample(level)
      self?.ambientWindow.update(level: level)
      self?.icon.note(level: level)
      if self?.controls.isVisible == true { self?.controls.state.meter.level = level }
    }

    setupMenuBar()
    setupHotKeys()
    statusWindow.onPlacementChange = { [weak self] in self?.settingsModel.position = .custom }
    statusWindow.prepare()

    SettingsManager.shared.getAnimationStyle().prepare()
    // Reading the key can put up a dialog that holds everything until it is answered.
    // The menu-bar icon should be there by then.
    DispatchQueue.main.async { self.settlePermissions() }
  }

  /// macOS may ask whether vox can read its key and use the mic, for example after an
  /// update. It should ask now, and not in the middle of a sentence.
  private func settlePermissions() {
    let settings = SettingsManager.shared
    let key = settings.lookUpAPIKey()
    if !settings.hasFinishedOnboarding() {
      guard key != .missing else {
        welcomeWindow.show()
        return
      }
      // Whoever has a key has used vox before and needs no introduction.
      settings.markOnboardingFinished()
    }
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
      AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }
  }

  /// `make install` ends the running vox with SIGTERM, which stops a process on the
  /// spot. Quitting instead closes a recording in progress, so that it isn't lost.
  private func quitProperlyWhenKilled() {
    signal(SIGTERM, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    source.setEventHandler { NSApp.terminate(nil) }
    source.resume()
    terminationSignal = source
  }

  /// Opening vox while it runs, from Finder or Spotlight, should show that it is there.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows { openSettings() }
    return false
  }

  func applicationWillTerminate(_ notification: Notification) {
    unregisterAllHotKeys()
    flow.closeForQuit()
    recordings.purgeDiscarded()
    TranscriptionHistory.shared.flush()
  }

  // MARK: - Dictating

  @objc func startRecording() {
    switch SettingsManager.shared.lookUpAPIKey() {
    case .found:
      if isMicrophoneBlocked {
        gesture.recordingDidEnd()
        presenter.showError(
          "macOS blocks the microphone for vox", detail: "Turn vox on in System Settings", for: 5)
        SystemSettings.open(.microphone)
      } else {
        flow.start()
      }
    case .missing:
      // The press that led here must not be read as part of a later recording.
      gesture.recordingDidEnd()
      settingsWindow.show(.transcription)
    case .blocked:
      gesture.recordingDidEnd()
      presenter.showError(
        "macOS didn’t let vox read your API key", detail: "Choose Always Allow when it asks", for: 5)
    }
  }

  private var isMicrophoneBlocked: Bool {
    let status = AVCaptureDevice.authorizationStatus(for: .audio)
    return status == .denied || status == .restricted
  }

  @objc func stopRecording() { flow.stop() }
  @objc func cancelRecording() { flow.cancel() }
  @objc func cancelTranscription() { flow.cancelTranscription() }
  @objc func undoCancel() { flow.undoCancel() }
  @objc func transcribeLastAgain() { flow.transcribeLastAgain() }

  @objc func retryRecording(_ sender: NSMenuItem) {
    guard let recording = sender.representedObject as? PendingRecording else { return }
    flow.retry(recording)
  }

  /// The menu lists the newest ones. The files can be played in any audio app.
  @objc func showSavedRecordings() {
    NSWorkspace.shared.activateFileViewerSelecting(recordings.all().map(\.url))
  }

  private func handle(_ event: DictationEvent) {
    presenter.show(event)
    switch event {
    case .listening:
      // Can end the recording.
      settleGesture()
    case .transcribing:
      gesture.recordingDidEnd()
    case .ended:
      if !flow.isRecording { gesture.recordingDidEnd() }
    case .waking, .notice:
      break
    }
    updateFlowHotKeys()
    updateActivity()
    if controls.isVisible { refreshControls() }
  }

  /// Keeps macOS from slowing vox down or going to sleep while it holds words that
  /// aren't text yet.
  private func updateActivity() {
    let isBusy = flow.isRecording || flow.isTranscribing
    if isBusy, activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Dictation")
    } else if !isBusy, let running = activity {
      ProcessInfo.processInfo.endActivity(running)
      activity = nil
    }
  }

  /// Puts the text where the user wants it and says where that was.
  private func deliver(_ text: String, isNewest: Bool) -> String {
    welcomeWindow.note(text: text)
    guard isNewest else { return "Saved to History" }
    if SettingsManager.shared.getInsertAtCursor(), TextInserter.isAllowed {
      // Give the document keyboard focus before sending the paste.
      if controls.isVisible { controls.close() }
      if inserter.insert(text) { return "Inserted" }
    }
    inserter.copy(text)
    return "Copied"
  }

  // MARK: - Menu actions

  @objc func copyRecentTranscription(_ sender: NSMenuItem) {
    guard let text = sender.representedObject as? String else { return }
    copyRecent(text)
  }

  func copyRecent(_ text: String) {
    inserter.copy(text)
    guard !flow.isRecording, !flow.isTranscribing else { return }
    presenter.showSuccess("Copied", detail: DictationPresenter.preview(of: text))
  }

  @objc func setPosition(_ sender: NSMenuItem) {
    guard let position = sender.representedObject as? StatusWindowPosition else { return }
    settingsModel.position = position
  }

  @objc func setAnimationStyle(_ sender: NSMenuItem) {
    guard let style = sender.representedObject as? RecordingAnimationStyle else { return }
    settingsModel.style = style
  }

  @objc func setIndicatorSize(_ sender: NSMenuItem) {
    guard let size = sender.representedObject as? IndicatorSize else { return }
    settingsModel.size = size
  }

  /// Moves a dictation in progress over to the newly chosen style, size and position.
  func styleDidChange() {
    statusWindow.readSettings()
    SettingsManager.shared.getAnimationStyle().prepare()
    presenter.styleDidChange()
  }

  @objc func openSettings() { settingsWindow.show() }
  @objc func openHistory() { historyWindow.show() }
  @objc func quitApp() { NSApp.terminate(nil) }

  @objc func showAbout() { settingsWindow.show(.about) }
}

/// Facts about this build.
enum AppInfo {
  static var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
  }
}
