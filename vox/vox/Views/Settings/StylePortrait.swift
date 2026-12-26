import SwiftUI

/// The small picture of a style on the Indicator page: its figure at night, the way the
/// large preview above it plays the style.
struct StylePortrait: View {
  nonisolated static let size = CGSize(width: 76, height: 54)

  let style: RecordingAnimationStyle
  @ObservedObject private var album = PortraitAlbum.shared

  var body: some View {
    ZStack {
      NightSky()
      if style.isAmbient {
        AuroraPortrait()
      } else if let image = album.images[style] {
        Image(decorative: image, scale: PortraitAlbum.pixelsPerPoint)
          .transition(.opacity)
      } else {
        // While its picture is made, and on a Mac that can't make one.
        Image(systemName: style.symbolName)
          .font(.system(size: 17))
          .foregroundStyle(style.accentColor)
      }
    }
    .frame(width: Self.size.width, height: Self.size.height)
    .animation(.easeOut(duration: 0.25), value: album.images[style] != nil)
    .onAppear { album.fill() }
  }
}

/// What the previews are shown on. Most of the styles are made of light, which needs
/// something dark behind it.
struct NightSky: View {
  var body: some View {
    LinearGradient(
      colors: [
        Color(red: 0.13, green: 0.14, blue: 0.21), Color(red: 0.07, green: 0.07, blue: 0.12)
      ],
      startPoint: .top, endPoint: .bottom)
  }
}

/// A screen with light along its edges.
private struct AuroraPortrait: View {
  var body: some View {
    let edge = RoundedRectangle(cornerRadius: 9, style: .continuous)
    let light = AngularGradient(
      colors: [
        Color(red: 0.30, green: 0.95, blue: 0.70), Color(red: 0.28, green: 0.75, blue: 0.95),
        Color(red: 0.62, green: 0.45, blue: 0.98), Color(red: 0.95, green: 0.45, blue: 0.80),
        Color(red: 0.30, green: 0.95, blue: 0.70)
      ],
      center: .center, angle: .degrees(35))
    ZStack {
      edge.stroke(light, lineWidth: 9).blur(radius: 6).opacity(0.75)
      edge.stroke(light, lineWidth: 4).blur(radius: 1.6)
    }
  }
}

// MARK: - Pictures

/// Pictures of the figures, made once per launch, when the page is first opened.
///
/// They come from the same shaders as the moving figures, so they can't go out of date.
/// A scene hears a made-up voice for a few seconds without being shown, and the frame it
/// ends on is the picture.
@MainActor
final class PortraitAlbum: ObservableObject {
  static let shared = PortraitAlbum()
  nonisolated static let pixelsPerPoint: CGFloat = 2

  @Published private(set) var images: [RecordingAnimationStyle: CGImage] = [:]
  private var isFilling = false
  /// Not the queue that prepares the large preview, which shouldn't have to wait.
  private let queue = DispatchQueue(label: "vox.portraits", qos: .utility)

  func fill() {
    guard !isFilling else { return }
    isFilling = true
    for style in RecordingAnimationStyle.allCases where !style.isAmbient {
      queue.async {
        guard let image = Self.picture(of: style) else { return }
        DispatchQueue.main.async { self.images[style] = image }
      }
    }
  }

  nonisolated static func picture(of style: RecordingAnimationStyle) -> CGImage? {
    style.scene.flatMap { picture(of: $0, field: style.showsField) }
  }

  private nonisolated static func picture<Scene: ShaderScene>(of type: Scene.Type, field: Bool) -> CGImage? {
    var scene = Scene()
    // Up to a second longer, if that moment falls into a blink.
    for step in 0...264 where step <= 204 || !scene.eyesAreOpen {
      let time = Double(step) / 60
      scene.advance(to: 1000 + time, IndicatorInput(level: DemoDictation.voice(at: time), showsField: field))
    }
    if field {
      let size = StylePortrait.size.applying(.init(scaleX: pixelsPerPoint, y: pixelsPerPoint))
      return Scene.painter?.image(scene.uniforms(for: size), size: size, detail: 3)?.image
    }
    let (center, height) = Scene.portrait
    let frame = Scene.designSize
    let scale = StylePortrait.size.height * pixelsPerPoint / height
    let size = CGSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
    let width = StylePortrait.size.width * pixelsPerPoint
    let part = CGRect(
      x: center.x * scale - width / 2, y: (center.y - height / 2) * scale, width: width, height: height * scale)
    return Scene.painter?.image(scene.uniforms(for: size), size: size, detail: 3)?.image
      .cropping(to: part.integral)
  }
}
