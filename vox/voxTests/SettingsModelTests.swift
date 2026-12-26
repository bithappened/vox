import Carbon.HIToolbox
import XCTest

@testable import vox

@MainActor
final class SettingsModelTests: XCTestCase {
  private var sandbox: Sandbox!
  private var settings: SettingsManager!

  override func setUp() async throws {
    sandbox = Sandbox()
    settings = SettingsManager(defaults: sandbox.defaults, credentialStore: InMemoryCredentialStore())
  }

  override func tearDown() async throws { sandbox.remove() }

  private func model(
    hooks: SettingsModel.Hooks = .init(), verdict: KeyCheck.Verdict = .accepted
  ) -> SettingsModel {
    SettingsModel(settings: settings, hooks: hooks, checkKey: { _ in verdict })
  }

  private let option5 = Shortcut(keyCode: UInt32(kVK_ANSI_5), modifiers: UInt32(optionKey | controlKey))
  private let key = "sk-test-0123456789abcdef"

  // MARK: Changes apply at once

  func testEveryChangeIsStoredImmediately() {
    let model = model()
    model.behavior = .hold
    model.playsSounds = false
    model.language = "de"
    model.vocabulary = ["Kubo", " Kubo ", "", "vox"]
    model.style = .fireflies
    model.size = .large
    model.position = .bottomLeft

    XCTAssertEqual(settings.getHotkeyBehavior(), .hold)
    XCTAssertFalse(settings.getSoundFeedback())
    XCTAssertEqual(settings.getLanguagePreference(), "de")
    XCTAssertEqual(settings.getVocabulary(), ["Kubo", "vox"])
    XCTAssertEqual(settings.getAnimationStyle(), .fireflies)
    XCTAssertEqual(settings.getIndicatorSize(), .large)
    XCTAssertEqual(settings.getPosition(), .bottomLeft)
  }

  func testStyleAndSizeReachTheRunningApp() {
    var changes = 0
    let model = model(hooks: .init(styleDidChange: { changes += 1 }))
    model.style = .vuMeter
    model.size = .small
    XCTAssertEqual(changes, 2)
  }

  func testReloadPicksUpWhatTheMenuChanged() {
    let model = model()
    settings.saveAnimationStyle(.constellation)
    settings.savePosition(.centerTop)
    model.reload()
    XCTAssertEqual(model.style, .constellation)
    XCTAssertEqual(model.position, .centerTop)
  }

  // MARK: Shortcut

  func testANewShortcutIsStoredAndClaimed() {
    var claimed: [Shortcut] = []
    let settings = settings!
    let model = model(hooks: .init(claimShortcut: {
      claimed.append(settings.getShortcut())
      return true
    }))
    XCTAssertTrue(model.finishShortcutCapture(option5))
    XCTAssertEqual(model.shortcut, option5)
    XCTAssertEqual(claimed, [option5])
  }

  func testAPlainLetterIsRefused() {
    let model = model()
    XCTAssertFalse(model.finishShortcutCapture(Shortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: 0)))
    XCTAssertEqual(settings.getShortcut(), .standard)
    XCTAssertNotNil(model.shortcutProblem)
  }

  /// ⌘C as a global shortcut would end copying everywhere.
  func testCommandWithOneKeyIsLeftToOtherApps() {
    let model = model()
    XCTAssertFalse(model.finishShortcutCapture(Shortcut(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey))))
    XCTAssertEqual(settings.getShortcut(), .standard)
    XCTAssertFalse(Shortcut(keyCode: UInt32(kVK_F13), modifiers: UInt32(cmdKey)).isUsedByMostApps)
    XCTAssertFalse(Shortcut.standard.isUsedByMostApps)
  }

  func testAShortcutAnotherAppHasIsGivenBack() {
    let model = model(hooks: .init(claimShortcut: { false }))
    XCTAssertFalse(model.finishShortcutCapture(option5))
    XCTAssertEqual(settings.getShortcut(), .standard)
    XCTAssertEqual(model.shortcut, .standard)
  }

  func testTheOldShortcutIsReleasedWhileANewOneIsPressed() {
    var events: [String] = []
    let model = model(hooks: .init(
      claimShortcut: { events.append("claim"); return true }, releaseShortcut: { events.append("release") }))
    model.beginShortcutCapture()
    model.cancelShortcutCapture()
    XCTAssertEqual(events, ["release", "claim"])
  }

  // MARK: API key

  func testAGoodKeyIsStored() async {
    let model = model()
    let saved = await model.saveKey("  \(key)\n")
    XCTAssertTrue(saved)
    XCTAssertEqual(settings.getAPIKey(), key)
    XCTAssertEqual(model.key, .stored(hint: "sk-…cdef", verdict: .accepted))
  }

  func testARejectedKeyLeavesTheOldOneInPlace() async {
    settings.saveAPIKey(key)
    let model = model(verdict: .rejected)
    let saved = await model.saveKey("sk-test-another-wrong-key-0000")
    XCTAssertFalse(saved)
    XCTAssertEqual(settings.getAPIKey(), key)
    XCTAssertNotNil(model.keyProblem)
  }

  func testAKeyIsStoredWhenOpenAICantBeReached() async {
    let model = model(verdict: .unreachable)
    let saved = await model.saveKey(key)
    XCTAssertTrue(saved, "being offline says nothing about the key")
  }

  func testSomethingThatIsNoKeyIsNeverSent() async {
    var asked = false
    let model = SettingsModel(settings: settings, checkKey: { _ in asked = true; return .accepted })
    let saved = await model.saveKey("https://platform.openai.com/api-keys")
    XCTAssertFalse(saved)
    XCTAssertFalse(asked)
  }

  func testRemovingTheKey() {
    settings.saveAPIKey(key)
    let model = model()
    model.removeKey()
    XCTAssertEqual(model.key, .missing)
    XCTAssertNil(settings.getAPIKey())
  }
}

