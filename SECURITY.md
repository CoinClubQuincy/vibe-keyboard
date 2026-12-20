# Security policy

## Reporting a vulnerability

Please don't open a public issue for a security problem. Use GitHub's private vulnerability reporting instead: open the repository's **Security** tab and choose **Report a vulnerability**.

Include what you found, how to reproduce it, and the impact you expect. You'll get an acknowledgement, and fixes are released as soon as practical.

## Scope

Of particular interest:

- Anything that could expose dictated text, clipboard contents or the Your words list beyond the device.
- Ways another app could read or inject data through the shared app group or the `vibecoder://` URL scheme.
- Insertion bugs that let dictated text land in an unintended field.

## Design notes

- The keyboard and app contain no network code.
- Audio isn't stored. Transcripts pass through the app group only briefly, in files protected until the device is first unlocked, and are deleted after use.
- Debug builds keep a local diagnostic trace and timing metrics in the app group. They contain no transcript text, and release builds compile them out.
