# R4 — Insert at cursor (opt-in)

**Status:** todo · **Size:** M · **Depends:** —

## Goal

Transcribed text appears where the user is typing, not just in the clipboard. This is the single biggest UX gap vs. superwhisper/Wispr Flow. It requires Accessibility permission, so per CLAUDE.md hard rule 3 it is **opt-in** with graceful fallback to today's clipboard behavior.

## Design

- Setting `vox_insert_at_cursor` (Bool, default **false**). Settings UI: a toggle in a new "Output" group with a footer explaining the permission, plus an "Enable Accessibility…" button that appears while the app is untrusted.
- Flow on transcription success (in `AppDelegate.transcribe` success branch, `AppDelegate.swift:414` as of 2026-07-06):
  1. If the setting is off or `AXIsProcessTrusted()` is false → current behavior (set clipboard, show "Copied").
  2. Else: snapshot the pasteboard, write the transcript, synthesize ⌘V, then after ~0.4 s restore the snapshot **only if** `NSPasteboard.general.changeCount` still matches what we set (the user may have copied something meanwhile). Show "Inserted" instead of "Copied".
- Paste synthesis: `CGEventSource(stateID: .combinedSessionState)`; key-down + key-up `CGEvent(keyboardEventSource:virtualKey: CGKeyCode(kVK_ANSI_V) keyDown:)` with `.maskCommand` flags; post to `.cghidEventTap`.
- Pasteboard snapshot/restore: capture `NSPasteboard.general.pasteboardItems`' `(type, data)` pairs into fresh `NSPasteboardItem`s (items can't be re-written once attached to a pasteboard — copy the data out).
- Permission UX: never trigger the AX prompt mid-dictation. The Settings button calls `AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary)`; the dictation path checks silently (`AXIsProcessTrusted()`), falling back to clipboard + "Copied".

## Files to touch

`SettingsManager.swift` (key + accessor), `SettingsWindow.swift` (Output group), `AppDelegate.swift` (success branch), new `Services/TextInserter.swift` (snapshot/restore + CGEvent paste — keep it a small pure-ish unit; the snapshot/restore logic is testable with a custom pasteboard via `NSPasteboard(name:)`).

## Gotchas

- **Secure input fields** (password boxes, some terminals with secure keyboard entry) silently ignore synthetic ⌘V. Acceptable; the text is still on the clipboard at that moment. Mention in the settings footer.
- Some apps paste asynchronously; restoring the pasteboard too early truncates the paste. 0.4 s is the compromise — make it a constant, not magic inline.
- If AX permission is revoked while running, `AXIsProcessTrusted()` reflects it live — the silent fallback covers this.
- When running via `make run` (bare binary) the AX grant is keyed to the binary path and resets on rebuild; when testing, prefer `make install` + running the bundled app, or expect to re-grant. Note this in the QA script output if it bites.
- Info.plist: no new usage-description key is required for AX, but while in there per CLAUDE.md rule 2 any plist edit hits both files.

## Acceptance criteria

- With the toggle on and permission granted: dictating into TextEdit inserts the text at the caret; the previous clipboard content is intact afterward; the pill says "Inserted".
- With permission missing or toggle off: exact current behavior ("Copied").
- Copying something else during the 0.4 s window is not clobbered by the restore.

## QA script

1. `make install`, run the bundled app, enable the toggle, grant AX via the Settings button.
2. Copy "SENTINEL" to the clipboard. Focus TextEdit, dictate "hello from vox" → text appears at caret; `pbpaste` afterward prints "SENTINEL".
3. System Settings → revoke AX → dictate again → falls back to "Copied", no error.
4. Try a password field → nothing inserted (expected), transcript recoverable from history.

## Out of scope

Per-app insert rules, typing simulation (`CGEventKeyboardSetUnicodeString`) for apps that block paste — revisit if real-world apps demand it.
