import SwiftUI

struct MenuDashboard: View {
  @ObservedObject var model: SettingsModel
  @ObservedObject var state: MenuState
  let action: (MenuAction) -> Void
  let fit: () -> Void

  private let background = Color(red: 0.086, green: 0.092, blue: 0.113)
  private var tint: Color { model.style.accentColor }
  private var busy: Bool { state.recording || state.transcribing }
  private var status: String {
    if state.recording { return state.since == nil ? "Starting" : "Recording" }
    return state.transcribing ? "Transcribing" : "Ready"
  }

  var body: some View {
    let edge = RoundedRectangle(cornerRadius: 21, style: .continuous)
    VStack(spacing: 0) {
      if state.choosingStyle {
        MenuGallery(model: model) { state.choosingStyle = false }
      } else {
        header
        transport
        if !state.recording { recovery }
        recent
        footer
      }
    }
    .frame(width: 390)
    .fixedSize()
    .buttonStyle(.plain)
    .background(background)
    .clipShape(edge)
    .overlay(edge.strokeBorder(.white.opacity(0.16), lineWidth: 1).allowsHitTesting(false))
    .foregroundStyle(.white)
    .environment(\.colorScheme, .dark)
    .onChange(of: state.choosingStyle) { _ in fit() }
    .onChange(of: model.style) { _ in fit() }
  }

