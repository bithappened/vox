import SwiftUI

/// Everything vox has transcribed, newest first, grouped by day.
struct HistoryView: View {
  @StateObject private var model: HistoryModel
  @FocusState private var isSearching: Bool

  init(history: TranscriptionHistory = .shared) {
    _model = StateObject(wrappedValue: HistoryModel(history: history))
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      if model.days.isEmpty {
        emptyState
      } else {
        list
      }
      if let deleted = model.deleted { undoBar(deleted) }
    }
    .frame(minWidth: 520, idealWidth: 680, minHeight: 360, idealHeight: 560)
    .onAppear {
      model.reload()
      isSearching = true
    }
  }

  // MARK: Header

  private var header: some View {
    HStack(spacing: 12) {
      HStack(spacing: 7) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search", text: $model.query)
          .textFieldStyle(.plain)
          .focused($isSearching)
        if !model.query.isEmpty {
          Button(action: { model.query = "" }, label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
          })
          .buttonStyle(.plain)
          .accessibilityLabel("Clear the search")
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

      Text(model.summary.text).font(.callout).foregroundStyle(.secondary).monospacedDigit().fixedSize()
        .help(model.summary.detail)

      Menu {
        Button("Export as Text…") { model.export() }
        Divider()
        Button("Delete All…", role: .destructive) { model.deleteAll() }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .disabled(model.isEmpty)
      .accessibilityLabel("More")
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
  }

  // MARK: List

  private var list: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
        ForEach(model.days) { day in
          Section {
            ForEach(day.entries) { entry in
              HistoryRow(entry: entry, query: model.query, model: model)
              Divider().padding(.leading, 84).padding(.trailing, 18).opacity(0.6)
            }
          } header: {
            Text(day.title)
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 18)
              .padding(.top, 14)
              .padding(.bottom, 6)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(.bar)
          }
        }
      }
      .padding(.bottom, 12)
    }
  }

  private var emptyState: some View {
    VStack(spacing: 10) {
      Image(systemName: model.isEmpty ? "waveform" : "magnifyingglass")
        .font(.system(size: 38, weight: .light))
        .foregroundStyle(.tertiary)
      if model.isEmpty {
        Text("Nothing here yet").font(.headline)
        Text("What you dictate is kept here, on this Mac.").foregroundStyle(.secondary)
      } else {
        Text("No match for “\(model.query)”").font(.headline)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func undoBar(_ entry: TranscriptionEntry) -> some View {
    HStack {
      Text("Deleted “\(DictationPresenter.preview(of: entry.text, limit: 40))”").lineLimit(1)
      Spacer()
      Button("Undo") { model.undoDelete() }.keyboardShortcut("z", modifiers: .command)
    }
    .font(.callout)
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
    .background(.bar)
    .overlay(alignment: .top) { Divider() }
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }
}

// MARK: - Summary

/// How much the user has dictated, and how much typing that saved.
struct HistorySummary: Equatable {
  /// What people type on average, in words per minute.
  private static let typingSpeed = 40.0

  private(set) var text = ""
  private(set) var detail = ""

  init(_ entries: [TranscriptionEntry]) {
    guard !entries.isEmpty else { return }
    let words = entries.reduce(0) { $0 + $1.wordCount }
    text = "\(words.formatted()) \(words == 1 ? "word" : "words")"

    // Entries from early versions don't say how long they took.
    let timed = entries.filter { $0.duration != nil }
    let talking = timed.reduce(0) { $0 + ($1.duration ?? 0) }
    let typing = Double(timed.reduce(0) { $0 + $1.wordCount }) / Self.typingSpeed * 60
    guard typing - talking >= 5 * 60 else { return }
    text += " · \(Self.time(typing - talking)) of typing saved"
    detail = "\(timed.count.formatted()) dictations in \(Self.time(talking)). Typing them at "
      + "\(Int(Self.typingSpeed)) words a minute would have taken \(Self.time(typing))."
  }

  static func time(_ seconds: TimeInterval) -> String {
    let minutes = Int((seconds / 60).rounded())
    return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
  }
}

// MARK: - Row

private struct HistoryRow: View {
  let entry: TranscriptionEntry
  let query: String
  @ObservedObject var model: HistoryModel
  @State private var isHovered = false

  private static let time: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .none
    formatter.timeStyle = .short
    return formatter
  }()

  private var isCopied: Bool { model.copied == entry.id }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 14) {
      VStack(alignment: .trailing, spacing: 2) {
        Text(Self.time.string(from: entry.timestamp)).font(.system(size: 11)).foregroundStyle(.secondary)
        if let duration = entry.duration {
          Text(Caption.clock(duration)).font(.system(size: 11)).foregroundStyle(.tertiary)
        }
      }
      .monospacedDigit()
      .frame(width: 52, alignment: .trailing)

      Transcript(text: HistoryModel.highlighted(entry.text, query: query))
        .frame(maxWidth: .infinity, alignment: .leading)

      HStack(spacing: 2) {
        rowButton(isCopied ? "checkmark" : "doc.on.doc", "Copy", tint: isCopied ? .green : .secondary) {
          model.copy(entry)
        }
        rowButton("trash", "Delete", tint: .secondary) { model.delete(entry) }
      }
      .opacity(isHovered || isCopied ? 1 : 0)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
    .background(Color.primary.opacity(isHovered ? 0.035 : 0))
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .contextMenu {
      Button("Copy") { model.copy(entry) }
      Button("Delete", role: .destructive) { model.delete(entry) }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAction(named: "Copy") { model.copy(entry) }
    .accessibilityAction(named: "Delete") { model.delete(entry) }
  }

  private func rowButton(
    _ symbol: String, _ name: String, tint: Color, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(tint)
        .frame(width: 26, height: 22)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(name)
    .accessibilityLabel(name)
  }
}

/// A transcript, cut after a few lines with a way to see the rest.
private struct Transcript: View {
  let text: AttributedString
  @State private var isExpanded = false
  @State private var isCut = false

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      styled
        .lineLimit(isExpanded ? nil : 5)
        .textSelection(.enabled)
        .background { if !isExpanded { measure } }
      if isCut {
        Button(isExpanded ? "Show Less" : "Show More") { isExpanded.toggle() }
          .buttonStyle(.link)
          .font(.system(size: 12))
      }
    }
  }

  private var styled: some View { Text(text).font(.system(size: 13)).lineSpacing(2) }

  /// Lays out the whole text, unseen, to find out whether some of it is missing.
  private var measure: some View {
    GeometryReader { shown in
      styled
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { whole in
          Color.clear
            .onAppear { isCut = whole.size.height > shown.size.height + 1 }
            .onChange(of: whole.size.height - shown.size.height) { isCut = $0 > 1 }
        })
        .hidden()
    }
    .accessibilityHidden(true)
  }
}