@MainActor
final class HistoryModelTests: XCTestCase {
  private func entries(_ count: Int, words: Int, seconds: TimeInterval?) -> [TranscriptionEntry] {
    let text = Array(repeating: "word", count: words).joined(separator: " ")
    return (0..<count).map { _ in TranscriptionEntry(text: text, language: "en", duration: seconds) }
  }

  func testTheSummary_CountsTheTypingItSaved() {
    XCTAssertEqual(HistorySummary([]).text, "")
    XCTAssertEqual(HistorySummary(entries(1, words: 1, seconds: 1)).text, "1 word")
    // 100 dictations of 30 s and 80 words: 50 minutes of talking, 200 of typing.
    let summary = HistorySummary(entries(100, words: 80, seconds: 30))
    XCTAssertEqual(summary.text, "\(8000.formatted()) words · 2 h 30 min of typing saved")
    XCTAssertEqual(
      summary.detail,
      "100 dictations in 50 min. Typing them at 40 words a minute would have taken 3 h 20 min.")
  }

  func testTheSummary_ClaimsNothingItCannotKnow() {
    XCTAssertEqual(HistorySummary(entries(100, words: 80, seconds: nil)).text, "\(8000.formatted()) words")
    XCTAssertEqual(HistorySummary(entries(3, words: 10, seconds: 60)).text, "30 words", "slower than typing")
  }

  private func entry(_ text: String, hoursAgo: Double, from now: Date) -> TranscriptionEntry {
    TranscriptionEntry(text: text, language: "en", timestamp: now.addingTimeInterval(-hoursAgo * 3600))
  }

  func testEntriesAreGroupedByDay() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
    let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12)))
    let entries = [
      entry("a", hoursAgo: 1, from: noon), entry("b", hoursAgo: 11, from: noon),
      entry("c", hoursAgo: 13, from: noon), entry("d", hoursAgo: 60, from: noon)
    ]
    let days = HistoryModel.group(entries, now: noon, calendar: calendar)
    XCTAssertEqual(days.map { $0.entries.map(\.text) }, [["a", "b"], ["c"], ["d"]])
    XCTAssertEqual(days.prefix(2).map(\.title), ["Today", "Yesterday"])
  }

  func testSearchIgnoresCaseAccentsAndOrder() {
    let now = Date()
    let entries = [entry("Call Anaïs about the budget", hoursAgo: 1, from: now), entry("Budget only", hoursAgo: 2, from: now)]
    XCTAssertEqual(HistoryModel.matching(entries, query: "budget anais").map(\.text), [entries[0].text])
    XCTAssertEqual(HistoryModel.matching(entries, query: "  ").count, 2)
  }

  func testEveryMatchIsHighlighted() {
    let text = HistoryModel.highlighted("one two One", query: "one")
    let marked = text.runs.filter { $0.backgroundColor != nil }.map { String(text[$0.range].characters) }
    XCTAssertEqual(marked, ["one", "One"])
  }

  func testTheListFollowsNewDictationsAndUndoPutsAnEntryBack() {
    let sandbox = Sandbox()
    defer { sandbox.remove() }
    let history = TranscriptionHistory(defaults: sandbox.defaults, directory: sandbox.directory, log: sandbox.log)
    let model = HistoryModel(history: history)
    model.reload()
    XCTAssertTrue(model.isEmpty)
    for (index, text) in ["first", "second", "third"].enumerated() {
      history.addEntry(text: text, language: "en", timestamp: Date(timeIntervalSinceNow: Double(index) - 10))
    }
    XCTAssertEqual(model.days.flatMap(\.entries).map(\.text), ["third", "second", "first"])

    model.delete(model.days[0].entries[1])
    XCTAssertEqual(history.getEntries().map(\.text), ["third", "first"])
    model.undoDelete()
    XCTAssertEqual(history.getEntries().map(\.text), ["third", "second", "first"])
    XCTAssertNil(model.deleted)
    history.flush()
  }

  func testSearchingYearsOfDictationStaysFast() {
    let now = Date()
    let text = String(repeating: "the quick brown fox jumps over the lazy dog ", count: 6)
    let entries = (0..<20_000).map { entry(text + "\($0)", hoursAgo: Double($0) / 4, from: now) }
    let began = Date()
    _ = HistoryModel.group(HistoryModel.matching(entries, query: "zebra"), now: now)
    XCTAssertLessThan(Date().timeIntervalSince(began), 1.5)
  }
}

final class KeyCheckTests: XCTestCase {
  func testWhatCountsAsAKey() {
    XCTAssertTrue(KeyCheck.looksLikeKey("sk-proj-0123456789abcdef"))
    XCTAssertFalse(KeyCheck.looksLikeKey("sk-short"))
    XCTAssertFalse(KeyCheck.looksLikeKey("sk-proj-0123456789 abcdef"))
    XCTAssertFalse(KeyCheck.looksLikeKey("pk-proj-0123456789abcdef"))
  }

  func testTheHintNeverShowsTheKey() {
    XCTAssertEqual(KeyCheck.hint("sk-proj-0123456789abcdef"), "sk-…cdef")
  }
}
