# R3 — Live menu-bar icon

**Status:** done (2026-07-06; visual QA — bar contrast in light/dark — still needs a human look) · **Size:** S · **Depends:** —

## Goal

The menu-bar icon currently never changes — `mic.fill` is set once in `setupMenuBar()` (`AppDelegate.swift:50` as of 2026-07-06), so there is no glanceable "vox is recording" state. Make the status item reflect state, with a tiny live waveform while recording.

## Design

- **Idle**: current template `mic.fill` (unchanged, follows menu-bar tint).
- **Recording**: a custom-drawn ~22×16 pt `NSImage` — 5 rounded vertical bars whose heights come from recent audio levels, drawn in `systemRed` (non-template). Redraw at ~12 fps via a `Timer` that only runs while recording.
- **Transcribing**: a subtle 3-dot ellipsis pulse (same timer cadence, template-tinted or secondary gray).
- **Success/Error**: momentary `checkmark.circle.fill` / `exclamationmark.circle.fill` for ~1.2 s, then back to idle.

## Implementation

- `AppDelegate` already receives levels via `audioRecorder.onAudioLevelChange` — append into a small ring buffer (last ~24 floats) alongside the existing forwarding to the windows.
- Draw with `NSImage(size:flipped:drawingHandler:)`: compute 5 bar heights by sampling the ring buffer (newest right), min height 2 pt, round caps (`NSBezierPath(roundedRect:)`). Set `image.isTemplate = false` for the recording image; **restore** `isTemplate = true` when returning to the idle symbol.
- Centralize in a `private func updateStatusIcon(for state: ...)` + `startIconAnimation()/stopIconAnimation()`; call from the same places that drive `showRecordingStatus` / `showTranscribingStatus` / success / error / cancel paths. Make sure **every** exit path (cancel, error at start, hotkey stop) stops the timer — no idle CPU burn.
- Update `statusItem?.button?.toolTip` with state ("vox — recording", "vox — transcribing…").

## Gotchas

- Colored (non-template) images ignore the menu-bar's automatic dark/light tinting — red on both appearances is fine, but check contrast against a light menu bar with a light wallpaper.
- The button image should be set on the main thread only (levels callback already hops to main in `AudioRecorder.updateAudioLevel`).
- `rebuildMenu()` recreates menu items but not the button image — the two are independent; don't couple them.
- Keep the timer tolerant (`timer.tolerance = 0.02`) to stay power-friendly.

## Acceptance criteria

- Recording shows animated red bars in the menu bar that visibly react to speech; transcribing pulses; success/error flash; idle returns to the template mic.
- No timer runs when idle (verify with a debugLog or Activity Monitor sanity check).
- Works in light and dark menu bars.

## QA script

1. `make rerun` → icon is the normal mic.
2. ⌘⇧R, speak loudly/softly → bars in the menu bar track your voice. Esc → icon reverts instantly.
3. Full flow → ellipsis during transcribe → checkmark flash → idle.
4. Trigger an error (no key / no network) → error flash → idle.
5. Toggle system appearance and repeat step 2.
