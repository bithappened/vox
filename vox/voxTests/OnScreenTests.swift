import AppKit
import SwiftUI
import XCTest

@testable import vox

/// Plays a dictation in the real floating window, on the real screen, and saves
/// pictures of that window. Offscreen renders can't show how the window server
/// blends it with the desktop. Runs only when VOX_ON_SCREEN_DIR is set:
///
///   VOX_ON_SCREEN_DIR=/tmp/vox VOX_STYLE=black_hole VOX_SIZE=full_screen \
///     swift test --filter OnScreenTests
@MainActor
final class OnScreenTests: XCTestCase {
  /// One of the windows that `testFilmEveryStyle` films.
  private struct FilmScene {
    let style: RecordingAnimationStyle
    let size: IndicatorSize
    let page: URL?

    var name: String {
      let place = page?.deletingPathExtension().lastPathComponent
      return [style.rawValue, size.rawValue, place].compactMap { $0 }.joined(separator: "-")
    }
  }

  func testPlayDictation() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let path = environment["VOX_ON_SCREEN_DIR"] else {
      throw XCTSkip("set VOX_ON_SCREEN_DIR to play a dictation on screen")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let style = RecordingAnimationStyle(rawValue: environment["VOX_STYLE"] ?? "") ?? .blackHole
    let size = IndicatorSize(rawValue: environment["VOX_SIZE"] ?? "") ?? .medium

    NSApplication.shared.setActivationPolicy(.accessory)
    let controller = StatusWindowController()
    controller.prepare()
    controller.showWaking()
    controller.viewModel.animationStyle = style
    controller.viewModel.indicatorSize = size

    let began = Date()
    var slowestTurn: TimeInterval = 0
    func run(until end: TimeInterval, _ each: (TimeInterval) -> Void = { _ in }) {
      while Date().timeIntervalSince(began) < end {
        let turn = Date()
        each(Date().timeIntervalSince(began))
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60))
        slowestTurn = max(slowestTurn, Date().timeIntervalSince(turn))
      }
    }
    func shoot(_ name: String) throws {
      let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.level == .statusBar })
      try Self.capture(window, to: folder.appendingPathComponent("\(style.rawValue)-\(name).png"))
    }
    func speak(_ time: TimeInterval) { controller.appendSample(DemoDictation.voice(at: time + 0.6)) }

    run(until: 0.15)
    controller.showRecording(startTime: Date())
    run(until: 1.7, speak)
    try shoot("recording")
    controller.showTranscribing()
    run(until: Date().timeIntervalSince(began) + 0.8)
    try shoot("transcribing")
    controller.showSuccess("Copied", detail: "42 words")
    run(until: Date().timeIntervalSince(began) + 0.25)
    try shoot("success")
    controller.hide(after: 0.5)
    run(until: Date().timeIntervalSince(began) + 1.6)
    XCTAssertFalse(NSApp.windows.contains { $0.isVisible && $0.level == .statusBar }, "still on screen")
    print(String(format: "SLOWEST TURN %.0f ms", slowestTurn * 1000))
  }

  /// Plays dictations the way the app does: the style comes from the settings, and the
  /// window is made at launch and reused. Each figure has to be there every time, also
  /// the second time and right after another style. Stays behind the wallpaper.
  ///
  ///   VOX_SHOW_DIR=/tmp/vox VOX_STYLES=black_hole,black_hole,tiny_robot \
  ///     swift test --filter testEveryDictationShowsItsFigure
  func testEveryDictationShowsItsFigure() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let path = environment["VOX_SHOW_DIR"] else {
      throw XCTSkip("set VOX_SHOW_DIR to play dictations and photograph them")
    }
    let styles = (environment["VOX_STYLES"] ?? "black_hole,black_hole,tiny_robot,black_hole")
      .split(separator: ",").compactMap { RecordingAnimationStyle(rawValue: String($0)) }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let sandbox = Sandbox()
    defer { sandbox.remove() }
    let settings = SettingsManager(defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore())
    settings.saveAnimationStyle(try XCTUnwrap(styles.first))
    let size = environment["VOX_SIZE"].flatMap(IndicatorSize.init(rawValue:)) ?? .medium

    NSApplication.shared.setActivationPolicy(.accessory)
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    let controller = StatusWindowController(settings: settings)
    controller.prepare()
    let window = try XCTUnwrap(NSApp.windows.first { !before.contains(ObjectIdentifier($0)) })
    window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    func wait(_ duration: TimeInterval, speaking: Bool = false) {
      let began = Date()
      while Date().timeIntervalSince(began) < duration {
        if speaking { controller.appendSample(DemoDictation.voice(at: Date().timeIntervalSince(began) + 0.6)) }
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 30))
      }
    }
    wait(0.5)

    for (index, style) in styles.enumerated() {
      settings.saveAnimationStyle(style)
      settings.saveIndicatorSize(size)
      controller.showWaking()
      wait(0.1)
      controller.showRecording(startTime: Date())
      wait(1.4, speaking: true)
      let file = folder.appendingPathComponent("\(index + 1)-\(style.rawValue).png")
      try Self.capture(window, to: file)
      let layout = StageLayout(style: style, size: size, position: .topRight)
      if style.fillsDisplay(at: size) {
        let screen = try XCTUnwrap(NSScreen.main)
        XCTAssertEqual(window.frame, screen.frame)
        XCTAssertTrue(window.ignoresMouseEvents)
        XCTAssertFalse(window.isKeyWindow)
      }
      let painted = try Self.paintedShare(of: file, in: layout.figure, of: layout.size)
      print(String(format: "%d %@: %.1f%% painted", index + 1, style.rawValue, painted * 100))
      let required = style.fillsDisplay(at: size) ? 0.99 : (style.usesPanel ? 0.95 : 0.002)
      XCTAssertGreaterThan(painted, required, "dictation \(index + 1): \(style) is missing")
      controller.showTranscribing()
      wait(0.2)
      controller.showSuccess("Copied", detail: "And this is how it starts…")
      controller.hide(after: 0.1)
      wait(0.9)
      XCTAssertFalse(window.isVisible)
    }
    window.close()
  }

  /// How much of an area in a picture of a window has something in it.
  private static func paintedShare(of file: URL, in area: CGRect, of size: CGSize) throws -> Double {
    let image = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: file)))
    let scale = CGFloat(image.pixelsWide) / size.width
    var painted = 0, all = 0
    for column in stride(from: area.minX, to: area.maxX, by: 2) {
      for row in stride(from: area.minY, to: area.maxY, by: 2) {
        all += 1
        let color = image.colorAt(x: Int(column * scale), y: Int(row * scale))
        if (color?.alphaComponent ?? 0) > 0.25 { painted += 1 }
      }
    }
    return Double(painted) / Double(max(1, all))
  }

  /// Opens the Settings, Welcome and History windows with made-up contents and saves a
  /// picture of each page. They stay behind the wallpaper and never take the keyboard, so
  /// their controls look the way they do in an inactive window. VOX_ACTIVE brings them to
  /// the front instead.
  func testShowSettings() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let path = environment["VOX_ON_SCREEN_DIR"] else {
      throw XCTSkip("set VOX_ON_SCREEN_DIR to open the windows on screen")
    }
    let isActive = environment["VOX_ACTIVE"] != nil
    func settle(_ window: NSWindow?, for duration: TimeInterval) {
      if !isActive { window?.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1) }
      RunLoop.main.run(until: Date().addingTimeInterval(duration))
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let sandbox = Sandbox()
    defer { sandbox.remove() }
    let settings = SettingsManager(
      defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore(initial: "sk-test-0123456789abcdef"))
    let style = environment["VOX_STYLE"].flatMap(RecordingAnimationStyle.init(rawValue:))
    settings.saveAnimationStyle(style ?? .tinyRobot)
    if let raw = environment["VOX_SIZE"], let size = IndicatorSize(rawValue: raw) {
      settings.saveIndicatorSize(size)
    }
    settings.saveVocabulary(["Kubernetes", "SwiftUI", "Anaïs", "Grafana", "pgvector"])

    // An app that may not become active can't take the keyboard from anyone.
    NSApplication.shared.setActivationPolicy(isActive ? .accessory : .prohibited)
    let controller = SettingsWindowController(
      model: SettingsModel(settings: settings, checkKey: { _ in .accepted }))
    // VOX_PANES=indicator,history shows only these.
    let wanted = environment["VOX_PANES"]?.split(separator: ",").map(String.init)
    for pane in SettingsPane.allCases where wanted?.contains(pane.rawValue) ?? true {
      controller.show(pane)
      settle(controller.window, for: pane == .indicator ? 2.6 : 0.7)
      try Self.capture(
        try XCTUnwrap(controller.window), to: folder.appendingPathComponent("settings-\(pane.rawValue).png"))
    }
    controller.window?.close()

    if wanted?.contains("welcome") ?? true {
      let welcome = WelcomeWindowController(
        settings: SettingsModel(
          settings: SettingsManager(defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore()),
          checkKey: { _ in .accepted }))
      welcome.show()
      settle(welcome.window, for: 1.6)
      try Self.capture(try XCTUnwrap(welcome.window), to: folder.appendingPathComponent("welcome.png"))
      welcome.window?.close()
    }
    guard wanted?.contains("history") ?? true else { return }

    let history = TranscriptionHistory(defaults: sandbox.defaults, directory: sandbox.directory, log: sandbox.log)
    let hours: [(Double, String)] = [
      (220, "Remind me to send the invoice on Monday."),
      (51, "The search should ignore accents, so that typing Anais finds Anaïs, and it should not care about the order of the words."),
      (27, "Could you move the review to Thursday afternoon? Anaïs is out until then and I would rather have everyone there."),
      (3, "Let’s ship the smaller change first and measure it for a week before we decide about the rest."),
      (0.4, "Draft a short reply that says we like the proposal, the budget works, and the only open question is who owns the rollout after launch. Then add that we can start in the second week of January if they confirm by Friday, and that I am happy to join a call before then. If they ask about the price, say that it stays the same for the first year and that we talk again in the autumn. Also mention that Anaïs will be their contact while I am away, and that she knows the project as well as I do.")
    ]
    for (age, text) in (0..<40).map({ (Double(260 + $0 * 9), hours[$0 % 4].1) }).reversed() + hours {
      history.addEntry(text: text, language: "en", duration: Double(text.count) / 14, timestamp: Date(timeIntervalSinceNow: -age * 3600))
    }
    let historyWindow = HistoryWindowController(history: history)
    historyWindow.show()
    settle(historyWindow.window, for: 0.8)
    try Self.capture(try XCTUnwrap(historyWindow.window), to: folder.appendingPathComponent("history.png"))
    historyWindow.window?.close()
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
  }

  /// Plays a dictation in every style at once, in windows behind the wallpaper where
  /// nobody sees them, and photographs each phase. Unlike `RenderQATests`, which draws
  /// the layers' final values, this shows running animations as they look.
  ///
  /// VOX_STYLE and VOX_SIZE choose what to film, VOX_PAGE names pictures of pages to lay
  /// behind the windows. Each takes several values with commas between them.
  ///
  ///   VOX_FILM_DIR=/tmp/vox VOX_SIZE=medium,full_screen swift test --filter testFilmEveryStyle
  func testFilmEveryStyle() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let path = environment["VOX_FILM_DIR"] else { throw XCTSkip("set VOX_FILM_DIR to film the styles") }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func values(_ name: String) -> [String] {
      environment[name]?.split(separator: ",").map(String.init) ?? []
    }
    let sizes = values("VOX_SIZE").compactMap(IndicatorSize.init)
    let styles = values("VOX_STYLE").compactMap(RecordingAnimationStyle.init)
    let pages = values("VOX_PAGE").map(URL.init(fileURLWithPath:))

    NSApplication.shared.setActivationPolicy(.accessory)
    let below = Int(CGWindowLevelForKey(.desktopWindow))
    var scenes: [FilmScene] = []
    for style in styles.isEmpty ? RecordingAnimationStyle.allCases.filter(\.isCharacter) : styles {
      for size in sizes.isEmpty ? [.medium] : sizes {
        for page in pages.isEmpty ? [nil] : pages.map(Optional.some) {
          scenes.append(FilmScene(style: style, size: size, page: page))
        }
      }
    }
    var backdrops: [NSWindow] = []
    let actors = scenes.map { scene in
      let model = StatusViewModel()
      (model.animationStyle, model.indicatorSize) = (scene.style, scene.size)
      model.state = .recording(startTime: Date())
      let host = NSHostingView(rootView: CompactStatusView(viewModel: model))
      let frame = NSRect(origin: NSPoint(x: 40, y: 40), size: host.fittingSize)
      if let picture = scene.page.flatMap({ NSImage(contentsOf: $0) }) {
        let backdrop = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.level = NSWindow.Level(rawValue: below - 2)
        backdrop.isReleasedWhenClosed = false
        let page = NSImageView(image: picture)
        page.imageScaling = .scaleAxesIndependently
        backdrop.contentView = page
        backdrop.orderFrontRegardless()
        backdrops.append(backdrop)
      }
      let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.level = NSWindow.Level(rawValue: below - 1)
      window.isReleasedWhenClosed = false
      window.isOpaque = false
      window.backgroundColor = .clear
      window.contentView = host
      window.orderFrontRegardless()
      return (name: scene.name, model: model, window: window)
    }
    defer { (actors.map(\.window) + backdrops).forEach { $0.close() } }

    func play(_ name: String, _ state: StatusState?, for duration: TimeInterval) throws {
      if let state { actors.forEach { $0.model.state = state } }
      let began = Date()
      while Date().timeIntervalSince(began) < duration {
        let level = DemoDictation.voice(at: Date().timeIntervalSince(began) + 0.6)
        if state == nil { actors.forEach { $0.model.level = level } }
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 30))
      }
      for (index, actor) in actors.enumerated() {
        let file = folder.appendingPathComponent("\(actor.name)-\(name).png")
        if let camera = environment["VOX_CAMERA"], !backdrops.isEmpty {
          // Photographs several windows together, as they blend on screen.
          try Self.run(camera, [file.path, "\(backdrops[index].windowNumber)", "\(actor.window.windowNumber)"])
        } else {
          try Self.capture(actor.window, to: file)
        }
      }
    }
    try play("1-recording", nil, for: 4.1)
    try play("2-transcribing", .transcribing, for: 1.1)
    try play("3-success", .success("Copied", detail: "And this is how it starts…"), for: 0.9)
    try play("4-error", .error("You’re offline", detail: "Recording saved"), for: 0.8)
  }

  /// Photographs the preview in Settings for every style, behind the wallpaper.
  func testShowStages() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_STAGE_DIR"] else {
      throw XCTSkip("set VOX_STAGE_DIR to photograph the previews")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    NSApplication.shared.setActivationPolicy(.accessory)
    let windows = RecordingAnimationStyle.allCases.map { style in
      let host = NSHostingView(rootView: StyleStage(style: style).frame(width: 500).padding(10))
      let window = NSWindow(
        contentRect: NSRect(origin: NSPoint(x: 40, y: 40), size: host.fittingSize), styleMask: .borderless,
        backing: .buffered, defer: false)
      window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
      window.isReleasedWhenClosed = false
      window.contentView = host
      window.orderFrontRegardless()
      return (style, window)
    }
    defer { windows.forEach { $0.1.close() } }
    RunLoop.main.run(until: Date().addingTimeInterval(3))
    for (style, window) in windows {
      try Self.capture(window, to: folder.appendingPathComponent("\(style.rawValue).png"))
    }
  }

  /// Plays a short dictation in one style behind the wallpaper while a recorder films it,
  /// to judge how things move. VOX_RECORDER is a tool that gets the folder and the
  /// numbers of the page's and the indicator's windows, and says "rolling" once it runs.
  func testPlayForTheRecorder() throws {
    let environment = ProcessInfo.processInfo.environment
    guard let recorder = environment["VOX_RECORDER"], let path = environment["VOX_FILM_DIR"],
      let page = environment["VOX_PAGE"].flatMap({ NSImage(contentsOfFile: $0) })
    else { throw XCTSkip("set VOX_RECORDER, VOX_FILM_DIR and VOX_PAGE to film a dictation") }
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    NSApplication.shared.setActivationPolicy(.accessory)
    let below = Int(CGWindowLevelForKey(.desktopWindow))
    let model = StatusViewModel()
    model.animationStyle = RecordingAnimationStyle(rawValue: environment["VOX_STYLE"] ?? "") ?? .tinyRobot
    model.indicatorSize = IndicatorSize(rawValue: environment["VOX_SIZE"] ?? "") ?? .medium
    let host = NSHostingView(rootView: CompactStatusView(viewModel: model))
    let frame = NSRect(origin: NSPoint(x: 40, y: 40), size: host.fittingSize)
    let windows = [NSImageView(image: page), host].enumerated().map { index, view in
      let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.level = NSWindow.Level(rawValue: below - 2 + index)
      window.isReleasedWhenClosed = false
      window.isOpaque = false
      window.backgroundColor = .clear
      window.contentView = view
      window.orderFrontRegardless()
      return window
    }
    defer { windows.forEach { $0.close() } }

    // The window server has to know the windows before the recorder can find them.
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    XCTAssertGreaterThan(host.fittingSize.width, 100)

    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: recorder)
    process.arguments = [path] + windows.map { "\($0.windowNumber)" }
    process.standardOutput = output
    try process.run()
    let greeting = String(data: output.fileHandleForReading.availableData, encoding: .utf8) ?? ""
    XCTAssertTrue(greeting.hasPrefix("rolling"), greeting)

    func play(_ state: StatusState, for duration: TimeInterval, voice: Bool = false) {
      model.state = state
      let began = Date()
      while Date().timeIntervalSince(began) < duration {
        if voice { model.level = DemoDictation.voice(at: Date().timeIntervalSince(began) + 0.6) }
        RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 30))
      }
    }
    play(.waking, for: 0.12)
    play(.recording(startTime: Date()), for: 2.3, voice: true)
    play(.transcribing, for: 0.9)
    play(.success("Copied", detail: "And this is how it starts…"), for: 1.3)
    model.isLeaving = true
    while process.isRunning { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    print(String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")
    XCTAssertEqual(process.terminationStatus, 0)
  }

  private static func capture(_ window: NSWindow, to url: URL) throws {
    try run("/usr/sbin/screencapture", ["-x", "-o", "-l\(window.windowNumber)", url.path])
  }

  private static func run(_ tool: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    try process.run()
    let deadline = Date().addingTimeInterval(20)
    while process.isRunning {
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      if Date() > deadline { process.terminate() }
    }
    XCTAssertEqual(process.terminationStatus, 0, "\(tool) failed")
  }
}

