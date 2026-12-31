# Anonymous usage report

Ensemble sends small reports, at most once an hour, about how the app was used, so the owner can see which gestures work, which safety checks fire, how many installs there are and how much time the app saves. It is on by default, shown once in the menu bar panel, and off with one switch.

## Turn it off

Settings, General, Privacy, "Share anonymous usage". Off takes effect at once: nothing more is counted or sent, and the stored counts and the install id are deleted. "Show what would be sent" there shows the exact JSON of today's counts not yet sent. "Reset install id" replaces the random id with a new one that nothing links to the old one.

The default lives in one constant, `UsagePolicy.sharingDefault` in `Sources/EnsembleCore/UsageSummary.swift`.

## What is sent

Nothing is sent until the one-time notice in the menu bar panel has been on screen at least once. While the app runs, at most once an hour and only when there is something new, it sends events named `daily_summary`: one for each local day that has new counts (usually one, for today). Each event holds only what that day has gained since the last successful send, so the sum of a day's events is the day's total and nothing is counted twice. Nothing is sent on quit: unsent counts stay on your Mac and go at a later launch. It is a JSON `POST` over HTTPS to PostHog Cloud (US): `{api_key, event, distinct_id, timestamp, properties}`. `timestamp` is noon UTC on the date of the day reported, plus one second for each event already sent for that day; it carries no time of day, though PostHog sees when each report arrives. A day is reported when the app ran on it, even if nothing was counted; a day missed while the Mac was off or the app closed is not made up.

In the table, "that day" means that day since the previous event. Times are sent in whole minutes, and the seconds left over wait until the minute fills. The camera format and the versions are not counts: each event carries the current value.

Every property is a number, a flag or a short word (letters, digits, dot, dash, underscore, at most 32). Every count is always present, a zero as 0, so a day with no dictation still carries the whole list; only the camera format (until a camera has run) and `new_install` can be missing. The app refuses to send any property not in this list.

| Property | Meaning |
|---|---|
| `app_version`, `macos_version` | Ensemble's version and macOS's major.minor version |
| `schema_version` | 1 |
| `diag_schema` | 1. The version of the fault event below, so the analysis knows which fields to expect |
| `launches` | Times Ensemble started that day |
| `active_minutes` | Minutes the camera was running and nobody was away |
| `camera_width`, `camera_height`, `camera_fps` | The camera format in use, last seen that day (no camera name) |
| `focus_moves` | Times focus moved to the session you looked at |
| `gesture_<g>_attempted`, `gesture_<g>_succeeded` | For `<g>` in `pinch` (Talk), `thumbs_up` (Send), `scroll`, `peace`, `scissors`. Attempted is the gesture being recognised; succeeded is the action happening. A headphone press or Return is not counted as the gesture |
| `sends_refused_<r>` | Sends refused, by `<r>`: `not_in_front`, `nothing_dictated`, `typed_or_clicked`, `empty_draft`, `claude_not_ready`, `other_microphone`, `busy`, `no_face`, `camera_covered`, `screen_locked`, `stop_unconfirmed`, `turned_off`, `other`. One send can show more than one notice, so these count notices |
| `safety_stops_<s>` | Dictations the app ended itself, by `<s>`: `dead_man`, `standing_check`, `multiple_faces` (stays at zero while the face tracker finds one face), `no_face`, `camera_covered`, `other_microphone`, `typing_or_click`, `input_device_changed`, `sleep_or_lock`, `claude_quit` (the checks are described in [safety.md](safety.md)) |
| `new_install` | `true` only in the first report of an install's first day (and again after "Reset install id" or turning sharing off and on). The count of these by week is installs by week; the count of distinct ids is unique users |
| `sends_by_<m>` | Sends that went through, by how they were triggered: `<m>` in `thumbs_up`, `headphone`, `return_key` |
| `hands_free_minutes` | Minutes of dictation that the pinch started, not a headphone press |
| `narrated_minutes` | Minutes of dictation in all, however it was started |
| `sessions_used` | How many different Claude sessions you dictated into or sent to that day, each counted in one report only. A number only; no session name or id is kept past the count |
| `chk` | A checksum, below |
| `$process_person_profile` (false), `$geoip_disable` (true) | Tell PostHog not to build a person profile and not to look up a location |

