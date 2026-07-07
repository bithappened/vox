# R1 — Recording safety & visible errors

**Status:** done (2026-07-06; interactive QA script still needs a human mic session) · **Size:** M · **Depends:** —

## Goal

Never lose the user's words, and never fail silently. Today a failed transcription **deletes the recording** (the cleanup `try? FileManager.default.removeItem(at: audioURL)` in `AppDelegate.transcribe` runs on both success and failure paths — `AppDelegate.swift:447` as of 2026-07-06), and when the Foxfire style is active, error text is never shown (`showErrorStatus` early-returns behind `isFoxfireStyle` — `AppDelegate.swift:552`). A network blip = words gone, no explanation.

## Changes

### 1. Keep audio when transcription fails; add Retry
- On failure in `transcribe(audioURL:recordingDuration:)`, **move** the temp file to `~/Library/Application Support/vox/pending/` (create dir; `FileManager.default.urls(for: .applicationSupportDirectory, ...)` + bundle-safe subdir `vox/pending`). On success, delete as today.
- Track the pending recording (path + recorded date + duration) in UserDefaults under `vox_pending_recording` (path string is not a secret). Keep at most 3 files in `pending/`; prune oldest.
- Menu: when a pending recording exists, show a "Retry Last Transcription" item (with relative time, e.g. "Retry Last Transcription (2m ago)") near the top of the menu in `rebuildMenu()`. Action re-runs the transcribe flow with the pending file; success clears the pending record and deletes the file.
- Esc-cancel during recording keeps its current semantics (recording discarded intentionally — that's a user choice, not a failure).

### 2. Errors are always visible — including over Foxfire
- In the error path, show the status pill regardless of style: remove the `isFoxfireStyle` guard from `showErrorStatus` (keep it for success/transcribing so Foxfire remains the sole visual there — Foxfire's error phase still tints the network as secondary feedback).
- Ordering gotcha: both panels are `.statusBar` level. After showing Foxfire, `statusWindow`'s panel must order in front of it (`orderFrontRegardless()` is already called in `animateIn`; verify the pill is visible above the veil — if not, call `window.order(.above, relativeTo:)` against the Foxfire panel's window number or bump the pill's level to `.statusBar + 1` while Foxfire is active).

### 3. Cancel during transcription
- `TranscriptionService`: keep a reference to the in-flight `URLSessionDataTask`; add `func cancelTranscription()` that cancels it. Treat `NSURLErrorCancelled` in the completion as silent (no error UI).
- `AppDelegate`: keep the Esc hotkey registered through the transcribing phase (today `unregisterRecordingHotKeys()` runs at stop — split so Esc stays until the flow ends). Esc during transcribing: cancel the task, keep the audio as pending (per §1) so Retry works, hide indicators.

### 4. Timeouts and one retry
- Use a dedicated `URLSession` with `timeoutIntervalForRequest = 30`, `timeoutIntervalForResource = 180` (today it's `URLSession.shared` with defaults).
- On transient network errors (`URLError` domain, not API errors), auto-retry once after ~1.5 s before surfacing the error.

### 5. Duration guard
- The API rejects files > 25 MB (~25 min at 128 kbps AAC). While recording: at 20:00 show a warning caption ("Long recording — will stop at 24:00"); at 24:00 auto-stop-and-transcribe. Constants at the top of `AppDelegate`.

## Files to touch

`AppDelegate.swift` (transcribe/cleanup/menu/hotkey lifetime), `TranscriptionService.swift` (session, cancel, retry), `StatusWindow.swift` (only if pill-over-Foxfire ordering needs work). New helper worth extracting: a tiny `PendingRecordingStore` (testable: init with injected UserDefaults + directory, mirroring `SettingsManager`'s injection pattern).

## Gotchas

- Don't leak the temp → pending move across volumes; `moveItem` within the same volume is atomic and fine here.
- Completion handlers arrive off-main in `TranscriptionService` — the existing `DispatchQueue.main.async` wrapper in `transcribe` must still wrap all new paths.
- `hasAPIKey()` error at recording start already shows the pill directly regardless of style (`toggleRecording`) — keep that behavior consistent with the new §2 policy.

## Acceptance criteria

- Transcription failure leaves an audio file in `pending/`, shows an error pill in **both** styles, and the menu offers Retry; Retry succeeds once the network is back, then cleans up.
- Esc while "Transcribing…" cancels within ~1 s, no error flash, pending file kept.
- Requests time out at 30 s instead of hanging; a single transient failure self-heals via retry.
- Recording auto-stops at the duration cap with a visible warning beforehand.

## QA script

1. `make rerun`, configure a valid key. Turn Wi-Fi **off**. Record "hello world", press Enter → error pill appears (test with Foxfire style too). Menu shows "Retry Last Transcription".
2. Turn Wi-Fi on → Retry → "Copied", entry lands in history, `pbpaste` shows text, pending cleared.
3. Record → Enter → immediately press Esc during Transcribing → indicators hide, Retry appears.
4. (Optional) Temporarily set the warn/stop thresholds to 10 s/20 s, confirm the warning caption and auto-stop, then restore.

## Out of scope

Audio retention for *successful* recordings (that's R10 Phase 1), silence auto-stop (R7/R11).
