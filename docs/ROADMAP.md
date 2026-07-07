# vox — Roadmap

*Execution plan for `docs/VISION.md`. This table is the single source of truth for what's done — update it in the same change that completes an item.*

## How to work this roadmap

1. Read `CLAUDE.md` first (hard rules), then pick the **topmost `todo` item whose dependencies are `done`** — or the item the user names.
2. Read the item's spec in `docs/specs/` completely, then read every file it touches. Specs cite symbols (authoritative) and line numbers *as of 2026-07-06* (hints — expect drift; the code wins).
3. Implement only that item. For size-L items, do the next unfinished phase, not the whole thing.
4. Verify with the `vox-build-verify` skill, including the spec's QA script.
5. Update the Status and Notes columns here (date + one line). If conventions or commands changed, update `CLAUDE.md`.
6. Offer to commit; never push unless asked.

Sizes: **S** ≈ under an hour, **M** ≈ one focused session, **L** = phased across sessions (phases are defined in the spec).

## Items

| ID  | Title                                        | Size | Depends on          | Spec                                        | Status | Notes |
|-----|----------------------------------------------|------|---------------------|---------------------------------------------|--------|-------|
| R0  | Agentic setup (docs, skills, commands)       | M    | —                   | —                                            | done   | 2026-07-06 — this document set |
| R1  | Recording safety & visible errors            | M    | —                   | [R1](specs/R1-recording-safety.md)           | done   | 2026-07-06 — all five changes shipped + menu extracted to AppDelegate+Menu.swift; unit-tested; interactive QA (mic/Wi-Fi flows) still needs a human run |
| R2  | Hold-to-talk (push-to-talk hotkey)           | M    | —                   | [R2](specs/R2-hold-to-talk.md)               | done   | 2026-07-06 — tap/hold/toggle behaviors via HotkeyGestureArbiter (unit-tested incl. async-start races); hotkey plumbing extracted to AppDelegate+Hotkeys.swift; all three modes verified against the live app with synthetic key events; 0.35 s threshold *feel* still needs a human hand |
| R3  | Live menu-bar icon                           | S    | —                   | [R3](specs/R3-live-menu-bar-icon.md)         | done   | 2026-07-06 — waveform/pulse/flash states + tooltips; renderer unit-tested; visual QA (contrast, light/dark) needs a human look |
| R4  | Insert at cursor (opt-in)                    | M    | —                   | [R4](specs/R4-insert-at-cursor.md)           | todo   | |
| R5  | Custom vocabulary + AI polish modes          | M    | —                   | [R5](specs/R5-vocabulary-and-ai-modes.md)    | todo   | Phase A (vocabulary) is a quick S |
| R6  | Dock presence + file transcription           | M    | R1 (nice-to-have)   | [R6](specs/R6-dock-and-file-transcription.md)| todo   | |
| R7  | Audio engine upgrade (AVAudioEngine)         | M    | —                   | [R7](specs/R7-audio-engine.md)               | todo   | Enabler for R8 pitch/onset, silence stop, streaming |
| R8  | Foxfire: growth, voice origin, Aurora edge   | L    | R7 (soft — level-only works) | [R8](specs/R8-foxfire-growth-aurora.md) | superseded | 2026-07-06 — Foxfire retired by user direction ("janky"); R14 shipped Aurora in its place. R8's growth/voice-origin ideas remain available as future Aurora upgrades |
| R9  | Rover companion mode + Foxfire crossover     | L    | R8 for the crossover phase | [R9](specs/R9-rover-companion-crossover.md) | todo   | Companion phase has no deps; the crossover phase now targets Aurora (rewrite that part of the spec before starting it) |
| R10 | Voice Desk (history → voice-notes studio)    | L    | R1; R6 helpful      | [R10](specs/R10-voice-desk.md)               | todo   | Phase 1 storage, Phase 2 UI |
| R11 | Polish pass (settings, onboarding, sounds…)  | S×10 | varies per item     | [R11](specs/R11-polish-pass.md)              | todo   | Independent bite-size items — good filler work |
| R12 | Streaming / realtime transcription           | L    | R7                  | *(no spec yet — write one first)*            | future | OpenAI realtime WS for live; SSE `stream=true` for response streaming |
| R13 | Meeting capture (system audio)               | L    | R10                 | *(no spec yet — write one first)*            | future | ScreenCaptureKit audio tap; the "ambitious wing" |
| R14 | Aurora + Black Hole styles (Foxfire retired) | M    | —                   | *(user-directed, no spec)*                   | done   | 2026-07-06 — Aurora: veil-free edge light, pure Core Animation (no per-frame CPU); Black Hole: Doppler-beamed accretion-disk character with success jet; "voice_wave"/"edge_aura" migrate to `aurora`; verified via headless PNG renders across phases + light/dark. 2026-07-07 — Black Hole craft pass (user: "needs a lot better refinement"): lensed far-side rebuilt as a tight circular halo buried in the band (kills the eye/outline read), conic-shaded photon ring, 9-orbit ribbon band with Doppler+taper in one gradient, success jet replaced by ring bloom + one glint lap settling to an ember; same day: geometry +18% to fill its stage, and Aurora's perimeter-sweeping success crest replaced by an in-place center-out surge (user: no edge-tracing). Session log: docs/updates/20260707-indicator-craft-pass.md |
| R15 | VU Deck, Constellation, Fireflies styles     | M    | —                   | *(user-directed, no spec)*                   | done   | 2026-07-06 — three characters: analog VU with stateless spring ballistics (`VUNeedleMath`, unit-tested overshoot), Constellation (voice onsets ignite stars, comet retrace, gold loop-close; session model survives phase swaps), Fireflies (ink bodies + CA wander/blink, sync-flash success, slow-motion error); all render-QA'd over light+dark. 2026-07-07 — craft pass: Constellation gets painted star sprites (ink seat/halo/diffraction cross), inset chart lines, twinkle, comet trailer, graze-free loop close; Fireflies get lantern sprites + depth tiers + cascade transcribing tell; both anchor repeating choreography to a shared media-time epoch (and fireflies share session energy) so the per-phase view swap lands on the same sky/swarm — fixes the "whole different swarm on every state change" report |
| R16 | Indicator wow pass II (bigger + real skies)  | M    | —                   | *(user-directed, no spec)*                   | done   | 2026-07-07 (second session) — user: characters should be bigger/more wow; Constellation "needs a lot more". Black Hole: second growth (~15%, canvas grew with it) + Keplerian knot physics (per-orbit r^-3/2 pacing, orbital-shear streaks, ribbon-luminance clamp so no knot outshines its paint), voice-heat blue shift, slow precession, third infall wisp. Constellation: full rebuild around eight real star charts dealt like a deck (Orion, Big Dipper, Cassiopeia, Cygnus, Lyra, Corona Borealis, Delphinus, Scorpius) with authored connected ignite orders, background field stars, meteors once the figure completes, success completes + signs the figure's name; canvas 248×172; model split to ConstellationCharts.swift. IndicatorSize gains Extra Large (1.7×). Session log: docs/updates/20260707-indicator-wow-pass.md |
| R17 | Mycelium style (the substrate returns)       | M    | —                   | *(design in the R16 session log)*            | todo   | User wants the "connects everything" substrate idea back (Star Trek: Discovery's mycelial network; Foxfire's fungal lineage reborn as threads, not a veil) — a CA-layer character: luminous network grows from a heart node as you speak, pulses ride the threads, success blooms center-out. Full design + build checklist in docs/updates/20260707-indicator-wow-pass.md §Mycelium |

## Recommended order

R1 → R2 → R3 → R4 → R5 → R6 → R7 → R8 → R9 → R10, with R11 items slotted in whenever a session has spare capacity. Rationale: trust first (R1), then the two features that make vox a daily driver (R2, R4), visible state (R3), intelligence wins (R5), the app opening up (R6), then the enabler (R7) and the signature visualization work (R8, R9), then the big app build-out (R10).

## Definition of done (every item)

- `make check`, `make build`, and `make test` pass (see CLAUDE.md for the historical CLI-test caveat).
- The spec's QA script passes against the running app (`make rerun`).
- Both animation styles verified when the change touches recording flow, indicators, or windows.
- No new accessibility-permission requirement in the default path; Reduce Motion respected; persisted raw values stable.
- This table updated.
