import Combine
import SwiftUI

/// The four pages of the Settings window.
enum SettingsPane: String, CaseIterable {
  case general, transcription, indicator, about

  static let width: CGFloat = 560

  var title: String {
    switch self {
    case .general: return "General"
    case .transcription: return "Transcription"
    case .indicator: return "Indicator"
    case .about: return "About"
    }
  }

  var symbol: String {
    switch self {
    case .general: return "gearshape"
    case .transcription: return "waveform"
    case .indicator: return "sparkles"
    case .about: return "info.circle"
    }
  }

  @MainActor @ViewBuilder
  func view(_ model: SettingsModel) -> some View {
    Group {
      switch self {
      case .general: GeneralPane(model: model)
      case .transcription: TranscriptionPane(model: model)
      case .indicator: IndicatorPane(model: model)
      case .about: AboutPane()
      }
    }
    .frame(width: Self.width)
    .fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: - General

struct GeneralPane: View {
  @ObservedObject var model: SettingsModel
  private let everySecond = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

  var body: some View {
    Form {
      Section {
        HStack {
          Text("Shortcut")
          Spacer()
          ShortcutField(model: model)
        }
        if let problem = model.shortcutProblem { ProblemLine(problem) }
        Picker("Pressing it", selection: $model.behavior) {
          ForEach(HotkeyBehavior.allCases, id: \.self) { Text($0.displayName).tag($0) }
        }
      } footer: {
        FootNote("\(model.behavior.description) While recording, Return finishes and Esc cancels.")
      }

      Section {
        Toggle(isOn: $model.insertsAtCursor) {
          Text("Type the text where my cursor is")
          Text(
            model.insertsAtCursor
              ? "Your clipboard is put back afterwards." : "Off: the text is copied to the clipboard.")
        }
        if model.insertsAtCursor && !model.canInsert {
          LabeledContent {
            Button("Allow…") { TextInserter.openSettings() }
          } label: {
            ProblemLine("macOS has to allow this under Accessibility. Until then vox copies the text.")
          }
        }
        Toggle("Play sounds", isOn: $model.playsSounds)
        Toggle(
          "Open vox at login",
          isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) })
        )
        .disabled(!LaunchAtLogin.isAvailable)
        if let problem = model.loginProblem {
          LabeledContent {
            Button("Login Items…") { LaunchAtLogin.openLoginItems() }
          } label: {
            ProblemLine(problem)
          }
        }
      }

      Section {
        HStack(spacing: 10) {
          Text("Microphone")
          Spacer()
          Text(model.microphoneName).foregroundStyle(.secondary).lineLimit(1)
          Button("Change…") { SystemSettings.open(.soundInput) }
        }
      } footer: {
        FootNote("vox records from the input chosen in System Settings.")
      }
    }
    .formStyle(.grouped)
    .onReceive(everySecond) { _ in if !model.canInsert { model.refreshPermissions() } }
  }
}

// MARK: - Transcription

struct TranscriptionPane: View {
  @ObservedObject var model: SettingsModel

  static let languages: [(code: String, name: String)] = [
    ("auto", "Detect automatically"), ("en", "English"), ("es", "Spanish"), ("fr", "French"),
    ("de", "German"), ("it", "Italian"), ("pt", "Portuguese"), ("ja", "Japanese"),
    ("ko", "Korean"), ("zh", "Chinese")
  ]

  var body: some View {
    Form {
      Section {
        KeyField(model: model)
      } footer: {
        FootNote("vox sends your recordings to OpenAI with this key and keeps it in your Mac’s Keychain.")
      }

      Section {
        Picker("Language", selection: $model.language) {
          ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
        }
      } footer: {
        FootNote("If you always speak one language, choosing it helps with very short recordings.")
      }

      Section("Names and terms") {
        VocabularyField(words: $model.vocabulary)
      }
    }
    .formStyle(.grouped)
  }
}

/// The stored key with its state, or a field for a new one.
struct KeyField: View {
  @ObservedObject var model: SettingsModel
  @State private var isReplacing = false
  @State private var draft = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    if case .stored(let hint, let verdict) = model.key, !isReplacing {
      LabeledContent("OpenAI API key") {
        HStack(spacing: 10) {
          state(verdict)
          Text(hint).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
          Menu("Change") {
            Button("Replace…") {
              isReplacing = true
              isFocused = true
            }
            Button("Remove", role: .destructive) { model.removeKey() }
          }
          .fixedSize()
        }
      }
    } else {
      LabeledContent("OpenAI API key") {
        HStack(spacing: 8) {
          SecureField("", text: $draft, prompt: Text("Paste it here"))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(width: 210)
            .focused($isFocused)
            .onSubmit(save)
            .disabled(model.isCheckingKey)
          if model.isCheckingKey {
            ProgressView().controlSize(.small).frame(width: 44)
          } else {
            Button("Save", action: save).disabled(draft.isEmpty)
          }
          if isReplacing { Button("Cancel") { finish() } }
        }
      }
      if model.key == .blocked {
        ProblemLine("macOS didn’t let vox read the stored key. Choose Always Allow when it asks, or paste it again.")
      }
      if let problem = model.keyProblem { ProblemLine(problem) }
      if let page = URL(string: "https://platform.openai.com/api-keys") {
        Link("Get a key from OpenAI ↗", destination: page).font(.callout)
      }
    }
  }

  @ViewBuilder
  private func state(_ verdict: KeyCheck.Verdict?) -> some View {
    switch verdict {
    case nil: ProgressView().controlSize(.small)
    case .accepted: badge("Works", "checkmark.circle.fill", .green)
    case .rejected: badge("Not accepted", "xmark.octagon.fill", .red)
    case .unreachable: badge("OpenAI didn’t answer", "wifi.exclamationmark", .orange)
    }
  }

  private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
    HStack(spacing: 4) {
      Image(systemName: symbol).foregroundStyle(color)
      Text(text)
    }
    .font(.callout)
  }

  private func save() {
    let text = draft
    Task { if await model.saveKey(text) { finish() } }
  }

  private func finish() {
    draft = ""
    isReplacing = false
  }
}