// MARK: - Model

@MainActor
final class HistoryModel: ObservableObject {
  struct Day: Identifiable {
    let id: Date
    let title: String
    var entries: [TranscriptionEntry]
  }

  @Published var query = "" { didSet { if query != oldValue { regroup() } } }
  @Published private(set) var days: [Day] = []
  @Published private(set) var summary = HistorySummary([])
  @Published private(set) var isEmpty = true
  @Published private(set) var copied: UUID?
  /// The entry deleted last, while it can still come back.
  @Published private(set) var deleted: TranscriptionEntry?

  private let history: TranscriptionHistory
  private let recordings: PendingRecordingStore
  private var observer: NSObjectProtocol?
  private var undoTimer: Timer?

  init(history: TranscriptionHistory, recordings: PendingRecordingStore = .shared) {
    self.history = history
    self.recordings = recordings
    observer = NotificationCenter.default.addObserver(
      forName: TranscriptionHistory.didChange, object: history, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
  }

  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

  func reload() {
    let entries = history.getEntries()
    isEmpty = entries.isEmpty
    summary = HistorySummary(entries)
    regroup()
  }

  private func regroup() {
    days = Self.group(Self.matching(history.getEntries(), query: query))
  }

  /// Every word of the query has to occur, in any order. Accents don't matter.
  nonisolated static func matching(_ entries: [TranscriptionEntry], query: String) -> [TranscriptionEntry] {
    let words = query.split(whereSeparator: \.isWhitespace)
    guard !words.isEmpty else { return entries }
    return entries.filter { entry in
      words.allSatisfy { entry.text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
  }

  nonisolated static func group(
    _ entries: [TranscriptionEntry], now: Date = Date(), calendar: Calendar = .current
  ) -> [Day] {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.dateStyle = .full
    formatter.timeStyle = .none
    formatter.doesRelativeDateFormatting = false
    var days: [Day] = []
    for entry in entries {
      let day = calendar.startOfDay(for: entry.timestamp)
      if days.last?.id == day {
        days[days.count - 1].entries.append(entry)
        continue
      }
      let title: String
      if calendar.isDate(day, inSameDayAs: now) {
        title = "Today"
      } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
        calendar.isDate(day, inSameDayAs: yesterday) {
        title = "Yesterday"
      } else {
        title = formatter.string(from: day)
      }
      days.append(Day(id: day, title: title, entries: [entry]))
    }
    return days
  }

  nonisolated static func highlighted(_ text: String, query: String) -> AttributedString {
    var result = AttributedString(text)
    for word in query.split(whereSeparator: \.isWhitespace) {
      var start = result.startIndex
      while let match = result[start...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
        result[match].backgroundColor = .yellow.opacity(0.35)
        start = match.upperBound
      }
    }
    return result
  }

  // MARK: Actions

  func copy(_ entry: TranscriptionEntry) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(entry.text, forType: .string)
    copied = entry.id
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
      if self.copied == entry.id { self.copied = nil }
    }
  }

  func delete(_ entry: TranscriptionEntry) {
    history.deleteEntry(id: entry.id)
    withAnimation(.easeOut(duration: 0.2)) { deleted = entry }
    undoTimer?.invalidate()
    undoTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { withAnimation { self?.deleted = nil } }
    }
  }

