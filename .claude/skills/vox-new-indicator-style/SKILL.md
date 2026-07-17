---
name: vox-new-indicator-style
description: Recipe for adding a new recording visualization style to vox (or heavily reworking one) — every required touch point, persistence rules, and QA. Use when creating a new animation style like Aurora, Murmuration, Koi, or Constellation.
---

# Add a new indicator style

vox styles come in two shapes: **character** (Rover Buddy, Black Hole — a Canvas view floating on the desktop, scalable) and **ambient** (Aurora — a full-screen edge overlay; the pill shows only a mini variant). Decide which shape first; it determines the window path.

## Touch points (all required)

1. **`Views/Animations/IndicatorCore.swift` — `RecordingAnimationStyle`**: add a case with a **brand-new raw value** (kebab/snake like `"murmuration"`). NEVER reuse or repurpose `"voice_wave"`, `"edge_aura"`, `"tiny_robot"`, `"aurora"`, `"black_hole"`, `"vu_meter"`, `"constellation"`, `"fireflies"`, `"mycelium"`, or any past raw value — raw values are persisted in UserDefaults forever (see `SettingsManager.getAnimationStyle`'s migration chain). Fill in `displayName`, `menuDescription` (one evocative sentence — match the existing voice), `recordingFrameSize`/`transcribingFrameSize` (pill-slot size), `accentColor`.
2. **The visualization itself** in `Views/Animations/<Name>.swift`:
   - Character shape → follow `RoverBuddy.swift`: fixed design space (`designSize`), `TimelineView(.animation)` driving a `Canvas`, pure `*Content` view taking `time/level/phase/age/reduceMotion/scale`.
   - Ambient shape → follow `Aurora.swift` + `AuroraWindow.swift`: a pure choreography type (layout/palettes/energy — unit-testable) plus a Core Animation view whose idle motion is repeating CAAnimations on the render server and whose voice/phase changes retarget the layer model via short `CATransaction`s. **No per-frame CPU render loop** — the retired Foxfire engine repainted a full-screen CGContext at 60 fps and never held frame rate; don't reintroduce that architecture. Full-screen borderless non-activating panel, `ignoresMouseEvents`, `.canJoinAllSpaces`, and never an opaque veil over the desktop.
3. **Mini pill variant** (ambient styles only) — see `AuroraMiniIndicator.swift`; required so the pill/menu has a representation.
4. **`StatusIndicatorFactory`** (same file): wire `recording`, `transcribing`, and `feedback` cases.
5. **All `IndicatorPhase` cases** implemented: `.listening`, `.transcribing`, `.success`, `.error` (and `.idle` if R9 added it). Success and error must be visually distinct, not just recolored.
6. **`AppDelegate`**: SF symbol in `imageForAnimationStyle`; if the style has sub-options, add a nested menu section gated on the active style — copy the "Indicator Size" pattern in `rebuildMenu`. Ambient styles route through `RecordingAnimationStyle.isAmbient` (`showAmbient` / `isAmbientStyle` guards) — a second ambient style means generalizing `ambientWindow`, not adding parallel guards.
7. **`IndicatorSize`**: character styles scale with it (`isCharacter` gates this in `StatusWindow.swift` and the size submenu); ambient styles ignore it. Floating characters declare their own chip headroom (see `floatingLayout`). `scale(for:)` is style-aware — Full Screen (raw `full_screen`, also forever) computes a per-style multiplier from the display, and `StatusWindow` centers that window + makes it click-through. Canvas styles scale for free; a CA-layer style must consume the scale by hand — multiply stroke widths and sprite radii by a `scale` property (unit-space geometry scales with bounds already) or the style goes wiry at large sizes (see `MyceliumView.scale`).
8. **Accessibility**: `.accessibilityLabel` per phase, and a real `reduceMotion` accommodation (calmer ≠ disabled — see `RoverBuddyContent.motion()`'s early return and R8's calm-mode parameters).

## Phase-swap continuity (CA-layer characters)

SwiftUI swaps the indicator view at **every** phase change, so a CA-layer style that rebuilds its layers naively teleports everything home on each transition ("a whole different swarm" — a real user report). Three rules keep it seamless:

1. **Anchor every repeating animation to a shared media-time epoch** — `private static let choreographyEpoch = CACurrentMediaTime()` on the view class, `anim.beginTime = Self.choreographyEpoch` on each repeating animation. Position/opacity become pure functions of absolute time, so a rebuilt view lands exactly where the old one was. (Canvas characters get this for free: they draw from wall-clock `time`.)
2. **Session state lives outside the view** — generated content in a shared model (`ConstellationField.shared`), continuous inputs in statics (`FirefliesView.sharedEnergy` feeds the gather lean); a fresh view re-applies them un-animated at build.
3. **Freeze before you retarget** — when replacing a running animation (blink → cascade, twinkle → dim), copy `presentation()?.opacity` into the model inside a disabled transaction, *then* remove the animation and glide to the new value. Removing an animation snaps to the model otherwise.

## Craft bar

Rover, Black Hole, and Aurora set the standard: real shadows/lighting and a grounding element on characters (rim, bounce, ambient occlusion, Black Hole's space-backing pocket), organic decorrelated motion on ambients. A new style must not read as programmer art. Design tokens: warm palettes, `plusLighter` additive glow for light effects (give it something dark to glow against — additive light washes out over light desktops), `.continuous` rounded rects. Verify against renders: a temporary XCTest that snapshots the view to PNGs (over light AND dark stand-in backgrounds) beats guessing — see AuroraTests for the view-hosting pattern; strokes drawn as many short additive segments bead at the seams, so build continuous paths.

Hard-won specifics from the 2026-07-07 craft pass:

- **No uniform outlines.** A plain stroked circle/ellipse reads as debug geometry the instant it ships (the Black Hole's old photon ring and precession ellipse). Rings get conic-gradient shading so brightness follows the light source; ribbons get along-path linear gradients so tips melt to nothing before any stroke cap shows.
- **CA layers are not paint.** A `CALayer` disc with a border reads as a button; `shadowColor` glow never reads as light. Pre-render sprites into `CGImage`s (radial gradients: ink seat → halo → hot core) and set them as `contents` — swap contents inside a transaction and CA crossfades the tint for free.
- **No stray dots.** Any accent that orbits (knots, sparks, glints) must ride the *same* parametric curve as the paint and clamp to the luminous zones; scale accent alpha by activity² so quiet states don't leave a lone pinprick floating in space.
- **Done states are exhales, not fireworks.** Success reads as one soft bloom + a single traveling glint that settles, on geometry the physics already owns — never new spikes/jets bolted on.

And from the 2026-07-07 wow pass (real star charts + Keplerian Black Hole):

- **Accents may never outshine their paint.** Clamping an accent to the luminous zone is not enough where a brightness law (Doppler d²) peaks exactly where the paint melts — multiply the accent by the paint's own along-path luminance ramp AND a hard melt window before the tip (`ribbonLuminance`/`chordLocation` in BlackHole.swift). Smooth fades double as pop-free entry/exit for anything orbiting into view.
- **These layer trees are AppKit y-up.** Author unit-space y-up and map `y: unit.y * bounds.height` with NO flip — a `(1 − y)` flip hangs every figure upside down (invisible with generative content, fatal with real charts; it shipped that way once). "Down" motions (sags, drops) are −y.
- **The canvas's bottom band belongs to the chip unless you claim it.** `chipHeadroom` pulls the caption chip up over the canvas's bottom pixels; art living there (the constellation's name signature) must shrink the style's headroom (12 → 4) or the chip sits on it.
- **Big style = two files.** Authored data + session model go in a `<Name>Charts.swift`-style pure-logic file (unit-testable); sprites/layers stay in the art file. That's also what holds the 800-line file lint limit.

## Tests

Ambient styles get a lifecycle test like `AuroraTests.testViewSurvivesSessionLifecycle` (build, level burst, full phase cycle, stop/restart) plus pure-choreography assertions (edge containment, per-phase palette distinctness, level→energy monotonicity).

## QA (via vox-build-verify, plus)

- Select the style from the menu **while idle** and **mid-recording** — `AppDelegate.setAnimationStyle` performs a live swap between the pill and ambient windows; both directions must be clean.
- Full flow in the new style: record → levels react → Enter → transcribing state → success; and an error path (no key / no network).
- Restart the app → the style persists (round-trips through its raw value).
- Light + dark desktops; Reduce Motion on.
