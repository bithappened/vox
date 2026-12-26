import AppKit
import Carbon.HIToolbox
import XCTest

@testable import vox

@MainActor
final class IndicatorControlTests: XCTestCase {
  private var sandbox: Sandbox!

  override func setUp() async throws { sandbox = Sandbox() }
  override func tearDown() async throws { sandbox.remove() }

  private func settings() -> SettingsManager {
    SettingsManager(defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore())
  }

  func testEverySizeAndStyleRoundTripsAcrossLaunches() {
    for style in RecordingAnimationStyle.allCases {
      for size in IndicatorSize.allCases where size != .fullScreen {
        let model = SettingsModel(settings: settings())
        model.style = style
        model.size = size
        model.toggleSize()
        XCTAssertEqual(model.size, .fullScreen)
        let next = SettingsModel(settings: settings())
        XCTAssertEqual(next.size, .fullScreen)
        XCTAssertEqual(next.style, style)
        next.toggleSize()
        XCTAssertEqual(next.size, size)
        XCTAssertEqual(settings().getIndicatorSize(), size)
        XCTAssertEqual(settings().getAnimationStyle(), style)
      }
    }
  }

  func testFullScreenUsesMediumUntilTheUserChoosesAnotherSize() {
    let model = SettingsModel(settings: settings())
    model.style = .aurora
    XCTAssertEqual(model.size, .fullScreen)
    model.toggleSize()
    XCTAssertEqual(model.size, .medium)
    model.size = .large
    model.toggleSize()
    model.style = .toonTotti
    model.size = .extraLarge
    model.toggleSize()
    model.style = .aurora
    model.toggleSize()
    XCTAssertEqual(model.size, .extraLarge)
  }

  func testExistingFullScreenKeepsTheOpenViewOnlyOnFirstUpgrade() {
    sandbox.defaults.set("matrix", forKey: "vox_recording_animation_style")
    sandbox.defaults.set("full_screen", forKey: "vox_recording_indicator_size")
    let model = SettingsModel(settings: settings())
    XCTAssertEqual(model.style, .matrixRain)
    model.selectFamily(.emergence)
    XCTAssertEqual(model.style, .emergenceNetwork)
    model.style = .emergence
    let again = SettingsModel(settings: settings())
    XCTAssertEqual(again.style, .emergence)
    again.selectFamily(.matrix)
    XCTAssertEqual(again.style, .matrixRain)
  }

  func testOldCornerKeepsTheOrbAndEachFamilyRemembersItsOwnChoice() {
    sandbox.defaults.set("emergence", forKey: "vox_recording_animation_style")
    let model = SettingsModel(settings: settings())
    XCTAssertEqual(model.style, .emergence)
    model.style = .matrixRain
    model.selectFamily(.emergence)
    XCTAssertEqual(model.style, .emergence)
    model.style = .emergenceNetwork
    model.selectFamily(.matrix)
    XCTAssertEqual(model.style, .matrixRain)
    model.toggleSize()
    XCTAssertTrue(model.style.fillsDisplay(at: model.size))
    model.style = .matrix
    XCTAssertFalse(model.style.fillsDisplay(at: model.size))
    model.selectFamily(.emergence)
    XCTAssertEqual(model.style, .emergenceNetwork)
  }

  func testOnlyTheTemporaryShortcutMayUseAShiftedLetter() {
    let model = SettingsModel(settings: settings())
    XCTAssertEqual(model.sizeShortcut, Shortcut(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(shiftKey)))
    XCTAssertTrue(model.sizeShortcut.isUsableForSize)
    XCTAssertFalse(model.sizeShortcut.isUsable)
    XCTAssertFalse(model.finishShortcutCapture(.toggleSize))
    XCTAssertFalse(model.finishSizeShortcutCapture(.standard))
    XCTAssertFalse(model.finishSizeShortcutCapture(Shortcut(keyCode: UInt32(kVK_ANSI_F), modifiers: 0)))
    let other = Shortcut(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(controlKey | shiftKey))
    XCTAssertTrue(model.finishSizeShortcutCapture(other))
    XCTAssertFalse(model.finishShortcutCapture(other))
    XCTAssertEqual(settings().getSizeShortcut(), other)
    let blocked = SettingsModel(settings: settings(), hooks: .init(claimSizeShortcut: { _ in false }))
    XCTAssertFalse(blocked.finishSizeShortcutCapture(.toggleSize))
    XCTAssertNotNil(blocked.sizeShortcutProblem)
    XCTAssertEqual(settings().getSizeShortcut(), other)
  }

