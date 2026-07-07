# R10 — Voice Desk (history → voice-notes studio)

**Status:** todo · **Size:** L (phased) · **Depends:** R1 (pending-audio dir conventions); R6 helpful (regular-activation plumbing, file queue)

## Goal

Grow `HistoryWindow` into the app's destination: every capture keeps transcript (+ optionally audio), with pins, tags, playback, re-transcription, and export. This is VISION pillar P2 — the moment vox becomes an app you *open*, not just an overlay.

## Phase 1 — Storage (do this alone; it's the risky part)

- Replace UserDefaults persistence (`TranscriptionHistory`, key `vox_transcription_history`, 50-entry cap) with files:
  - Dir: `~/Library/Application Support/vox/` → `entries.json` + `audio/` subdir.
  - Entry fields: existing (`id, text, timestamp, language, duration`) + `rawText: String?` (R5), `pinned: Bool` (default false), `tags: [String]` (default []), `audioFilename: String?`. All new fields optional/defaulted so old JSON decodes (custom `init(from:)` with `decodeIfPresent` — verify against a legacy blob in tests).
  - **Migration**: on first launch, if the UserDefaults key exists → decode, write `entries.json`, remove the key only after a successful write. Never destroy on failed decode (leave the key, log).
- Keep `TranscriptionHistory`'s public API (`addEntry/getEntries/deleteEntry/clearHistory`) so callers don't churn; add `setPinned`, `setTags`, `search(query:)`. Make the store injectable (directory + defaults) like `SettingsManager` for tests.
- Drop the 50 cap; add `vox_history_retention` setting (`all` default | `500` | `100`) applied on insert.
- Audio retention: `vox_keep_audio` (Bool, default false). When on, the success path **moves** the temp recording into `audio/<id>.m4a` and stamps `audioFilename` instead of deleting. Deleting an entry deletes its audio. "Clear History" wipes both (keep the existing confirmation alert).
- Atomic writes (`Data.write(..., options: .atomic)`); serialize mutations through one queue or `@MainActor` — the current class is called from main only; keep it that way and document it.
- Tests: store CRUD, migration from a canned legacy payload, retention pruning, audio cleanup on delete — all against a temp directory.

## Phase 2 — The Desk UI

- Rename the surface: menu item "Voice Desk…" (keep ⌘H), window title "vox — Voice Desk". Update README.
- Convert `HistoryWindowController`'s panel to a plain `NSWindow` (`.titled, .closable, .resizable, .miniaturizable`, normal level) — panels don't Cmd-Tab; this pairs with R6's Dock presence.
- Layout: `NavigationSplitView` — sidebar (All, Pinned, then Tags) · entry list (existing row design, plus pin glyph) · detail pane:
  - Full transcript (selectable), raw vs polished toggle when `rawText` exists.
  - Actions: Copy, Delete, Pin, tag editor (token-ish text field is fine), **Play** when audio exists (`AVAudioPlayer`, play/pause + progress bar), **Re-transcribe** when audio exists (routes through the normal transcribe flow honoring current model/mode; updates the entry).
- Export: toolbar button — selected entry → `.md`/`.txt` via `NSSavePanel`; "Export All" → one Markdown file, `## <date>` sections. (Obsidian/Notes automation stays future.)
- Search stays (already implemented) — it should now also match tags.
- Stats header (cheap, high-delight): total captures, total words, total speaking time; "this month" variant. Compute from entries on appear.

## Phase 3 — Later (do not start without asking)

Daily journal view, iCloud/file sync, per-segment timestamps for file transcriptions, batch operations.

## Gotchas

- `HistoryView` loads entries in `onAppear` only — after the flow adds an entry while the window is open, it's stale. Phase 2 should make the store observable (simplest: a `NotificationCenter` post on mutation; cleanest: make the store an `ObservableObject` singleton the view observes).
- The menu's "Recent" section reads `TranscriptionHistory.shared.getEntries()` on every `rebuildMenu` — with the cap gone, keep `getEntries` cheap (in-memory cache, load once, mutate in place).
- Audio files belong to the entry-id namespace — never trust filenames from JSON without sanitizing to the expected `<uuid>.m4a` pattern.
- Deleting the app should leave exportable data — Application Support is right; don't hide anything in UserDefaults blobs anymore.

## Acceptance criteria

- Existing history survives the migration byte-for-byte (text/timestamps/durations intact).
- With keep-audio on: new captures are replayable and re-transcribable from the Desk; deleting removes the audio file.
- Pins and tags persist across restarts; sidebar filters work; search matches tags.
- Export All produces a well-formed Markdown file.
- The window Cmd-Tabs and appears in the Dock (with R6).

## QA script

1. Before upgrading: create 3 entries on the old build. Upgrade, launch → all 3 present.
2. Enable keep-audio → dictate → entry has Play; play it; Re-transcribe with a different model → text updates.
3. Pin one, tag another "ideas" → restart → sidebar shows Pinned(1), ideas(1).
4. Export All → open the .md.
5. Delete an audio-bearing entry → its file is gone from `Application Support/vox/audio/`.
