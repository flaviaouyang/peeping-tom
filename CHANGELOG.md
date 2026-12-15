# Changelog

Notable changes to Peeping Tom are listed here. Versions follow [Semantic Versioning](https://semver.org).

## 1.1.0 (unreleased)

- Each job in the list now shows how soon it runs, then where it comes from: the app or project folder it runs from, or your crontab. A long schedule no longer hides that a job runs tomorrow. The schedule in plain English is in the job's details.
- A new menu bar icon: Tom peeping over his newspaper, in place of the stopwatch.

## 1.0.0 (2026-12-14)

The first public release.

- A menu bar schedule of the cron jobs and the launchd agents and daemons on your Mac, in the order they run next, with plain-English schedules and their state: running, exit code, off or not loaded.
- Job details: the next runs, status and process ID, the schedule as written, the command, the definition file and logs. From there you can reveal the file in Finder, open a log in Console, open Activity Monitor for a running job, and copy a path or process ID.
- Search by name, label or command.
- Light and dark appearance with three palettes each, and a pixel-art reading room whose reader and activity you choose.
- Keyboard shortcuts you can change, and a popover you can resize.
- Open at login, off by default.
- Times follow your Mac's 12- or 24-hour clock setting.
- Read-only: it never changes a job, and it makes no network connections.
- Universal app for Apple silicon and Intel, signed with a Developer ID and notarized.