  func undoDelete() {
    guard let entry = deleted else { return }
    history.restore(entry)
    undoTimer?.invalidate()
    withAnimation(.easeOut(duration: 0.2)) { deleted = nil }
  }

  func deleteAll() {
    let alert = NSAlert()
    alert.messageText = "Delete all transcripts?"
    alert.informativeText = "Your last recording goes too. This can’t be undone."
    alert.alertStyle = .warning
    alert.addButton(withTitle: "Delete All").hasDestructiveAction = true
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    history.clearHistory()
    recordings.removeLast()
    deleted = nil
  }

  func export() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "vox transcripts.txt"
    panel.allowedContentTypes = [.plainText]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    let text = history.getEntries().reversed()
      .map { "\(formatter.string(from: $0.timestamp))\n\($0.text)\n" }
      .joined(separator: "\n")
    do {
      try Data(text.utf8).write(to: url, options: .atomic)
    } catch {
      NSAlert(error: error).runModal()
    }
  }
}

// MARK: - Window

@MainActor
final class HistoryWindowController: NSObject, NSWindowDelegate {
  private let history: TranscriptionHistory
  private(set) var window: NSWindow?

  init(history: TranscriptionHistory = .shared) { self.history = history }

  func show() {
    let window = window ?? build()
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  /// A closed window that is kept would sort all entries again after every dictation.
  func windowWillClose(_ notification: Notification) { window = nil }

  private func build() -> NSWindow {
    let window = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(history: history)))
    window.title = "History"
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.setContentSize(NSSize(width: 680, height: 560))
    window.center()
    window.setFrameAutosaveName("vox-history")
    self.window = window
    return window
  }
}
