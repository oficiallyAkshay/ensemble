# Privacy: what the app touches, and what leaves the Mac

Video, text and names never leave the Mac. The app has no crash upload. It sends an anonymous usage report at most once an hour (counts only, listed field by field in [docs/telemetry.md](telemetry.md)), which Settings, General, Privacy turns off.

| What | How it is used | Where it goes |
|---|---|---|
| Camera frames | Head pose (MediaPipe in a web view served from inside the app) and hand pose (Apple Vision), analysed in memory | Discarded after analysis; never written to disk, never sent anywhere |
| Claude desktop's accessibility tree | Finds session panes and presses Claude's dictation, Send and scroll controls, and finds the dividers between panes that the peace sign and scissors drag | Stays in the process |
| Which apps use the microphone, and the default output device state | Safety checks while Claude is listening, and pausing other audio | Stays in the process |
| The lid state, the list of audio inputs and the default input | With the lid closed, the default input moves to a working microphone before a dictation starts and is put back when the lid opens or Ensemble is switched off (a Settings switch turns it off); device names go to the log | Stays in the process |
| Keyboard and mouse activity | Whether you typed or clicked, to stop a dictation, refuse a send for 1.5 seconds, and hold focus and resizing while you type (the Refusals row of [safety.md](safety.md)). While a dictation runs in the session you look at, and for a moment after, key events are watched and only a plain Return with Claude in front is held back (it stops the dictation or asks for a send); every other key passes untouched. While Ensemble resizes sessions, every key you type is held back in memory and stops the resize, then is passed on once the keyboard is back in the message box, or dropped if a divider still holds it | Not stored; no key is logged except as "Return", and nothing about a key held during a resize is logged |
| Microphone loudness, optional | Only while the live sound bars setting is on and Claude is listening: the default input is reduced to one loudness number to animate the sound bars. With the setting off, Ensemble never touches the microphone | The audio is never recorded, stored or sent |
| Settings (calibration, gesture options) | The app's preferences, domain `dev.ensemble.app` | Stay in the user's Library |
| Usage report | Counts of gestures, refusals, safety stops and sends, minutes of dictation (all, and started by the pinch), how many sessions were used, a first-day flag, the app and macOS versions and the camera format, kept per day under a random install id in the app's preferences. A separate fault report holds only a cause class and a code place, at most once an hour for each class | Sent at most once an hour, when there is something new (a fault when it happens), to PostHog Cloud (US) over HTTPS while "Share anonymous usage" is on; off deletes the counts and the id |
| Log | Events and numbers, no images and no text of drafts, rolled over at 1 MB, in `~/Library/Logs/Ensemble` | Stay on disk; optional per-frame trace (numbers and states only) only when the user turns it on |
| Safety records | "Dictation started" and "input muted" records so a crash can be undone on the next launch, in `~/Library/Application Support/Ensemble` | Stay on disk |

The app makes two kinds of network connection. The usage report above is one. The other is Sparkle's request for the update feed (an appcast file on GitHub Pages),
and only after the user turns on automatic update checks or presses Check for Updates; until the feed and signing key
are configured it never starts. Updates are verified against an EdDSA key pinned in the app and Apple's code signature
before they are installed. The face tracker's page, WebAssembly and model are bundled and served through a custom URL
scheme, so nothing is fetched at run time. CI fails if a network call appears in the app sources
(`scripts/check-network.sh`).
