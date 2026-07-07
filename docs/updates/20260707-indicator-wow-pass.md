# 2026-07-07 (session 2) — Indicator wow pass: real skies, bigger physics, XL

**Commits, in order, all on `recording-indicator-polish` (not pushed):**
`9b6a1c6` Black Hole second growth + Keplerian physics · `dce24ee` Constellation real sky ·
`6d1fb62` Extra Large size · (docs/handoff commit follows)

Continues `20260707-indicator-craft-pass.md` (same branch, earlier the same day).
The feel-check list from that log was **not yet run by the user** — it still applies,
now superseded by the updated list below.

## Why

User direction this session, verbatim themes:

1. "Things that are beautiful should be bigger" — Rover's default size is right, but
   wants an *option* for even bigger. Black Hole "could be a lot more wow if we make
   it bigger… refine the physics even better."
2. Constellation "needs a LOT more enhancement… I don't know if I'm a big fan.
   Different constellations, options, bigger, more exciting, amazing."
3. Bring back the retired "substrate" idea, much more refined — "this thing isn't any
   one thing, it's a thing that connects… featured in Star Trek as a way to time
   travel." That's the **mycelial network** (Star Trek: Discovery). Foxfire was
   literally fungal glow, so this is that lineage reborn as *connective threads*,
   never a veil. → designed this session, build next (R17, §Mycelium below).

## What shipped

### Black Hole (`BlackHole.swift`) — `9b6a1c6`

- **Second growth**: rHole 18.3→21, disk 63.5/17.1→73/19.6, and this time the canvas
  grew with the figure (characterSize 150×112→172×128) so tips keep their margins.
  Pocket, corona, landing bloom rescaled.
- **Keplerian knots**: each plasma knot now owns an orbit *inside* the band
  (radial 0.74/0.85/0.96) and paces at v ∝ r^(−3/2) — the inner knot visibly laps the
  outer. Each knot is sheared into a streak along its own parametric orbit (linear
  gradient melting to clear at both ends — no caps).
- **Ribbon-luminance clamp** (`chordLocation` + `ribbonLuminance` + a hard melt window
  0.76–0.84): a knot may never outshine the paint it rides. Found via renders: d²
  Doppler beaming peaks exactly where the band's left tip melts, and an unchecked knot
  parks a bright stray pearl on dying haze. A plain zone fade was NOT enough — beaming
  bought the pearl back; the hard melt window past loc 0.84 is what killed it.
- **Voice heat**: loud feeding drives the inner rim past white toward blue
  (level²-gated stroke at radial 0.72) — hotter is bluer, and it's the one color the
  orange palette doesn't own. Listening only.
- **Precession**: the whole system nods ±0.7° over ~57 s (sin(t·0.11)·0.012). Reduce
  Motion skips it. Error's faster distress wobble stacks on top.
- **Infall**: third wisp, longer spiral (toTh +0.65).

### Constellation (`Constellation.swift` + new `ConstellationCharts.swift`) — `dce24ee`

The random scatter is gone. The concept now: **your voice draws tonight's real
constellation.**

- **Eight real charts**, hand-normalized into a 248×172 canvas (y-up unit space):
  Orion, The Big Dipper, Cassiopeia, Cygnus, Lyra, Corona Borealis, Delphinus,
  Scorpius. Each carries authored `igniteOrder` (every new star shares an edge with a
  lit one — the figure *draws*, never scatters; Scorpius kindles Antares first then
  curls down the tail to the sting; Corona grows outward from Alphecca its jewel).
  Tiers from real magnitudes drive sprite size.
- **Deck dealing**: charts shuffle into a deck; every figure appears before any
  repeats; a fresh deck never opens with the figure just drawn.
- **Field stars**: ~15 faint background stars seeded per session, min-distance from
  the figure and each other; slower deeper twinkle; **they never gold** — success
  celebrates against a cool sky.
- **Meteors**: once the figure completes, each further syllable falls as a meteor
  (pre-rendered ink-seated streak sprite, upper-sky lane, one-shot, removes itself).
