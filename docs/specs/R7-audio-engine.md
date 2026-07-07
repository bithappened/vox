# R7 — Audio engine upgrade (AVAudioEngine)

**Status:** todo · **Size:** M · **Depends:** — · **Enables:** R8 pitch/onset, silence auto-stop, R12 streaming

## Goal

Replace `AVAudioRecorder` + metering-timer internals with an `AVAudioEngine` tap, **without changing `AudioRecorder`'s public API**. This unlocks real audio features (onsets, pitch, FFT) for the visualizations, silence detection, and eventually streaming — none of which the current 20 Hz `averagePower` polling can provide.

## Public API contract (must not break)

`startRecording(completion:)`, `stopRecording(completion:) -> URL`, `cancelRecording()`, `isRecording`, `onAudioLevelChange: ((Float) -> Void)?` (normalized 0–1, main queue, ~20 Hz), `debugMode`. `AppDelegate` should compile unchanged except for optionally adopting the new features callback.

## Implementation

- Engine graph: `engine.inputNode` → `installTap(onBus: 0, bufferSize: 2400, format: inputNode.outputFormat(forBus: 0))` (2400 frames ≈ 50 ms at 48 kHz — matches the current 20 Hz cadence).
- File writing: `AVAudioFile(forWriting: url, settings: <same AAC settings as today — 48 kHz mono AAC 128 kbps>, commonFormat: .pcmFormatFloat32, interleaved: false)`; write each tap buffer. Keep the same temp-file naming (`recording_<uuid>.m4a`).
- Level: RMS over the buffer → dB (`20 * log10(rms)`) → normalize with the **same −50…0 dB mapping** as `updateAudioLevel` today (visual continuity for Rover/Foxfire). Deliver on main.
- New optional callback: `onAudioFeatures: ((AudioFeatures) -> Void)?` with `struct AudioFeatures { let level: Float; let onset: Bool; let pitch: Float? }`.
  - **Onset**: spectral-flux-lite — keep the previous buffer's level; onset = (level − prevLevel) > 0.12 with a 100 ms refractory. Simple and good enough for viz bursts.
  - **Pitch** (stretch, may ship as always-nil first): autocorrelation over the 50 ms window via `vDSP` (Accelerate is already linkable, no new deps); only report when confidence is decent (clear peak, level > 0.15). Normalize to 0–1 over ~80–400 Hz.
- Permission flow unchanged (`AVCaptureDevice.requestAccess(for: .audio)` wrapper stays).
- Config-change resilience: observe `.AVAudioEngineConfigurationChange` — restart the tap/engine mid-recording if the device changes (AirPods connect, etc.); keep writing to the same file if formats allow, else stop gracefully with the partial file.

## Migration safety

- Do it as a rewrite of `AudioRecorder`'s internals in place, keeping the file's public surface. If risk feels high mid-session, an env/debug flag choosing old vs new implementation is acceptable temporarily, but delete the old path before marking this item done — two recorders is worse than one.
- Tests: extract pure helpers — `normalizeDb(_:)` (assert the −50 floor mapping matches current behavior at −50/−25/0 dB) and the onset detector (synthetic level sequences) — into testable functions.

## Gotchas

- `inputNode.outputFormat(forBus: 0)` sample rate follows the device (may be 44.1 kHz) — write the AVAudioFile with the tap's *actual* format settings or convert; do not assume 48 kHz.
- Tap callbacks arrive on a realtime-ish thread: no allocation-heavy work, no main-thread calls — compute, then hop to main for callbacks.
- Engine startup is slower than AVAudioRecorder (~50–150 ms): call `engine.prepare()` at init and consider pre-warming on hotkey-down so perceived start latency doesn't regress.
- Deallocate taps on stop/cancel (`removeTap(onBus:)`) — leaking taps is the classic AVAudioEngine bug.
- `stopRecording` must finalize the AVAudioFile (deinit closes it — nil the reference) *before* invoking the completion so the file is fully written when transcription reads it.

## Acceptance criteria

- All existing flows behave identically (record/stop/cancel; Rover and Foxfire react as before; transcription succeeds on the produced file).
- Recording survives an input-device swap mid-session (AirPods on/off) without crashing.
- `onAudioFeatures` fires with sane onsets when speaking plosives ("p-p-p test").
- Level-normalization tests pass and match the previous mapping.

## QA script

1. `make rerun` → full record→transcribe flow in both styles; visually compare indicator reactivity to pre-change (should be indistinguishable or better).
2. Start recording, connect/disconnect Bluetooth headphones mid-recording → no crash; recording either continues or fails visibly (R1 pending path).
3. `AppDelegate.debugMode = true` → dumped file in `~/vox_debug_audio` plays in QuickTime, correct duration.
4. 5-minute recording → stable memory (Activity Monitor), file transcribes.
