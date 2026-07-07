# R9 — Rover companion mode + Foxfire crossover

**Status:** todo · **Size:** L (phased) · **Depends:** crossover phase needs R8 Phase 1 (origin API); companion phase has no deps

## Goal

Rover graduates from recording indicator to **companion**: an optional desktop presence that idles, sleeps, watches your cursor, and wakes for recordings. Then the signature scene: with Foxfire active, Rover stays visible and **his antenna is the origin of the sparks** — the character conducts the network.

## Phase 1 — Idle phase + companion window

- Add `case idle` to `IndicatorPhase` (`IndicatorCore.swift`). The compiler flags every exhaustive switch: `RoverBuddyContent.accent`, eyes/mouth/motion, `FoxfireMiniIndicator.palette`, `FoxfireEngine.tick`'s phase switch, `RoverBuddyIndicator.accessibilityLabel`, etc. Sensible idle values: dim accent (warm gray-cyan), engine params below `.listening`.
- Rover idle behavior in `RoverBuddyContent`: breath period 6 s (vs 4), antenna glow ~0.2 intensity, normal blinks, occasional "look around" — pupil drift from layered sines (`sin(time*0.23)+sin(time*0.11)` style, small amplitude). After `idleDuration > 120 s` (pass idle-start age in, reuse the `age` input), **sleep**: eyes to slits (`eyeH ≈ 1.8`), antenna glow ~0.05, small "z" glyphs drifting up-right (Canvas can draw `Text` via `context.draw(Text("z")...)`; 2–3 z's on staggered loops). Wake = existing success-style pop on phase change. All gated on `reduceMotion` (static calm face instead).
- New `RoverCompanionWindowController` (model on `StatusWindowController`, simplified): borderless non-activating panel at `.floating` level, hosts `RoverBuddyIndicator(samples: [], phase: .idle, scale: settings size)`. **Draggable**: `panel.isMovableByWindowBackground = true` and ensure the hosting view doesn't swallow drags (Canvas doesn't hit-test by default; add a `.background(Color.black.opacity(0.001))` if dragging is unreliable). Persist frame origin under `vox_rover_companion_position` (string "x,y"); clamp to visible screen on restore.
- Setting `vox_rover_companion` (Bool, default false). Menu: "Rover on Desktop" toggle inside the Animation Style submenu's Rover section.
- Idle frame-rate: don't burn 60 fps while idle — recreate the `TimelineView` with `minimumInterval: 1/12` for `.idle` (e.g. `.id(phase)` to force reinit, or branch on phase when constructing the TimelineView schedule).

## Phase 2 — Recording handoff + cursor gaze

- Handoff v1 (keep simple): while a recording flow is active and the style is Rover, hide the companion (the status window's Rover takes over at its configured position); companion reappears on flow end, back at its saved spot. v2 (stretch, only if clean): status window spawns *at the companion's position* — add an origin override to `StatusWindowController.computeOrigin`.
- Cursor gaze: while companion is visible and not sleeping, poll `NSEvent.mouseLocation` at ~8 Hz (Timer in the controller); compute a normalized offset vector from the panel's head-center to the cursor, clamp to unit; pass `gaze: CGVector` into `RoverBuddyContent` and add it to the eye/pupil offset (±2.5 pt) and a touch of head tilt (±2°). Disabled under `reduceMotion`. Kill the timer whenever the panel is hidden — zero idle cost when companion is off.

## Phase 3 — Foxfire crossover (needs R8 origin API)

- Condition: companion enabled **and** animation style == Foxfire. During recording: show Foxfire as usual *and* keep the companion visible above the veil — order the companion panel front after `foxfireWindow.show` (`orderFrontRegardless()`; both `.statusBar`-adjacent levels, ordering by sequence works — verify, else raise companion's level by 1 while Foxfire shows).
- Feed the origin: expose `static func antennaTipOffset(scale: CGFloat) -> CGPoint` from `RoverBuddyContent` (the antenna tip in design space is head-center + (sway, −39) — derive from `drawAntenna`'s geometry, ignore sway) → companion controller computes the tip in screen coords from its panel frame → `foxfireWindow.setOrigin(screenPoint:)` on show and on drag (observe `NSWindow.didMoveNotification`).
- Companion Rover during crossover recording uses phase `.listening` (he's awake and reacting — his level-driven motion already exists; feed him `statusWindow.viewModel.samples`? Simpler: give the companion its own sample append from `audioRecorder.onAudioLevelChange` — AppDelegate already fans out there).
- Result: sparks pour out of Rover's antenna and the network grows from him. On success, R8's bloom origin = antenna → the gold wave radiates from Rover.

## Gotchas

- `IndicatorPhase` gains a case → check `StatusIndicatorFactory` still never receives `.idle` from status flows; companion is the only `.idle` client.
- Two Rovers must never be visible at once (companion + status window) — the handoff hide must be synchronous with `showRecordingStatus`.
- Panel must set `collectionBehavior = [.canJoinAllSpaces, .stationary]` so the companion lives on all Spaces like the pill does.
- Sleep/wake state is time-derived in the view (pure function of `age`/inputs) — keep it that way; no timers inside SwiftUI views.

## Acceptance criteria

- Companion on: Rover idles on the desktop, breathes slowly, blinks, drifts his gaze; sleeps after 2 min with z's; wakes on ⌘⇧R.
- Dragging Rover persists across app restarts; he never strands offscreen after display changes.
- Cursor gaze visibly tracks (and is off under Reduce Motion).
- Crossover: with Foxfire style, sparks originate at Rover's antenna; dragging Rover mid-recording moves the origin; success bloom radiates from him.
- CPU while idle ≤ a few percent (12 fps idle cadence, no gaze timer when hidden).

## QA script

1. Enable companion (Rover style) → idle behavior; wait 2 min → sleep; ⌘⇧R → wake + recording handoff; finish → companion returns.
2. Drag Rover to bottom-left; quit (`pkill -x vox`), `make rerun` → he's back at bottom-left.
3. Move the cursor in circles → his eyes follow. Enable Reduce Motion → they don't.
4. Switch style to Foxfire, record → antenna-origin sparks; drag him mid-recording → origin follows; Enter → gold bloom from Rover.