// MARK: - Indicator

struct IndicatorPane: View {
  /// Keep all the portraits within the width of the preview.
  private static let rows = stride(from: 0, to: RecordingAnimationStyle.families.count, by: 6).map {
    Array(RecordingAnimationStyle.families.dropFirst($0).prefix(6))
  }

  @ObservedObject var model: SettingsModel

  var body: some View {
    VStack(spacing: 14) {
      StyleStage(style: model.style, size: model.size)
      VStack(spacing: 12) {
        ForEach(Self.rows, id: \.first) { row in
          HStack(spacing: 12) {
            ForEach(row) { style in
              StyleButton(style: model.settings.preferredVariant(of: style), isChosen: style == model.style.family) {
                model.selectFamily(style)
              }
            }
          }
        }
      }
      Text(model.style.menuDescription)
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
    .padding(.horizontal, 20)
    .padding(.top, 20)

    Form {
      if !model.style.variants.isEmpty {
        Picker("View", selection: $model.style) {
          ForEach(model.style.variants) { Text($0.variantName).tag($0) }
        }
        .pickerStyle(.segmented)
      }
      Picker("Size", selection: $model.size) {
        ForEach(IndicatorSize.allCases) { Text($0.displayName).tag($0) }
      }
      Picker("Position", selection: $model.position) {
        ForEach(model.positions, id: \.self) { Text($0.displayName).tag($0) }
      }
      .disabled(model.size == .fullScreen)
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Toggle Full Screen")
          Text("While recording or transcribing. Drag a smaller indicator to place it.")
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        ShortcutField(model: model, forSize: true)
      }
      if let problem = model.sizeShortcutProblem { ProblemLine(problem) }
    }
    .formStyle(.grouped)
  }
}

private struct StyleButton: View {
  let style: RecordingAnimationStyle
  let isChosen: Bool
  let choose: () -> Void

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    Button(action: choose) {
      VStack(spacing: 6) {
        StylePortrait(style: style)
          .clipShape(shape)
          .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
          .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(isChosen ? Color.accentColor : .clear, lineWidth: 2)
              .padding(-3.5))
        Text(style.family.displayName)
          .font(.system(size: 11, weight: isChosen ? .medium : .regular))
          .foregroundStyle(isChosen ? .primary : .secondary)
          .lineLimit(1)
          .fixedSize()
      }
      .frame(width: StylePortrait.size.width)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

// MARK: - About

struct AboutPane: View {
  var body: some View {
    VStack(spacing: 6) {
      Image(nsImage: NSApp.applicationIconImage)
        .resizable()
        .frame(width: 128, height: 128)
        .accessibilityHidden(true)
      Text("vox").font(.system(size: 26, weight: .bold))
      Text("Version \(AppInfo.version)").foregroundStyle(.secondary)
      HStack(spacing: 10) {
        if let page = URL(string: "https://github.com/bithappened/vox") {
          Link(destination: page) { Text("Source on GitHub") }
        }
        Button("Show Log in Finder") { EventLog.shared.reveal() }
      }
      .buttonStyle(.bordered)
      .padding(.top, 12)
      FootNote("The log holds times, sizes and error codes. Never what you said, and never your key.")
        .multilineTextAlignment(.center)
        .padding(.top, 4)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 24)
    .padding(.bottom, 28)
  }
}

// MARK: - Small parts

private struct FootNote: View {
  private let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

struct ProblemLine: View {
  private let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
      Text(text).fixedSize(horizontal: false, vertical: true)
    }
    .font(.callout)
  }
}

/// Pages of System Settings that vox sends the user to.
enum SystemSettings: String {
  case soundInput = "com.apple.Sound-Settings.extension?input"
  case microphone = "com.apple.preference.security?Privacy_Microphone"
  case accessibility = "com.apple.preference.security?Privacy_Accessibility"

  static func open(_ page: SystemSettings) {
    if let url = URL(string: "x-apple.systempreferences:\(page.rawValue)") { NSWorkspace.shared.open(url) }
  }
}
