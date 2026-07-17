# CLAUDE.md

vox is a macOS menu-bar voice-capture + transcription app: Swift / SwiftUI / AppKit, a plain SwiftPM executable (no third-party dependencies), macOS 13+. Press ⌘⇧R (tap to toggle, hold to talk) → record → OpenAI transcription → clipboard. Seven recording visualizations: six characters — **Rover Buddy** (hand-rendered robot), **Black Hole** (accretion disk that feeds on your voice), **VU Deck** (analog needle with real spring ballistics), **Constellation** (your words kindle a real star chart — Orion, Lyra, the Dipper… — dealt fresh each recording), **Fireflies** (ink-bodied motes that gather to listen), **Mycelium** (a living web of light that grows from a heart node with every phrase) — plus ambient **Aurora** (polar light along the screen edges; it replaced the retired full-screen Foxfire).

## Where to start

- `docs/VISION.md` — product direction. Thesis: "the voice layer for your Mac, with a soul."
- `docs/ROADMAP.md` — sequenced work items with live statuses. **Feature work starts here.** Pick an item, read its spec in `docs/specs/`, and keep the status table updated when you finish.
- Skills: `vox-build-verify` (how to build/run/QA changes), `vox-new-indicator-style` (recipe for adding a visualization style). Commands: `/pickup` (orient), `/next-task` (work the roadmap).

## Commands

- `make build` — debug build. `make rerun` — kill running vox, build, relaunch (use this after changes).
- `make check` — the enforced SwiftLint gate; must pass before finishing any change. One pre-existing warning is expected (AppDelegate type-body length — a deliberate ratchet signal; see the comment in `.swiftlint.yml`). Add zero new violations.
- swift-format is **advisory**: `make format-check` to consult it, but never run blanket `make format` — the animation files carry `// swift-format-ignore-file` on purpose and the repo's continuation style predates the tool. Match surrounding style by eye.
- `make test` — runs the full XCTest suite from the CLI and must pass (fast — well under a minute including the build). A historical Swift 6.3 module-resolution bug used to break CLI test runs; verified working as of 2026-07-06 — if that exact XCTest module error reappears after a toolchain update, it's the toolchain, not your change (fall back to Xcode via `Package.swift`).
- `make build-app` / `make install` — release bundle via `scripts/build-app.sh`.
- `pkill -x vox` — stop the app. `pbpaste` — inspect the clipboard after a transcription.

## Architecture (all under `vox/vox/`)

- `voxApp.swift` — `@main` shell; everything lives in `AppDelegate`.
- `AppDelegate.swift` — status item + menu (rebuilt on every open; construction in `AppDelegate+Menu.swift`), the record→transcribe→clipboard flow, and routing to either `StatusWindow` (floating characters / pill) or `AuroraWindow` (full-screen edge overlay) based on whether the selected style `isAmbient`. Carbon global hotkeys live in `AppDelegate+Hotkeys.swift` (⌘⇧R tap-toggle / hold-to-talk decided by `HotkeyGestureArbiter`; Esc/Enter registered only while recording).
- `Services/` — `AudioRecorder` (AVAudioRecorder, 48 kHz mono AAC, ~20 Hz normalized level callback), `TranscriptionService` (OpenAI multipart POST), `TranscriptionHistory` (UserDefaults, 50-entry cap), `SettingsManager` (UserDefaults + Keychain via injectable `CredentialStore`), `Logger` (`debugLog`, no-op in release).
- `Views/` — `StatusWindow` (floating NSPanel + `StatusViewModel`; pill layout for ambient styles, floating character + caption chip for Rover/Black Hole), `AuroraWindow` (borderless full-screen edge overlay; pure Core Animation — idle drift/breathing are repeating CAAnimations on the render server, voice/phase retarget the model via short `CATransaction`s, **no per-frame CPU**), `SettingsWindow`, `HistoryWindow`.
- `Views/Animations/` — `IndicatorCore` (styles, sizes, phases, factory), `RoverBuddy` + `BlackHole` + `VUMeter` (Canvas characters; `VUNeedleMath` is a pure stateless spring), `Constellation` + `Fireflies` + `Mycelium` (CA-layer characters via `NSViewRepresentable`; `ConstellationCharts.swift` holds the real star-chart catalog + session `ConstellationField` that keeps the sky alive across phase swaps, `MyceliumField.swift` the onset-grown network model — both pure logic, unit-tested — and `MyceliumArt.swift` its palette + sprite builders), `Aurora` (pure choreography tables), `AuroraMiniIndicator` (compact pill variant). `IndicatorSize.scale(for:)` is style-aware: the Full Screen tier sizes the active character to the display, and `StatusWindow` then centers it and goes click-through (`ignoresMouseEvents`) so a screen-filling character never blocks the Mac. Craft rules: paint (normal blend) first so styles read over light desktops, additive glow second; no per-frame blur stacks; CA-layer styles must survive the per-phase view swap seamlessly (repeating animations anchor to a shared media-time epoch, session state lives outside the view, presentation values freeze before retargeting — see the `vox-new-indicator-style` skill); `RenderQATests` snapshots every style/phase over light+dark (`VOX_RENDER_QA_DIR=… swift test --filter RenderQATests`).

## Hard rules

1. **Persisted raw values are forever.** The retired ambient values `"voice_wave"` (Voice Wave → Foxfire) and `"edge_aura"` map to `.aurora` in `SettingsManager.getAnimationStyle()`; current raw values are `"tiny_robot"`, `"black_hole"`, `"vu_meter"`, `"constellation"`, `"fireflies"`, `"mycelium"`, `"aurora"`. Settings keys are `vox_*`. Never rename or reuse a stored raw value — retire it and add a migration in `SettingsManager` following the existing patterns.
2. **Two Info.plists.** `vox/vox/Info.plist` (source tree) and the heredoc inside `scripts/build-app.sh` (what actually ships in vox.app). Any plist change must land in both.
3. **The core flow requires no accessibility permission** (Carbon hotkeys are permission-free — it's a selling point in the README). Features that need AX (paste-at-cursor etc.) must be opt-in and degrade gracefully to clipboard-only.
4. **Secrets live in the Keychain** (`CredentialStore`). Never in UserDefaults, never logged.
5. **Respect Reduce Motion** in every animation (characters read `@Environment(\.accessibilityReduceMotion)`; `AuroraView` reads `NSWorkspace` at `start` and skips its idle drift/breathing, keeping only slow level fades). Every indicator view gets an `.accessibilityLabel`.
6. **Style**: 2-space indent, `make format` formats, `.swiftlint.yml` is authoritative (function bodies ≤ 80 lines warn). Comments explain *why* and constraints, never what the next line does — match the existing voice.
7. **Tests** (`vox/voxTests/`) use isolated UserDefaults suites and `InMemoryCredentialStore`; they must never touch real settings. Add tests for pure logic (engines, multipart body, settings migrations) — UI polish doesn't need them.

## Verifying changes

Use the `vox-build-verify` skill. Short version: `make check && make rerun`, then exercise the real flow (⌘⇧R → speak → Enter → `pbpaste`). Full transcription needs an OpenAI key in Settings; without one, verify the error path instead. When touching indicator/status code, test **both** animation styles, including switching styles mid-recording (the menu supports it live). `AppDelegate.debugMode = true` dumps recordings to `~/vox_debug_audio` with verbose logs.
