# Contributing

Thanks for helping improve Vibe Coder Keyboard. Bug reports, fixes and focused features are all welcome.

## Getting set up

1. Follow [Build and install](README.md#build-and-install) to configure your own signing in `Config/Local.xcconfig`. Never commit that file; it's gitignored.
2. Run the tests: `sh Tests/run.sh`.
3. Install on a device. Keyboard extensions behave differently in the simulator, so test dictation, Full Access and the Edit and Nav actions on real hardware.

## Making a change

- Keep pull requests small and focused on one change.
- Add or update tests in `Tests/` for anything in the text pipeline, the keyboard-to-app protocol or layout decisions.
- Run `sh Tests/run.sh` and build both Debug and Release before opening a PR. CI runs both.
- If you change `project.yml`, run `xcodegen generate` and commit the regenerated project.
- Describe what you tested on a device, and on which device and iOS version.

## Ground rules

- **Privacy first.** The keyboard has no network code and stores no audio or transcripts. Changes that add networking, analytics or data collection won't be accepted.
- **No personal identifiers in commits:** no team IDs, bundle prefixes, device names or personal vocabulary. Use `Config/Local.xcconfig` and the in-app Your words list.
- **Text integrity.** Dictation must never silently drop or duplicate text. Changes to insertion logic need tests covering it.

## Reporting bugs

Open an issue with your device, iOS version, the app you were typing in, what you expected, and what happened. For dictation problems, say which output style you used. Debug builds can show timings under **Acceptance** in the app; those numbers help.

## Security

Please report vulnerabilities privately. See [SECURITY.md](SECURITY.md).