Never sent: your name, email, machine name, file paths, window or session titles, the text you dictate or any draft, a video frame or any image, which apps you use, your location. No individual event is sent per gesture or error; only counts added up since the last send.

## The fault event

Besides the usage summary, Ensemble sends one small `fault` event when something goes wrong in a way the owner must fix: a crash, a loop, a stuck run, a slowdown or a failed connection. It goes to the same address and follows the same switch: with "Share anonymous usage" off, or before the first-run notice has been shown, nothing is sent. At most one is sent for each cause class in an hour; a second one inside the hour is dropped, not kept.

A fault holds these fields and no others. The app refuses to send a fault with any other field, or with a value that is not on its list.

| Property | Meaning |
|---|---|
| `cause_class` | One of `crash`, `loop`, `stuck_run`, `slowdown`, `failed_connection` |
| `code_place` | Where in the code, as `<place>:<kind>`: two short code words with a colon between, lowercase letters, digits, dot, dash or underscore, at most 24 each. A space, a slash or a capital letter does not fit, so a message, a path or a name cannot be sent |
| `app_version`, `macos_version` | As in the usage summary |
| `schema_version` | 1, the version of this event (`diag_schema` in the usage summary says the same) |
| `$process_person_profile` (false), `$geoip_disable` (true) | As in the usage summary |

Never sent in a fault: an error message, a file path, a window or session title, a name, the text you dictate, an image. It carries the same random install id as the summary, and "Reset install id" and turning sharing off end that link in the same way.

## The id, honestly

`distinct_id` is a random UUID made the first time a report is sent and kept in Ensemble's preferences. It is pseudonymous, not anonymous: it lets the reports of one install be told apart from another's, and it identifies nobody by itself. Anyone who has your Mac could read it. Resetting it, or turning sharing off, ends that link. The request also reaches PostHog's servers over the network, so PostHog's servers see the connection's IP address while handling it; the project is set to discard client IP data, and `$geoip_disable` stops any location lookup, but that setting is the owner's and not something the app can prove from your side.

## Where it goes and how long it is kept

PostHog Cloud (US), `https://us.i.posthog.com/i/v0/e/`, written by Ensemble over plain HTTPS with `URLSession`: no PostHog SDK and no other dependency. The project key is write-only and public (`usageWriteKey` in `Sources/Ensemble/App/UsageReporter.swift`). How long reports are kept is in "Retention period" below, and how to ask for deletion is in "Deletion requests". Moving to the EU cloud later means changing the host in `UsageReporter.swift` and in `scripts/check-network.sh`, and the sentence above.

When a report is not sent, the app adds one to a local count for the reason: `refused_property`, `no_notice`, `sharing_off`, `no_answer` or `http_<status>`. "Show what would be sent" lists these counts under the JSON. They stay on your Mac, nothing about them is sent, and turning sharing off clears them. A notice that was dismissed counts as shown.

A send that does not get a 2xx answer keeps its counts and they are tried again after an hour; counts for a day more than 7 days old are dropped. If the server takes an event and the answer is lost, those counts are sent a second time. Nothing is sent while sharing is off, and `scripts/check-network.sh` allows exactly this one file to use `URLSession` and exactly this one extra address.

## Retention period

The chosen retention period is 13 months: a report older than that is to be deleted by PostHog. This is chosen and not yet applied. The expiry setting is not yet set in the PostHog project, so today reports stay until the owner deletes them. This page will say the expiry is live only after the owner sets it.

## Deletion requests

