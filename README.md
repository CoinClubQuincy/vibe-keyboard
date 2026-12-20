# Vibe Coder Keyboard

[![CI](https://github.com/CoinClubQuincy/vibe-coder-keyboard/actions/workflows/ci.yml/badge.svg)](https://github.com/CoinClubQuincy/vibe-coder-keyboard/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![iOS 26+](https://img.shields.io/badge/iOS-26%2B-black.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

A custom iOS keyboard for people who talk to their computers. It puts fast, private dictation one tap away in any app, with text cleanup that understands code and the shell, and a compact set of editing, cursor and terminal controls. The layout adapts to foldable phones, folded or open.

<p align="center">
  <img src="docs/screenshots/main.png" width="19%" alt="Bottom row: Nav, Edit, Dictate, Keys, Emoji">
  <img src="docs/screenshots/listening.png" width="19%" alt="Dictating: live words underlined in the text field, Stop button">
  <img src="docs/screenshots/edit.png" width="19%" alt="Edit drop-up: Cut, Copy, Paste, History, Copy all, Cut all, Delete word, Undo dictation">
  <img src="docs/screenshots/nav.png" width="19%" alt="Nav panel: terminal keys, arrows with Shell switch, word and line movement">
  <img src="docs/screenshots/keys.png" width="19%" alt="Full QWERTY keyboard">
</p>
<p align="center"><sub>Bottom row · Dictating · Edit · Nav · Keys</sub></p>

The keyboard ships as an extension inside a small container app. The app handles permissions and setup, and can hold the microphone for the keyboard as a backup when needed.

---

## Features

**Dictation**
- One tap to start and stop. Press and hold for push-to-talk.
- Words show up live, underlined, in the text field you're typing in, and settle into normal text when the recognizer finalizes them. Nothing sits in a separate preview.
- Text cleanup per output style:
  - **Natural / Message:** removes filler words (*um*, *uh*), collapses stutters, fixes "i" to "I", capitalizes sentences and tidies spacing. A pause followed by *and*, *but*, *so* or *because* continues the same sentence instead of starting a new one.
  - **Code / Terminal:** spoken symbols become characters ("dash dash help" → `--help`, "tilde slash code" → `~/code`).
  - **Verbatim:** exactly what was recognized.
- Choose the output style with **Style** in the Edit drop-up.
- Voice commands: *scratch that* removes the last dictated phrase, *press enter* inserts a new line.
- **Your words:** a list of names and terms that recognition favors, stored only on the phone. Edit it in the app, or select a word while typing and tap **Teach** in Nav. The built-in list covers common developer vocabulary.

**Edit** (drop-up)
- Cut, Copy and Paste for the current selection, plus clipboard **History**.
- **Copy all** and **Cut all** for the whole field, **Delete word**, and **Undo dictation**.

**Nav**
- Esc, Tab, Ctrl, ^C and Return for terminals.
- Arrow keys with a **Shell** switch: off moves the text cursor, on sends terminal arrow keys (`ESC [ A–D`).
- Word and line movement, plus `|`, `~/` and `-`.

**Keys**
- A full QWERTY keyboard with symbols as a fallback, split under each thumb when the phone is open.

**Emoji**
- Recents plus eight categories, scrolling sideways like the system emoji keyboard.

**Layout**
- Five equal buttons along the bottom: **Nav** and **Edit** on the left, **Dictate** in the middle, **Keys** and **Emoji** on the right. On open foldables they split under each thumb in the same order. A slim full-width globe bar above the row switches to the next keyboard.

**Foldable layouts**
- Follows the hinge when iOS reports it, and falls back to keyboard width otherwise. Folded, half-folded and unfolded each get a layout sized for the screen.

---

## How dictation works

iOS lets a keyboard use the microphone only with **Allow Full Access** turned on and microphone and speech permission granted. Dictation tries three paths in order:

1. **App already holding the mic.** If the backup microphone in the container app is on, the keyboard sends it a start command over the shared app group and streams back the transcript.
2. **In-keyboard engine.** Otherwise the keyboard records and transcribes inside the extension itself.
3. **Hand-off.** If the keyboard can't record (for example, permission hasn't been granted yet), Dictate opens the container app through `vibecoder://dictate`. The app requests permission or turns its microphone on, then returns to the app you were typing in. If it can't tell which app that was, it asks you to tap the system's ◀ back button.

Without Full Access, the Dictate button reads **Full Access**, and tapping it opens the setting.

Speech recognition uses Apple's Speech framework (US English) and runs on the device when the device supports it.

---

## Setup

1. Install the app (see [Build and install](#build-and-install)).
2. Open **Vibe Coder Keyboard** and tap **Allow microphone and speech**.
3. Go to **Settings › General › Keyboard › Keyboards › Add New Keyboard** and choose **Vibe Coder**.
4. Tap **Vibe Coder** in that list and turn on **Allow Full Access**.
5. In any text field, switch to Vibe Coder with the globe key and tap **Dictate**.

Reinstalling a development build can turn Full Access off. If the Dictate button reads **Full Access**, turn it back on.

### Backup microphone (optional)

If in-keyboard recording isn't available, the app can hold the microphone for the keyboard. Turn it on in section 3 of the app. With **Keep mic on**, it stays on until you turn it off and comes back after calls and Siri. Otherwise it turns off after 10 minutes. While it's on, iOS shows the orange microphone indicator.

---

## Privacy

- **No recordings.** Audio isn't saved. While the backup microphone is on and you aren't dictating, audio is discarded as it arrives.
- **Speech.** Audio goes to speech recognition only between Start and Stop, on the device when supported. Otherwise Apple Speech may process it on Apple's servers.
- **Local only.** The keyboard and app share commands, transcripts and your word list through a private app group on the phone. Transcript files are deleted shortly after use. Clipboard history stays on the phone.
- **No network.** The keyboard has no network code and sends nothing elsewhere.

---

## Project structure

```
Config/                  Base.xcconfig (placeholders) and your gitignored Local.xcconfig
App/                     Container app
  VibeCoderKeyboardApp     Setup screen, permissions, vibecoder:// links, return to the host app
  VoiceSession             Backup microphone: heartbeat, commands, recovery after interruptions
Keyboard/                Keyboard extension
  KeyboardViewController   Extension entry point, height, hinge updates
  KeyboardView             SwiftUI layout: bottom row, Edit, Nav, Keys, Emoji, Dictate control
  KeyboardModel            State, dictation flow, live text, editing and cursor actions
  VoiceClient              Chooses the dictation path and talks to the app session
  TextPipeline             Normalizer, clipboard store, posture rules
Shared/                  Built into both targets
  DictationEngine          AVAudioEngine and SFSpeechRecognizer, segmenting long dictation
  AppGroup                 App group ID, read from the build settings
  VoiceLink                App-group messages, debug trace and acceptance metrics
  Vocabulary               Built-in developer terms plus your words (stored on the phone)
Tests/                   Mac-hosted tests (no device needed)
project.yml              XcodeGen project definition
```

---

## Build and install

Requirements: Xcode 26 or later (Xcode 27.1 or later to follow the hinge on foldables; older versions choose layouts from width), iOS 26 or later on the device, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and an Apple developer account for signing (a free account works for installing on your own phone).

**1. Set your signing identity.** The repo has no team or bundle IDs of its own. Copy the example config and fill in yours:

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

```
DEVELOPMENT_TEAM = ABCDE12345      // your Apple team ID
BUNDLE_ID_PREFIX = com.yourname    // a reverse-DNS prefix you control
```

`Config/Local.xcconfig` is gitignored. Everything else follows from it: the app is `<prefix>.vibecoderkeyboard`, the keyboard `<prefix>.vibecoderkeyboard.keys`, and the app group `group.<prefix>.vibecoderkeyboard`. Without it, the project builds with the placeholder `com.example` and no team, and won't install.

**2. Build and install.**

```sh
xcodegen generate
xcodebuild -project VibeCoderKeyboard.xcodeproj -scheme VibeCoderKeyboard \
  -destination 'id=<DEVICE_UDID>' -derivedDataPath build -allowProvisioningUpdates build
xcrun devicectl device install app --device <DEVICE_UDID> \
  build/Build/Products/Debug-iphoneos/VibeCoderKeyboard.app
```

Find the device UDID with `xcrun devicectl list devices`. After installing, close and reopen the app you're typing in so it loads the new keyboard.

---

## Testing

```sh
Tests/run.sh
```

This compiles the text pipeline and the voice client for macOS, using a fake text field and simulated app messages. It covers normalization (fillers, stutters, capitals, symbols, self-correction, sentence continuation), insertion safety, foldable layout decisions, and the keyboard-to-app protocol, including stale sessions, batched segments and late finals. It doesn't measure recognition accuracy or how individual apps behave; check those on a device.

### Device acceptance

Test with real speech and reference transcripts: fast, tired and noisy speech, background noise, technical vocabulary, shell commands, names, numbers, self-corrections, and dictation several minutes long. Try the app's own test field, Notes, Messages and a terminal (using harmless commands). Include pauses, the 48-second segment rollover, moving the cursor mid-dictation, switching fields, interruptions, and stopping mid-phrase.

| Metric | Target |
|---|---|
| First live words after you start speaking | about 300 ms |
| Words stop changing | about 700 ms |
| Final text inserted after Stop | 1–2 s |
| Correct insertions (no lost or duplicated text) | over 99% |

Debug builds measure each session on the phone and summarize it in the app under **Acceptance (debug build)**: time from your first sound to the first live words, time from Stop to the final text, phrases recognized versus inserted, dropped phrases, and whether recognition ran on the device. Only timings and counts are stored, never transcript text. Word-level stability (the 700 ms target) and recognition accuracy still need reference transcripts and a manual review.

Score insertion integrity separately from word error rate, and separately for names, numbers, symbols, commands, punctuation and formatting. Report sample counts and device conditions with each result.

### Debugging

Debug builds write a trace of dictation events, without transcript text, to `trace.log` in the app group. The app echoes the keyboard's lines to its console:

```sh
xcrun devicectl device process launch --console --terminate-existing \
  --device <DEVICE_UDID> <BUNDLE_ID_PREFIX>.vibecoderkeyboard
```

Release builds compile the trace out.

### Screenshots

Debug builds include a gallery that renders the keyboard in each state, so screenshots don't need the keyboard open in another app:

```sh
for s in main listening edit nav keys emoji; do
  xcrun devicectl device process launch --terminate-existing --device <DEVICE_UDID> \
    <BUNDLE_ID_PREFIX>.vibecoderkeyboard -- -gallery $s
  sleep 3
  xcrun devicectl device capture screenshot --device <DEVICE_UDID> --destination docs/screenshots/$s.png
done
```

---

## Known limitations

- **Selection.** iOS gives keyboards no way to select text. **Copy all** and **Cut all** read the field by moving the cursor through it, which takes about a second on long text, and fields that hide their context can't be read this way.
- **Live text.** Live words use iOS marked text. A few apps, some terminals among them, show marked text poorly or only once it's final.
- **Return to the previous app.** After a hand-off, getting back to the app you were in relies on an undocumented iOS system call. That's fine for personally signed builds but not App Store safe. If it fails, use the system's ◀ back button.
- **Full Access.** Required for dictation, clipboard and haptics. iOS may switch it off when a development build is reinstalled.
- **Language.** US English only.
- **Not on the App Store.** Install from source with your own signing. App Store distribution would first require replacing the two undocumented calls (opening the app from the keyboard, and returning to the previous app).

---

## Status

Version 1.0 is verified on a physical device (a foldable phone running iOS 27): dictation into other apps, Full Access and permission flows, the keyboard-to-app microphone hand-off, on-device recognition, and the screenshots above. In the first instrumented session, every recognized phrase was inserted and none were dropped. The latency targets in [Device acceptance](#device-acceptance) are instrumented but haven't been measured across enough sessions to report yet. Results will be published as they're collected.

---

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), and report security issues privately as described in [SECURITY.md](SECURITY.md). Changes are recorded in [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
