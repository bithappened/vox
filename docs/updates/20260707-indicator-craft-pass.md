# 2026-07-07 — Indicator craft pass: Black Hole, Constellation, Fireflies (+ Aurora landing)

**Commits, in order, all on `recording-indicator-polish` (not pushed):**
`1093a7d` the craft pass · `8c634e0` docs/skill · `f3e0d2e` Aurora surge ·
`657e622` Black Hole fills the stage · (this doc's refresh follows)

## Why

User verdict on the shipped characters (with screenshots): the Black Hole had a visible
"circle that envelops the thing" and a done state that was "not subtle at all";
Constellation and Fireflies "don't look great". Standing bar: *build a product worth
paying money for.* Mid-session addition: fireflies phase changes felt like "a whole
different swarm" — jumpy, not seamless.

## What shipped

### Black Hole (`BlackHole.swift`)

- **The enveloping circle** was two artifacts: a full stroked precession ellipse drawn
  during transcribing (deleted) and a uniform hairline photon ring (now conic-shaded —
  brightness follows the disk plane: beamed left, dark under the band, near-invisible
  crown — so it reads as light, never as an outline).
- **The eye problem**: the old lensed arc floated as an "eyebrow" over a "lid," closing
  an almond. The far side is now a tight *circular* halo whose ends dive below the disk
  plane and bury inside the band's glow at the shadow's flanks (`lensedPoint`) — halo +
  band is the actual Gargantua figure; the composition's outer tips belong to the band
  alone. Power-law ellipse→dome blends were tried and rejected: they leave quasi-straight
  flanks that re-close the almond.
- **The band** is a 9-orbit stack with geometrically decaying weight; Doppler asymmetry
  and tip taper live in one along-ribbon linear gradient (`ribbonStops`), with early-zero
  dead zones so shorter inner orbits' round caps can't scallop the tips. Outer haze
  orbits use a thinned receding tail so the right tip stays a slim ribbon on white.
- **The done state**: jets deleted. Landing = one champagne ring bloom (~1 s envelope,
  `landingPulse`) + a single glint lap around the ring (conic trail, eased), settling to
  a contented ember (`activity` 0.55 + pulse). Reduce Motion: light-only fade, no lap.
- Knots (front/back spots) ride the real curves, clamp to luminous zones
  (0.14π–0.86π front; halo param back), and dim with activity² — no stray dots.
- Menu copy and success accessibility label updated (no more jets).

### Constellation (`Constellation.swift`)

- Stars are pre-rendered **sprites** (ink seat → halo → hot core; diffraction cross on
  primaries; 3 size tiers) instead of bordered CALayer discs. Phase tint = sprite swap
  inside a transaction (CA crossfades contents).
- Chart lines: thinner ink/light pair with near-matched widths (no tram-tracks on
  white), **inset short of the stars** so the figure connects glows without stabbing
  through them.
- Decorrelated twinkle (epoch-anchored, see below); comet gained a dimmer trailer and a
  model-space start position (snapshots used to render it at the origin); comet is
  explicitly cleared on phase exit.
- `closeLoop()` prefers a seam that doesn't pass within 0.07 unit-space of a third star
  (fallback preserves the old farthest-pair guarantee, so tests hold).

### Fireflies (`Fireflies.swift`)

- **Lantern sprites** (saturated amber body + hot core — the mid-tones survive white
  desktops) on ink bodies; the lamp is on the **abdomen** (`rotateAuto` makes local +x
  the flight direction — the old build had it on the nose).
- Three depth tiers (scale/brightness/loop radius), an additive bob so nobody flies a
  clean ellipse, firefly blink waveform (fast bloom, slow fade, long dark).
- Transcribing tell: blink **cascades** around the swarm ordered by angle (a word being
  passed along). Success: synchronized flash + scale pop. Error: freeze-dim + half-tempo
  (container `speed`), unchanged concept.

### Continuity (the "different swarm" fix — applies to both CA styles)

SwiftUI swaps the indicator view every phase change. Three mechanisms make the swap
invisible; they're now documented in the `vox-new-indicator-style` skill:

1. All repeating animations anchor `beginTime` to a process-wide
   `choreographyEpoch = CACurrentMediaTime()` → positions/opacities are functions of
   absolute time; a rebuilt view lands on the exact same swarm/sky mid-wingbeat.
2. Voice energy is session-scoped (`FirefliesView.sharedEnergy`); a fresh view re-applies
   the gather lean un-animated, then relaxes it deliberately (0.6 s) when listening ends.
3. Every animation handoff freezes `presentation()` into the model before
   `removeAnimation` (blink→cascade, →flash, →error dim, twinkle→dim) — no snaps.

## Same-day follow-ups (user feedback while testing live)

### Aurora: landing surge replaces the perimeter crest (`f3e0d2e`)

User verdict: likes Aurora, dislikes the success light "tracing the edge of the
screen." `runCrest()` (a gradient blob racing the full perimeter in 1.05 s) is gone —
layer, path, and all. New `runSurge()`: success recolors to gold as before (0.5 s
glide), then each bottom lobe crests **in place** — opacity + height one-shots
staggered by `|along − 0.5|` so a single heartbeat rolls outward from the center of
the horizon; sides follow; the horizon core answers under the first beat; everything
exhales back to the success resting values (which the window fade then masks). Each
one-shot's first keyframe equals the layer's resting model value and begins after the
recolor lands, so nothing snaps. Reduce Motion keeps the previous calm full-curtain
lift. Model state is untouched → RenderQA snapshots are unchanged by design.

### Black Hole: fill the stage (`657e622`)

User: "make it bigger, more prominent — the animation is starting to look better."
Core geometry scaled ~18% (rHole 15.5→18.3, diskA 54→63.5, diskB 14.5→17.1, plus
pocket/corona/landing-bloom radii) inside the unchanged design box, so window and
chip layout stay put while the figure commands its frame. Tips verified clear of the
canvas over light + dark at every phase; observed once live before the Keychain
prompt interrupted (see State).

## Verification

- `make check` — clean; only the pre-existing AppDelegate type-body ratchet remains.
- `make test` — 91 tests, 0 failures.
- Render QA (extended): Black Hole success sampled at three ages (bloom / lap /
  settled); transcribing at two glint positions; Constellation + Fireflies now cover
  transcribing and success over both backdrops. All styles/phases eyeballed over the
  near-white and dark stand-ins.
- Live: full flow driven synthetically (⌘⇧R → transcribe → clipboard verified) with
  Black Hole recording/transcribing observed over a white page; Constellation and
  Fireflies observed recording; fireflies observed across the Enter transition.

**Gates re-run after the follow-ups:** `make check` clean (only the AppDelegate
ratchet), 91 tests green, Black Hole re-rendered at the new size over both backdrops
(all phases), Aurora lifecycle test updated (crest layer no longer expected).

**Not exercised — the feel-check list for the user (~2 minutes total):**

1. **Aurora landing surge**: switch style to Aurora, dictate once, watch the bottom
   edge as it lands — one center-out heartbeat, no perimeter racing. (Motion can't be
   proven from stills; this is the one change with zero live observation.)
2. **Black Hole landing at 60 fps**: bloom → glint lap → settle (age-sampled renders
   verified; realtime judgment is the user's).
3. **Fireflies continuity**: record → Enter → Copied; the swarm must read as the same
   swarm throughout (fix verified by construction + across-transition stills).
4. **Mid-recording style switching from the menu** — never driven this session.
5. Reduce Motion live feel (calm variants implemented and reviewed, not felt).

## Housekeeping / state

- App **running** the latest build (all four commits). Style is **black_hole** —
  the user's own selection while testing; nothing to restore.
- **Keychain will re-prompt on the next transcription**: each `make rerun` produces a
  new ad-hoc signature, so macOS asks again for the "so.kubo.vox" item. One
  **Always Allow** (user's password) clears it until the next rebuild. A prompt from
  this session was dismissed without granting; no password was entered by the agent.
- Test transcriptions overwrote the user clipboard twice and left two room-audio
  entries in history.
- Pre-existing, not a defect of this change: the floating panel plants itself
  per-recording on the active screen (captures across a Space switch show different
  x). Follow `computeOrigin` in `StatusWindow.swift` if it ever bothers in daily use.

## Next candidates

- VU Deck craft pass (untouched this round; the sprite/gradient toolkit and the
  continuity rules in `vox-new-indicator-style` apply directly).
- Merge `recording-indicator-polish` → `main` once the feel-check list passes.
- Rover Buddy is untouched and was already at bar; Aurora idle/listening untouched
  (user likes it).
