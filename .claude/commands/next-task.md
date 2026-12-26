---
description: Implement the next vox roadmap item end-to-end (or a named item, e.g. R3)
argument-hint: [item id, e.g. R3]
---

Work exactly one item from `docs/ROADMAP.md`: $ARGUMENTS if given, otherwise the topmost `todo` item whose dependencies are all `done`. For size-L items, do only the next unfinished phase.

1. Read the item's spec in `docs/specs/` completely, then read every file it touches before editing anything.
2. Specs cite symbols (authoritative) and 2026-07-06 line numbers (hints only). Where the spec and current code disagree, the code wins — follow the spec's *intent* and note the drift in your final report.
3. Implement within the item's scope, honoring CLAUDE.md's hard rules: persisted raw values are forever, both Info.plists stay in sync, no accessibility permission in the default path, Keychain for secrets, Reduce Motion + accessibility labels on anything animated.
4. Verify with the `vox-build-verify` skill, including the spec's own QA script. Report QA results honestly — including steps you could not perform (e.g. no API key, no Bluetooth device) rather than marking them passed.
5. Update `docs/ROADMAP.md`: status (`todo` → `done`, or a phase note for L items) + a one-line dated note. Update `docs/ARCHITECTURE.md` if files were added or moved, and `CLAUDE.md` only if commands or rules changed.
6. Summarize what changed and offer to commit (never push unless asked).