  private var header: some View {
    HStack {
      VStack(alignment: .leading, spacing: 15) {
        HStack(spacing: 6) {
          Image(systemName: "waveform").font(.system(size: 16, weight: .heavy)).foregroundStyle(tint)
          Text("vox").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.6)
        }
        HStack(spacing: 8) {
          let color = state.recording ? Color(red: 1, green: 0.38, blue: 0.36) : tint
          Circle().fill(color).frame(width: 7, height: 7)
            .shadow(color: color.opacity(0.6), radius: 4)
          Text(status).font(.system(size: 13, weight: .medium))
          if let since = state.since, state.recording {
            Text(since, style: .timer).font(.system(size: 13)).monospacedDigit()
              .foregroundStyle(.white.opacity(0.7))
          }
        }
      }
      .padding(.leading, 21)
      Spacer()
    }
    .frame(height: 108)
    .background(alignment: .trailing) {
      MenuArtwork(style: model.style, phase: state.transcribing && !state.recording ? .transcribing : .listening,
                  meter: state.meter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .background {
      RadialGradient(colors: [tint.opacity(0.14), .clear], center: .trailing, startRadius: 0, endRadius: 320)
        .mask(LinearGradient(colors: [.white, .white, .clear], startPoint: .top, endPoint: .bottom))
    }
  }

  private var transport: some View {
    HStack(spacing: 8) {
      Button { action(state.recording ? .stop : .record) } label: {
        HStack(spacing: 9) {
          Image(systemName: state.recording ? "stop.fill" : "mic.fill")
          Text(state.recording ? "Stop & Transcribe" : "Start Recording")
          Spacer(minLength: 2)
          KeyHint(text: state.recording ? "↩" : model.shortcut.displayName, inverted: true)
        }
        .padding(.horizontal, 13)
        .frame(height: 39)
        .foregroundStyle(.black.opacity(0.86))
        .background(tint.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
      }
      if busy {
        Button { action(.cancel) } label: {
          HStack(spacing: 8) {
            Text("Cancel")
            KeyHint(text: "esc")
          }
          .padding(.horizontal, 12)
          .frame(height: 39)
          .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .accessibilityLabel(state.recording ? "Cancel Recording" : "Cancel Transcription")
      }
    }
    .font(.system(size: 13, weight: .semibold))
    .padding(.horizontal, 14)
    .padding(.bottom, 10)
  }

  private var recovery: some View {
    HStack {
      if state.discarded != nil {
        Button { action(.undo) } label: { Label("Undo Cancel", systemImage: "arrow.uturn.backward") }
      }
      if !state.pending.isEmpty {
        Menu {
          ForEach(state.pending.prefix(20), id: \.path) { recording in
            Button(recording.menuLabel) { action(.retry(recording)) }.help(recording.reason ?? "")
          }
          Divider()
          Button("Show in Finder") { action(.finder) }
        } label: {
          Label("Retry Recording (\(state.pending.count))", systemImage: "arrow.clockwise")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
      }
    }
    .font(.system(size: 12, weight: .medium))
    .foregroundStyle(tint)
    .padding(.vertical, state.discarded != nil || !state.pending.isEmpty ? 5 : 0)
  }

  private var recent: some View {
    VStack(spacing: 1) {
      HStack {
        Text("Recent").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
        Spacer()
        Button { action(.history) } label: {
          HStack(spacing: 5) {
            Image(systemName: "clock.arrow.circlepath")
            Text("History")
          }.font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(.white.opacity(0.78))
        .help("History  ⌘H")
      }
      .padding(.horizontal, 11)
      .frame(height: 32)
      if state.recent.isEmpty {
        Text("Your last five transcripts will appear here.")
          .font(.callout).foregroundStyle(.secondary).frame(height: 40)
      }
      ForEach(Array(state.recent.enumerated()), id: \.element.id) { index, entry in
        TranscriptRow(entry: entry, shortcut: "⌘\(index + 1)", tint: tint) { action(.copy(entry.text)) }
      }
    }
    .padding(.horizontal, 9)
    .padding(.bottom, 10)
  }

  private var footer: some View {
    HStack(spacing: 3) {
      Button { state.choosingStyle = true } label: {
        HStack(spacing: 9) {
          Image(systemName: "sparkles").foregroundStyle(tint).font(.system(size: 16))
          VStack(alignment: .leading, spacing: 2) {
            Text(model.style.menuTitle).font(.system(size: 13, weight: .medium))
            let detail = model.size == .fullScreen ? "Full Screen" : "\(model.size.displayName) · \(model.position.displayName)"
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.61))
          }
          Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
          Spacer(minLength: 2)
        }
        .padding(.leading, 10)
        .frame(height: 46)
        .menuHover()
      }
      .help("Change indicator")
      Button { model.toggleSize() } label: {
        HStack(spacing: 5) {
          Image(systemName: model.size == .fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
          if busy && model.sizeShortcutProblem == nil { KeyHint(text: model.sizeShortcut.displayName) }
        }
        .padding(.horizontal, 7).frame(minWidth: 32, minHeight: 32).menuHover()
      }
      .accessibilityLabel("Switch to \(model.settings.nextIndicatorSize.displayName)")
      .help("Switch to \(model.settings.nextIndicatorSize.displayName)  \(model.sizeShortcut.displayName) during dictation")
      Button { action(.settings) } label: {
        Image(systemName: "gearshape").frame(width: 32, height: 32).menuHover()
      }.help("Settings  ⌘,")
      Menu {
        if !state.recording, let last = state.last {
          Button("Transcribe Again (\(last.menuLabel))") { action(.again) }
          Divider()
        }
        Button("About vox") { action(.about) }
        Button("Quit vox") { action(.quit) }
      } label: {
        Image(systemName: "ellipsis").frame(width: 30, height: 32)
      }
      .menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize()
      .help("More actions")
    }
    .font(.system(size: 15, weight: .medium))
    .padding(.horizontal, 10).padding(.vertical, 7)
    .background(.white.opacity(0.035))
    .overlay(alignment: .top) { Color.white.opacity(0.08).frame(height: 1) }
  }
}

private struct MenuArtwork: View {
  let style: RecordingAnimationStyle
  let phase: IndicatorPhase
  @ObservedObject var meter: MenuState.Meter

  var body: some View {
    StatusIndicatorFactory.indicator(
      style: style, phase: phase, level: meter.level, size: style.usesPanel ? .fullScreen : .small)
      .scaleEffect(style.usesPanel ? 1 : 0.61)
      .frame(width: style.usesPanel ? 295 : 160, height: 110)
      .mask {
        LinearGradient(stops: [
          .init(color: .clear, location: 0),
          .init(color: .white, location: style.usesPanel ? 0.56 : 0.1)
        ], startPoint: .leading, endPoint: .trailing)
        .mask(LinearGradient(stops: [
          .init(color: .white, location: style.usesPanel ? 0.6 : 0.92),
          .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom))
      }
  }
}

private struct TranscriptRow: View {
  let entry: TranscriptionEntry
  let shortcut: String
  let tint: Color
  let copy: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: copy) {
      HStack(spacing: 9) {
        Image(systemName: hovering ? "doc.on.doc" : "text.quote")
          .foregroundStyle(hovering ? tint : Color.white.opacity(0.44))
          .frame(width: 15)
        Text(DictationPresenter.preview(of: entry.text, limit: 80)).lineLimit(1)
        Spacer(minLength: 0)
        if hovering {
          KeyHint(text: shortcut)
        } else {
          Text(entry.timestamp, style: Calendar.current.isDateInToday(entry.timestamp) ? .time : .date)
            .font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.5))
            .fixedSize()
        }
      }
      .font(.system(size: 13))
      .padding(.horizontal, 11)
      .frame(height: 34)
      .contentShape(Rectangle())
      .background(.white.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
    }
    .onHover { hovering = $0 }
    .help("Copy  \(shortcut)\n\(entry.text)")
    .accessibilityLabel("Copy \(entry.text)")
  }
}

private struct KeyHint: View {
  let text: String
  var inverted = false

  var body: some View {
    let ink: Color = inverted ? .black : .white
    Text(text).font(.system(size: 11, weight: .medium, design: .rounded))
      .foregroundStyle(ink.opacity(0.68))
      .padding(.horizontal, 5).frame(minWidth: 22, minHeight: 19)
      .background(ink.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
  }
}

private struct MenuHover: ViewModifier {
  @State private var hovering = false
  func body(content: Content) -> some View {
    content.contentShape(Rectangle())
      .background(.white.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
      .onHover { hovering = $0 }
  }
}

extension View {
  func menuHover() -> some View { modifier(MenuHover()) }
}
