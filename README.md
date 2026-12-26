# vox

Dictation for the Mac, from the menu bar. Press a shortcut, talk, and the text is on your
clipboard. OpenAI does the transcription, with your own API key.

## What it does

- **One shortcut.** Tap `⌘⇧R` to start and again to stop, or hold it while you talk. You can choose another shortcut in Settings.
- **Twelve indicators.** Choose a figure that moves with your voice or let Aurora light the edges of your screen. Preview each style in **Settings › Indicator**.
- **Nothing you say gets lost.** vox writes the recording to disk while you talk, and can read it even after a crash or a power cut. If OpenAI can't be reached, it tries four times and then keeps the recording. The menu has **Retry a Recording**. If a text is wrong or incomplete, **Transcribe Again** sends your last recording once more. vox keeps only that one, until your next dictation.
- **Names and terms.** Give vox the names and technical terms you use, so that they are spelled your way.
- **Types for you, if you want.** vox can insert the text at your cursor and leave your clipboard as it was. This is off until you turn it on.
- **History.** The last 20,000 dictations, with search.
- **Private.** Your key is in the Keychain. The history stays on your Mac. Recordings go to OpenAI and nowhere else.

## Recording indicators

In **Settings › Indicator**, choose **Singularity** to see a network of light grow as
you speak. When the text arrives, the strands fold into a single point and reopen
in gold. With Reduce Motion on, the network stays in place and the light moves slowly.

**Emergence** shows the network from farther away. As you speak, distant points
of light respond together. Choose **Full Screen** to see the network from inside.
The connections extend to every edge of the display.

Choose **Matrix** for green code that falls faster as you speak.
Small through Extra Large show the rain inside a glass cube. **Full Screen** covers the
active display with rain and keeps the timer near the bottom. Clicks still reach the
apps underneath.

<img src="docs/indicators.png" alt="The Indicator pane with Emergence selected and all twelve styles visible" width="560">

## Requirements

- macOS 13 or later
- An OpenAI API key from <https://platform.openai.com/api-keys>
- To build it: a current Xcode or its command line tools (last built with Swift 6.4)

## Install

```bash
git clone https://github.com/bithappened/vox.git
cd vox
make install
```

This builds and signs `vox.app`, copies it to `~/Applications` and opens it. If vox is
running, it quits first and saves a recording in progress. The first launch opens a short
setup: microphone, key, shortcut.

`make build-app` signs with your developer certificate if you have one. Without one, macOS
asks for the microphone again after every new build.

## Use

| Key | What it does |
|-----|--------------|
| `⌘⇧R` | Tap to start and stop, or hold while you talk |
| `Return` | While recording: finish and transcribe |
| `Esc` | While recording: cancel. While transcribing: stop, and keep the recording |

A recording of three seconds or more that you cancelled can be brought back from the menu
for ten minutes.

vox registers `Return` and `Esc` only while it records or transcribes. At all other times
they belong to your other apps.

## Permissions

vox asks for the **microphone**, and for nothing else. Only **Type the text where my cursor
is** also needs Accessibility access, and Settings asks for it when you turn that on.

## Where vox keeps things

| What | Where |
|------|-------|
| Your OpenAI key | The Keychain, as `so.kubo.vox` |
| Settings | The preferences of `com.vox.app` |
| History | `~/Library/Application Support/vox/entries.json` |
| Recordings | Next to it: `pending/` waits for a transcript, `last/` is the one that **Transcribe Again** sends, `cancelled/` can be brought back for ten minutes |
| Log | `~/Library/Logs/vox/vox.log` |

`make uninstall` removes the app and leaves all of this where it is.

## When something goes wrong

The menu says what happened and offers to try again. **Settings › About › Show Log in
Finder** opens `~/Library/Logs/vox/vox.log`, which has a line for every step of a
dictation: when the mic was live, the size of the upload, and the answer or error code of
each attempt. It never contains your words or your key.

| Message | Cause |
|---------|-------|
| You’re offline / OpenAI didn’t answer | The connection. vox has already tried four times, and the recording is saved |
| OpenAI didn’t accept your API key | The key was revoked or mistyped. Replace it in **Settings › Transcription** |
| Your OpenAI account is out of credit | Add credit at <https://platform.openai.com/settings/organization/billing> |
| OpenAI is limiting your requests | Too many requests in a short time. Wait a minute, then retry from the menu |
| The mic wasn’t ready yet | You let go of the shortcut before the mic had started. Bluetooth headsets need two or three seconds. Speak when the figure wakes up |
| The microphone didn’t start / The microphone got stuck | Often a Bluetooth headset or another app. Choose another input in **System Settings › Sound** |

## Develop

Install SwiftLint with `brew install swiftlint` before running `make check` or `make all`.
The macOS workflow runs `make all` and checks that the release bundle builds and signs.
See [Testing](docs/TESTING.md) for visual checks that need a Mac with a display.

```bash
make rerun   # quit vox, build, run from source
make check   # SwiftLint, must be clean
make test    # all tests
make help    # everything else
```

| Folder | What is in it |
|--------|---------------|
| `vox/vox/` | The app: `Services/` does the work, `Views/` shows it, `Views/Animations/` draws the figures |
| `vox/voxTests/` | The tests |
| `scripts/`, `resources/` | The script that builds and signs `vox.app`, and the app icon |
| `docs/` | The documents below |
| `.claude/` | Skills and commands for Claude Code |

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how a dictation runs, and what each file does
- [docs/TESTING.md](docs/TESTING.md): the tests, and the ones that need a screen or a microphone
- [docs/ROADMAP.md](docs/ROADMAP.md): what is done and what is next, with specs in [docs/specs/](docs/specs/)
- [docs/VISION.md](docs/VISION.md): where the product is going
- [docs/updates/](docs/updates/): a log of each working session, with the reasons for decisions
- [CLAUDE.md](CLAUDE.md): the rules that every change has to follow, for people and for agents

## License

Private project. All rights reserved.
