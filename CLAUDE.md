# CLAUDE.md

vox is a dictation app for the macOS menu bar: Swift, AppKit with SwiftUI views, Metal, SwiftPM, macOS 13+, no dependencies. Press ⌘⇧R → record → OpenAI transcribes → clipboard, or typed at the cursor if the user turned that on. Vox has twelve indicator families. Matrix offers Cube or Rain and Emergence offers Orb or Network at every size. Aurora lights the screen edges in Full Screen. Press ⇧F during dictation to switch sizes. Drag a floating indicator to save its position across styles.

## Where to look

| For | Read |
|-----|------|
| What a file does and how a dictation runs | `docs/ARCHITECTURE.md`, before you change code |
| What is done and what is next | `docs/ROADMAP.md`. **Feature work starts here**: pick an item, read its spec in `docs/specs/` |
| Where the product is going | `docs/VISION.md` |
| Tests that need a screen or a microphone | `docs/TESTING.md` |
| Why something is the way it is | `docs/updates/`, one log per session |
| How to check a change, how to add a style | skills `vox-build-verify` and `vox-new-indicator-style` |

`/pickup` reports where the project stands. `/next-task` works on the roadmap.

## Commands

- `make rerun` — quit vox, build, run from source.
- `make check` — SwiftLint. Must be clean, without warnings.
- `make test` — about a minute, must pass.
- `make install` — build, sign, replace `~/Applications/vox.app`, open it.
- Never run `make format` over everything. The line breaks predate the tool; match the surrounding style.

## Working here

- **The user dictates with the installed vox all day.** `make install` and `make rerun` quit it. First read the last line of `~/Library/Logs/vox/vox.log`: it has to contain `ended` or `launch`, or somebody is talking right now.
- **The repo is public.** Never commit a key, a recording, a dictated text, or the photos that Totti was modelled on.
- Commit or push only when the user asks.
- **Look at what you draw.** Render a figure on a white and a dark page, compare it with the version before, and judge the pictures before you call it done.
- Totti and Toon Totti share `FurTools`, `FurGrowth`, `FurShader`, `FurRenderer` and `ShihTzuScene`. After a change there, look at both.
- A test that fails now and then is a bug, in vox or in the test. Find out which before you go on.

## Hard rules

1. **Persisted raw values are forever.** The retired ambient values `"voice_wave"` (Voice Wave → Foxfire) and `"edge_aura"` map to `.aurora` in `SettingsManager.getAnimationStyle()`; current raw values are `"shih_tzu"`, `"toon_totti"`, `"tiny_robot"`, `"black_hole"`, `"vu_meter"`, `"constellation"`, `"fireflies"`, `"mycelium"`, `"matrix"`, `"matrix_rain"`, `"singularity"`, `"emergence"`, `"emergence_network"`, `"aurora"`. Settings keys are `vox_*`. `"vox_transcription_model"` is retired. Never rename or reuse a stored raw value: retire it and add a migration in `SettingsManager`.
2. **Two Info.plists.** `vox/vox/Info.plist` (source tree) and the heredoc inside `scripts/build-app.sh` (what ships in vox.app). Any change must land in both.
3. **The core flow requires no accessibility permission.** Features that need it must be opt-in and fall back to the clipboard.
4. **Secrets live in the Keychain** (`CredentialStore`). Never in UserDefaults, never logged. The repo is public: no real key in a test, ever.
5. **Respect Reduce Motion** in every animation: calmer, not frozen. Every indicator view has an `.accessibilityLabel` for each phase.
6. **Style**: 2-space indent, `.swiftlint.yml` is authoritative. Comments explain *why* and constraints, never what the next line does, and a reader who doesn't know the file must understand them.
7. **Tests** use isolated UserDefaults suites, temp folders and `InMemoryCredentialStore` (`Sandbox` in `TestSupport.swift`). They must never touch real settings, the real Keychain or the real history.
8. **Speech is never lost.** A recording is deleted only when its text and that of a later one are saved in the history, when the user cancelled it, or when it is empty. Every other ending keeps the file and says so.
9. **While vox holds the Esc key, something is on screen.** Both promises are checked with random sequences of events in `DictationPresenterTests`.

## Traps

- **A window without height is on no screen.** `MTKView` then takes the scale 0, and macOS shows nothing although every frame is drawn. `ShaderView.matchScale()` is there for that. Offscreen tests can't see this mistake; `testEveryDictationShowsItsFigure` can.
- **Foundation ends the process** when a task is started on an invalidated `URLSession`. `ServiceState.dropSession()` therefore waits ten seconds before it invalidates one.
- **ScreenCaptureKit**: never run two captures at the same time. Four at once jammed the capture service of the whole Mac for two minutes.
- **SwiftUI's `View` is on the main actor**, its static constants included. What a background queue reads needs `nonisolated`.

## Done means

`make check` and `make test` pass without warnings, the real flow works (⌘⇧R → speak → Return → `pbpaste`), and the documents still tell the truth: `docs/ROADMAP.md` for the status, `docs/ARCHITECTURE.md` for new or moved files, `README.md` for what a user can see. Say which checks you could not do.
