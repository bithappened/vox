# R6 — Dock presence + file transcription

**Status:** todo · **Size:** M · **Depends:** R1 nice-to-have (shared error UX)

## Goal

Give vox a reason to exist in the Dock and a second superpower: transcribing existing audio files. Today the app is `LSUIElement` + `.accessory` (`AppDelegate.swift:22`) — no Dock icon ever, and no way to transcribe anything but the live mic.

## Part 1 — "Transcribe Audio File…" (works regardless of Dock)

- Menu item in `rebuildMenu()` (below History): opens an `NSOpenPanel` with `allowedContentTypes` for the formats the API accepts: m4a, mp3, wav, mp4/m4v audio, mpeg, webm (`UTType.mpeg4Audio, .mp3, .wav, .mpeg4Movie, .movie, .audio` — filter pragmatically).
- Guard: file > 25 MB → friendly error ("File exceeds the API's 25 MB limit"), no upload attempt.
- Flow: show the transcribing indicator (existing `showTranscribingStatus` / Foxfire `.transcribing`), reuse `TranscriptionService.transcribe(audioURL:)` (it already takes a URL — pass `filename` and `Content-Type` matching the real extension in the multipart body instead of hardcoded `audio.m4a`, a small generalization of `createMultipartBody`).
- Result → clipboard + history. Duration for the history entry via `AVURLAsset(url:).load(.duration)` (or the sync `.duration` given macOS 13 target and local files).
- Process serially; a simple FIFO queue in `AppDelegate` is enough. Do **not** delete source files (they're the user's).

## Part 2 — Dock presence while windows are open

- Keep `LSUIElement = true` (menu-bar-first identity). Flip `NSApp.setActivationPolicy(.regular)` when the History (or Settings) window shows, and back to `.accessory` when the last of those windows closes.
- Implementation: observe `NSWindow.willCloseNotification` for both controllers' windows; on close, if no other qualifying window is visible, revert after a beat (`DispatchQueue.main.asyncAfter` ~0.2 s) and re-`NSApp.activate` to avoid focus limbo. Window controllers currently create panels lazily (`HistoryWindowController.show`, `SettingsWindowController.show`) — hook there.
- `applicationDockMenu(_ sender: NSApplication) -> NSMenu?` on `AppDelegate`: Start/Stop Recording, the 5 recents (reuse the copy action), "Transcribe Audio File…", "Open History".

## Part 3 — Drag-and-drop onto the Dock icon

- Register `CFBundleDocumentTypes` for public.audio (and the specific UTTypes above) — **in both plists** (`vox/vox/Info.plist` and the heredoc in `scripts/build-app.sh`; CLAUDE.md rule 2).
- Implement `func application(_ application: NSApplication, open urls: [URL])` → enqueue each audio file into the Part 1 queue. While a batch runs, show progress via `NSApp.dockTile.badgeLabel = "1/3"`; clear when done.
- Note: drops only work while the Dock icon is visible (a History window is open). That's acceptable — the Voice Desk is the natural drop context. Finder "Open With → vox" also routes through `application(_:open:)` and works even from `.accessory` (macOS launches/activates the app), so test both paths.

## Gotchas

- Switching activation policy can flash the menu bar / steal focus — always follow with `NSApp.activate(ignoringOtherApps: true)` and test Cmd-Tab behavior (app should appear in the switcher only while regular).
- `HistoryWindowController`'s panel is an `NSPanel` with `.floating` level; panels don't appear in the Window menu/Cmd-Tab the way windows do. For the Dock era, downgrade it to a plain `NSWindow` at `.normal` level (R10 wants this anyway).
- The multipart `Content-Type` per extension: m4a → `audio/m4a`, mp3 → `audio/mpeg`, wav → `audio/wav`; default `application/octet-stream` is accepted but be explicit.
- Files with no audio track: the API errors — surface the API's message (existing `TranscriptionError.apiError` path covers it).

## Acceptance criteria

- "Transcribe Audio File…" turns a local m4a into clipboard text + a history entry with correct duration.
- Opening History puts vox in the Dock with a working right-click dock menu; closing it removes the Dock icon within a second.
- Dropping two audio files on the Dock icon transcribes both, showing badge progress.
- 30 MB file → clean refusal, no network call.

## QA script

1. `make rerun` → menu → Transcribe Audio File… → pick a short m4a (record one with QuickTime if needed) → "Copied", entry in History with duration.
2. Open History → Dock icon appears → right-click → Start Recording works from the dock menu.
3. Drag two mp3s onto the Dock icon → badge counts down → both in History.
4. Close History + Settings → icon leaves the Dock; Cmd-Tab no longer lists vox.

## Out of scope

Chunking >25 MB files, video files with extraction, per-segment timestamps/SRT export (Voice Desk / future), animated dock tile (R9 stretch).
