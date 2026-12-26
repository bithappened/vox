---
name: vox-build-verify
description: Build, lint, run, and check vox after code changes — the project's verify workflow. Use after any change to vox source, before declaring work done or committing.
---

# Verify a vox change

## 1. Static checks and tests

```bash
make check    # SwiftLint, must be clean
make test     # about a minute, must pass
```

The baseline is zero warnings from the compiler and from SwiftLint. swift-format is advisory (`make format-check`). Never run `make format` over everything, because it would rewrite hand-formatted code.

Write a test for every bug you fix, and see it fail without the fix. The parts with logic all take their surroundings from outside, so tests can replace them:

| Part | Stand-ins in the tests |
|------|------------------------|
| `DictationFlow` | `FakeMic`, `FakeTranscriber` |
| `DictationPresenter` | fake windows and icon in `DictationPresenterTests` |
| `AudioRecorder` | a `SoundFileWriting` that breaks on demand |
| `TranscriptionService` | `StubServer`, which answers what the test says |
| Settings, history, recordings, log | `Sandbox`: a temp folder and its own UserDefaults suite |

## 2. Run it for real

```bash
make rerun    # quits vox, builds, runs from source
```

1. ⌘⇧R → the figure appears at once, wakes up when the mic is live, and moves with your voice.
2. Speak a sentence → Return → "Transcribing" → "Copied" → `pbpaste` prints your words → the menu shows them under Recent.
3. ⌘⇧R → Esc → everything disappears. After three seconds or more of recording, the menu offers to undo it.
4. `tail ~/Library/Logs/vox/vox.log` shows the dictation: `mic-live`, `recorded`, one `request` per attempt with its result, `ended`.

Without an OpenAI key, check the error path instead: vox says "Add your OpenAI key in Settings" and keeps the recording. Say in your report which steps you could not do.

## 3. Depending on what you touched

- **Recording, upload, retry:** `VOX_SEEDS=100-160 swift test --filter testWhateverHappens`, a few ranges at once. `VOX_MIC_TEST=1 swift test --filter MicrophoneTests` for the real microphone.
- **A figure or its window:** `VOX_SHOW_DIR=/tmp/show swift test --filter testEveryDictationShowsItsFigure` runs dictations on screen and fails if a figure isn't there. Then `VOX_RENDER_QA_DIR` for storyboards on light and dark, and look at them. Check Reduce Motion, and Full Screen.
- **Settings, Welcome, History:** `VOX_ON_SCREEN_DIR=/tmp/pages swift test --filter testShowSettings`, and look at the pictures.
- **Changing the style while recording:** the menu allows it at any moment, between figures and Aurora in both directions.
- **An Info.plist or the bundle:** `make build-app`, then compare the heredoc in `scripts/build-app.sh` with `vox/vox/Info.plist`.

The windows of these tests stay behind the wallpaper. Run only one test that takes pictures at a time.

## 4. When something is wrong

- `~/Library/Logs/vox/vox.log` has times, sizes and error codes of every step.
- Debug builds also write to the system log: `/usr/bin/log stream --predicate 'subsystem == "so.kubo.vox"' --level debug`.
- `pkill -x vox` quits vox. It saves a recording in progress first.
