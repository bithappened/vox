---
name: vox-new-indicator-style
description: Recipe for adding a new recording visualization style to vox (or heavily reworking one) — every required touch point, persistence rules, and QA. Use when creating a new animation style like Aurora, Murmuration, Koi, or Constellation.
---

# Add a new indicator style

vox styles come in two shapes: **character** (Rover Buddy — a Canvas view in the floating pill window, scalable) and **ambient** (Foxfire — a full-screen engine window; the pill shows only a mini variant). Decide which shape first; it determines the window path.

## Touch points (all required)

1. **`Views/Animations/IndicatorCore.swift` — `RecordingAnimationStyle`**: add a case with a **brand-new raw value** (kebab/snake like `"aurora"`). NEVER reuse or repurpose `"voice_wave"`, `"edge_aura"`, `"tiny_robot"`, or any past raw value — raw values are persisted in UserDefaults forever (see `SettingsManager.getAnimationStyle`'s migration chain). Fill in `displayName`, `menuDescription` (one evocative sentence — match the existing voice), `recordingFrameSize`/`transcribingFrameSize` (pill-slot size), `accentColor`.
2. **The visualization itself** in `Views/Animations/<Name>.swift`:
   - Character shape → follow `RoverBuddy.swift`: fixed design space (`designSize`), `TimelineView(.animation)` driving a `Canvas`, pure `*Content` view taking `time/level/phase/age/reduceMotion/scale`.
   - Ambient shape → follow `Foxfire.swift` + `FoxfireWindow.swift`: an engine class rendering into a capped CGContext buffer (`maxBufferDimension` ≈ 1440), ticked ~60 fps on a background queue, frames pushed to a layer; full-screen borderless non-activating panel, `ignoresMouseEvents`, `.canJoinAllSpaces`.
3. **Mini pill variant** (ambient styles only) — see `FoxfireMiniIndicator.swift`; required so the pill/menu has a representation.
4. **`StatusIndicatorFactory`** (same file): wire `recording`, `transcribing`, and `feedback` cases.
5. **All `IndicatorPhase` cases** implemented: `.listening`, `.transcribing`, `.success`, `.error` (and `.idle` if R9 added it). Success and error must be visually distinct, not just recolored.
6. **`AppDelegate`**: SF symbol in `imageForAnimationStyle`; if the style has sub-options, add a nested menu section gated on the active style — copy the "Rover Size" pattern in `rebuildMenu`. If ambient, mirror the Foxfire routing (`showFoxfire`-style guards in the show/hide helpers) — study how `isFoxfireStyle` gates the status pill before touching it.
7. **`IndicatorSize`**: character styles scale with it; ambient styles ignore it (see `stableIndicatorFrameSize` in `StatusWindow.swift`).
8. **Accessibility**: `.accessibilityLabel` per phase, and a real `reduceMotion` accommodation (calmer ≠ disabled — see `RoverBuddyContent.motion()`'s early return and R8's calm-mode parameters).

## Craft bar

Rover and Foxfire set the standard: real shadows/lighting on characters (rim, bounce, ambient occlusion — see the `Rover` palette passes), persistence/organic motion on ambients (Foxfire's fade-don't-clear buffer). A new style must not read as programmer art. Design tokens: warm palettes, `plusLighter` additive glow for light effects, `.continuous` rounded rects.

## Tests

Ambient engines get a survival test like `FoxfireTests.testEngineSurvivesLongSession` (long tick loop across all phases, assert a frame exists) and, if the view has its own render loop, a frame-production test like `testLiveViewProducesFrames`.

## QA (via vox-build-verify, plus)

- Select the style from the menu **while idle** and **mid-recording** — `AppDelegate.setAnimationStyle` performs a live swap between the pill and ambient windows; both directions must be clean.
- Full flow in the new style: record → levels react → Enter → transcribing state → success; and an error path (no key / no network).
- Restart the app → the style persists (round-trips through its raw value).
- Light + dark desktops; Reduce Motion on.
