# Testing vox

`make test` runs every test that needs only a terminal, in about a minute. They use temp
folders, their own UserDefaults and a stand-in for the Keychain, so they never touch your
settings, your key or your history.

About twenty tests are skipped, because they need a screen, a microphone or your eyes. Set
their variable to run them:

```bash
VOX_RENDER_QA_DIR=/tmp/qa swift test --filter ShihTzu
```

| Variable | What it does |
|----------|--------------|
| `VOX_RENDER_QA_DIR=<folder>` | Draws storyboards of the styles, their phases and the menu-bar icons |
| `VOX_ON_SCREEN_DIR=<folder>` | Photographs the Settings, Welcome and History windows. `VOX_PANES=indicator VOX_STYLE=matrix` shows the Indicator page with Matrix selected. Use `VOX_STYLE=matrix_rain VOX_SIZE=full_screen` for edge-to-edge rain |
| `VOX_SHOW_DIR=<folder>` | Runs whole dictations on screen and fails if a figure isn't there. `VOX_STYLES=matrix_rain,emergence_network VOX_SIZE=full_screen` checks display coverage and click-through |
| `VOX_MENU_DIR=<folder>` | Photographs the menu and gallery using sample transcripts |
| `VOX_TEST_CONTROLS=1` | Checks Carbon registration and release of ⇧F, then exercises a drag and live resize behind the desktop. Run `swift test --filter IndicatorControlTests` when the shortcut is free |
| `VOX_FILM_DIR=<folder>` | Films a dictation. `VOX_STYLE`, `VOX_SIZE` and `VOX_PAGE` take lists |
| `VOX_SPEED=1` | Measures GPU time per frame. `VOX_STYLES` limits it |
| `VOX_SOAK=60` | Plays that many dictations and fails if memory grows with each. `VOX_STYLES` limits it |
| `VOX_SLOW_PORT=8123` | Uploads to a slow server of yours on this Mac. `VOX_SLOW_SECONDS` is the length of the recording |
| `VOX_MIC_TEST=1` | Records half a second from the real microphone |
| `VOX_SEEDS=100-900` | Plays other random sequences through the presenter |

The windows of these tests stay behind the wallpaper and never take the keyboard.
`VOX_ACTIVE=1` brings Settings to the front. The screen has to be unlocked, and only one test
that takes pictures or films may run at a time.

What to run after which change is in the skill
[vox-build-verify](../.claude/skills/vox-build-verify/SKILL.md).