  func testSizeKeyDoesNotRepeatOrOutliveDictation() {
    var registrations = 0
    let key = SizeHotKey { _ in
      registrations += 1
      return { registrations -= 1 }
    }
    XCTAssertTrue(key.claim(.toggleSize))
    XCTAssertEqual(registrations, 0)
    XCTAssertFalse(key.shouldToggle(isPress: true))
    for _ in 0..<3 { key.update(busy: true, shortcut: .toggleSize) }
    XCTAssertEqual(registrations, 1)
    XCTAssertTrue(key.shouldToggle(isPress: true))
    XCTAssertFalse(key.shouldToggle(isPress: true))
    XCTAssertFalse(key.shouldToggle(isPress: false))
    XCTAssertTrue(key.shouldToggle(isPress: true))
    key.beginCapture()
    key.update(busy: true, shortcut: .toggleSize)
    XCTAssertEqual(registrations, 0)
    key.cancelCapture(.toggleSize)
    XCTAssertEqual(registrations, 1)
    XCTAssertTrue(key.shouldToggle(isPress: true))
    key.update(busy: false, shortcut: .toggleSize)
    XCTAssertEqual(registrations, 0)
    XCTAssertFalse(key.shouldToggle(isPress: true))
    key.update(busy: true, shortcut: .toggleSize)
    XCTAssertTrue(key.shouldToggle(isPress: true))
    key.release()
    XCTAssertEqual(registrations, 0)
  }

  func testDropKeepsTheArtworkCenteredWhenItsSizeAndScreenChange() throws {
    let area = CGRect(x: -1800, y: 20, width: 1800, height: 1000)
    let placement = IndicatorPlacement(center: CGPoint(x: -1200, y: 420), visibleFrame: area, display: 12)
    let model = SettingsModel(settings: settings())
    XCTAssertFalse(model.positions.contains(.custom))
    model.settings.savePlacement(placement)
    let next = SettingsModel(settings: settings())
    XCTAssertEqual(next.position, .custom)
    XCTAssertTrue(next.positions.contains(.custom))
    let smaller = CGRect(x: 0, y: 0, width: 1200, height: 900)
    for style in RecordingAnimationStyle.allCases {
      next.style = style
      next.size = .large
      let stage = StageLayout(style: style, size: .large, position: next.position)
      let saved = try XCTUnwrap(next.settings.placement)
      let origin = saved.origin(in: smaller, stage: stage)
      XCTAssertEqual(origin.x + stage.figure.midX, 400, accuracy: 0.01)
      XCTAssertEqual(origin.y + stage.size.height - stage.figure.midY, 360, accuracy: 0.01)
      XCTAssertEqual(next.position, .custom)
    }
    next.position = .center
    XCTAssertEqual(settings().getPosition(), .center)
    XCTAssertEqual(settings().placement, placement)
    let far = IndicatorPlacement(center: .init(x: -3200, y: 4000), visibleFrame: area, display: 12)
    let stage = StageLayout(style: .matrixRain, size: .extraLarge, position: .custom)
    let origin = far.origin(in: area, stage: stage)
    XCTAssertGreaterThanOrEqual(origin.x + stage.figure.minX, area.minX)
    XCTAssertLessThanOrEqual(origin.y + stage.size.height, area.maxY)
  }

