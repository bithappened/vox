# R8 — Foxfire: growth, voice origin, phase choreography, Aurora edge mode

**Status:** todo · **Size:** L (phased) · **Depends:** R7 soft (level-only works; pitch/onset make it better)

## Goal

Fulfill the Foxfire North Star: the network **grows while you speak** (the visualization becomes a record of the utterance), sparks originate from a meaningful **source point** (enables the R9 Rover crossover), success/error get real choreography, and an **edge mode** makes Foxfire usable all day without the full-screen veil.

Engine: `Views/Animations/Foxfire.swift` (`FoxfireEngine`). Display: `Views/FoxfireWindow.swift`. Structure today is static after `build()`; sparks spawn at random strands in `spawnSpark` (`Foxfire.swift:219` as of 2026-07-06).

## Phase 1 — Voice origin API

- `FoxfireEngine`: add `var origin: CGPoint?` (buffer coordinates). When set, bias `spawnSpark`: ~65% of non-seed spawns pick from the N (~40) strands whose start (`p0`) is nearest the origin — precompute the nearest-strand list once per origin change, don't sort per spawn. The remaining 35% keep today's awakened/random behavior so the whole field stays alive.
- `FoxfireView`: `func setOrigin(screenPoint: CGPoint?)` converting screen → view → buffer coordinates. **Coordinate trap**: the CGContext buffer is bottom-left origin like AppKit screen coords, but the buffer is scaled by `pixelSize/bounds` — multiply by that scale factor (see `computePixelSize`). `FoxfireWindowController` forwards a `setOrigin(_:)`.
- Default origin when unset: nil (today's behavior). AppDelegate may set it later (R9 antenna; or bottom-center for a "voice rises from below" feel — leave that choice to R9).

## Phase 2 — Growth while speaking

- In `tick(level:phase:)` during `.listening`: accumulate `growthBudget += smoothedLevel` when `smoothedLevel > 0.22`; when budget > ~2.5, spend it: pick an active spark's current position (or an origin-near strand at `u ~ rand`), `makeStrand` there (length `rand(30, 90)`, generation `parent.generation + 1`, then `branchFrom(child, 1, …)`), and set the new strand's `activation = 0.9` so it glows into existence.
- **Never remove strands** — sparks, junctions, and `children` hold indices into `strands`; removal corrupts them. Instead cap growth: at most ~320 grown strands per engine lifetime (`grownCount`); the engine is rebuilt each show (`FoxfireWindowController.hide` releases the panel), so growth resets per session, which is the right metaphor anyway.
- Wire dust/junctions as today (`makeStrand` already appends junctions).
- With R7 available, spawn a small spark burst on `onset == true` — syllables visibly ripple through the web (plumb through `FoxfireView.setLevel` → an optional `noteOnset()`).

## Phase 3 — Phase choreography

- **Success bloom**: on transition to `.success`, record `bloomFrame = frame` and `bloomCenter = origin ?? center`. For ~90 frames, compute wavefront radius `r = (frame - bloomFrame) * 14`; strands whose midpoint distance to `bloomCenter` lies in `[r-50, r]` get `activation = 1` and one extra warm-gold stroke pass that frame. Junctions crossed by the front render "fruiting caps": a warm radial (reuse `radial(...)`) at ~2.5× junction radius fading over ~30 frames (store `bloomedAt` per junction).
- **Error embers**: during `.error`, force spark palette to ember red-orange (a phase-based color override where `sp.warm` colors are chosen in `drawSpark`), decay each spark's `power *= 0.965` per frame, spawn nothing new after the first ~30 frames. The web should die down, not celebrate.
- Keep `.transcribing` as-is (it already reads as "thinking" via spawn rate/speed).

## Phase 4 — Aurora edge mode (Foxfire coverage setting)

- Setting: `vox_foxfire_coverage`, enum `FoxfireCoverage: String` — `full` (default), `edges`. Menu: nested section under Animation Style visible only while Foxfire is selected — copy the existing "Rover Size" pattern in `rebuildMenu()` (`AppDelegate.swift:160`).
- Engine: `init` gains a `coverage` parameter. For `.edges`, `build()` places tree centers along the screen perimeter and clamps all strand control points into a border band (~170 px inset); growth clamps likewise. Dust count halved, spread along the band.
- View: for `.edges`, **no veil** — `layer?.backgroundColor` stays clear (the veil is `FoxfireView.veilColor`, applied in `init`); pass coverage into the view so it decides. Light-desktop legibility is acceptable in edge mode because strands hug the screen rim; slightly raise stroke alphas (×1.4) in edge mode to compensate.
- Reduce Motion (closes the known gap): when `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`, engine runs calm — `speedScale ×0.35`, spawn rates ×0.4, no coordination bursts, no success extra-spawn loop. Read once at `start(phase:)` and on the workspace's `accessibilityDisplayOptionsDidChangeNotification`.

## Tests (extend `FoxfireTests`)

- Long session with origin set + growth active + phase cycling → no trap, `image != nil` (mirror `testEngineSurvivesLongSession`).
- Growth respects the cap (expose `strandCount`/`grownCount` as internal for `@testable`).
- Edge coverage: all strand endpoints within the band (± the existing ±200 overshoot clamp).

## Acceptance criteria

- Speaking for 30 s visibly densifies the network near the origin; silence stops growth.
- Success rolls one clean gold wave with junction blooms; error dies to embers.
- Edge mode leaves the screen center fully untouched and un-veiled, still voice-reactive.
- Reduce Motion produces a visibly calmer Foxfire.

## QA script

1. `make rerun`, style Foxfire, coverage full. Speak continuously 30 s → new filaments appear; stop → growth stops, web breathes.
2. Enter → transcribe → success → gold wavefront + caps. Force an error (Wi-Fi off) → embers.
3. Coverage → Edges → no veil, border-only network; record over a full-screen light document → center readable.
4. Enable Reduce Motion → noticeably calmer propagation.
