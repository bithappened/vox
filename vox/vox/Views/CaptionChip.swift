import SwiftUI

// MARK: - Caption

/// What the display under the indicator says.
struct Caption: Equatable {
  enum Mark: Equatable { case light, check, warning }

  /// Captions of one kind only change their text. Another kind takes over with a fade.
  var kind: String
  var mark: Mark?
  var title: String
  var detail: String?
  /// Shows a running clock in place of the title.
  var clockStart: Date?
  /// A light passes over the text while vox works.
  var isWorking = false

  init?(_ state: StatusState, notice: String?, isWakingSlowly: Bool) {
    kind = state.kind
    if let notice {
      (kind, title) = ("remark-\(notice)", notice)
      return
    }
    switch state {
    case .hidden:
      return nil
    case .waking:
      guard isWakingSlowly else { return nil }
      (title, isWorking) = ("Starting the mic", true)
    case .recording(let start):
      (mark, clockStart) = (.light, start)
      title = Self.clock(Date().timeIntervalSince(start))
    case .transcribing:
      (title, isWorking) = ("Transcribing", true)
    case .success(let title, let detail):
      (mark, self.title, self.detail) = (.check, title, detail)
    case .notice(let title, let detail):
      (self.title, self.detail) = (title, detail)
    case .error(let title, let detail):
      (mark, self.title, self.detail) = (.warning, title, detail)
    }
  }

  static func clock(_ duration: TimeInterval) -> String {
    // The timeline fires on the second, sometimes a hair before it.
    let total = max(0, Int(duration + 0.05))
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}

// MARK: - Display

/// The line of text under the indicator: the clock while recording, then what happened.
/// It is a small display of dark glass, so it goes with every figure and reads on every
/// desktop. One display stays for the whole dictation and changes its size.
struct CaptionChip: View {
  @ObservedObject var viewModel: StatusViewModel
  /// Grows with a large figure, but far less than the figure does.
  var scale: CGFloat = 1
  /// Where the figure above has its middle. The display stays below it as long as its
  /// text fits into `width`.
  var center: CGFloat = CaptionChip.widest / 2
  var width: CGFloat = CaptionChip.widest

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// The built-in mic is live within a tenth of a second. The wait is worth a caption
  /// only on a mic that takes longer.
  @State private var isWakingSlowly = false
  /// The text on the display. It follows the caption a moment later, when the old text
  /// has faded, so that two texts never mix.
  @State private var shown: Caption?
  @State private var isTextVisible = true

  /// Room for two lines, always reserved, so the indicator above stays still when a
  /// second line appears.
  static let height: CGFloat = 50
  static let widest: CGFloat = 312

  var body: some View {
    let caption = Caption(
      viewModel.state, notice: viewModel.transientNotice, isWakingSlowly: isWakingSlowly)
    ZStack(alignment: .topLeading) {
      if let caption {
        let size = metrics.size(of: caption, within: width)
        let middle = min(max(center, size.width / 2), width - size.width / 2)
        let radius = min(size.height / 2, 15 * scale)
        DarkGlass(radius: radius)
          .overlay {
            let text = shown ?? caption
            CaptionLabel(caption: text, metrics: metrics, level: level, reduceMotion: reduceMotion)
              .frame(maxWidth: metrics.size(of: text, within: width).width - 2 * metrics.padding)
              .fixedSize()
              .id(text.kind)
              .transition(.identity)
              .opacity(isTextVisible ? 1 : 0)
              // The red light shines within the glass, not on the page around it.
              .frame(width: size.width, height: size.height)
              .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
          }
          .frame(width: size.width, height: size.height)
          .offset(x: middle - size.width / 2)
          .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.86, anchor: anchor)))
      }
    }
    .frame(width: width, height: Self.height * scale, alignment: .topLeading)
    .environment(\.colorScheme, .dark)
    .animation(
      reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.76),
      value: caption?.kind)
    .onChange(of: caption) { change(to: $0) }
    .task(id: viewModel.state.kind) {
      isWakingSlowly = false
      guard viewModel.state == .waking else { return }
      try? await Task.sleep(nanoseconds: 250_000_000)
      if !Task.isCancelled { isWakingSlowly = true }
    }
  }

  private var metrics: CaptionMetrics { CaptionMetrics(scale: scale) }
  private var anchor: UnitPoint { UnitPoint(x: center / max(width, 1), y: 0) }

  private func change(to next: Caption?) {
    guard let next, let old = shown, old.kind != next.kind else {
      shown = next
      isTextVisible = true
      return
    }
    withAnimation(.easeOut(duration: 0.07)) { isTextVisible = false }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      shown = Caption(viewModel.state, notice: viewModel.transientNotice, isWakingSlowly: isWakingSlowly)
      withAnimation(.easeOut(duration: 0.16)) { isTextVisible = true }
    }
  }

  /// The voice, for the recording light.
  private var level: CGFloat { max(0, min(1, (CGFloat(viewModel.level) - 0.14) / 0.5)) }
}

