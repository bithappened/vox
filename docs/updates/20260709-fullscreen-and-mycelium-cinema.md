# 2026-07-09 — Full Screen spectacle + the Mycelium cinema pass (R18)

Two pieces of user direction this session:

1. *"The only thing I really want to see is for the black hole to be much
   bigger. Like, fill up almost my entire screen."*
2. On the shipped R17 Mycelium: *"so ugly — I was envisioning Star Trek
   visual-level stuff."*

## Full Screen (the spectacle tier)

`IndicatorSize` gains a fifth case, **Full Screen** (raw value `full_screen`
— persisted forever, never reuse). The old constant `scale` became
style-aware `scale(for:)`: the fixed tiers ignore the style, Full Screen
computes whatever multiplier makes the *active character's* design frame
claim ~92% of the visible frame's width or ~84% of its height, whichever
binds (never below Extra Large's 1.7×). On a 14" MacBook the Black Hole
lands around 5–6× — an accretion disk the size of your screen.

Window mechanics, because a screen-filling status window must never cost
the user their Mac:

- **Centered**: the spectacle ignores the corner-position preference and
  takes center stage (`computeOrigin`/`originForResize` short-circuit).
- **Click-through**: `ignoresMouseEvents` while a character is at Full
  Screen — the floating layout has no controls, so nothing is lost; the
  ambient pill (which has a cancel button) keeps normal hit-testing.
- Live size switches mid-recording re-evaluate both (the existing
  size/style subscriptions call `updateMousePassthrough()`).

Canvas characters scale resolution-independent. CA-sprite styles scale
their geometry for free (unit space × bounds) — Mycelium now also scales
its stroke widths and sprites (below); Constellation/Fireflies keep their
authored widths at any size and may deserve the same treatment later.

Two new unit tests pin the contract: raw values + fixed multipliers are
stable, and Full Screen actually fills most of one screen axis for every
character while staying inside the visible frame.

## Mycelium: the cinema pass

The R17 feel-check failed hard. Diagnosis against the craft bar: thin
single strokes (0.8–1.5 pt) read as **outline-y geometry** — a diagram,
not a substrate; a node-dot at every junction read as connect-the-dots; no
grounding pool, no depth, nothing behind the web but desktop. The growth
model was never the problem — `MyceliumField` and its 6 tests are
untouched.

The rewrite rebuilds the picture in strata, back to front:

- **Grounding pool** — a tight dark radial hugging the web (0.70×0.66 of
  the canvas at the heart), not a whole-canvas wash: the Black Hole's
  space-backing lesson, a big pool reads as a grey smudge over light
  content. Round one shipped the smudge; the render QA caught it.
- **Nebula washes** — two vast soft blooms (deep + mid palette colors)
  drifting on 26 s/33 s epoch-anchored loops. Depth fog.
- **Strata** — two dim sibling webs *grown by the same tested model* from
  session-derived seeds (`MyceliumField.sessionSeed` &+ salts), scaled
  about the heart (1.18× / 1.52×) and melting toward the frame edge via a
  per-segment distance fade. The network visibly continues past what the
  voice has lit. Color-forward, ink-light (0.16/0.42 alphas) — a
  grey-dominant stratum reads as dead branches on a bright desktop.
- **The live web** — every thread is now a five-stroke stack: ink seat →
  wide glow → tight glow → body → white-hot core, widths by depth
  (10.5 pt spill down to 0.8 pt core at depth 3), colors blended per depth
  from the phase palette (`MyceliumPalette.body/glow/filament` — limbs run
  deep, the growing edge runs whitest). Threads are S-meander cubics
  seeded per segment id, so strokes and riders agree on the curve forever.
- **Tips vs knots** — only the growing edge burns white-hot; when a tip
  branches, its node demotes to a sleeping interior knot (contents
  crossfade, 0.62 opacity, 0.72 scale). No more button-dots everywhere.
- **Heart nexus** — bigger (r 13), brighter halo (0.42 base, swells with
  voice), wide mid-color aura.
- **Riders are comets** — teardrop sprites (hot tail melting to nothing,
  white core head) oriented along their path by `rotationMode =
  .rotateAuto`, anchor at the head. Onset pulses ride heart→tip;
  transcribing carriers loop tip→heart, staggered, epoch-anchored.
- **Idle life** — the 4.6 s breath stays; each filament core also shimmers
  on its own 3.4–6.2 s seeded cycle; eight bokeh spore motes drift in the
  foreground on 17–30 s wanders. Everything epoch-anchored, so the
  per-phase view swap still lands mid-breath. Reduce Motion: no shimmer,
  no drift, no breath — fades only, as before.
- **Success** — a gold shockwave exhales from the heart across the web,
  then the generation-cascade blooms and spores; the strata answer a
  breath later (brief brighten). **Error** — the drain runs leaves-first
  as before, now also pulling the glow stacks, motes, and strata down to
  the ember; the idle shimmer is removed before the dim so it can't fight
  the drain.
- **Scale-aware**: `MyceliumView.scale` multiplies stroke widths and
  sprite radii (geometry already scales with bounds), so Full Screen
  Mycelium is thick luminous cable, not wire. RenderQA now snapshots at
  scale 2 to match its 2× frame.

`Mycelium.swift` holds the choreography (builders split into same-file
extensions to stay under the type-body lint cap); `MyceliumArt.swift` is
new — palette + sprite builders (node/bloom/pool/comet). Design size grew
to 236×170.

## Verified

`make check` clean (only the pre-existing AppDelegate ratchet warning),
101 tests green (2 new size-contract tests), full render QA (7 suites, 50
PNGs) eyeballed over near-white and dark at all four phases — round one
caught the grey-smudge pool and a heart with no presence; round two
shipped. App relaunched; user's settings preset to Black Hole + Full
Screen for the feel-check.

## Open

- User feel-check: the giant Black Hole live, and whether the Mycelium
  rewrite clears the "Star Trek visual-level" bar in motion.
- Constellation/Fireflies don't scale stroke widths/sprites with the size
  tier yet — worth the Mycelium treatment if Full Screen becomes a daily
  driver.
- VU Deck still hasn't had a craft pass (skipped by every wow pass so far).
