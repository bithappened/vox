import SwiftUI

/// A list of words as removable chips, with a field at the end for the next one.
struct VocabularyField: View {
  @Binding var words: [String]
  @State private var draft = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !words.isEmpty {
        FlowLayout(spacing: 6) {
          ForEach(words, id: \.self) { word in
            chip(word).transition(.scale(scale: 0.8).combined(with: .opacity))
          }
        }
      }
      TextField("", text: $draft, prompt: Text(words.isEmpty ? "For example: Kubernetes, Anaïs, SwiftUI" : "Add another"))
        .textFieldStyle(.plain)
        .labelsHidden()
        .onSubmit(add)
        .accessibilityLabel("Add a word")
        .onChange(of: draft) { text in if text.hasSuffix(",") { add() } }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .animation(.spring(response: 0.28, dampingFraction: 0.85), value: words)
  }

  private func chip(_ word: String) -> some View {
    HStack(spacing: 5) {
      Text(word).lineLimit(1)
      Button(action: { words.removeAll { $0 == word } }, label: {
        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
          .frame(width: 12, height: 12).contentShape(Rectangle())
      })
      .buttonStyle(.plain)
      .accessibilityLabel("Remove \(word)")
    }
    .padding(.leading, 9)
    .padding(.trailing, 6)
    .padding(.vertical, 4)
    .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.14)))
  }

  /// Takes several at once, so a list can be pasted.
  private func add() {
    let new = draft.split { $0 == "," || $0.isNewline }
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { word in !word.isEmpty && !words.contains { $0.caseInsensitiveCompare(word) == .orderedSame } }
    words += new
    draft = ""
  }
}

/// Lays views out like words in a paragraph.
struct FlowLayout: Layout {
  var spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let places = arrange(subviews, width: proposal.width ?? 400)
    let height = zip(places, subviews).map { $0.y + $1.sizeThatFits(.unspecified).height }.max() ?? 0
    return CGSize(width: proposal.width ?? 400, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (place, view) in zip(arrange(subviews, width: bounds.width), subviews) {
      view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified)
    }
  }

  private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGPoint] {
    var places: [CGPoint] = []
    var corner = CGPoint.zero
    var rowHeight: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if corner.x > 0 && corner.x + size.width > width {
        corner = CGPoint(x: 0, y: corner.y + rowHeight + spacing)
        rowHeight = 0
      }
      places.append(corner)
      corner.x += size.width + spacing
      rowHeight = max(rowHeight, size.height)
    }
    return places
  }
}
