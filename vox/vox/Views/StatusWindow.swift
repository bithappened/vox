import AppKit
import Combine
import SwiftUI

// MARK: - Status state

enum StatusState: Equatable {
  case hidden
  /// The shortcut was pressed and the mic is starting.
  case waking
  case recording(startTime: Date)
  case transcribing
  case success(String, detail: String?)
  /// Something to say that is neither a success nor a problem.
  case notice(String, detail: String?)
  case error(String, detail: String?)

  var kind: String {
    switch self {
    case .hidden: return "hidden"
    case .waking: return "waking"
    case .recording: return "recording"
    case .transcribing: return "transcribing"
    case .success: return "success"
    case .notice: return "notice"
    case .error: return "error"
    }
  }

  /// What the indicator above the caption acts out.
  var phase: IndicatorPhase? {
    switch self {
    case .hidden: return nil
    case .waking, .recording, .notice: return .listening
    case .transcribing: return .transcribing
    case .success: return .success
    case .error: return .error
    }
  }
}

// MARK: - View model

/// Holds what the floating window shows. The window's hosting view observes this
/// directly, so a level arriving 30 times a second doesn't force a rebuild or
/// a reposition.
final class StatusViewModel: ObservableObject {
  @Published var state: StatusState = .hidden
  /// How loud the voice is, from 0 to 1.
  @Published var level: Float = 0
  @Published var animationStyle: RecordingAnimationStyle = .tinyRobot
  @Published var indicatorSize: IndicatorSize = .medium
  @Published var position: StatusWindowPosition = .topRight
  @Published var placement: IndicatorPlacement?

  /// Near either edge, leave space for the caption to grow toward the middle.
  var layoutPosition: StatusWindowPosition {
    guard position == .custom, let placement else { return position }
    return placement.xFraction < 0.5 ? .topLeft : .topRight
  }

  /// True from the moment the window starts to go until it is gone.
  @Published var isLeaving = false
  /// A short-lived message that takes the caption's place without changing the
  /// state, for example the long-recording warning.
  @Published var transientNotice: String?
}

// MARK: - View

/// The indicator with its caption. There is no box around them: the characters
/// float on the desktop and draw their own shadow or glow.
struct CompactStatusView: View {
  @ObservedObject var viewModel: StatusViewModel

  var body: some View {
    let stage = StageLayout(
      style: viewModel.animationStyle, size: viewModel.indicatorSize, position: viewModel.layoutPosition)
    ZStack(alignment: .topLeading) {
      // An ambient style draws on the edges of the screen. This window then only
      // carries error messages.
      if !viewModel.animationStyle.usesAmbientWindow(at: viewModel.indicatorSize), let phase = viewModel.state.phase {
        indicator(phase: phase)
          .frame(width: stage.figure.width, height: stage.figure.height)
          .offset(x: stage.figure.minX, y: stage.figure.minY)
      }
      CaptionChip(
        viewModel: viewModel, scale: stage.captionScale, center: stage.figure.midX - StageLayout.padding,
        width: stage.size.width - 2 * StageLayout.padding
      )
      .offset(x: StageLayout.padding, y: stage.captionTop)
      .opacity(viewModel.isLeaving ? 0 : 1)
      .animation(.easeOut(duration: 0.15), value: viewModel.isLeaving)
    }
    .frame(width: stage.size.width, height: stage.size.height, alignment: .topLeading)
  }

  private func indicator(phase: IndicatorPhase) -> some View {
    StatusIndicatorFactory.indicator(
      style: viewModel.animationStyle, phase: phase, level: phase == .listening ? viewModel.level : 0,
      size: viewModel.indicatorSize, isLive: viewModel.state != .waking,
      isLeaving: viewModel.isLeaving
    )
  }
}

/// Where the figure and its caption stand in the window. The window has room for the
/// longest caption from the start, so nothing moves when a long one appears.
struct StageLayout: Equatable {
  /// Room around the caption for its shadow.
  static let padding: CGFloat = 14

  let size: CGSize
  let figure: CGRect
  let captionTop: CGFloat
  let captionScale: CGFloat