// MARK: - Measures

struct CaptionMetrics {
  let scale: CGFloat

  var padding: CGFloat { 13 * scale }
  var gap: CGFloat { 7 * scale }
  var titleSize: CGFloat { 12.5 * scale }
  var detailSize: CGFloat { 11 * scale }

  func markWidth(_ mark: Caption.Mark?) -> CGFloat {
    switch mark {
    case nil: return 0
    case .light: return 8 * scale
    case .check: return 11 * scale
    case .warning: return 14 * scale
    }
  }

  /// The size of the display. It is worked out ahead of the layout, so that the glass can
  /// grow or shrink to it while the texts change over.
  func size(of caption: Caption, within limit: CGFloat) -> CGSize {
    let text = max(
      Self.width(caption.title, titleSize, .semibold),
      caption.detail.map { Self.width($0, detailSize, .regular) } ?? 0)
    let mark = caption.mark == nil ? 0 : markWidth(caption.mark) + gap
    return CGSize(
      width: min(ceil(text + mark + 2 * padding) + 2, limit),
      height: (caption.detail == nil ? 28 : 45) * scale)
  }

  private static func width(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
    let plain = NSFont.systemFont(ofSize: size, weight: weight)
    let font = plain.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
    // Digits are drawn equally wide, so the clock doesn't tremble.
    let shape = String(text.map { $0.isNumber ? "0" : $0 })
    return (shape as NSString).size(withAttributes: [.font: font]).width
  }
}

// MARK: - Text

private struct CaptionLabel: View {
  let caption: Caption
  let metrics: CaptionMetrics
  let level: CGFloat
  let reduceMotion: Bool

  var body: some View {
    HStack(spacing: metrics.gap) {
      if let mark = caption.mark { markView(mark).frame(width: metrics.markWidth(mark)) }
      VStack(alignment: caption.mark == nil ? .center : .leading, spacing: 0.5 * metrics.scale) {
        title.font(.system(size: metrics.titleSize, weight: .semibold, design: .rounded))
        if let detail = caption.detail {
          Text(detail)
            .font(.system(size: metrics.detailSize, design: .rounded))
            .foregroundStyle(.white.opacity(0.64))
        }
      }
      .lineLimit(1)
    }
    .foregroundStyle(.white.opacity(0.96))
  }

  @ViewBuilder
  private var title: some View {
    if let start = caption.clockStart {
      TimelineView(.periodic(from: start, by: 1)) { timeline in
        let time = Caption.clock(timeline.date.timeIntervalSince(start))
        Text(time)
          .monospacedDigit()
          .contentTransition(reduceMotion ? .identity : .numericText())
          .animation(.spring(response: 0.3, dampingFraction: 0.9), value: time)
      }
    } else if caption.isWorking {
      ShimmeringText(caption.title, isMoving: !reduceMotion)
    } else {
      Text(caption.title)
    }
  }

  @ViewBuilder
  private func markView(_ mark: Caption.Mark) -> some View {
    switch mark {
    case .light: RecordingLight(level: level, size: 8 * metrics.scale, isBreathing: !reduceMotion)
    case .check: CheckMark(size: 11 * metrics.scale, draws: !reduceMotion)
    case .warning:
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 12 * metrics.scale, weight: .semibold))
        .foregroundStyle(Color(red: 1, green: 0.70, blue: 0.22))
        .shadow(color: Color(red: 1, green: 0.55, blue: 0.1).opacity(0.55), radius: 4 * metrics.scale)
    }
  }
}

/// The red light of a recorder. It glows with the voice, which shows that the mic hears,
/// and breathes slowly in a pause.
private struct RecordingLight: View {
  let level: CGFloat
  let size: CGFloat
  let isBreathing: Bool
  @State private var isBright = false

