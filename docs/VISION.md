# vox — Vision

*Written 2026-07-06, before most of it was built. This is the durable product direction. What exists today is in `README.md`, and what is done and what is next in `docs/ROADMAP.md`.*

## Thesis

**vox is the voice layer for your Mac — with a soul.**

Every competitor in this space (superwhisper, Wispr Flow, MacWhisper, VoiceInk) is a gray utility: hotkey, waveform, text. vox has *characters*: a robot, a shih tzu made of a hundred thousand hairs, a black hole that eats your words. Nobody else has personality, and personality is the moat. The strategy is therefore two-track:

1. **Match the table-stakes dictation mechanics** so vox can be someone's daily driver (hold-to-talk, insert at cursor, AI cleanup, reliability).
2. **Lean hard into personality** so vox is the one people screenshot, gift, and remember (Rover as a companion, Foxfire as an environment, and the two unified into one scene).

## The three product pillars

### P1 — A serious dictation tool
The mechanics that decide whether vox gets used 40× a day or deleted:
- **Hold-to-talk**: press-and-hold the hotkey to record, release to transcribe; tap still toggles. One gesture instead of three.
- **Insert at cursor** (opt-in, needs Accessibility): transcribed text appears where you're typing, previous clipboard restored. Clipboard-only stays the permission-free default.
- **Reliability**: a failed transcription must never destroy the recording; errors must always be visible (today they're invisible in Foxfire mode); Esc must work during transcription too.
- **Intelligence**: custom vocabulary (the API's `prompt` field), AI polish modes (clean prose / notes / email / message / commit) using the key the user already has, optionally auto-selected by frontmost app.
- **Privacy option**: an on-device engine (WhisperKit / whisper.cpp / SpeechAnalyzer where available) for offline, free, keyless transcription.

### P2 — The missing app: the Voice Desk
The history window grows into a real destination — a voice-notes studio where every capture keeps its audio + transcript, with pins, tags, search, playback, re-transcription, and export (Markdown / Obsidian / Apple Notes). Plus a **transcription dropzone**: drag any audio/video file onto the Dock icon or window → transcript with export. This is when vox stops being only an overlay and becomes an app you open. The Dock icon appears when the Voice Desk is open (dock menu: record, recents, transcribe file). The ambitious wing — meeting capture via system-audio tap (ScreenCaptureKit) — stays parked until the Desk exists.

### P3 — Personality as the brand
- **Rover Buddy** becomes a companion: an optional desktop pet that sleeps between recordings, wakes on the hotkey, occasionally watches your cursor, gets dragged around, reacts to your voice with real physics, and has skins/seasonal moments.
- *(Amended 2026-07-06)* **Foxfire retired; Aurora shipped in its place** (R14). The full-screen mycelium never held its frame rate and its veil covered the desktop — the polar-light edge glow is the ambient identity now: veil-free, GPU-composited, breathing with the voice. Foxfire's unfulfilled ambitions transfer to Aurora: *the light should eventually grow/deepen while you speak* so a long utterance leaves a visible record on the horizon.
- **Black Hole** *(shipped with R14)*: the second character — a pocket accretion disk that feeds on your voice, Doppler-bright, firing a relativistic jet on success. Companion-mode ideas (R9) apply to characters generally, not just Rover.
- **The crossover** — the signature no one can copy: Rover sits on the desktop while Aurora plays, and *his antenna feeds the horizon* — the curtains stand tallest above wherever he sits.
- New styles later (each with a mini-pill variant): Murmuration (starling flock), Koi Pond, Constellation Scribe.

## North-star experiences

1. *Hold ⌘⇧R, speak a sentence, release* → the words are already in the text field you were editing, your clipboard untouched, and Rover gave you a little nod.
2. *Working late, Aurora on* → you think out loud for 90 seconds while polar light breathes along the bottom of your screen, swelling with every phrase; on success one bright crest sweeps the whole perimeter.
3. *Drop a 40-minute voice memo on the Dock icon* → a transcript lands in the Voice Desk, tagged and searchable, exportable as Markdown.

## Design principles

- **No accessibility permission by default.** Carbon hotkeys need none; anything that does is opt-in with graceful degradation.
- **Persisted values are forever.** Enum raw values and settings keys never break saved preferences; migrations only.
- **Personality is craft, not clipart.** Rover's lighting model, Black Hole's beamed disk, and Aurora's render-server choreography set the bar — new visual work must meet it (real shadows/grounding, phase choreography, Reduce Motion accommodations, accessibility labels, and it must hold frame rate).
- **Never lose the user's words.** Audio survives failures; raw transcript survives AI-mode failures; retry is always available.
- **The overlay must never get in the way**: non-activating panels, ignore-mouse where appropriate, quiet by default, quick to dismiss.

## Non-goals (for now)

- Windows/iOS ports, team/cloud sync, accounts.
- Real-time meeting bots or calendar integrations (meeting *capture* is parked as P2's ambitious wing).
- A plugin system. Modes are curated presets first.
- Streaming word-by-word display — attractive, but it rides on the audio-engine upgrade (R7) and OpenAI's realtime API; sequence it after the fundamentals.

## Competitive frame (2026)

superwhisper and Wispr Flow own "serious dictation" (modes, context-awareness, hold-to-talk); MacWhisper owns "file transcription studio"; VoiceInk is the open-source utility. None of them have a character, an ambient environment, or any emotional hook. vox wins P1 by parity, P2 by focus (voice-first notes, not general notes), and P3 uncontested.