  init(style: RecordingAnimationStyle, size: IndicatorSize, position: StatusWindowPosition) {
    if style.fillsDisplay(at: size) {
      let screen = NSScreen.main
      let frame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
      let dock = (screen?.visibleFrame.minY ?? frame.minY) - frame.minY
      self.size = frame.size
      figure = CGRect(origin: .zero, size: frame.size)
      captionScale = min(1.6, max(1, frame.height / 800))
      captionTop = frame.height - dock - CaptionChip.height * captionScale - Self.padding
      return
    }
    let scale = size.scale(for: style)
    let floating = !style.usesAmbientWindow(at: size)
    let design = floating ? style.recordingFrameSize : .zero
    let figure = CGSize(width: design.width * scale, height: design.height * scale)
    captionScale = floating ? max(1, pow(scale, 0.35)) : 1
    let extra = max(0, CaptionChip.widest * captionScale - figure.width)
    let width = figure.width + extra + 2 * Self.padding

    // The figure keeps to its corner of the screen, and a long caption grows away
    // from it.
    let left: CGFloat
    switch size == .fullScreen && style.isCharacter ? .centerTop : position {
    case .topLeft, .bottomLeft: left = Self.padding
    case .topRight, .bottomRight: left = Self.padding + extra
    case .centerTop, .center, .custom: left = Self.padding + extra / 2
    }
    self.figure = CGRect(origin: CGPoint(x: left, y: 0), size: figure)

    // Figures keep empty space at the bottom of their frame for a shadow or a glow to
    // fade out. The caption moves up into it, so it sits just below the figure.
    captionTop = max(0, figure.height - (style.chipHeadroom - 4) * scale)
    self.size = CGSize(
      width: width, height: captionTop + CaptionChip.height * captionScale + Self.padding)
  }
}

// MARK: - Window controller

final class StatusWindowController: NSObject, FloatingIndicator {
  let viewModel = StatusViewModel()

  private let settings: SettingsManager
  private var window: IndicatorPanel?
  var onPlacementChange: (() -> Void)?
  private var hostingView: NSHostingView<CompactStatusView>?
  private var isVisible = false
  private var hideWorkItem: DispatchWorkItem?
  private var noticeWorkItem: DispatchWorkItem?
  private var subscriptions: Set<AnyCancellable> = []
  private var transitionID = 0

  private var reduceMotion: Bool {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  }

  /// Full Screen characters own the whole display, so their window must let every
  /// click fall through. Nothing in it can be clicked anyway.
  private var isSpectacle: Bool {
    viewModel.indicatorSize == .fullScreen && viewModel.animationStyle.isCharacter
  }

  init(settings: SettingsManager = .shared) {
    self.settings = settings
    super.init()
    readSettings()

    // Style, size or position changed in the middle of a dictation. A publisher speaks
    // before the property has its new value, so this waits for the next turn.
    Publishers.CombineLatest3(viewModel.$animationStyle, viewModel.$indicatorSize, viewModel.$position)
      .removeDuplicates(by: ==)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.placeWindow() }
      .store(in: &subscriptions)

