import AppKit
import SwiftUI

/// Shows the shortcut as key caps. A click makes it wait for a new one.
struct ShortcutField: View {
  @ObservedObject var model: SettingsModel
  var forSize = false
  private var shortcut: Shortcut { forSize ? model.sizeShortcut : model.shortcut }
  @State private var isListening = false
  @State private var monitor: Any?
  @State private var wiggle: CGFloat = 0

  var body: some View {
    Button(action: { isListening ? stop() : listen() }, label: {
      Group {
        if isListening {
          Text("Press the new shortcut").foregroundStyle(.secondary)
        } else {
          KeyCaps(shortcut.keyCaps)
        }
      }
      .frame(minWidth: 92, minHeight: 22)
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color.primary.opacity(isListening ? 0.03 : 0.05)))
      .overlay(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .strokeBorder(isListening ? Color.accentColor : .clear, lineWidth: 1.5))
      .contentShape(Rectangle())
    })
    .buttonStyle(.plain)
    .modifier(Wiggle(progress: wiggle))
    .help(isListening ? "Esc keeps the old one" : "Click to change")
    .accessibilityLabel("\(forSize ? "Full Screen" : "Recording") shortcut, \(shortcut.displayName)")
    .accessibilityHint("Changes the shortcut")
    .onDisappear(perform: stop)
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
  }

  private func listen() {
    isListening = true
    if forSize { model.beginSizeShortcutCapture() } else { model.beginShortcutCapture() }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      let escape: UInt16 = 53
      if event.keyCode == escape && event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) {
        stop()
      } else if accept(Shortcut(event: event)) {
        endListening()
      } else {
        withAnimation(.linear(duration: 0.35)) { wiggle += 1 }
      }
      return nil
    }
  }

  private func accept(_ shortcut: Shortcut) -> Bool {
    forSize ? model.finishSizeShortcutCapture(shortcut) : model.finishShortcutCapture(shortcut)
  }

  private func stop() {
    guard isListening else { return }
    if forSize { model.cancelSizeShortcutCapture() } else { model.cancelShortcutCapture() }
    endListening()
  }

  private func endListening() {
    isListening = false
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }
}

/// The side-to-side shake macOS uses for "no".
private struct Wiggle: GeometryEffect {
  var progress: CGFloat
  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(CGAffineTransform(translationX: 5 * sin(progress * .pi * 6), y: 0))
  }
}

/// Keyboard keys drawn as small caps, one per key.
struct KeyCaps: View {
  private let caps: [String]
  init(_ caps: [String]) { self.caps = caps }

  var body: some View {
    HStack(spacing: 3) {
      ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
        Text(cap)
          .font(.system(size: 12, weight: .medium, design: .rounded))
          .frame(minWidth: 14)
          .padding(.horizontal, 4)
          .padding(.vertical, 2)
          .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
              .fill(Color(nsColor: .controlBackgroundColor))
              .shadow(color: .black.opacity(0.22), radius: 0.5, y: 0.75))
          .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
              .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
      }
    }
  }
}
