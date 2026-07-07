# R2 — Hold-to-talk

**Status:** todo · **Size:** M · **Depends:** —

## Goal

One-gesture dictation: **hold** ⌘⇧R to record, release to stop-and-transcribe. A quick **tap** keeps today's toggle behavior. No new permissions — Carbon hotkeys deliver release events too.

## Design

- `kEventHotKeyReleased` is a first-class Carbon event kind. Extend `setupGlobalShortcut()` (`AppDelegate.swift:229` as of 2026-07-06) to install the handler for **two** event types: `kEventHotKeyPressed` and `kEventHotKeyReleased` (pass an array of 2 `EventTypeSpec` and count 2 to `InstallEventHandler`). In the callback, read the event kind via `GetEventKind(event)` in addition to the hot-key ID.
- Behavior state machine (id == 1, the ⌘⇧R hotkey):
  - **pressed** while idle → start recording, stamp `hotKeyPressStart = Date()`.
  - **released** while recording → if `Date().timeIntervalSince(hotKeyPressStart) > holdThreshold` (0.35 s), this was a hold: stop-and-transcribe. Otherwise it was a tap: do nothing (recording continues; toggle semantics).
  - **pressed** while recording (i.e. a second tap later) → stop-and-transcribe, as today.
- Setting: `vox_hotkey_behavior` with a new enum `HotkeyBehavior: String, CaseIterable` — `auto` (default: tap toggles, hold is push-to-talk), `toggle` (ignore releases), `hold` (recording only while held; a tap shorter than the threshold cancels rather than leaves it running). Add to `SettingsManager` with the usual save/get + default pattern, and a picker row in `SettingsWindow`'s Shortcuts group.

## Gotchas

- **Verify repeats empirically.** Carbon hotkeys are not supposed to auto-repeat, but guard anyway: ignore a `pressed` that arrives < 0.25 s after the previous `pressed` for the same ID. Log with `debugLog` during development (`AppDelegate.debugMode`).
- The Esc/Enter hotkeys (ids 2, 3) are registered only during recording — their handler goes through the same callback; make sure the new kind-switch doesn't change their behavior (they only need `pressed`).
- Keep `recordingStartTime` semantics intact — the press timestamp is a *separate* piece of state from the recording start used for durations.
- Releasing outside the app (focus elsewhere) still delivers the release — that's the point of `GetApplicationEventTarget` registration with global hotkeys; verify while another app is frontmost.
- Update the About text, Settings shortcuts group, and README shortcut table to describe tap vs hold.

## Acceptance criteria

- Hold ⌘⇧R for 2 s while speaking, release → transcription starts immediately; text lands per the normal flow.
- Quick tap → recording starts and *persists*; second tap stops it (unchanged).
- `toggle` mode restores exact current behavior; `hold` mode never leaves a recording running after release.
- Rapid double-tap does not double-start or instantly stop (debounce works).

## QA script

1. `make rerun`. Default (`auto`): tap → recording persists → tap → transcribes. Hold 2 s → release → transcribes.
2. Switch behavior to `toggle` in Settings → hold has no release effect.
3. Switch to `hold` → tap (<0.35 s) cancels rather than latching; hold works.
4. Do a hold-release while a different app is frontmost (e.g. TextEdit focused).
5. Watch for repeat weirdness with a long 10 s hold.

## Out of scope

Custom hotkey recording UI (different feature — would replace the hardcoded ⌘⇧R), Fn-key double-tap (needs `NSEvent` global monitor + input-monitoring permission — violates the no-permission default; revisit only as an opt-in).
