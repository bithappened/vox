import SwiftUI

struct MenuGallery: View {
  @ObservedObject var model: SettingsModel
  let done: () -> Void

  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Button(action: done) {
          Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
            .frame(width: 27, height: 27).menuHover()
        }
        .accessibilityLabel("Back")
        Text("Indicator").font(.system(size: 16, weight: .semibold))
        Spacer()
        Button("Done", action: done).foregroundStyle(model.style.accentColor)
      }
      LazyVGrid(columns: Array(repeating: GridItem(.fixed(82)), count: 4), spacing: 14) {
        ForEach(RecordingAnimationStyle.families) { family in
          let selected = model.style.family == family
          let style = model.settings.preferredVariant(of: family)
          Button { model.selectFamily(family) } label: {
            VStack(spacing: 6) {
              let edge = RoundedRectangle(cornerRadius: 10, style: .continuous)
              StylePortrait(style: style)
                .clipShape(edge)
                .overlay(edge.strokeBorder(.white.opacity(0.12)))
                .overlay(edge.inset(by: -2).stroke(style.accentColor, lineWidth: selected ? 2 : 0))
              Text(family.displayName).font(.system(size: 11, weight: .medium)).lineLimit(1)
                .foregroundStyle(selected ? style.accentColor : .white.opacity(0.8))
            }
            .frame(width: 82, height: 80)
            .menuHover()
          }
          .help(style.menuDescription)
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      Divider()
      if !model.style.variants.isEmpty {
        Picker("View", selection: $model.style) {
          ForEach(model.style.variants) { Text($0.variantName).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().buttonStyle(.automatic).frame(maxWidth: .infinity)
      }
      HStack(spacing: 12) {
        Picker("Size", selection: $model.size) {
          ForEach(IndicatorSize.allCases) { Text($0.displayName).tag($0) }
        }
        Picker("Position", selection: $model.position) {
          ForEach(model.positions, id: \.self) { Text($0.displayName).tag($0) }
        }
        .disabled(model.size == .fullScreen)
      }
      .buttonStyle(.automatic)
      .controlSize(.regular)
      .font(.system(size: 12))
      Text("Drag a smaller indicator to save its position.")
        .font(.system(size: 12)).foregroundStyle(.secondary)
    }
    .padding(18)
  }
}