    // A display was unplugged, or changed its size, while the window was on it.
    NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.placeWindow() }
      .store(in: &subscriptions)
  }

  /// Style, size and position as they are set now.
  func readSettings() {
    viewModel.animationStyle = settings.getAnimationStyle()
    viewModel.indicatorSize = settings.getIndicatorSize()
    viewModel.placement = settings.placement
    viewModel.position = settings.getPosition()
  }

  // MARK: Public API

  /// Builds the window ahead of time, so the first dictation shows without delay.
  func prepare() {
    ensureWindow()
    hostingView?.layoutSubtreeIfNeeded()
  }

  func showWaking() {
    viewModel.level = 0
    present(.waking)
  }

  func showRecording(startTime: Date) { present(.recording(startTime: startTime)) }
  func showTranscribing() { present(.transcribing) }
  func showSuccess(_ message: String, detail: String? = nil) { present(.success(message, detail: detail)) }
  func showNotice(_ message: String, detail: String? = nil) { present(.notice(message, detail: detail)) }
  func showError(_ message: String, detail: String? = nil) { present(.error(message, detail: detail)) }

  func appendSample(_ level: Float) {
    guard isVisible else { return }
    viewModel.level = level
  }

  /// Shows a message in the caption's place for a moment.
  func flashNotice(_ text: String, for duration: TimeInterval = 3) {
    guard isVisible else { return }
    viewModel.transientNotice = text
    noticeWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.viewModel.transientNotice = nil }
    noticeWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
  }

  func hide() { hide(after: 0) }

  func hide(after delay: TimeInterval) {
    hideWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.animateOut() }
    hideWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
  }

  // MARK: Internals

  private func present(_ state: StatusState) {
    hideWorkItem?.cancel()
    hideWorkItem = nil
    // An outcome is more important than a passing remark.
    if state.phase != .listening {
      noticeWorkItem?.cancel()
      viewModel.transientNotice = nil
    }
    if !isVisible { readSettings() }
    viewModel.state = state
    ensureWindow()
    if !isVisible {
      placeWindow()
      animateIn()
    }
  }

  private func ensureWindow() {
    guard window == nil else { return }
    let panel = IndicatorPanel(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.isFloatingPanel = true
    panel.level = .statusBar
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.ignoresMouseEvents = viewModel.indicatorSize == .fullScreen
    panel.onDrop = { [weak self] point in self?.rememberPlacement(at: point) }
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
    panel.alphaValue = 0
    let hosting = NSHostingView(rootView: CompactStatusView(viewModel: viewModel))
    panel.contentView = hosting
    hostingView = hosting
    window = panel
  }

  /// Gives the window the size and the place that style, size and position ask for. It
  /// never animates: an animated `setFrame` blocks the main thread until it is done.
  private func placeWindow() {
    guard let window else { return }
    let stage = StageLayout(
      style: viewModel.animationStyle, size: viewModel.indicatorSize, position: viewModel.layoutPosition)
    window.ignoresMouseEvents = viewModel.indicatorSize == .fullScreen
    let frame = NSRect(origin: homeOrigin(for: stage), size: stage.size)
    if window.frame != frame { window.setFrame(frame, display: true) }
  }

  // MARK: Show / hide animations

  private func animateIn() {
    guard let window else { return }
    transitionID += 1
    isVisible = true
    viewModel.isLeaving = false
    let home = window.frame.origin

    if window.displayIsAsleep {
      window.alphaValue = 1
      window.orderFrontRegardless()
      return
    }

    // On its way out: turn around where it is.
    if window.isVisible || reduceMotion {
      window.setFrameOrigin(home)
      window.animator().alphaValue = 1
      window.orderFrontRegardless()
      return
    }

    window.setFrameOrigin(NSPoint(x: home.x, y: isSpectacle ? home.y : home.y - 6))
    window.alphaValue = 0
    window.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.22
      context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.3, 1.0)
      window.animator().alphaValue = 1
      window.animator().setFrameOrigin(home)
    }
  }

  private func animateOut() {
    guard isVisible else { return }
    isVisible = false
    viewModel.isLeaving = true
    transitionID += 1
    let token = transitionID
    let closing = reduceMotion || window?.displayIsAsleep == true || !viewModel.animationStyle.isCharacter
      ? 0 : viewModel.animationStyle.closingTime
    DispatchQueue.main.asyncAfter(deadline: .now() + closing) { [weak self] in
      // Shown again in the meantime.
      guard let self, token == self.transitionID else { return }
      self.fadeOut(token)
    }
  }

  private func fadeOut(_ token: Int) {
    guard let window else { return }
    if window.displayIsAsleep {
      window.alphaValue = 0
      finishHiding()
      return
    }
    let duration = reduceMotion ? 0.12 : 0.18
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.timingFunction = CAMediaTimingFunction(name: .easeIn)
      window.animator().alphaValue = 0
    }
    // AppKit can suspend animation callbacks while the display sleeps. Release
    // the Metal view on schedule, unless a new dictation needs the panel.
    DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
      guard let self, token == self.transitionID else { return }
      self.finishHiding()
    }
  }

  private func finishHiding() {
    window?.orderOut(nil)
    viewModel.state = .hidden
    viewModel.isLeaving = false
    viewModel.transientNotice = nil
    viewModel.level = 0
  }

  // MARK: Placement

  /// How far figure and caption keep from the edges of the screen.
  private static let margin: CGFloat = 22

  private func rememberPlacement(at mouse: NSPoint) {
    guard let window, viewModel.indicatorSize != .fullScreen,
          let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? window.screen else { return }
    let stage = StageLayout(
      style: viewModel.animationStyle, size: viewModel.indicatorSize, position: viewModel.layoutPosition)
    let center = CGPoint(
      x: window.frame.minX + stage.figure.midX, y: window.frame.maxY - stage.figure.midY)
    settings.savePlacement(IndicatorPlacement(
      center: center, visibleFrame: screen.visibleFrame, display: screen.indicatorDisplayID))
    viewModel.placement = settings.placement
    viewModel.position = .custom
    placeWindow()
    onPlacementChange?()
  }

  private func homeOrigin(for stage: StageLayout) -> NSPoint {
    let size = stage.size
    guard let screen = NSScreen.main else { return .zero }
    if viewModel.animationStyle.fillsDisplay(at: viewModel.indicatorSize) { return screen.frame.origin }
    let area = screen.visibleFrame
    // A character that fills the screen takes the middle whatever the corner
    // preference says. In a corner it would only be cut off.
    if isSpectacle {
      return NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
    }
    // The window's own padding is part of the distance to the edge.
    let margin = Self.margin - StageLayout.padding
    let left = area.minX + margin
    let right = area.maxX - size.width - margin
    let top = area.maxY - size.height - Self.margin
    let bottom = area.minY + margin
    switch viewModel.position {
    case .topRight: return NSPoint(x: right, y: top)
    case .bottomRight: return NSPoint(x: right, y: bottom)
    case .topLeft: return NSPoint(x: left, y: top)
    case .bottomLeft: return NSPoint(x: left, y: bottom)
    case .centerTop: return NSPoint(x: area.midX - size.width / 2, y: top)
    case .center:
      return NSPoint(x: area.midX - stage.figure.midX, y: area.midY + stage.figure.midY - size.height)
    case .custom:
      guard let placement = viewModel.placement else { return NSPoint(x: right, y: top) }
      let saved = NSScreen.screens.first { $0.indicatorDisplayID == placement.display }
      return placement.origin(in: saved?.visibleFrame ?? area, stage: stage)
    }
  }
}
