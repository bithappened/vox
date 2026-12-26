---
name: vox-new-indicator-style
description: Recipe for adding a new recording visualization style to vox (or heavily reworking one) — every place to touch, the persistence rules, the craft bar and the checks. Use when creating a new figure like Rover, the Fireflies jar or Constellation.
---

# Add a new indicator style

A style is either a **figure** (it stands in the floating window, at any size) or **ambient** (Aurora, light on the edges of the screen). This recipe is for a figure. A second ambient style means generalizing `AmbientIndicator` and `RecordingAnimationStyle.isAmbient`; don't add parallel checks.

## The two files

1. **`Views/Animations/<Name>Scene.swift`** — a struct that conforms to `ShaderScene`. It decides what happens in each frame: `advance(to:_:)` gets the time and an `IndicatorInput` (phase, whether the mic is live, whether the window is leaving, level, Reduce Motion), and `uniforms(for:)` returns the frame for the shader as bytes. It also says how large the frame is (`designSize`), how much empty space the caption may use at the bottom (`headroom`), how long the figure takes to leave (`closingTime`) and what its picture in Settings shows (`portrait`).
   - No clock, no randomness without a seed, no views. Then a test can step through a whole dictation.
   - Move everything with `Spring` or `approach`. Nothing may jump, also when the phase changes twice in a row.
   - Turn the level into motion with `VoiceMeter`. It makes a quiet voice move the figure as much as a loud one.
2. **`Views/Animations/<Name>Shader.swift`** — the Metal source as a Swift string. `ShaderPainter.common` is put in front of it. It must have a `sceneFragment` and a `finishFragment`.
   - Colors are premultiplied, in Display P3. Everything outside the figure has alpha 0.
   - Every length is measured in the frame's own units, so that the figure looks the same at every size.
   - The `Uniforms` struct has the same fields in the same order as the Swift one. Write the test that compares them byte for byte.

For a figure that one shader over the whole picture can't paint, such as one with real hair, give the painter's `Style` a `renderer` that conforms to `SceneRenderer`. Then the source needs no `sceneFragment`. `FurRenderer` is the example. A new furry figure needs its own shape, groom and face for `FurShader.source`; the `ToonTotti…` files show how little that is.

If the figure blinks, return `eyesAreOpen` too, so that its picture in Settings isn't taken in a blink.

## The other places

3. **`IndicatorCore.swift`, `RecordingAnimationStyle`**: a case with a **brand-new raw value**. It is stored on people's Macs forever; see hard rule 1 in `CLAUDE.md`. Then `displayName`, `menuDescription` (one sentence that says what it does with your voice), `symbolName`, `accentColor`, and the scene in `scene`. Sizes, the menu, Settings, the preview, the caption and the preparation at launch all follow from that.
4. **Tests** in `<Name>Tests.swift`, following `RoverTests.swift`: asleep until the mic is live, moves with the voice, gone when the window goes, a pause doesn't make it jump, calm with Reduce Motion, nothing outside sensible limits after random input, the shader compiles, the uniforms match, the edge of the picture is empty.

## What each phase has to say

| Phase | Has to be clear at a glance |
|-------|-----------------------------|
| Mic starting (`isLive` false) | It is there, but it doesn't hear you yet |
| Listening | It hears you, and it reacts within two frames |
| Transcribing | It is working. Different from listening even without color |
| Success | A short moment of joy, over within a second, then calm |
| Error | Something went wrong. Not only red: the posture changes too |
| Leaving (`isLeaving`) | It goes away by itself, within `closingTime` |

## Craft bar

Totti, Rover, the Black Hole and the Fireflies jar set it. The user's words: "Disney 3D Pixar type quality", "world class".

- **Light makes it real.** One key light, a soft fill, a rim, contact shadows, and light that the figure itself throws on its surroundings.
- **It has to work on a white page and in a dark editor.** Light alone vanishes on white. Give it a body, or something dark behind it.
- **No uniform outlines.** A plain stroked circle looks like a debugging aid.
- **No stray dots.** Every spark needs a visible reason and has to come from somewhere.
- **Joy is small.** One gesture that settles, not fireworks.
- **Nothing may be cut off** at the frame's edge, also not a glow. Fade everything out before it gets there. Below, the caption begins.
- **Speed.** At Extra Large on a Retina display a frame should take the GPU less than 6 ms on an M3 Max. `ShaderView` paints less finely by itself when a machine can't keep up. Bound every loop and leave rays that miss the figure early.

## Look at it

```bash
VOX_RENDER_QA_DIR=/tmp/qa swift test --filter <Name>          # storyboard, light and dark
VOX_SHOW_DIR=/tmp/show VOX_STYLES=<raw>,<raw> swift test --filter testEveryDictationShowsItsFigure
VOX_SPEED=1 VOX_STYLES=<raw> swift test --filter testHowLongAFrameTakes
VOX_SOAK=60 VOX_STYLES=<raw> swift test --filter testADictationLeavesNothingBehind
```

The storyboard draws the scene without a window, so it can't see mistakes in the window. The second command can. Then use it: change the style while idle and while recording, in Full Screen, with Reduce Motion, and restart vox to see that the choice is kept.