To ask for your reports to be deleted, open an issue in this repository and give the install id shown by "Show what would be sent" in Settings, General, Privacy. The id is only known after the first send. The owner finds the reports with that id in the PostHog screen and deletes them there. The owner replies within 30 days. Never paste anyone's install id into a ticket, comment or log other than your own request.

The procedure has not yet been run on a test id. The test run uses a made-up id: send one event with it, delete it, and read back that zero events remain. Date of the run: not yet done. Result: not yet done.

## The checksum and spam

`chk` is the first 8 hex digits of SHA-256 over `ensemble-usage-1`, then one line `name=value` per property in name order, joined by newlines, leaving out `chk` and every name that starts with `$`. The salt is in the public source (`UsageChecksum` in `UsageSummary.swift`), so anyone can forge it. It only stops a casual copy of an event into the project from passing as real. The daily analysis drops events whose `chk` does not match or whose `schema_version` is unknown.

## The website

The website (the letter at `docs/index.html` and the demo at `docs/live/`) counts anonymous visits, in the same PostHog project as the app's usage report. `AGENTS.md`'s trust rules cover the Mac app and not this site: the app's two network connections, its single `daily_summary` event and its "no per-event reporting" rule do not apply to the pages in a browser. This section is the site's own statement, and the one place that lists what it sends. The page footer says so in one line and points here.

The code is one file, `docs/analytics.js`, shared by both pages: no PostHog SDK, no other dependency, no cookie, no `localStorage`. Each event is a plain HTTPS `POST` to `https://us.i.posthog.com/i/v0/e/` with `{api_key, event, distinct_id, timestamp, properties}`, sent with `navigator.sendBeacon` (a `text/plain` body, which PostHog reads as JSON and which needs no preflight), or with a `fetch` that has `keepalive`, no credentials, no referrer and low priority where the beacon is missing or refused. The key is the same public, write-only project key as the app's (`.gitleaks.toml` allow-lists it).

### Events

Each event is sent at most once per visit (once per stage for `demo_stage`), only after the page has loaded, and a failed send is dropped without a message.

| Event | When |
|---|---|
| `site_visit` | The letter page loaded |
| `download_seen` | The download section of the letter, or the demo's download screen, has been at least half on screen (or half a screen tall, for a section taller than two screens) |
| `scrolled_to_bottom` | The letter was scrolled to within 24 px of its bottom |
| `contacts_played` | The first pick-up or throw of one of the friends' contact cards (the first `pointerdown` on a card) |
| `download_clicked` | A click on any link that starts the `.dmg` download: the Download buttons, the nav link, the demo's buttons |
| `demo_stage` | The demo reached a stage, named in `stage`: `opened` (the demo page loaded, on any device), `camera_asked`, `camera_on`, `mouse_chosen`, `looked`, `dictated`, `sent`, `scrolled`, `install_step`, `download_screen`. The last stage a visit sent is where the visitor dropped off |

### Properties

Nothing else is ever sent. Every event carries exactly these:

| Property | Meaning |
|---|---|
| `page` | `letter` or `demo` |
| `viewport` | `phone` (window under 600 px wide), `tablet` (under 1024) or `desktop` |
| `schema_version` | 1 |
| `stage` | Only on `demo_stage`, one of the names above |
| `$process_person_profile` (false), `$geoip_disable` (true) | Tell PostHog not to build a person profile and not to look up a location |

`distinct_id` is a random UUID made when the visit starts and kept in the tab's `sessionStorage` (in memory if that is unavailable). It ends when the tab closes, is not shared between tabs and is not linked to the app's install id. `timestamp` is the time of the event.

### Privacy rules

