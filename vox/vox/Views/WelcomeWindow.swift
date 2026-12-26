import AVFoundation
import Combine
import SwiftUI

/// The first launch: allow the microphone, add a key, and dictate once. The third
/// step uses the real shortcut and the real indicator, so by the end the user has
/// already done what vox is for.
struct WelcomeView: View {
  @ObservedObject var model: WelcomeModel
  @ObservedObject var settings: SettingsModel
  @StateObject private var demo = DemoDictation()
  private let everySecond = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

  var body: some View {
    VStack(spacing: 0) {
      hero
      VStack(alignment: .leading, spacing: 0) {
        step(1, "Allow the microphone", isDone: model.microphone == .allowed) { microphoneStep }
        Divider().padding(.leading, 40)
        step(2, "Add your OpenAI key", isDone: hasKey) { keyStep }
        Divider().padding(.leading, 40)
        step(3, "Say something", isDone: model.firstText != nil) { tryStep }
      }
      .padding(.horizontal, 28)
      .padding(.vertical, 8)
      footer
    }
    .frame(width: 520)
    .fixedSize(horizontal: false, vertical: true)
    .onReceive(everySecond) { _ in model.refresh() }
    .onAppear { demo.start() }
    .onDisappear { demo.stop() }
  }

  private var hasKey: Bool {
    if case .stored(_, let verdict) = settings.key { return verdict != .rejected }
    return false
  }

  private var hero: some View {
    ZStack(alignment: .bottom) {
      FigureView<BlackHoleScene>(
        phase: demo.phase, level: demo.level, scale: 1.06
      )
      .offset(y: -38)
      VStack(spacing: 4) {
        Text("Welcome to vox").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
        Text("Speak, and get your words as text.").foregroundStyle(.white.opacity(0.7))
      }
      .padding(.bottom, 20)
    }
    .frame(maxWidth: .infinity)
    .frame(height: 262)
    .background(
      // Only the sky reaches up behind the window's buttons.
      LinearGradient(
        colors: [Color(red: 0.05, green: 0.05, blue: 0.09), Color(red: 0.11, green: 0.09, blue: 0.13)],
        startPoint: .top, endPoint: .bottom
      )
      .ignoresSafeArea(edges: .top))
  }

  private func step<Content: View>(
    _ number: Int, _ title: String, isDone: Bool, @ViewBuilder _ content: () -> Content
  ) -> some View {
    HStack(alignment: .top, spacing: 14) {
      ZStack {
        Circle().fill(isDone ? Color.green : Color.primary.opacity(0.08))
        if isDone {
          Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
        } else {
          Text("\(number)").font(.system(size: 12, weight: .semibold, design: .rounded))
        }
      }
      .frame(width: 24, height: 24)
      .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isDone)
      VStack(alignment: .leading, spacing: 8) {
        Text(title).font(.headline).frame(minHeight: 24)
        content()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, 14)
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder
  private var microphoneStep: some View {
    switch model.microphone {
    case .allowed:
      explanation("vox listens only while you record.")
    case .undecided:
      HStack {
        explanation("vox listens only while you record.")
        Spacer()
        Button("Allow…") { model.askForMicrophone() }
      }
    case .denied:
      HStack {
        ProblemLine("macOS blocks the microphone for vox.")
        Spacer()
        Button("Open Settings…") { SystemSettings.open(.microphone) }
      }
    }
  }

  private var keyStep: some View {
    VStack(alignment: .leading, spacing: 8) {
      explanation("OpenAI turns your recordings into text and bills your account for it.")
      KeyField(model: settings)
    }
  }

  @ViewBuilder
  private var tryStep: some View {
    if let text = model.firstText {
      Text("“\(text)”")
        .font(.system(size: 14, design: .serif))
        .italic()
        .lineLimit(4)
        .transition(.opacity)
      explanation("It’s on your clipboard. Paste it anywhere with ⌘V.")
    } else {
      HStack(spacing: 8) {
        explanation("Press")
        KeyCaps(settings.shortcut.keyCaps)
        explanation("say a sentence, and press it again.")
      }
      .opacity(hasKey && model.microphone == .allowed ? 1 : 0.45)
    }
  }

  private func explanation(_ text: String) -> some View {
    Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }

  private var footer: some View {
    HStack {
      Label("vox lives in the menu bar", systemImage: "menubar.arrow.up.rectangle")
        .font(.callout)
        .foregroundStyle(.secondary)
      Spacer()
      Button(model.firstText == nil ? "Finish Later" : "Done") { model.close() }
        .keyboardShortcut(.defaultAction)
        .controlSize(.large)
    }
    .padding(.horizontal, 28)
    .padding(.top, 10)
    .padding(.bottom, 22)
  }
}

@MainActor
final class WelcomeModel: ObservableObject {
  enum Microphone { case undecided, allowed, denied }

  @Published private(set) var microphone = WelcomeModel.currentMicrophone
  /// What the user said in the third step.
  @Published var firstText: String?
  var close: () -> Void = {}

  func refresh() {
    let now = Self.currentMicrophone
    if now != microphone { microphone = now }
  }

  func askForMicrophone() {
    AVCaptureDevice.requestAccess(for: .audio) { _ in
      DispatchQueue.main.async { self.refresh() }
    }
  }

  private static var currentMicrophone: Microphone {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return .allowed
    case .notDetermined: return .undecided
    default: return .denied
    }
  }
}

@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
  private let makeSettings: () -> SettingsModel
  private let model = WelcomeModel()
  private var settings: SettingsManager?
  private(set) var window: NSWindow?

  init(settings: @escaping @autoclosure () -> SettingsModel) {
    makeSettings = settings
    super.init()
    model.close = { [weak self] in self?.window?.close() }
  }

  func show() {
    if window == nil {
      let settings = makeSettings()
      settings.loadKey()
      self.settings = settings.settings
      let host = NSHostingController(rootView: WelcomeView(model: model, settings: settings))
      host.sizingOptions = [.preferredContentSize]
      let window = NSWindow(contentViewController: host)
      window.styleMask = [.titled, .closable, .fullSizeContentView]
      window.titlebarAppearsTransparent = true
      window.titleVisibility = .hidden
      window.title = "Welcome to vox"
      window.isMovableByWindowBackground = true
      window.isReleasedWhenClosed = false
      window.delegate = self
      window.center()
      self.window = window
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }

  /// The user has dictated something while the window was open.
  func note(text: String) {
    guard window?.isVisible == true else { return }
    withAnimation(.easeOut(duration: 0.3)) { model.firstText = text }
  }

  func windowWillClose(_ notification: Notification) {
    settings?.markOnboardingFinished()
    // Its animated picture would otherwise keep drawing.
    DispatchQueue.main.async { self.window = nil }
  }
}
