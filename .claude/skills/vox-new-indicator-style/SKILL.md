---
name: vox-new-indicator-style
description: Recipe for adding a new recording visualization style to vox (or heavily reworking one) — every required touch point, persistence rules, and QA. Use when creating a new animation style like Aurora, Murmuration, Koi, or Constellation.
---

# Add a new indicator style

vox styles come in two shapes: **character** (Rover Buddy, Black Hole — a Canvas view floating on the desktop, scalable) and **ambient** (Aurora — a full-screen edge overlay; the pill shows only a mini variant). Decide which shape first; it determines the window path.

## Touch points (all required)

1. **`Views/Animations/IndicatorCore.swift` — `RecordingAnimationStyle`**: add a case with a **brand-new raw value** (kebab/snake like `"murmuration"`). NEVER reuse or repurpose `"voice_wave"`, `"edge_aura"`, `"tiny_robot"`, `"aurora"`, `"black_hole"`, or any past raw value — raw values are persisted in UserDefaults forever (see `SettingsManager.getAnimationStyle`'s migration chain). Fill in `displayName`, `menuDescription` (one evocative sentence — match the existing voice), `recordingFrameSize`/`transcribingFrameSize` (pill-slot size), `accentColor`.
2. **The visualization itself** in `Views/Animations/<Name>.swift`:
   - Character shape → follow `RoverBuddy.swift`: fixed design space (`designSize`), `TimelineView(.animation)` driving a `Canvas`, pure `*Content` view taking `time/level/phase/age/reduceMotion/scale`.
   - Ambient shape → follow `Aurora.swift` + `AuroraWindow.swift`: a pure choreography type (layout/palettes/energy — unit-testable) plus a Core Animation view whose idle motion is repeating CAAnimations on the render server and whose voice/phase changes retarget the layer model via short `CATransaction`s. **No per-frame CPU render loop** — the retired Foxfire engine repainted a full-screen CGContext at 60 fps and never held frame rate; don't reintroduce that architecture. Full-screen borderless non-activating panel, `ignoresMouseEvents`, `.canJoinAllSpaces`, and never an opaque veil over the desktop.
3. **Mini pill variant** (ambient styles only) — see `AuroraMiniIndicator.swift`; required so the pill/menu has a representation.
4. **`StatusIndicatorFactory`** (same file): wire `recording`, `transcribing`, and `feedback` cases.
5. **All `IndicatorPhase` cases** implemented: `.listening`, `.transcribing`, `.success`, `.error` (and `.idle` if R9 added it). Success and error must be visually distinct, not just recolored.
6. **`AppDelegate`**: SF symbol in `imageForAnimationStyle`; if the style has sub-options, add a nested menu section gated on the active style — copy the "Indicator Size" pattern in `rebuildMenu`. Ambient styles route through `RecordingAnimationStyle.isAmbient` (`showAmbient` / `isAmbientStyle` guards) — a second ambient style means generalizing `ambientWindow`, not adding parallel guards.
7. **`IndicatorSize`**: character styles scale with it (`isCharacter` gates this in `StatusWindow.swift` and the size submenu); ambient styles ignore it. Floating characters declare their own chip headroom (see `floatingLayout`).
8. **Accessibility**: `.accessibilityLabel` per phase, and a real `reduceMotion` accommodation (calmer ≠ disabled — see `RoverBuddyContent.motion()`'s early return and R8's calm-mode parameters).

## Craft bar

Rover, Black Hole, and Aurora set the standard: real shadows/lighting and a grounding element on characters (rim, bounce, ambient occlusion, Black Hole's space-backing pocket), organic decorrelated motion on ambients. A new style must not read as programmer art. Design tokens: warm palettes, `plusLighter` additive glow for light effects (give it something dark to glow against — additive light washes out over light desktops), `.continuous` rounded rects. Verify against renders: a temporary XCTest that snapshots the view to PNGs (over light AND dark stand-in backgrounds) beats guessing — see AuroraTests for the view-hosting pattern; strokes drawn as many short additive segments bead at the seams, so build continuous paths.

## Tests

Ambient styles get a lifecycle test like `AuroraTests.testViewSurvivesSessionLifecycle` (build, level burst, full phase cycle, stop/restart) plus pure-choreography assertions (edge containment, per-phase palette distinctness, level→energy monotonicity).

## QA (via vox-build-verify, plus)

- Select the style from the menu **while idle** and **mid-recording** — `AppDelegate.setAnimationStyle` performs a live swap between the pill and ambient windows; both directions must be clean.
- Full flow in the new style: record → levels react → Enter → transcribing state → success; and an error path (no key / no network).
- Restart the app → the style persists (round-trips through its raw value).
- Light + dark desktops; Reduce Motion on.