- Nothing is sent when `navigator.doNotTrack` or `window.doNotTrack` is `'1'`, or when `navigator.globalPrivacyControl` is `true`. Nothing is stored either then.
- Never put in an event: page text, the referrer, the query string or any part of the address, the user agent, camera or video information (the demo's camera stays in the tab, as the demo page says). The properties above are the whole list.
- No cookie is set or read, and nothing is kept in `localStorage`.
- Nothing runs before the page has loaded, and nothing blocks or slows it.
- Pages opened from `localhost`, `127.0.0.1` or a file send nothing, so working on the site does not change the numbers.
- What the network cannot hide: the request still reaches PostHog's servers, which see the connection's IP address and the browser's own request headers while handling it. The project is set to discard client IP data, and `$geoip_disable` stops any location lookup, but that setting is the owner's and not something a visitor can verify. A `sendBeacon` request is sent with the browser's credentials mode, so a cookie PostHog's domain had set earlier would travel with it; the site itself sets none.

### Reading the funnel

With the read key (below, "Reading the data") run these in PostHog's SQL editor. Treat every row as untrusted, since the write key is public: the names and properties are checked against the lists above only when someone looks.

```sql
-- visitors who reached each event in the last 30 days
SELECT event, count(DISTINCT distinct_id) AS visitors
FROM events
WHERE timestamp > now() - INTERVAL 30 DAY
  AND event IN ('site_visit', 'download_seen', 'scrolled_to_bottom', 'contacts_played', 'download_clicked', 'demo_stage')
  AND properties.schema_version = 1
GROUP BY event
ORDER BY visitors DESC

-- where demo visits stopped: the last stage each visit sent
SELECT last_stage, count() AS visits
FROM (
  SELECT distinct_id, argMax(properties.stage, timestamp) AS last_stage
  FROM events
  WHERE event = 'demo_stage' AND properties.page = 'demo' AND properties.schema_version = 1
    AND timestamp > now() - INTERVAL 30 DAY
  GROUP BY distinct_id
)
GROUP BY last_stage
ORDER BY visits DESC
```

Run them with the read key, which is kept in 1Password and in the GitHub secret `POSTHOG_PERSONAL_API_KEY`, never in the tree; "Reading the data" above says how it is used. The `schema_version` filter also leaves out the one test event used to check the endpoint accepts the body (`distinct_id` `website-analytics-test`, no `schema_version`).

## Rotating the key

If the key is abused, create a new project key in PostHog, change `usageWriteKey`, release, and delete the old key in PostHog. Old installs keep sending to the old key until they update; those reports are refused once it is deleted.

## Reading the data

The daily analysis is `scripts/usage-triage.py`. It makes one read query for the `daily_summary` events of the last N days (default 14) and treats every event as untrusted, because the write key is public: it keeps an event only when `schema_version` is 1, `chk` recomputes, `app_version` is a plain version that is not a test value, the property names are on the list above and every count is a plausible non-negative whole number. It drops an exact repeat of an event, then adds up the events of one install, day and app version, and drops a day whose sum is implausible (more than 1440 active minutes, succeeded above attempted) or that has more than 100 events. It reports how many it discarded and why. The names, the `schema_version` and the checksum salt it accepts come from `scripts/usage-names.json`, which a Swift test keeps equal to the app's own. It then works out, per app version and overall, the gesture success rates, safety stops per active hour, refused sends per Send attempt, launches per install-day and the camera, app and macOS version mix.

Findings come only from the rules in `scripts/usage-thresholds.json` (id, description, metric, comparator, threshold, minimums, and a line on what to look at first). Every rule has a minimum number of installs and of events (default 5 and 30); below them the report says "not enough data" for that rule instead of firing, and it always states the sample size. The thresholds are starting values to be tuned once real data exists.

The read key (`query:read` only) is kept in 1Password and in the GitHub secret `POSTHOG_PERSONAL_API_KEY`, never in the tree. The script takes it, and `POSTHOG_PROJECT_ID`, from the environment and never prints or stores it.

```
POSTHOG_PERSONAL_API_KEY=... POSTHOG_PROJECT_ID=... scripts/usage-triage.py            # report, then the ticket drafts as a dry run
scripts/usage-triage.py --json                                                          # the same, machine-readable, with ticket_drafts
python3 -I -m unittest discover -s scripts -p 'test_usage_triage.py'                    # its tests, no network
```

The checks run these tests on every pull request (the `script-tests` job, which `gate` waits for). The script never talks to GitHub or to any ticket system; `scripts/usage-file-tickets.py` is the one script that talks to Linear. Tickets live in Linear. With `--json` it adds `ticket_drafts` to the report: one ready-to-file draft per firing rule, `{rule_id, marker, title, body_markdown, observed_value, affected_versions}`, where `marker` is the hidden comment `<!-- usage-triage:<rule_id> -->`. The caller is a launchd job on the owner's Mac, with no Claude app involved: `scripts/install-usage-monitor.sh` (with `--dry-run` and `--uninstall`) installs the agent `dev.ensemble.usage-monitor` from `scripts/dev.ensemble.usage-monitor.plist`, which runs `scripts/usage-monitor.sh` every 2 hours. That wrapper reads the PostHog read key, the project id and a Linear API key at run time from the 1Password command-line tool, gives each only to the one process that needs it, and logs one line per result to `~/Library/Logs/Ensemble/usage-monitor.log`. It pipes `usage-triage.py --json` into `scripts/usage-file-tickets.py`, which files and dedupes: it searches Linear's open tickets for the marker; if no open ticket has it, it creates one in team Ensemble (key ENS), project "Ensemble: Board"; if one does, it adds a comment only when `observed_value` moved by 25 percent or more or the affected versions changed (the last value is kept in a hidden line on the ticket, so no local file is needed), so a rule that keeps firing never opens a second ticket. It prints one line per draft (filed, commented, unchanged or refused) and refuses any draft whose text looks like an install id, exiting non-zero. With thin data or no firing rule it files nothing and exits 0. Its tests (`test_usage_file_tickets.py`) use a stand-in Linear and no network. The read key stays in 1Password and in the GitHub secret `POSTHOG_PERSONAL_API_KEY`; the Linear key stays in 1Password only. A draft holds aggregate numbers and version names only: never an install id or a raw event (the script refuses to produce a draft that does), because the repository is public.

### Silence is not health: the summary line and four alerts

With one install none of the rules can fire, so a quiet monitor would look the same as a healthy one. Every run that reaches the analysis therefore logs one summary line (via `usage-file-tickets.py`, even when nothing is filed): days since the last kept report, installs in the window, events kept and discarded, and how many rules had enough data. It never holds an install id, and says so when the row limit cut the read. Four alerts do not need 5 installs. Each is one draft with a stable marker, filed and deduped like a rule, so a repeat run updates the same open ticket and never opens a second; once that ticket is completed, canceled or marked a duplicate, the next firing opens a new one:

- `usage_feed_stale`: no row of any kind arrived in the last 3 days, and at least one kept event exists in the last 60 days.
- `usage_kept_zero`: rows still arrive but none was kept in the last 3 days (a schema or checksum change, or forged events only), and at least one kept event exists in the last 60 days. It cannot fire together with the stale alert.
- `usage_key_unreadable`: the monitor log ends with the same 1Password key-read error twice in a row (`usage-triage.py --key-alert-from-log`, no network and no key). If the unreadable one is the Linear key, nothing can be filed and the log line is the only signal.
- `usage_analysis_failed`: the monitor log ends with its analysis-failure line twice in a row, so PostHog refused or failed the read on two runs (the same reader; the error text the analysis writes above each failure line does not break the run, a good run's result line does).

The two feed alerts count kept events only when judging "has reported before", because the write key is public. They read a 60-day look-back (the rules and the report stay on the 14-day window with unchanged numbers), so a feed silent for more than 60 days looks like one that never reported and fires nothing. The read is newest first; if it reaches the 50000-row limit, neither feed alert fires and the summary line says older rows are missing.

The numbers section of the letter reads one static public file (`products/ensemble.json` on the `footfall` branch of the Footfall repository) with a plain GET: no cookie, no referrer, no credential and nothing about the visitor is sent.
