---
name: vox-build-verify
description: Build, lint, run, and manually verify vox after code changes — the project's verify workflow. Use after any change to vox source, before declaring work done or committing.
---

# Verify a vox change

## 1. Static checks

```bash
make check    # SwiftLint — the enforced gate, must pass
make build    # debug build — must pass
```

Expected baseline: **exactly one** pre-existing warning (AppDelegate type-body length — a deliberate ratchet signal; see `.swiftlint.yml`). Your change must add zero new violations; don't "fix" pre-existing findings outside your item's scope. Targeted `// swiftlint:disable:next <rule>` only where existing code already uses that pattern.

swift-format is **advisory** (`make format-check`): the animation files opt out via `// swift-format-ignore-file`, and remaining findings in other files are known style disagreements. Never run blanket `make format` — it would churn hand-crafted code. Match surrounding style by eye.

## 2. Tests

`make test` (`swift test`) runs the full XCTest suite and **must pass** (fast — the suite itself is sub-second). A historical Swift 6.3 module-resolution bug used to break CLI runs — verified fixed as of 2026-07-06; if that exact XCTest module error reappears after a toolchain update, it's the toolchain, not your change (fall back to Xcode via `Package.swift`). Add tests for any new pure logic (stores, parsing, engines) following the isolated-suite pattern in `vox/voxTests/`.

## 3. Run it for real

```bash
make rerun    # kills any running vox, rebuilds, relaunches
```

The app appears as a mic icon in the menu bar (no Dock icon — it's an accessory app). First run on a fresh build path prompts for microphone permission.

Core QA loop:
1. ⌘⇧R → indicator appears (floating character, or Aurora edge-light depending on style) and visibly reacts to your voice.
2. Speak a sentence → Enter → "Transcribing…" → "Copied" → `pbpaste` prints your words → menu shows it under Recent.
3. ⌘⇧R → Esc → recording cancels, indicator disappears, nothing lands in history.

No OpenAI API key configured? The full flow can't run — verify the error path instead (⌘⇧R should surface "Please configure API key in Settings") and say so in your report rather than skipping verification silently.

## 4. Situational checks

- **Touched indicators / status / recording flow?** Test **both** animation styles (menu → Animation Style), including switching styles *mid-recording* — `AppDelegate.setAnimationStyle` swaps live and is easy to break.
- **Touched animations?** Spot-check Reduce Motion (System Settings → Accessibility → Display → Reduce motion).
- **Touched windows/panels?** Check multi-Space behavior (indicators use `.canJoinAllSpaces`) and both light/dark appearance.
- **Touched plists or the bundle?** `make build-app` and confirm `scripts/build-app.sh`'s heredoc plist matches `vox/vox/Info.plist` — they are two separate files that must stay in sync.

## 5. Debugging aids

- `AppDelegate.debugMode = true` → verbose `debugLog` + every recording copied to `~/vox_debug_audio/` (revert before finishing).
- `pkill -x vox` to stop the app when done.
- Logs: `debugLog` is a no-op in release; debug builds emit via os_log (subsystem `so.kubo.vox`) — watch live with `log stream --predicate 'subsystem == "so.kubo.vox"' --level debug` (they do NOT appear in plain stdout, and `log show` misses debug-level lines).