  func testMenuKeysOnlyCopyTheChosenEntryAndClosingClearsTheList() throws {
    _ = NSApplication.shared
    let panel = MenuPanel()
    let entries = ["one", "two"].map { TranscriptionEntry(text: $0, language: "en") }
    panel.state.update(recording: false, since: nil, transcribing: false,
                       recent: entries, pending: [], last: nil, discarded: nil)
    var copies: [String] = []
    panel.setUpContent(settings: SettingsModel(settings: settings())) { action in
      if case .copy(let text) = action { copies.append(text) }
    }
    let event = try XCTUnwrap(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 1, windowNumber: panel.windowNumber,
      context: nil, characters: "2", charactersIgnoringModifiers: "2", isARepeat: false, keyCode: UInt16(kVK_ANSI_2)))
    XCTAssertTrue(panel.performKeyEquivalent(with: event))
    XCTAssertEqual(copies, ["two"])
    panel.state.choosingStyle = true
    panel.cancelOperation(nil)
    XCTAssertFalse(panel.state.choosingStyle)
    XCTAssertEqual(panel.state.recent, entries)
    panel.cancelOperation(nil)
    XCTAssertTrue(panel.state.recent.isEmpty)
  }

  func testMacAcceptsShiftFAndReleasesIt() throws {
    guard ProcessInfo.processInfo.environment["VOX_TEST_CONTROLS"] != nil else {
      throw XCTSkip("set VOX_TEST_CONTROLS to check the temporary shortcut with Carbon")
    }
    _ = NSApplication.shared
    let delegate = AppDelegate()
    let key = delegate.sizeHotKey
    defer { key.release() }
    XCTAssertTrue(key.update(busy: true, shortcut: .toggleSize))
    XCTAssertTrue(key.registered)
    key.update(busy: false, shortcut: .toggleSize)
    XCTAssertFalse(key.registered)
    XCTAssertTrue(key.claim(.toggleSize))
    XCTAssertFalse(key.registered)
  }

  func testDragTheRunningPanelAndToggleDuringTranscription() throws {
    guard ProcessInfo.processInfo.environment["VOX_TEST_CONTROLS"] != nil else {
      throw XCTSkip("set VOX_TEST_CONTROLS to move the indicator behind the desktop")
    }
    NSApplication.shared.setActivationPolicy(.prohibited)
    let store = settings()
    let controller = StatusWindowController(settings: store)
    let model = SettingsModel(settings: store, hooks: .init(styleDidChange: controller.readSettings))
    controller.onPlacementChange = { model.position = .custom }
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    controller.prepare()
    let panel = try XCTUnwrap(NSApp.windows.first { !before.contains(ObjectIdentifier($0)) } as? IndicatorPanel)
    defer { panel.orderOut(nil) }
    let area = try XCTUnwrap(NSScreen.main).visibleFrame
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    let began = Date()
    func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.32)) }
    controller.showRecording(startTime: began)
    wait()
    XCTAssertFalse(panel.ignoresMouseEvents)
    func center() -> CGPoint {
      let stage = StageLayout(style: model.style, size: model.size, position: controller.viewModel.layoutPosition)
      return CGPoint(x: panel.frame.minX + stage.figure.midX, y: panel.frame.maxY - stage.figure.midY)
    }
    func send(_ kind: NSEvent.EventType, at point: CGPoint) throws {
      panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
        with: kind, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: 1,
        windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)))
    }
    let destination = CGPoint(x: area.midX - 56, y: area.midY + 32)
    try send(.leftMouseDown, at: center())
    try send(.leftMouseDragged, at: destination)
    try send(.leftMouseUp, at: destination)
    wait()
    XCTAssertEqual(model.position, .custom)
    XCTAssertEqual(settings().getPosition(), .custom)
    XCTAssertFalse(panel.isKeyWindow)
    model.style = .matrixRain
    model.size = .large
    wait()
    XCTAssertEqual(center().x, destination.x, accuracy: 1)
    XCTAssertEqual(center().y, destination.y, accuracy: 1)
    model.toggleSize()
    wait()
    XCTAssertTrue(panel.ignoresMouseEvents)
    XCTAssertEqual(controller.viewModel.state, .recording(startTime: began))
    controller.showTranscribing()
    model.style = .emergence
    model.toggleSize()
    wait()
    XCTAssertFalse(panel.ignoresMouseEvents)
    XCTAssertEqual(model.size, .large)
    XCTAssertEqual(center().x, destination.x, accuracy: 1)
    XCTAssertEqual(center().y, destination.y, accuracy: 1)
    XCTAssertEqual(controller.viewModel.state, .transcribing)
  }
}
