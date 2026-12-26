import SwiftUI

enum MenuAction {
  case record, stop, cancel, copy(String), history, settings, about, quit
  case again, retry(PendingRecording), undo, finder
}

@MainActor
final class MenuState: ObservableObject {
  @Published var choosingStyle = false
  private(set) var recording = false
  private(set) var since: Date?
  private(set) var transcribing = false
  private(set) var recent = [TranscriptionEntry]()
  private(set) var pending = [PendingRecording]()
  private(set) var last: PendingRecording?
  private(set) var discarded: PendingRecording?
  let meter = Meter()

  final class Meter: ObservableObject {
    @Published var level: Float = 0
  }

  func update(
    recording: Bool, since: Date?, transcribing: Bool, recent: [TranscriptionEntry],
    pending: [PendingRecording], last: PendingRecording?, discarded: PendingRecording?
  ) {
    objectWillChange.send()
    self.recording = recording
    self.since = since
    self.transcribing = transcribing
    self.recent = recent
    self.pending = pending
    self.last = last
    self.discarded = discarded
    if !recording { meter.level = 0 }
  }
}

/// The panel can receive keyboard shortcuts while the user's editor stays frontmost.
final class MenuPanel: NSPanel {
  private(set) var state = MenuState()
  private var action: ((MenuAction) -> Void)?
  private weak var anchor: NSStatusBarButton?
  private var monitors = [Any]()
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    backgroundColor = .clear
    isOpaque = false
    hasShadow = true
    level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
    hidesOnDeactivate = false
    appearance = NSAppearance(named: .darkAqua)
    title = "vox"
  }

  func show(from button: NSStatusBarButton, settings: SettingsModel, action: @escaping (MenuAction) -> Void) {
    anchor = button
    setUpContent(settings: settings, action: action)
    makeKeyAndOrderFront(nil)
    let downs: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    if let outside = NSEvent.addGlobalMonitorForEvents(matching: downs, handler: { [weak self] _ in self?.close() }) {
      monitors.append(outside)
    }
    if let local = NSEvent.addLocalMonitorForEvents(matching: downs, handler: { [weak self] event in
      if let self, event.window !== self, event.window !== self.anchor?.window,
         event.window?.level ?? .normal < self.level { self.close() }
      return event
    }) {
      monitors.append(local)
    }
  }

  func setUpContent(settings: SettingsModel, action: @escaping (MenuAction) -> Void) {
    self.action = action
    let dashboard = MenuDashboard(model: settings, state: state, action: action) { [weak self] in
      DispatchQueue.main.async { self?.fit() }
    }
    let view = NSHostingView(rootView: dashboard)
    view.sizingOptions = [.intrinsicContentSize]
    contentView = view
    fit()
  }

  func fit() {
    guard let view = contentView else { return }
    view.layoutSubtreeIfNeeded()
    let size = view.intrinsicContentSize
    guard let anchor, let bar = anchor.window, let area = bar.screen?.visibleFrame else {
      setContentSize(size)
      return
    }
    let button = bar.convertToScreen(anchor.convert(anchor.bounds, to: nil))
    let left = min(max(area.minX + 6, button.midX - size.width / 2), area.maxX - size.width - 6)
    let top = min(area.maxY, button.minY) - 5
    setFrame(NSRect(x: left.rounded(), y: top - size.height, width: size.width, height: size.height), display: true)
  }

  override func close() {
    for monitor in monitors { NSEvent.removeMonitor(monitor) }
    monitors.removeAll()
    orderOut(nil)
    contentView = nil
    action = nil
    state = MenuState()
    anchor = nil
  }

  override func cancelOperation(_ sender: Any?) {
    if state.choosingStyle { state.choosingStyle = false } else { close() }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard event.modifierFlags.intersection([.shift, .command, .control, .option]) == .command,
          let key = event.charactersIgnoringModifiers else { return super.performKeyEquivalent(with: event) }
    switch key {
    case "h": action?(.history)
    case ",": action?(.settings)
    case "q": action?(.quit)
    default:
      guard let index = Int(key), state.recent.indices.contains(index - 1) else {
        return super.performKeyEquivalent(with: event)
      }
      action?(.copy(state.recent[index - 1].text))
    }
    return true
  }
}
