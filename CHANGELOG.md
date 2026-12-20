# Changelog

All notable changes to this project are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Emoji keyboard with recents and eight categories.
- Bottom row is five equal buttons: Nav, Edit, Dictate (center), Keys, Emoji. A slim full-width globe bar above the row switches to the next keyboard.
- Continuous integration: tests and unsigned Debug and Release builds on every push and pull request.
- Contributing guide, security policy and issue templates.

### Fixed
- The app no longer crashes when the microphone turns on. Audio and speech callbacks run off the main thread and are now marked for Swift 6.
- Dictate no longer crashes the keyboard when it opens the app to turn the microphone on.
- The output style can be changed again, with **Style** in the Edit drop-up. The control was lost when the top row was removed.

### Changed
- If the microphone is off, Dictate opens the app to turn it on, returns to your app, and starts dictating.
- Opening and closing panels is smooth: the keyboard height glides, panels fade in, and the bottom row stays anchored. Reduce Motion turns the animation off.
- Swift 6 language mode with complete concurrency checking.
- Permission requests use async APIs. Leftover debug-only state files were removed.
- Builds with Xcode 26 or later. Following the hinge needs the iOS 27.1 SDK; older SDKs fall back to width-based layouts.

## [1.0.1] - 2026-12-20

### Added
- Dictation in any app, with live words in the text field, on-device recognition, push-to-talk and voice commands (*scratch that*, *press enter*).
- Text cleanup: fillers, stutters, capitalization, spacing, and joining sentences across pauses. Code and Terminal styles turn spoken symbols into characters.
- Your words: a personal vocabulary stored only on the device.
- Edit drop-up: Cut, Copy, Paste, History, Copy all, Cut all, Delete word, Undo dictation.
- Nav panel: terminal keys, arrows with a Shell switch, word and line movement.
- Full keyboard, and split layouts for foldable phones.
- Backup microphone in the container app, with automatic recovery after interruptions.
- Debug-only acceptance metrics and screenshot gallery.

### Changed
- Signing identity moved to a gitignored `Config/Local.xcconfig`, so the repository is a clean template.

[Unreleased]: https://github.com/CoinClubQuincy/vibe-coder-keyboard/compare/v1.0.1...HEAD
[1.0.1]: https://github.com/CoinClubQuincy/vibe-coder-keyboard/releases/tag/v1.0.1
