# R11 — Polish pass (independent bite-size items)

**Status:** todo · **Size:** ~10 × S · **Depends:** varies per item (noted inline)

Each item below is standalone — pick any subset for a session, verify with `vox-build-verify`, and tick it here (change `[ ]` → `[x]` with a date). Don't do all ten in one session.

## Items

- [ ] **P1 · Personality pane in Settings.** Style and Rover-size currently live only in the menu-bar menu — Settings (`SettingsWindow.swift`) doesn't mention them. Add a "Personality" `SettingsGroup`: animation-style picker with **live previews** (embed `RoverBuddyIndicator(samples: [], phase: .listening, scale: 0.5)` and `FoxfireMiniIndicator(samples: [], phase: .listening)` side by side as tappable cards), Rover size, plus R8's coverage and R9's companion toggles when those exist. Menu stays; both surfaces read the same settings.
- [ ] **P2 · Launch at login.** `SMAppService.mainApp.register()/unregister()` toggle in Settings, state read from `.status`. Only meaningful when running from a bundle — disable the row with an explanatory footer when `Bundle.main.bundlePath` doesn't end in `.app` (dev builds via `make run`).
- [ ] **P3 · Sound feedback.** Subtle start/stop/success/error sounds, native-dictation energy. Toggle `vox_sound_feedback`, default **on**, volume ~0.3. Ship tiny AIFF/CAF assets in `resources/` — `scripts/build-app.sh` must copy them into the bundle's Resources (it currently only copies the icon), and dev builds need a fallback path (`Bundle.module` won't exist — load relative to the executable or embed via SwiftPM resources; check `Package.swift` resource handling). If asset wrangling gets heavy, `NSSound(named: "Pop"/"Purr")` system sounds are an acceptable v1.
- [ ] **P4 · Reduce Motion audit.** If R8 hasn't landed: Foxfire's full-screen loop ignores Reduce Motion entirely (only the window fades check it — `FoxfireWindowController.animate`). Apply the calm-mode parameters from the R8 spec (speed ×0.35, spawn ×0.4, no bursts). Also spot-check the pill spring animations.
- [ ] **P5 · Fix the bogus usage description.** Both plists carry `NSAppleEventsUsageDescription` claiming shortcuts need accessibility/Apple Events — false (Carbon hotkeys need neither, README says so). Remove the key from `vox/vox/Info.plist` **and** `scripts/build-app.sh` (CLAUDE.md rule 2).
- [ ] **P6 · Onboarding window.** Replace the welcome `NSAlert` (`AppDelegate.showWelcome`) with a small window, three steps: (1) animated Rover hello (reuse `RoverBuddyIndicator`, phase `.success`), (2) mic permission button (`AVCaptureDevice.requestAccess`) with status, (3) API key field with a **Test** button (GET `https://api.openai.com/v1/models` with the key; 200 = valid) + style pick with previews. Skippable; shows only when no key is stored.
- [ ] **P7 · Custom About window.** Replace the About `NSAlert` with a window: animated Rover, version (read from bundle), shortcut table (reuse `KeyCap` from SettingsWindow — needs extracting from `private`), credits.
- [ ] **P8 · "Paste Last" affordances.** Menu item "Copy Last Transcription" (⌘⇧C accel within the menu) that copies the newest history entry; if R4 landed and insert is enabled, offer "Insert Last Transcription" too. (A *global* paste-last hotkey stays future — hotkey customization first.)
- [ ] **P9 · Stats header.** In History/Voice Desk header: "N captures · X words · M min spoken" computed from entries; "this month" secondary line. (Trivial after R10 Phase 1; possible before it too.)
- [ ] **P10 · Rover-based app icon.** `resources/AppIcon.icns` via `scripts/generate-icon.py` currently isn't Rover. Render Rover (head + antenna on the warm palette from `RoverBuddy.swift`'s `Rover` enum) at icon sizes. Design-heavy — do it in a session with image-preview ability; keep the current icon until the replacement is clearly better.

## Global acceptance bar

Every item: `make check` clean, both animation styles unaffected unless the item targets them, no new permissions in the default path, both plists in sync when either changes.
