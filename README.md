# Peeping Tom

A small macOS menu bar app that shows what your Mac runs in the background and when: launchd agents and daemons, and cron jobs, laid out on a timeline of what fires next.

It only looks. It never creates, edits, loads, unloads or starts a job.

Status: early work in progress.

## What it reads

- Launch agents and daemons: `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`, and Apple's own under `/System/Library` (hidden by default).
- Your crontab (`crontab -l`).
- Live state from `launchctl list`, `launchctl print system` and `launchctl print-disabled`. `launchctl list` sees only your logged-in GUI session, so over SSH every agent shows as not loaded.

Calendar jobs (`StartCalendarInterval`, cron) get exact next-run times. Interval jobs (`StartInterval`) count from when launchd loaded them, which macOS doesn't report, so they show as "every N minutes" without a clock time.

Login items and background items registered with the Background Task Management database need `sudo sfltool dumpbtm` to read and aren't covered yet.

## Build and run

Needs macOS 15 or later and the Swift 6 toolchain (the Xcode Command Line Tools are enough).

```sh
./scripts/check.sh            # format lint, build, tests
swift run ptom                # command-line listing of the next 24 hours
./scripts/bundle.sh           # builds build/PeepingTom.app
open build/PeepingTom.app
.build/debug/PeepingTom --snapshot /tmp/peeping-tom   # renders the popover with invented jobs to PNG
```

Click the menu bar icon to see what runs next, then every other job by how it starts (on an interval, always on, at login or boot, on events, and off: disabled or not loaded). Click a job for its schedule, next runs, command, plist and logs. Apple's own jobs are hidden until you turn them on in the menu.

## Licence

MIT. See [LICENSE](LICENSE).