  var body: some View {
    let red = Color(red: 1, green: 0.23, blue: 0.19)
    ZStack {
      Circle()
        .fill(red)
        .frame(width: size * 1.9, height: size * 1.9)
        .blur(radius: size * 0.55)
        .scaleEffect(0.8 + 0.7 * level)
        .opacity(0.35 + 0.45 * level)
      Circle()
        .fill(
          RadialGradient(
            colors: [Color(red: 1, green: 0.72, blue: 0.66), red, Color(red: 0.86, green: 0.10, blue: 0.10)],
            center: UnitPoint(x: 0.40, y: 0.34), startRadius: 0, endRadius: size * 0.62)
        )
        .frame(width: size, height: size)
    }
    .frame(width: size, height: size)
    .animation(.linear(duration: 0.09), value: level)
    .opacity(isBright ? 1 : 0.72)
    .onAppear {
      guard isBreathing else {
        isBright = true
        return
      }
      withAnimation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true)) { isBright = true }
    }
  }
}

/// A check mark that draws itself.
private struct CheckMark: View {
  let size: CGFloat
  let draws: Bool
  @State private var isDrawn = false

  var body: some View {
    let green = Color(red: 0.36, green: 0.90, blue: 0.50)
    Path { path in
      path.move(to: CGPoint(x: 0.04 * size, y: 0.55 * size))
      path.addLine(to: CGPoint(x: 0.36 * size, y: 0.86 * size))
      path.addLine(to: CGPoint(x: 0.96 * size, y: 0.14 * size))
    }
    .trim(from: 0, to: isDrawn || !draws ? 1 : 0)
    .stroke(green, style: StrokeStyle(lineWidth: size * 0.19, lineCap: .round, lineJoin: .round))
    .shadow(color: green.opacity(0.7), radius: size * 0.35)
    .frame(width: size, height: size)
    .onAppear { withAnimation(.easeOut(duration: 0.30).delay(0.14)) { isDrawn = true } }
  }
}

/// Text with a soft light passing over it, for work in progress.
private struct ShimmeringText: View {
  private let text: String
  private let isMoving: Bool

  init(_ text: String, isMoving: Bool) {
    self.text = text
    self.isMoving = isMoving
  }

  var body: some View {
    if isMoving {
      Text(text)
        .foregroundStyle(.white.opacity(0.5))
        .overlay {
          TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            // One pass every 1.6 s, from off the left edge to off the right.
            let pass = timeline.date.timeIntervalSinceReferenceDate
              .truncatingRemainder(dividingBy: 1.6) / 1.6
            Text(text).mask {
              GeometryReader { geometry in
                LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                  .frame(width: geometry.size.width * 0.6)
                  .offset(x: geometry.size.width * (pass * 1.6 - 0.6))
              }
            }
          }
        }
    } else {
      Text(text)
    }
  }
}

// MARK: - Glass

/// Dark glass with light on its upper edge, like Rover's visor.
private struct DarkGlass: View {
  let radius: CGFloat
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let ink = Color(red: 0.045, green: 0.050, blue: 0.066)
    let isSolid = reduceTransparency || contrast == .increased
    ZStack {
      if !isSolid { shape.fill(.regularMaterial) }
      shape.fill(ink.opacity(isSolid ? 1 : 0.72))
      shape.fill(
        LinearGradient(
          stops: [
            .init(color: .white.opacity(0.15), location: 0), .init(color: .white.opacity(0.03), location: 0.42),
            .init(color: .clear, location: 0.55)
          ],
          startPoint: .top, endPoint: .bottom))
      shape.strokeBorder(
        LinearGradient(
          colors: [.white.opacity(isSolid ? 0.6 : 0.40), .white.opacity(isSolid ? 0.4 : 0.08)],
          startPoint: .top, endPoint: .bottom),
        lineWidth: 0.75)
    }
    // The shadow comes from the shape alone. Taken from the text and the translucent
    // material together, it reads as a muddy box.
    .background(
      shape
        .fill(ink)
        .shadow(color: .black.opacity(0.30), radius: 1, y: 0.5)
        .shadow(color: .black.opacity(0.26), radius: 9, y: 4)
        .mask(ShadowOnly(radius: radius)))
  }
}

/// Lets a shape's shadow through but not the shape, which would darken the glass above.
private struct ShadowOnly: View {
  let radius: CGFloat

  var body: some View {
    Rectangle()
      .padding(-40)
      .overlay(
        RoundedRectangle(cornerRadius: radius, style: .continuous).inset(by: 0.5).blendMode(.destinationOut))
      .compositingGroup()
  }
}