- **Success**: the sky finishes what the voice began — remaining stars cascade in
  already-gold (staggered 90 ms, links draw), the whole figure ripples star by star,
  then the constellation **signs its name** (letterspaced amber caps, bottom band,
  ink-seated so it reads on white; per-chart a11y labels name the figure too).
- **Chip headroom** 12→4 for this style: the signature owns the canvas's bottom band,
  so the caption chip no longer tucks up into it.
- **Model/art split**: catalog + onset gate + session field now live in
  `ConstellationCharts.swift` (pure logic, unit-tested); the sprites/layers stay in
  `Constellation.swift`. This is also what holds the 800-line file lint limit.
- Comet retrace, twinkle epoch-anchoring, freeze-before-retarget, error ember+sag all
  preserved from the craft pass.

**Hard-won bug**: the CA layer tree in these views is **AppKit y-up**, and the old
`(1 − unit.y)` mapping double-flipped y-up authoring — every figure rendered upside
down (invisible with random skies, fatal with Orion). `point()` no longer flips;
error sag now translates −y; the name settles upward. If you ever see a figure
hanging by its feet, check the flip before anything else. (Skill updated.)

### Extra Large indicator size (`IndicatorCore.swift`) — `6d1fb62`

`IndicatorSize.extraLarge` ("extra_large", 1.7×) joins the menu automatically. Rover's
default is untouched — this is the opt-in "character owns the corner" tier the user
asked for. Canvas art is resolution-independent; sprites are 2× — nothing pixelates.

## Verification

- `make check` clean (only the pre-existing AppDelegate ratchet) and `make test`
  green (95 tests) after **each** commit.
- RenderQA eyeballed over near-white + dark at every phase:
  - Black Hole: knot-pearl fix verified at both band tips; loud/quiet listening,
    two transcribing poses, success at three ages, error.
  - Constellation: dealt Lyra (pre-flip), Cygnus and Orion (post-fix) — figures read
    as their real selves; ORION/CYGNUS signature legible on white after deepening the
    amber + tightening the ink shadow (first attempt washed out — re-rendered).
- New tests: chart well-formedness (bounds incl. name-band margin, tier validity,
  ignite-order permutation + connected growth, star spacing ≥ 0.07, unique names,
  ≥1 primary per chart — this caught Delphinus shipping without an anchor star),
  meteor overflow after completion, completion idempotence, deck coverage, session
  lifecycle. RenderQA's success snapshot now waits out the 1.4 s completion cascade.

**Not exercised — the user feel-check list (~3 minutes, all judgment calls):**

1. **Constellation full flow** (the headline change): switch to Constellation,
   dictate ~6 short phrases → watch the figure draw star by star; keep talking after
   it completes → meteors; press Enter → comet retrace, then the gold completion +
   name reveal. Also: does the dealt-figure variety feel good across 2–3 recordings?
2. **Black Hole at 60 fps**: differential knot rotation (inner faster), heat-blue on
   loud syllables, the slow precession (watch ~30 s), bigger presence.
3. **Extra Large**: Animation Style → Indicator Size → Extra Large with Rover and
   Black Hole; window fitting and chip placement at 1.7×.
4. Carried over, still unseen live: Aurora's landing surge; fireflies continuity;
   mid-recording style switching; Reduce Motion feel.

## Mycelium — designed, ready to build (R17)

The substrate, reborn. One shippable design, so next session starts at the code:

- **Concept**: a living luminous network — the connective tissue beneath everything
  (Discovery's mycelial network; foxfire's fungal glow as *threads*, never a veil).
  It doesn't perform for you; it *carries* you. Speaking grows the web; light travels
  its threads; landing is the whole network agreeing at once.
- **Shape**: CA-layer character (NOT ambient — Aurora owns ambient; never revive
  per-frame full-screen CPU). Follow Fireflies/Constellation architecture:
  `MyceliumField` session model (shared singleton) + layer view + epoch-anchored
  repeating animations + freeze-before-retarget. designSize ≈ 212×156, chipHeadroom
  ≈ 10. **Author unit space y-up and do NOT flip in `point()`** (see the bug above).