extension OnScreenTests {
  /// Only the test's windows and made-up transcripts are photographed.
  func testMenuPanel() throws {
    guard let path = ProcessInfo.processInfo.environment["VOX_MENU_DIR"] else {
      throw XCTSkip("set VOX_MENU_DIR to photograph the menu")
    }
    let folder = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let sandbox = Sandbox()
    defer { sandbox.remove() }
    let settings = SettingsManager(defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore())
    let model = SettingsModel(settings: settings)
    NSApplication.shared.setActivationPolicy(.prohibited)
    let panel = MenuPanel()
    defer { panel.close() }
    panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
    let entries = [
      "Keep the light on the edge of the glass.",
      "There’s a little more room in the second version.",
      "I’ll bring the sketches tomorrow morning.",
      "We could take the train up the coast.",
      "The first draft is ready for review."
    ].enumerated().map { index, line in
      TranscriptionEntry(text: line, language: "en", timestamp: Date(timeIntervalSinceNow: -Double(index) * 1020))
    }
    model.style = .emergence
    panel.setUpContent(settings: model) { _ in XCTFail("Unexpected menu action") }
    panel.center()
    panel.orderFrontRegardless()
    func save(_ name: String) throws {
      RunLoop.main.run(until: Date().addingTimeInterval(1.3))
      XCTAssertEqual(panel.frame.width, 390)
      XCTAssertGreaterThan(panel.frame.height, 200)
      try Self.capture(panel, to: folder.appendingPathComponent("\(name).png"))
    }
    func update(recording: Bool, transcribing: Bool = false) {
      panel.state.update(
        recording: recording, since: recording ? Date(timeIntervalSinceNow: -75) : nil,
        transcribing: transcribing, recent: entries, pending: [], last: nil, discarded: nil)
      panel.state.meter.level = recording ? 0.49 : 0
      panel.fit()
    }
    try save("empty")
    update(recording: true)
    try save("recording")
    model.style = .matrixRain
    model.size = .fullScreen
    update(recording: false)
    try save("ready")
    panel.state.choosingStyle = true
    try save("indicator")
    model.style = .toonTotti
    model.size = .small
    try save("gallery")
    panel.cancelOperation(nil)
    update(recording: false, transcribing: true)
    try save("transcribing")
  }
}
