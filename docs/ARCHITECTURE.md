# How vox is built

A plain SwiftPM executable: Swift, AppKit with SwiftUI views, Metal for the figures, macOS 13
or later, no third-party code. Everything is under `vox/vox/`, the tests are in
`vox/voxTests/`.

## One dictation

```
⌘⇧R → AppDelegate → DictationFlow → AudioRecorder          writes pending/….aac while you talk
                         │
                         ├─ TranscriptionService → OpenAI   up to four attempts
                         │     text    → TranscriptionHistory → the recording moves to last/
                         │     failure → the recording stays, and the menu offers a retry
                         │
                         └─ DictationEvent → DictationPresenter → StatusWindow or AuroraWindow
                                                                  menu-bar icon, sounds
```

`AppDelegate` puts the text on the clipboard, or has `TextInserter` type it at the cursor.

## Start and glue

- `voxApp.swift` — `main()`. AppKit rather than SwiftUI's `App`, whose scene opened as an empty window. `SingleInstance` ends a second vox at once: two would overwrite each other's history. So `make run` does nothing while the installed vox runs; use `make rerun`.
- `AppDelegate.swift` — creates the parts and connects them. The menu is in `AppDelegate+Menu.swift`, the global shortcuts (Carbon) in `AppDelegate+Hotkeys.swift`. Return stops recording. Esc and the size shortcut stay registered until transcription ends. `SizeHotKey` releases the shortcut when idle and filters repeated presses.
- `DictationPresenter.swift` — what a dictation looks and sounds like: which window shows what, for how long, the menu-bar icon, the sounds. It knows the windows only as protocols, so tests can check what would be on screen.

## `Services/`

- `DictationFlow` — one dictation from key press to text. Each has its own recorder and request, so a new one can start while an earlier one is still being transcribed. It reports `DictationEvent`s and knows nothing about windows.
- `AudioRecorder` — one recording: 48 kHz mono AAC at 64 kbps in an `.aac` file, written to disk while the user talks. Such a file can be read at any moment, also after a crash. An `.m4a` file can't be read until it is closed. All calls into AVFoundation happen on the recorder's own queue, because opening a Bluetooth mic can block for seconds. The main thread checks that the queue still reports levels, and takes the file as it is when it doesn't.
- `AudioFile` — reads recordings, and packages one as `.m4a` in memory for the upload, because OpenAI doesn't take `.aac`.
- `PendingRecordingStore` — the folder that recordings are written to, and the list of those without a transcript (up to 300). It also keeps the one whose text came last, for **Transcribe Again**. `adoptOrphans` finds recordings that were left by a crash.
- `TranscriptionService` — the upload to OpenAI (`gpt-transcribe`), with `RetryPolicy` (four attempts) and `UploadWatchdog`, which gives up on an upload that has stopped moving. Each attempt is more patient than the one before, because macOS counts bytes as sent before they have left the Mac. `TranscriptionError` has the words the user sees.
- `TranscriptionHistory` — the last 20,000 texts, in `~/Library/Application Support/vox/entries.json`. `addEntry` says whether the text is safely on disk. Only then does the recording take the place of the last one, which is deleted.
- `SettingsManager` — preferences in UserDefaults, the key in the Keychain through `CredentialStore`. The last floating size and drop are shared. Matrix and Emergence each remember a view. Older full-screen preferences migrate to Rain and Network once.
- `HotkeyGestureArbiter` — decides whether a press was a tap or a hold. Pure logic.
- `TextInserter` — types the text at the cursor by pasting it, then puts the user's clipboard back. Opt-in, needs Accessibility access.
- `EventLog` — `~/Library/Logs/vox/vox.log`: times, sizes, error codes. Never words, never the key. The first place to look when something went wrong.
- Smaller: `Shortcut`, `SoundFeedback`, `KeyCheck`, `LaunchAtLogin`, `MultipartForm`, `Logger` (the system log, in debug builds).

## `Views/`

- `MenuPanel` anchors a nonactivating panel to the status button. `MenuDashboard` shows recording controls and recent transcripts. `MenuGallery` and the Settings window share one `SettingsModel`. Right-click opens the native menu.
- `IndicatorPlacement` stores the display ID and the center of the artwork as fractions of its visible area. `IndicatorPanel` handles drags without taking keyboard focus. Choosing a preset keeps the last drop available as Custom.
- `StatusWindow` — the floating window with a figure and the caption below it (`CaptionChip`). `StageLayout` computes the sizes. In Full Screen the window ignores the mouse, so it never blocks the Mac.
- `AuroraWindow` — the edge light. Pure Core Animation, no work per frame.
- `SettingsWindow` and `Settings/` — four pages (`SettingsPanes`), their state (`SettingsModel`), two input fields (`ShortcutField`, `VocabularyField`), the live preview (`StyleStage`) and the small pictures of the styles (`StylePortrait`).
- `WelcomeWindow`, `HistoryWindow`, `StatusItemIcon` (the menu-bar symbol).

## `Views/Animations/`

- `IndicatorCore` — twelve families and fourteen views. `showsField` selects the open rain or network at any size. `fillsDisplay(at:)` decides whether the floating window covers the entire screen. Aurora uses a separate edge light window only at Full Screen.
- `ShaderStage` — everything the drawn figures share: `ShaderPainter` compiles a style's Metal source at launch and draws a frame, `ShaderView` puts it on screen, `VoiceMeter` and `Spring` turn the voice into motion.
- Every figure has a **scene** and a **shader**. The scene (`…Scene`) is a plain struct that decides what happens in a frame. It reads no clock and knows no views, so tests step through it. The shader (`…Shader`) is Metal source in a Swift string, because `swift build` doesn't compile `.metal` files. Larger figures have more files with the same first word: `BlackHoleLight`, `RoverPose`, `VUMeterDial`, `Constellation…`, `Fireflies…`, `Mycelium…`.
- `MatrixScene` samples the last third of a second of sound. `MatrixShader` lights the rim of a glass cube and draws five layers of falling symbols inside it. The Rain view uses `MatrixRain` to draw the streams across a small panel or the entire display. Both views use the same alphabet that `Print` draws once. The shader never sees the transcript.
- `SingularityScene` keeps 16 recent voice levels so a syllable can travel from the center to the tips of the loops. `SingularityRenderer` draws the strands, links and moving points of light. `SingularityShader` puts them on the same 3D curves so they stay together as the view turns.
- `EmergenceScene` gives distant points the same slice of voice history, so they light up together. `EmergenceRenderer` draws the links and points in two Metal calls. `EmergenceShader` arranges them on three curved surfaces. Orb views the surfaces from outside. Network puts the camera inside at every size.
- `FurRenderer` — draws a figure with real hair: Totti and Toon Totti. A compute shader grows 108,000 hairs once. Every frame the GPU poses them with 15 bones, lights them and draws them. `FurShader.source(shape:groom:face:)` joins the Metal source from the parts that all furry figures share (`FurTools`, `FurGrowth`, `FurShader`) and the three that make a figure: `ShihTzuCoat` / `ToonTottiCoat` (shape and colors), `…Groom` (how the hair grows) and `…Face`. Both dogs act with the same `ShihTzuScene`. `ShihTzuAnatomy` says where their joints are.
- `Aurora` — the edge light's choreography. While a slow mic starts, Aurora shows only the caption, because its light would say that vox is listening.