- **Growth model** (`MyceliumField`, pure logic, unit-test it): heart node at
  (0.5, 0.52); session begins with the heart + 4–5 short primary stubs (the network
  pre-exists; your voice wakes it). Reuse `OnsetGate`. Each onset grows 1–2 segments
  from tips with fewest children: length by depth ~0.14/0.11/0.09/0.07 unit, heading
  = parent heading ± ≤40° jitter with a nudge away from the nearest existing tip;
  depth cap 3, segment cap ~26. After the cap, onsets are pure signal traffic
  (pulses only). Seeded RNG per session (`SeededRNG` is now internal — reuse it).
- **Rendering**: every segment = ink under-stroke (dark teal-navy ~0.32 α, widths
  2.6/2.2/1.8/1.4 by depth) + light over-stroke (teal-cyan, 1.5/1.25/1.0/0.8) with
  strokeEnd grow-in (~0.5 s easeOut). Node sprites at junctions (ink seat → teal halo
  → mint-white core; radius 5.5/4.5/3.5/2.8, heart 8 with a wider halo). Group layers:
  inkGroup (no breathing) + lightGroup (breathes 0.82→1.0 over ~4.6 s, epoch-anchored).
- **Voice**: session-scoped `sharedEnergy` (fireflies pattern) lifts lightGroup
  opacity floor and swells the heart halo (~1+0.3e). Onsets also send a **pulse** — a
  small bright sprite riding a heart→tip path (CAKeyframeAnimation, paced, ~1.1 s,
  opacity in/out at the ends, self-removing via completion block).
- **Phases**: *listening* teal-cyan (ink 0.04/0.13/0.16, light ≈ (0.45,0.96,0.88));
  *transcribing* deep blue (≈ (0.42,0.70,1.0)) with 2 staggered pulses running
  tip→heart on repeat (the network carries the words home); *success* gold recolor
  (house landing: sprite/color swap crossfade 0.5 s) + **bloom cascade by depth** —
  heart first, each generation brightens in place staggered (~90 ms/depth), node
  scale-pops, tips release 3–5 spore motes that drift up 8–10 px and fade (0.9 s) —
  then settled warm ember. In-place center-out, never perimeter racing. *error*:
  light drains toward the heart, dims to 0.35 ember, tiny −y droop; freeze
  presentation values before every retarget.
- **Reduce Motion**: no pulses, no breathing, no spores; growth = 0.5 s opacity fades;
  success = one gentle whole-network brighten.
- **Plumbing checklist** (the `vox-new-indicator-style` skill has the full list):
  raw value `"mycelium"` (new, never reused), case after `.fireflies`;
  displayName "Mycelium"; menuDescription ≈ "A living web of light grows with every
  phrase — your words travel the substrate that connects all things."; accentColor
  teal-cyan ≈ (0.42,0.88,0.86); SF symbol `point.3.connected.trianglepath.dotted`;
  factory wiring; a11y labels per phase; RenderQA test (mirror Fireflies') + growth
  unit tests. SettingsManager round-trip is covered by the existing allCases test.

## Housekeeping / state

- Branch `recording-indicator-polish`, clean tree, **21 commits ahead of main** (the
  whole indicator arc lives here), not pushed. Merge to main once the user's
  feel-check list passes.
- `make rerun` executed at handoff time — the app on the user's Mac runs the latest
  build (all three new commits). **Keychain will re-prompt on the next transcription**
  (fresh ad-hoc signature); one Always Allow with the user's password quiets it until
  the next rebuild.
- RenderQA snapshots from this session live in the session scratchpad (ephemeral);
  regenerate with `VOX_RENDER_QA_DIR=… swift test --filter RenderQATests`.
- Next candidates: **R17 Mycelium** (design above), then VU Deck craft pass (still
  untouched by both passes), then merge.
