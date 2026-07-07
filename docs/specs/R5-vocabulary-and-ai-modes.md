# R5 — Custom vocabulary + AI polish modes

**Status:** todo · **Size:** M (Phase A alone is S) · **Depends:** —

## Goal

Use the OpenAI key the user already has for two intelligence wins: (A) bias transcription toward the user's names/jargon via the API's `prompt` field, and (B) optional post-processing modes that turn raw transcript into clean prose, notes, an email, a message, or a commit message.

## Phase A — Custom vocabulary (S)

- `SettingsManager`: key `vox_custom_vocabulary` (String, default empty), save/get following the existing pattern.
- `SettingsWindow`: a text field in the Transcription group ("Vocabulary — names & jargon, comma-separated"), footer: "Helps the model spell your terms right."
- `TranscriptionService.createMultipartBody` (`TranscriptionService.swift:124` as of 2026-07-06): when non-empty, append a `prompt` form field before the file part. Content: the raw comma-separated terms wrapped as `"Vocabulary: <terms>."`. Keep it ≤ ~800 chars (whisper-1 only uses the final 224 tokens; gpt-4o-transcribe accepts prompts too).
- Extend `MultipartBodyTests` for: field present when set, absent when empty, correct boundary framing.

## Phase B — AI polish modes (M)

- New enum `PostProcessMode: String, CaseIterable`: `none` (default), `clean` (remove fillers/false starts, fix punctuation — keep the author's voice), `notes` (tight bullet points), `email`, `message` (casual Slack-style), `commit` (conventional commit message). **Raw values are persisted — stable forever** (CLAUDE.md rule 1). Key: `vox_post_process_mode`.
- Menu: a "Mode" submenu in `rebuildMenu()` mirroring the existing Transcription Model pattern (checkmark on current, tooltips describing each).
- New `Services/PostProcessor.swift`: `func polish(_ text: String, mode: PostProcessMode, completion: ...)` → POST `https://api.openai.com/v1/chat/completions`, model `gpt-4o-mini`, temperature 0.3, 15 s timeout, per-mode system prompt, user content = transcript. **On any failure or timeout, return the raw transcript** — the user's words always survive (VISION principle). Skip the call entirely when mode == none or the transcript is < 4 words.
- Flow: `AppDelegate.transcribe` success → if mode active, keep the transcribing indicator up with caption "Polishing…" (extend the status state or reuse `showTranscribing` with a custom label) → deliver polished text to clipboard/history.
- History: store the final text as `text` and add `rawText: String?` to `TranscriptionEntry` (optional Codable fields decode fine against old data; old entries → nil). History window: no UI change required now; R10 will surface it.
- Optional stretch (only if the session has room): `vox_mode_auto` Bool — capture `NSWorkspace.shared.frontmostApplication?.bundleIdentifier` at `startRecording` and map (Mail→email, Slack→message, Xcode/VS Code→clean); explicit mode setting wins over auto.

## Gotchas

- Chat responses arrive as `choices[0].message.content` — reuse the JSONSerialization style of `parseResponse` or introduce Codable structs locally; don't refactor the existing service while here.
- Two sequential network calls extend the perceived wait — the "Polishing…" caption is mandatory, not optional.
- Never log transcript content (privacy); `debugLog` may log mode + latency only.
- Modes must not run on Retry of a *failed* transcription differently than the normal path — route both through the same post-process step.

## Acceptance criteria

- With vocabulary set to an unusual proper noun, dictating it transcribes correctly (spot-check).
- `clean` mode strips "um, uh, like" and false starts; `none` bypasses the second call entirely (no added latency).
- Killing the network between transcribe and polish still delivers the raw transcript to the clipboard.
- History entries created with a mode active carry both `text` and `rawText`.

## QA script

1. Settings → vocabulary: "Foxfire, Rover Buddy, SwiftPM". Dictate "foxfire and rover buddy run on swift p m" → proper spellings in `pbpaste`.
2. Mode → Clean; dictate with deliberate "um"s → fillers gone. Mode → None → raw text, single network call (verify via timing or debugLog).
3. Mode → Email; dictate a request → subject-less but greeting/sign-off formatted body.
4. Wi-Fi off after Enter but before polish completes (use a long dictation) → raw text still lands.
